# Local helper for the qwen-local Codex provider (127.0.0.1:8091 only).
#   GET  /codex/models      -> models.json (Codex model catalog, via model_catalog_url)
#   ANY  /v1/*              -> proxied to llama-server http://127.0.0.1:8090/v1/*
#                              POST /v1/responses bodies get their `input` sanitized first so llama-server
#                              (b13098) does not reject Codex items such as the goal-mode
#                              function_call_output that has no call_id ("Cannot determine type of 'item'").
# SSE streams are passed through chunk by chunk. Rewrites are logged to <install root>/logs/proxy.log.
# The install root is the parent of this catalog folder, unless INSTALL_ROOT or QWEN_ROOT is set.
import http.server, socketserver, os, json, http.client, gzip, time, threading, traceback, re, hashlib, tempfile
from collections import OrderedDict

ROOT = os.path.dirname(os.path.abspath(__file__))
# Parent of catalog/ is the install folder. INSTALL_ROOT or QWEN_ROOT overrides that.
INSTALL_ROOT = os.environ.get('INSTALL_ROOT') or os.environ.get('QWEN_ROOT') or os.path.dirname(ROOT)
UP_HOST = '127.0.0.1'

def llama_port():
    """Upstream llama-server port. QWEN_LLAMA_PORT wins, then qwen.config.json, then 8090."""
    env = os.environ.get('QWEN_LLAMA_PORT')
    if env and str(env).isdigit():
        return int(env)
    path = os.path.join(INSTALL_ROOT, 'qwen.config.json')
    try:
        with open(path, encoding='utf-8-sig') as handle:
            data = json.load(handle)
        port = data.get('port')
        if isinstance(port, int) and 1 <= port <= 65535:
            return port
    except Exception:
        pass
    return 8090
LOG = os.path.join(INSTALL_ROOT, 'logs', 'proxy.log')
_loglock = threading.Lock()

def log(msg):
    try:
        with _loglock:
            if os.path.exists(LOG) and os.path.getsize(LOG) > 2_000_000:
                os.replace(LOG, LOG + '.1')
            with open(LOG, 'a', encoding='utf-8') as f:
                f.write(time.strftime('%Y-%m-%d %H:%M:%S ') + msg + '\n')
    except Exception:
        pass

USER_ROLES = ('user', 'system', 'developer')

def _txt(v, limit=20000):
    if isinstance(v, str):
        s = v
    else:
        try: s = json.dumps(v, ensure_ascii=False)
        except Exception: s = str(v)
    return s if len(s) <= limit else s[:limit] + '...[truncated]'

def _msg(role, text):
    return {'type': 'message', 'role': role, 'content': [{'type': 'input_text', 'text': text}]}

def _fix_parts(parts, role, notes):
    """Make message content parts acceptable: user/system/developer -> input_text/input_image,
    assistant -> output_text/input_text/refusal."""
    out = []
    for p in parts:
        if not isinstance(p, dict):
            out.append({'type': 'input_text', 'text': _txt(p)}); continue
        t = p.get('type')
        if role in USER_ROLES:
            if t == 'input_text' and 'text' in p:
                out.append(p)
            elif t in ('output_text', 'text') and isinstance(p.get('text'), str):
                out.append({'type': 'input_text', 'text': p['text']}); notes.append('part:%s->input_text' % t)
            elif t == 'input_image' and p.get('image_url'):
                iu = p['image_url']
                if isinstance(iu, dict): iu = iu.get('url', '')
                out.append({'type': 'input_image', 'image_url': iu})
            else:
                out.append({'type': 'input_text', 'text': '[%s] %s' % (t, _txt(p, 4000))}); notes.append('part:%s->text' % t)
        else:
            if t in ('output_text', 'input_text') and isinstance(p.get('text'), str):
                out.append(p)
            elif t == 'refusal' and isinstance(p.get('refusal'), str):
                out.append(p)
            elif t == 'text' and isinstance(p.get('text'), str):
                out.append({'type': 'output_text', 'text': p['text']}); notes.append('part:text->output_text')
            else:
                out.append({'type': 'output_text', 'text': '[%s] %s' % (t, _txt(p, 4000))}); notes.append('part:%s->text' % t)
    return out

def _out_to_valid(o, notes):
    """function_call_output.output must be a string or an array of input_text/input_image."""
    if isinstance(o, str):
        return o
    if o is None:
        return ''
    if isinstance(o, list):
        res, ok = [], True
        for e in o:
            if isinstance(e, dict) and e.get('type') in ('input_text', 'input_image') and \
               (('text' in e) if e['type'] == 'input_text' else bool(e.get('image_url'))):
                res.append(e)
            elif isinstance(e, dict) and e.get('type') in ('output_text', 'text') and isinstance(e.get('text'), str):
                res.append({'type': 'input_text', 'text': e['text']}); notes.append('output-part->input_text')
            else:
                ok = False; break
        if ok:
            return res
        notes.append('output->string')
        return _txt(o)
    notes.append('output->string')
    return _txt(o)

def sanitize_input(items, nsmap=None, search_outputs=None):
    """Return (new_items, notes). Never raises."""
    notes = []
    out = []
    seen_calls = set()   # call_ids of function_calls already emitted
    wire_names = {identity: wire for wire, identity in (nsmap or {}).items()}
    counter = [0]
    def new_id(prefix):
        counter[0] += 1
        return '%s_proxy_%d' % (prefix, counter[0])

    for item_index, it in enumerate(items):
        try:
            if isinstance(it, str):
                out.append(_msg('user', it)); notes.append('str->user'); continue
            if not isinstance(it, dict):
                out.append(_msg('user', _txt(it))); notes.append('nondict->user'); continue
            t = it.get('type')
            role = it.get('role')

            # --- messages (type may be missing for plain {role, content}) ---
            if role in USER_ROLES or role == 'assistant' or t == 'message':
                if role not in USER_ROLES and role != 'assistant':
                    role = 'user'; notes.append('message-role->user')
                c = it.get('content')
                if c is None:
                    parts = []
                elif isinstance(c, str):
                    parts = [{'type': 'input_text' if role in USER_ROLES else 'output_text', 'text': c}]
                elif isinstance(c, list):
                    parts = c
                else:
                    parts = [{'type': 'input_text', 'text': _txt(c)}]
                parts = _fix_parts(parts, role, notes)
                if role == 'assistant':
                    out.append({'type': 'message', 'role': 'assistant', 'content': parts})
                else:
                    if not parts:
                        continue   # empty user/system/developer message: nothing to say
                    out.append({'type': 'message', 'role': role, 'content': parts})
                continue

            # --- function calls ---
            if t == 'custom_tool_call' and it.get('name') == 'apply_patch' and isinstance(it.get('input'), str):
                cid = it.get('call_id') or it.get('id') or new_id('call')
                out.append({'type': 'function_call', 'call_id': cid, 'name': 'apply_patch',
                            'arguments': json.dumps({'patch': it['input']}, ensure_ascii=False)})
                seen_calls.add(cid); notes.append('custom patch->function_call'); continue
            if t == 'function_call':
                cid = it.get('call_id') if isinstance(it.get('call_id'), str) and it.get('call_id') else None
                if not cid:
                    cid = it.get('id') if isinstance(it.get('id'), str) and it.get('id') else new_id('call')
                    notes.append('function_call:+call_id')
                args = it.get('arguments')
                if not isinstance(args, str):
                    args = json.dumps(args if args is not None else {}, ensure_ascii=False)
                    notes.append('function_call:arguments->str')
                fname = str(it.get('name') or 'unknown')
                if isinstance(it.get('namespace'), str) and it.get('namespace'):
                    namespace = it['namespace']
                    fname = wire_names.get((namespace, fname), fname if namespace == 'functions' else flat_name(namespace, fname))
                    notes.append('history function_call namespace->flat name')
                out.append({'type': 'function_call', 'call_id': cid, 'name': fname, 'arguments': args})
                seen_calls.add(cid); continue

            # --- function call outputs ---
            if t == 'function_call_output':
                cid = it.get('call_id') if isinstance(it.get('call_id'), str) and it.get('call_id') else None
                name = it.get('name') or 'tool'
                if cid and cid in seen_calls:
                    out.append({'type': 'function_call_output', 'call_id': cid, 'output': _out_to_valid(it.get('output'), notes)})
                else:
                    # orphan (no matching call earlier in the history, or no call_id at all) -> plain context message
                    o = it.get('output')
                    body = o if isinstance(o, str) else _txt(o)
                    out.append(_msg('user', '[%s]\n%s' % (name, body)))
                    notes.append('orphan function_call_output(%s, call_id=%s)->user message' % (name, 'yes' if cid else 'none'))
                continue

            # --- Codex-native tool search (client execution) ---
            if t == 'tool_search_call':
                cid = it.get('call_id') if isinstance(it.get('call_id'), str) and it.get('call_id') else (it.get('id') or new_id('call'))
                a = it.get('arguments')
                out.append({'type': 'function_call', 'call_id': cid, 'name': 'tool_search',
                            'arguments': a if isinstance(a, str) else json.dumps(a if a is not None else {}, ensure_ascii=False)})
                seen_calls.add(cid); notes.append('tool_search_call->function_call'); continue
            if t == 'tool_search_output':
                cid = it.get('call_id') if isinstance(it.get('call_id'), str) else None
                if search_outputs is not None and item_index in search_outputs:
                    text = search_outputs[item_index]
                else:
                    text = tool_search_output_text(it.get('tools') or [], nsmap)
                if cid and cid in seen_calls:
                    out.append({'type': 'function_call_output', 'call_id': cid, 'output': text})
                else:
                    out.append(_msg('user', '[tool_search]\n' + text))
                notes.append('tool_search_output->function_call_output'); continue

            # --- reasoning ---
            if t == 'reasoning':
                c = it.get('content')
                summary = it.get('summary') or []
                parts = [{'type': 'reasoning_text', 'text': part['text']} for part in (c or [])
                         if isinstance(part, dict) and isinstance(part.get('text'), str)]
                if not parts:
                    parts = [{'type': 'reasoning_text', 'text': part['text']} for part in summary
                             if isinstance(part, dict) and isinstance(part.get('text'), str)]
                    if parts: notes.append('reasoning:summary->content')
                if parts:
                    out.append({'type': 'reasoning', 'summary': summary, 'content': parts})
                else:
                    notes.append('reasoning dropped (no readable text)')
                continue

            # --- anything else ---
            if isinstance(t, str) and (t.endswith('_call_output') or t.endswith('_output')) and isinstance(it.get('call_id'), str):
                cid = it['call_id']
                o = it.get('output')
                if cid in seen_calls:
                    out.append({'type': 'function_call_output', 'call_id': cid, 'output': _out_to_valid(o, notes)})
                    notes.append('%s->function_call_output' % t)
                else:
                    out.append(_msg('user', '[%s]\n%s' % (it.get('name') or t, o if isinstance(o, str) else _txt(o))))
                    notes.append('orphan %s->user message' % t)
                continue
            if isinstance(t, str) and t.endswith('_call') and isinstance(it.get('call_id'), str):
                cid = it['call_id']
                payload = {k: v for k, v in it.items() if k in ('arguments', 'input', 'action', 'command', 'query')}
                args = it.get('arguments') if isinstance(it.get('arguments'), str) else json.dumps(payload, ensure_ascii=False)
                out.append({'type': 'function_call', 'call_id': cid, 'name': str(it.get('name') or t), 'arguments': args})
                seen_calls.add(cid); notes.append('%s->function_call' % t); continue
            if t in ('compaction', 'compaction_summary', 'item_reference') or (not t and 'encrypted_content' in it):
                notes.append('%s dropped' % t); continue
            out.append(_msg('user', '[%s]\n%s' % (t or 'item', _txt({k: v for k, v in it.items() if k not in ('id', 'internal_chat_message_metadata_passthrough', 'encrypted_content')}))))
            notes.append('unknown(%s)->user message' % t)
        except Exception as e:
            notes.append('sanitize error on item: %r' % (e,))
            out.append(it)
    return out, notes


# ---------------------------------------------------------------------------------------------
# Namespace tools (Codex apps / plugins): llama-server skips tools of type "namespace", so we flatten
# them into ordinary function tools and map the names back in the model's responses.
# Which namespaces are exposed is controlled by tool-config.json next to this script (re-read on change).
# ---------------------------------------------------------------------------------------------
CFG_PATH = os.path.join(ROOT, 'tool-config.json')
DEFAULT_CFG = {
    'mode': 'search',   # 'search' = Codex-native tool_search (deferred tools); 'triggers' = keyword-loaded namespaces
    'coding_namespaces': ['functions', 'multi_agent_v1', 'multi_agent_v2', 'mcp__node_repl',
                          'mcp__serena', 'mcp__context7', 'mcp__ast_grep', 'mcp__github', 'mcp__codex_apps__github'],
    'always': ['multi_agent_v1', 'mcp__cua_repl', 'mcp__node_repl'],
    'keywords': {
        'mcp__codex_apps__gmail': ['gmail', 'email', 'e-mail', 'inbox'],
        'mcp__codex_apps__google_calendar': ['calendar', 'meeting', 'appointment', 'availability'],
        'mcp__codex_apps__google_contacts': ['contact'],
        'mcp__codex_apps__google_drive': ['google drive', 'drive', 'google doc', 'google sheet', 'spreadsheet', 'google slides'],
        'mcp__codex_apps__github': ['github', 'pull request'],
        'mcp__codex_apps__automations': ['automation', 'remind me', 'reminder'],
        'mcp__codex_apps__codex_document_control': ['document control', 'document session'],
        'mcp__codex_apps__sites': ['chatgpt site', 'publish a site'],
        'mcp__codex_apps__chatgpt_space': ['chatgpt space'],
        'mcp__codex_apps__health': ['health data', 'apple health', 'my health'],
        'mcp__codex_apps__plugin_management': ['plugin', 'install an app'],
        'mcp__codex_apps__pets': ['pet '],
        'mcp__codex_apps__vercel': ['vercel']
    },
    'desc_chars': 300,
    'param_desc_chars': 100,
    'max_namespace_chars': 90000,
    'max_total_chars': 130000
}
_cfg_cache = {'mtime': None, 'cfg': DEFAULT_CFG}

def load_cfg():
    try:
        m = os.path.getmtime(CFG_PATH)
        config_path = os.path.join(INSTALL_ROOT, 'qwen.config.json')
        try:
            m = (m, os.path.getmtime(config_path))
        except OSError:
            m = (m, None)
        if m != _cfg_cache['mtime']:
            c = dict(DEFAULT_CFG)
            with open(CFG_PATH, encoding='utf-8-sig') as handle:
                c.update(json.load(handle))
            try:
                with open(config_path, encoding='utf-8-sig') as handle:
                    settings = json.load(handle)
                mode = settings.get('toolMode')
                if mode in ('search', 'triggers'):
                    c['mode'] = mode
                if settings.get('vision') is True and isinstance(settings.get('mmprojRelativePath'), str):
                    c['vision_projector'] = os.path.join(INSTALL_ROOT, settings['mmprojRelativePath'])
            except Exception:
                pass
            _cfg_cache.update(mtime=m, cfg=c)
    except FileNotFoundError:
        pass
    except Exception as e:
        log('tool-config.json unreadable: %r (using last good/default)' % (e,))
    return _cfg_cache['cfg']

def alias(ns):
    if ns.startswith('mcp__codex_apps__'): a = 'app_' + ns[len('mcp__codex_apps__'):]
    elif ns.startswith('mcp__'): a = 'mcp_' + ns[5:]
    else: a = ns
    return re.sub(r'[^A-Za-z0-9_-]', '_', a)

def flat_name(ns, name, used=None):
    base = alias(ns) + '__' + re.sub(r'[^A-Za-z0-9_-]', '_', name).lstrip('_')
    h = hashlib.md5((ns + '/' + name).encode()).hexdigest()[:6]
    if len(base) > 64: base = base[:57] + '_' + h
    if used is not None and base in used: base = base[:57] + '_' + h
    return base

def _trim_desc(o, n):
    if isinstance(o, dict):
        return {k: (v[:n] if k == 'description' and isinstance(v, str) else _trim_desc(v, n)) for k, v in o.items()}
    if isinstance(o, list):
        return [_trim_desc(x, n) for x in o]
    return o

def _user_text(inp):
    """Text typed by the user (not injected context such as <environment_context> or AGENTS.md)."""
    parts = []
    if isinstance(inp, str): return inp
    for it in inp or []:
        if isinstance(it, dict) and it.get('role') == 'user':
            c = it.get('content')
            cs = [c] if isinstance(c, str) else [x.get('text') for x in (c or []) if isinstance(x, dict)]
            for t in cs:
                if isinstance(t, str) and not t.lstrip().startswith(('<', '#')) and len(t) < 6000:
                    parts.append(t)
    return '\n'.join(parts).lower()

def _used_namespaces(inp):
    u = set()
    for it in inp if isinstance(inp, list) else []:
        if isinstance(it, dict) and it.get('type') == 'function_call' and isinstance(it.get('namespace'), str):
            u.add(it['namespace'])
    return u

SEARCH_HINT = ("\n\nDeferred tools include Codex apps and plugins, for example Gmail, Google Calendar, Google Contacts, "
               "Google Drive, GitHub, Vercel, ChatGPT Sites/Space, automations, sub-agents (multi_agent_v1), node_repl and "
               "computer use. Before saying that a tool, app or integration is not available, call tool_search with a short "
               "query (e.g. 'gmail search emails', 'vercel list projects'). Tools it finds become callable in the next step.")
SEARCH_SENTINEL = ('\x00tool_search', None)
PATCH_SENTINEL = ('\x00custom_apply_patch', None)
CODING_SEARCH_HINT = (' Search for the exact tool or integration, e.g. "serena find_symbol", '
                      '"context7 query-docs", or "multi_agent_v1 spawn_agent".')
CONSUMER_APPS = {'gmail', 'google_calendar', 'google_contacts', 'google_drive', 'health',
                 'pets', 'sites', 'chatgpt_space', 'automations'}

def search_mentions_app(entry, query, keywords):
    """A broad code-tool search can also return unrelated consumer apps."""
    name = entry.get('name') or ''
    for app in CONSUMER_APPS:
        ns = 'mcp__codex_apps__' + app
        if name == ns or name.startswith(ns + '__'):
            terms = [ns, app, app.replace('_', ' '), *keywords.get(ns, [])]
            return any(re.search(r'(?<![a-z0-9])' + re.escape(term.strip()) + r'(?![a-z0-9])', query, re.I)
                       for term in terms if term.strip())
    return True

def patch_function(tool):
    """Codex 0.175 accepts freeform only. llama.cpp consumes JSON function tools."""
    return {'type': 'function', 'name': 'apply_patch',
            'description': (tool.get('description') or 'Apply a patch to workspace files.') +
                           ' Pass the complete multiline patch in patch. Start with *** Begin Patch, '
                           'use *** Add File:, *** Update File: or *** Delete File:, and end with *** End Patch.',
            'parameters': {'type': 'object', 'properties': {'patch': {'type': 'string'}},
                           'required': ['patch'], 'additionalProperties': False}}

def patch_input(arguments):
    if not arguments:
        return ''
    try:
        parsed = json.loads(arguments) if isinstance(arguments, str) else arguments
        if isinstance(parsed, dict) and isinstance(parsed.get('patch'), str):
            return parsed['patch']
    except ValueError:
        pass
    # Let Codex reject malformed model arguments and return its normal patch error.
    return '[Invalid apply_patch arguments: expected a JSON object containing a patch string]'

_catalog_lock = threading.Lock()

def update_catalog(path, features):
    with open(path, 'rb') as handle:
        data = handle.read()
    catalog = json.loads(data)
    changed = False
    for model in catalog['models']:
        if model.get('slug') == 'qwen4-35b-a3b' and any(model.get(k) != v for k, v in features.items()):
            model.update(features)
            changed = True
    if changed:
        data = (json.dumps(catalog, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
        # The CLI opens its catalog independently. Publish one complete JSON document.
        with tempfile.NamedTemporaryFile(dir=os.path.dirname(path), delete=False) as tmp:
            tmp_path = tmp.name
            try:
                tmp.write(data)
            except BaseException:
                tmp.close()
                os.unlink(tmp_path)
                raise
        try:
            os.replace(tmp_path, path)
        finally:
            if os.path.exists(tmp_path):
                os.unlink(tmp_path)
    return data

def sync_catalogs():
    """The launcher GETs /codex/models before starting the CLI, which reads the static copy."""
    with _catalog_lock:
        cfg = load_cfg()
        projector = cfg.get('vision_projector')
        modalities = ['text', 'image'] if projector and os.path.isfile(projector) else ['text']
        features = {'supports_search_tool': cfg.get('mode', 'search') == 'search',
                    'input_modalities': modalities, 'apply_patch_tool_type': 'freeform'}
        data = update_catalog(os.path.join(ROOT, 'models.json'), features)
        static = os.path.join(INSTALL_ROOT, 'codex', 'qwen4-model.json')
        if os.path.isfile(static):
            update_catalog(static, features)
        return data

def _namespace_functions(entry):
    """Yield client-side identities in the order supplied by tool_search."""
    if not isinstance(entry, dict):
        return
    if entry.get('type') == 'namespace':
        namespace = entry.get('name')
        if namespace == 'functions':
            namespace = None
        for tool in entry.get('tools') or []:
            if isinstance(tool, dict) and tool.get('type') == 'function' and tool.get('name'):
                yield namespace, tool
    elif entry.get('type') == 'function' and entry.get('name'):
        yield None, entry


def tool_search_output_text(tools, nsmap=None):
    names = {identity: wire for wire, identity in (nsmap or {}).items()}
    lines = []
    for entry in tools:
        for namespace, tool in _namespace_functions(entry):
            identity = namespace, tool['name']
            if nsmap is not None and identity not in names:
                continue  # A schema that did not fit the budget is unavailable.
            wire = names.get(identity) or (flat_name(*identity) if namespace else tool['name'])
            lines.append('- %s: %s' % (wire, (tool.get('description') or '').replace('\n', ' ')[:160]))
    if not lines:
        return 'No matching tools available. Try a narrower query.'
    return 'Available tools:\n' + '\n'.join(lines)


def flatten_tools(tools, inp, search_outputs=None):
    """Build a deterministic base prefix, then append discoveries in history order."""
    cfg = load_cfg()
    coding = os.environ.get('QWEN_TOOL_PROFILE', cfg.get('profile')) == 'coding'
    allowed = set(cfg['coding_namespaces'] if coding else cfg['always'])
    text, usedns = _user_text(inp), _used_namespaces(inp)
    search_on = any(isinstance(t, dict) and t.get('type') == 'tool_search' for t in tools)
    out, nsmap, notes = [], {}, []
    identities = set()
    chars = 2  # JSON list brackets
    namespace_chars = {}

    def append(tool, identity, namespace=None, core=False):
        nonlocal chars
        if identity in identities:
            return
        size = len(json.dumps(tool, ensure_ascii=False)) + (2 if out else 0)
        if not core and (chars + size > cfg['max_total_chars'] or
                         namespace_chars.get(namespace, 0) + size > cfg['max_namespace_chars']):
            notes.append('dropped over-budget tool ' + tool['name'])
            return
        chars += size
        namespace_chars[namespace] = namespace_chars.get(namespace, 0) + size
        identities.add(identity)
        nsmap[tool['name']] = identity
        out.append(tool)

    def expose(entry, discovered=False):
        functions = _namespace_functions(entry)
        if not discovered:
            functions = sorted(functions, key=lambda pair: pair[1]['name'])
        ns_desc = (entry.get('description') or '').replace('\n', ' ')[:200]
        for i, (namespace, tool) in enumerate(functions):
            name = tool['name']
            identity = namespace, name
            if identity in identities:
                continue
            if namespace:
                wire = flat_name(namespace, name, nsmap)
            else:
                wire = name
            if namespace is None and name == 'apply_patch':
                built = dict(tool)  # Retain the native function's patch parameter schema.
            else:
                desc = (tool.get('description') or '')[:cfg['desc_chars']]
                if i == 0 and ns_desc and entry.get('type') == 'namespace':
                    desc = ns_desc + ' | ' + desc
                built = {'type': 'function', 'name': wire, 'description': desc,
                         'parameters': _trim_desc(tool.get('parameters') or {'type': 'object', 'properties': {}},
                                                  cfg['param_desc_chars'])}
                if 'strict' in tool:
                    built['strict'] = tool['strict']
            append(built, identity, namespace, core=namespace is None and name == 'apply_patch')

    def sort_key(tool):
        return tool.get('name') or tool.get('type') or ''

    valid = [t for t in tools if isinstance(t, dict)]
    if len(valid) < len(tools):
        notes.append('dropped malformed tool')
    for t in sorted(valid, key=sort_key):
        ty = t.get('type')
        if ty == 'apply_patch' or (ty == 'custom' and t.get('name') == 'apply_patch'):
            append(patch_function(t), PATCH_SENTINEL, core=True)
        elif ty == 'function' and t.get('name'):
            name = t['name']
            # Older clients may send MCP functions already flattened.
            if coding and search_on and name.startswith('mcp__') and not any(
                    name.startswith(ns + '__') for ns in allowed):
                notes.append('deferred coding-profile tool ' + name)
                continue
            append(t, (None, name), core=True)
        elif ty == 'tool_search':
            desc = (t.get('description') or 'Search for deferred tools.') + (CODING_SEARCH_HINT if coding else SEARCH_HINT)
            params = t.get('parameters') or {'type': 'object', 'properties': {'query': {'type': 'string'},
                                             'limit': {'type': 'number'}}, 'required': ['query']}
            append({'type': 'function', 'name': 'tool_search', 'description': desc, 'parameters': params},
                   SEARCH_SENTINEL, core=True)
        elif ty != 'namespace':
            notes.append('dropped unsupported tool ' + str(t.get('name') or ty))

    for entry in sorted((t for t in valid if t.get('type') == 'namespace'), key=sort_key):
        ns = entry.get('name') or ''
        include = ns == 'functions' or ns in allowed
        if not coding:
            include = include or search_on
        if not search_on:
            include = include or ns in usedns or any(k in text for k in cfg['keywords'].get(ns, []))
        if include:
            expose(entry)
        else:
            notes.append('deferred namespace ' + ns)

    queries = {}
    for item_index, item in enumerate(inp if isinstance(inp, list) else []):
        if not isinstance(item, dict):
            continue
        if coding and item.get('type') == 'tool_search_call':
            args = item.get('arguments')
            if isinstance(args, str):
                try: args = json.loads(args)
                except ValueError: args = None
            if isinstance(args, dict) and isinstance(args.get('query'), str) and item.get('call_id'):
                queries[item['call_id']] = args['query']
        if item.get('type') == 'tool_search_output':
            query = queries.get(item.get('call_id'))
            entries = []
            for entry in item.get('tools') or []:
                if isinstance(entry, dict):
                    if query is not None and not search_mentions_app(entry, query, cfg['keywords']):
                        notes.append('deferred unrelated search result ' + entry['name'])
                        continue
                    expose(entry, discovered=True)
                    entries.append(entry)
            if search_outputs is not None:
                search_outputs[item_index] = tool_search_output_text(entries, nsmap)
    return out, nsmap, notes


_tool_orders = OrderedDict()
_tool_order_lock = threading.Lock()

def order_session_tools(tools, session):
    """Keep existing tool definitions in place when Codex advertises additional tools."""
    if not isinstance(session, str) or not session or len(session) > 512 or not tools:
        return tools
    with _tool_order_lock:
        prior = _tool_orders.pop(session, ())
        available = {tool['name']: tool for tool in tools}
        result = [available.pop(name) for name in prior if name in available]
        result.extend(available.values())
        _tool_orders[session] = tuple(tool['name'] for tool in result)
        if len(_tool_orders) > 256:
            _tool_orders.popitem(last=False)
        return result


def compact_request(payload):
    """Summarize readable history via llama-server's local Responses endpoint."""
    items = payload.get('input')
    if isinstance(items, str):
        items = [_msg('user', items)]
    if not isinstance(items, list):
        raise ValueError('compaction requires an input string or array')
    items, _ = sanitize_input(items)
    items = [item for item in items if item.get('type') != 'reasoning']
    items.append(_msg('user', 'Write a concise handoff for the next turn. Preserve the objective, '
                      'requirements, file paths, commands, test results, decisions and remaining work. '
                      'Only summarize the preceding conversation.'))
    result = {'model': payload['model'], 'input': items, 'stream': False,
              'max_output_tokens': payload.get('max_output_tokens') or 4096}
    if payload.get('instructions'):
        result['instructions'] = payload['instructions']
    return result

def compact_result(payload):
    messages = [item for item in payload.get('output', []) if item.get('type') == 'message'
                and item.get('role') == 'assistant' and any(
                    part.get('type') == 'output_text' and (part.get('text') or '').strip()
                    for part in item.get('content', []))]
    if payload.get('status') != 'completed' or not messages:
        raise ValueError('upstream did not finish a compaction summary')
    result = {key: payload[key] for key in ('id', 'created_at', 'usage') if key in payload}
    return dict(result, object='response.compaction', output=messages)


def map_back(o, nsmap, ctx=None):
    """Rewrite model output items back to what Codex expects:
    flattened names -> name + namespace; a tool_search function call -> a client tool_search_call item."""
    ch = False
    if isinstance(o, dict):
        if o.get('type') == 'function_call' and isinstance(o.get('name'), str) and o['name'] in nsmap and not o.get('namespace'):
            ns, nm = nsmap[o['name']]
            if (ns, nm) == PATCH_SENTINEL:
                o['type'] = 'custom_tool_call'
                o['input'] = patch_input(o.pop('arguments', ''))
                if ctx is not None and o.get('id'):
                    ctx.setdefault('patch_ids', set()).add(o['id'])
            elif (ns, nm) == SEARCH_SENTINEL:
                a = o.get('arguments')
                try:
                    args = json.loads(a) if isinstance(a, str) and a.strip() else (a if isinstance(a, dict) else {})
                except Exception:
                    args = {'query': a}
                if not isinstance(args, dict): args = {'query': str(args)}
                if isinstance(args.get('limit'), float): args['limit'] = int(args['limit'])
                new = {'type': 'tool_search_call', 'call_id': o.get('call_id'), 'execution': 'client',
                       'status': o.get('status') or 'completed', 'arguments': args}
                if o.get('id'):
                    new['id'] = o['id']
                    if ctx is not None: ctx.setdefault('search_ids', set()).add(o['id'])
                o.clear(); o.update(new)
            else:
                if ns is None and o['name'] == nm:
                    return False
                o['name'] = nm
                if ns: o['namespace'] = ns
            return True
        for v in o.values(): ch = map_back(v, nsmap, ctx) or ch
    elif isinstance(o, list):
        for v in o: ch = map_back(v, nsmap, ctx) or ch
    return ch

def rewrite_sse_event(ev, nsmap, ctx):
    """ev: raw bytes of one SSE event (without its blank-line terminator). Returns bytes, or None to drop it.
    Only events that mention a function_call are parsed."""
    if b'function_call' not in ev:
        return ev
    lines = ev.split(b'\n'); changed = False
    for i, ln in enumerate(lines):
        if ln.startswith(b'data:') and b'function_call' in ln:
            try:
                o = json.loads(ln[5:].strip())
            except Exception:
                continue
            ty = o.get('type', '') if isinstance(o, dict) else ''
            if ty.startswith('response.function_call_arguments') and o.get('item_id') in ctx.get('patch_ids', ()):
                if ty == 'response.function_call_arguments.delta':
                    return None  # JSON escapes may be split across deltas.
                if ty == 'response.function_call_arguments.done':
                    o['type'] = 'response.custom_tool_call_input.done'
                    o['input'] = patch_input(o.pop('arguments', ''))
                    lines[i] = b'data: ' + json.dumps(o, ensure_ascii=False).encode('utf-8')
                    for k, line in enumerate(lines):
                        if line.startswith(b'event:'):
                            lines[k] = b'event: response.custom_tool_call_input.done'
                    changed = True
                    continue
            if ty.startswith('response.function_call_arguments') and o.get('item_id') in ctx.get('search_ids', ()):
                return None   # argument deltas of a tool_search call: Codex gets the final tool_search_call item
            if map_back(o, nsmap, ctx):
                lines[i] = b'data: ' + json.dumps(o, ensure_ascii=False).encode('utf-8'); changed = True
    return b'\n'.join(lines) if changed else ev

HOP = {'connection', 'keep-alive', 'proxy-authenticate', 'proxy-authorization', 'te', 'trailers',
       'transfer-encoding', 'upgrade', 'content-length', 'host', 'accept-encoding'}

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *a): pass

    def _send_plain(self, code, body=b'', ctype='application/json'):
        self.send_response(code); self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body))); self.end_headers()
        if self.command != 'HEAD': self.wfile.write(body)

    def do_GET(self):
        p = self.path.split('?')[0].rstrip('/')
        if p in ('/codex/models', '/models'):
            return self._send_plain(200, sync_catalogs())
        if self.path.startswith('/v1/'):
            return self._proxy()
        self._send_plain(404)

    do_HEAD = do_GET
    def do_POST(self):
        if self.path.startswith('/v1/'): return self._proxy()
        self._send_plain(404)
    do_PUT = do_DELETE = do_PATCH = do_OPTIONS = do_POST

    def _proxy(self):
        up = None
        started = time.monotonic()
        turn = self.command == 'POST' and self.path.split('?')[0].rstrip('/') == '/v1/responses'
        compact = self.command == 'POST' and self.path.split('?')[0].rstrip('/') == '/v1/responses/compact'
        tool_count = input_count = dropped = deferred = patch_tools = None
        sanitized = False
        status = 502
        try:
            n = int(self.headers.get('Content-Length') or 0)
            body = self.rfile.read(n) if n else b''
            path = self.path
            rewrote = False
            nsmap = {}
            if compact:
                encoding = (self.headers.get('Content-Encoding') or 'identity').lower()
                if encoding not in ('identity', 'gzip'):
                    return self._send_plain(415, b'{"error":{"message":"unsupported compaction encoding"}}')
                try:
                    payload = json.loads(gzip.decompress(body) if encoding == 'gzip' else body)
                    body = json.dumps(compact_request(payload), ensure_ascii=False).encode('utf-8')
                except (AttributeError, OSError, EOFError, KeyError, TypeError, ValueError):
                    return self._send_plain(400, b'{"error":{"message":"invalid compaction request"}}')
                path, rewrote = '/v1/responses', True
            if turn and body:
                raw = body
                enc = (self.headers.get('Content-Encoding') or '').lower()
                try:
                    if enc == 'gzip': raw = gzip.decompress(body)
                    elif enc not in ('', 'identity'): raw = None
                except Exception:
                    raw = None
                if raw is not None:
                    try:
                        j = json.loads(raw)
                        if os.path.exists(os.path.join(INSTALL_ROOT, 'logs', 'dump-tools.flag')):
                            open(os.path.join(INSTALL_ROOT, 'logs', 'dump-request.json'), 'w', encoding='utf-8').write(json.dumps(j, ensure_ascii=False, indent=1))
                        tool_count = dropped = deferred = patch_tools = 0
                        items = j.get('input')
                        search_outputs = {}
                        input_count = len(items) if isinstance(items, list) else int(isinstance(items, str))
                        if isinstance(j.get('tools'), list):
                            t2, nsmap, notes = flatten_tools(j['tools'], items, search_outputs)
                            session = (self.headers.get('session_id') or self.headers.get('x-codex-session-id')
                                       or j.get('prompt_cache_key'))
                            t2 = order_session_tools(t2, session)
                            rewrote = t2 != j['tools']
                            j['tools'] = t2
                            tool_count = len(t2)
                            dropped = sum(n.startswith('dropped') for n in notes)
                            deferred = sum(n.startswith('deferred') for n in notes)
                            patch_tools = sum(t.get('name') == 'apply_patch' for t in t2)
                        if isinstance(items, list):
                            new, notes = sanitize_input(items, nsmap, search_outputs)
                            sanitized = bool(notes) or new != items
                            j['input'] = new
                        if rewrote or sanitized:
                            body = json.dumps(j, ensure_ascii=False).encode('utf-8')
                            rewrote = True
                    except Exception as e:
                        log('sanitize skipped (%r)' % (e,))
                        rewrote = False
                        nsmap = {}
                        tool_count = input_count = dropped = deferred = patch_tools = None
            headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP and not (rewrote and k.lower() == 'content-encoding')}
            headers['Content-Length'] = str(len(body))
            up = http.client.HTTPConnection(UP_HOST, llama_port(), timeout=10)
            up.connect()
            up.sock.settimeout(1800)
            up.request(self.command, path, body=body if body else None, headers=headers)
            r = up.getresponse()
            status = r.status
            if r.status >= 400:
                log('UPSTREAM %d for %s %s' % (r.status, self.command, path))
            ctype = (r.getheader('Content-Type') or '').lower()
            mode = 'pass'
            if compact and status == 200:
                data = json.dumps(compact_result(json.loads(r.read())), ensure_ascii=False).encode('utf-8')
                return self._send_plain(200, data)
            if nsmap and r.status == 200 and self.command == 'POST':
                if 'text/event-stream' in ctype: mode = 'sse'
                elif 'json' in ctype: mode = 'json'
            if mode == 'json':
                data = r.read()
                try:
                    o = json.loads(data)
                    if map_back(o, nsmap):
                        data = json.dumps(o, ensure_ascii=False).encode('utf-8'); log('mapped function_call name(s) back (json)')
                except Exception as e:
                    log('json map-back failed %r' % (e,))
                self.send_response(r.status)
                for k, v in r.getheaders():
                    if k.lower() in HOP: continue
                    self.send_header(k, v)
                self.send_header('Content-Length', str(len(data))); self.end_headers()
                self.wfile.write(data); self.wfile.flush()
                return
            self.send_response(r.status)
            clen = r.getheader('Content-Length')
            for k, v in r.getheaders():
                if k.lower() in HOP: continue
                self.send_header(k, v)
            chunked = (clen is None or mode == 'sse') and self.command != 'HEAD'
            if clen is not None and not chunked: self.send_header('Content-Length', clen)
            if chunked: self.send_header('Transfer-Encoding', 'chunked')
            self.end_headers()
            def emit(data):
                if not data: return
                if chunked: self.wfile.write(b'%x\r\n' % len(data) + data + b'\r\n')
                else: self.wfile.write(data)
                self.wfile.flush()
            if self.command != 'HEAD':
                buf = b''
                ctx = {}
                while True:
                    data = r.read1(65536) if hasattr(r, 'read1') else r.read(8192)
                    if not data: break
                    if mode == 'sse':
                        buf += data
                        while True:
                            m = re.search(rb'\r?\n\r?\n', buf)
                            if not m: break
                            ev, sep, buf = buf[:m.start()], buf[m.start():m.end()], buf[m.end():]
                            ev2 = rewrite_sse_event(ev, nsmap, ctx)
                            if ev2 is not None: emit(ev2 + sep)
                    else:
                        emit(data)
                if buf: emit(buf)
                if chunked:
                    self.wfile.write(b'0\r\n\r\n'); self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            self.close_connection = True   # client went away; closing upstream below cancels generation
        except Exception as e:
            log('PROXY ERROR %r %s' % (e, traceback.format_exc()[-400:]))
            try:
                self._send_plain(502, json.dumps({'error': {'message': 'proxy error: %r' % (e,), 'type': 'proxy_error'}}).encode())
            except Exception:
                self.close_connection = True
        finally:
            if up is not None:
                try: up.close()
                except Exception: pass
            if turn:
                log('turn /v1/responses tools=%s input_items=%s status=%d elapsed_ms=%d dropped=%s '
                    'deferred=%s sanitized=%d apply_patch=%s' %
                    (tool_count, input_count, status, (time.monotonic() - started) * 1000,
                     dropped, deferred, sanitized, patch_tools))
            if compact:
                log('compact /v1/responses/compact upstream_status=%d elapsed_ms=%d' %
                    (status, (time.monotonic() - started) * 1000))

class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True; allow_reuse_address = True

if __name__ == '__main__':
    log('proxy start'); sync_catalogs()
    S(('127.0.0.1', int(os.environ.get('QWEN_PROXY_PORT', '8091'))), H).serve_forever()

