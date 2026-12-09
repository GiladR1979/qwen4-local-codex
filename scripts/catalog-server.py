# Local helper for the qwen-local Codex provider (127.0.0.1:8091 only).
#   GET  /codex/models      -> models.json (Codex model catalog, via model_catalog_url)
#   ANY  /v1/*              -> proxied to llama-server http://127.0.0.1:8090/v1/*
#                              POST /v1/responses bodies get their `input` sanitized first so llama-server
#                              (b13098) does not reject Codex items such as the goal-mode
#                              function_call_output that has no call_id ("Cannot determine type of 'item'").
# SSE streams are passed through chunk by chunk. Rewrites are logged to <install root>/logs/proxy.log.
# The install root is the parent of this catalog folder, unless INSTALL_ROOT or QWEN_ROOT is set.
import http.server, socketserver, os, json, http.client, gzip, time, threading, traceback, re, hashlib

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

def sanitize_input(items):
    """Return (new_items, notes). Never raises."""
    notes = []
    out = []
    seen_calls = set()   # call_ids of function_calls already emitted
    counter = [0]
    def new_id(prefix):
        counter[0] += 1
        return '%s_proxy_%d' % (prefix, counter[0])

    for it in items:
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
                    fname = flat_name(it['namespace'], fname); notes.append('history function_call namespace->flat name')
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
                text = tool_search_output_text(it.get('tools') or [])
                if cid and cid in seen_calls:
                    out.append({'type': 'function_call_output', 'call_id': cid, 'output': text})
                else:
                    out.append(_msg('user', '[tool_search]\n' + text))
                notes.append('tool_search_output->function_call_output'); continue

            # --- reasoning ---
            if t == 'reasoning':
                c = it.get('content')
                text = None
                if isinstance(c, list) and c and isinstance(c[0], dict) and isinstance(c[0].get('text'), str):
                    text = c[0]['text']
                elif isinstance(it.get('summary'), list) and it['summary'] and isinstance(it['summary'][0], dict) \
                        and isinstance(it['summary'][0].get('text'), str):
                    text = it['summary'][0]['text']; notes.append('reasoning:summary->content')
                if text:
                    out.append({'type': 'reasoning', 'summary': it['summary'] if isinstance(it.get('summary'), list) else [],
                                'content': [{'type': 'reasoning_text', 'text': text}]})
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
            c = dict(DEFAULT_CFG); c.update(json.load(open(CFG_PATH, encoding='utf-8-sig')))
            try:
                with open(config_path, encoding='utf-8-sig') as handle:
                    mode = json.load(handle).get('toolMode')
                if mode in ('search', 'triggers'):
                    c['mode'] = mode
            except Exception:
                pass
            _cfg_cache.update(mtime=m, cfg=c)
            threading.Thread(target=sync_profile_catalog, daemon=True).start()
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

def catalog_bytes(path):
    """Serve the model catalog with supports_search_tool following tool-config.json 'mode'."""
    data = open(path, 'rb').read()
    try:
        want = load_cfg().get('mode', 'search') == 'search'
        j = json.loads(data)
        ch = False
        for m in j.get('models', []) if isinstance(j, dict) else []:
            if isinstance(m, dict) and m.get('supports_search_tool') != want:
                m['supports_search_tool'] = want; ch = True
        if ch: data = json.dumps(j, ensure_ascii=False, indent=2).encode('utf-8')
    except Exception as e:
        log('catalog patch failed %r' % (e,))
    return data

def sync_profile_catalog():
    """The `qwen` CLI profile reads a static catalog file; keep its supports_search_tool in line with mode."""
    path = os.path.join(INSTALL_ROOT, 'codex', 'qwen4-model.json')
    try:
        old = open(path, 'rb').read(); new = catalog_bytes(path)
        if new != old:
            open(path, 'wb').write(new); log('synced supports_search_tool in %s' % path)
    except Exception as e:
        log('profile catalog sync failed %r' % (e,))

def _flat_ns_tools(ns, ns_desc, inner, used, nsmap, cfg, first_prefix=True):
    built = []
    for i, x in enumerate(inner):
        if not (isinstance(x, dict) and x.get('type') == 'function' and x.get('name')):
            continue
        if ns in ('functions', '', None):
            fn = x['name']
            nsmap[fn] = (None, x['name'])
        else:
            fn = flat_name(ns, x['name'], used); nsmap[fn] = (ns, x['name'])
        used.add(fn)
        d = (x.get('description') or '')[:cfg['desc_chars']]
        if i == 0 and first_prefix and ns_desc:
            d = ns_desc.replace('\n', ' ')[:200] + ' | ' + d
        built.append({'type': 'function', 'name': fn, 'description': d,
                      'parameters': _trim_desc(x.get('parameters') or {'type': 'object', 'properties': {}}, cfg['param_desc_chars'])})
    return built

def tool_search_output_text(tools):
    lines = []
    for ns in tools:
        if not isinstance(ns, dict): continue
        if ns.get('type') == 'namespace':
            for x in ns.get('tools') or []:
                if isinstance(x, dict) and x.get('name'):
                    fn = x['name'] if ns.get('name') in ('functions', '', None) else flat_name(ns.get('name') or '', x['name'])
                    lines.append('- %s: %s' % (fn, (x.get('description') or '').replace('\n', ' ')[:160]))
        elif ns.get('name'):
            lines.append('- %s: %s' % (ns['name'], (ns.get('description') or '').replace('\n', ' ')[:160]))
    if not lines:
        return 'No matching tools found. Try a different query.'
    return 'Found %d tool(s); they are now available to call:\n' % len(lines) + '\n'.join(lines)

def flatten_tools(tools, inp):
    """Return (new_tools, nsmap {flat_name: (namespace|None, tool_name)}, notes)."""
    cfg = load_cfg()
    text = _user_text(inp); usedns = _used_namespaces(inp)
    used = {t.get('name') for t in tools if isinstance(t, dict) and t.get('type') == 'function'}
    out, nsmap, notes = [], {}, []
    loaded, skipped, total = [], [], 0
    search_on = any(isinstance(t, dict) and t.get('type') == 'tool_search' for t in tools)
    for t in tools:
        if not isinstance(t, dict):
            out.append(t); continue
        ty = t.get('type')
        if ty == 'function':
            out.append(t)
        elif ty == 'tool_search':
            desc = (t.get('description') or 'Search for deferred tools.') + SEARCH_HINT
            out.append({'type': 'function', 'name': 'tool_search', 'description': desc,
                        'parameters': t.get('parameters') or {'type': 'object', 'properties': {'query': {'type': 'string'}, 'limit': {'type': 'number'}}, 'required': ['query']}})
            nsmap['tool_search'] = SEARCH_SENTINEL; used.add('tool_search')
            notes.append('tool_search exposed as function')
        elif ty == 'namespace':
            ns = t.get('name') or ''
            inner = t.get('tools') or []
            # Codex chose to send this namespace directly: in search mode always expose it.
            include = search_on or (ns in cfg['always'] or ns in usedns or
                                    any(k in text for k in cfg['keywords'].get(ns, [])))
            tmpmap = {}
            built = _flat_ns_tools(ns, t.get('description'), inner, used, tmpmap, cfg)
            nsmap.update(tmpmap)
            if not include:
                skipped.append(ns); continue
            size = len(json.dumps(built, ensure_ascii=False))
            if size > cfg['max_namespace_chars']:
                notes.append('namespace %s too large (%d chars), not exposed' % (ns, size)); continue
            if total + size > cfg['max_total_chars']:
                notes.append('namespace %s over total tool budget, not exposed' % ns); continue
            total += size; out.extend(built); loaded.append('%s(%d)' % (ns, len(built)))
        else:
            notes.append('dropped unsupported tool type %s%s' % (ty, ' (%s)' % t.get('name') if t.get('name') else ''))
    # Tools found by earlier tool_search calls in this chat (Codex keeps tool_search_output in history).
    found = 0
    for it in inp if isinstance(inp, list) else []:
        if isinstance(it, dict) and it.get('type') == 'tool_search_output':
            for ns in it.get('tools') or []:
                if not isinstance(ns, dict): continue
                if ns.get('type') == 'namespace':
                    nsn = ns.get('name') or ''
                    inner = [x for x in (ns.get('tools') or []) if isinstance(x, dict) and
                             (x['name'] if nsn in ('functions', '') else flat_name(nsn, x.get('name') or '')) not in used]
                    built = _flat_ns_tools(nsn, ns.get('description'), inner, used, nsmap, cfg)
                elif ns.get('type') == 'function' and ns.get('name') and ns['name'] not in used:
                    built = _flat_ns_tools('functions', None, [ns], used, nsmap, cfg)
                else:
                    built = []
                out.extend(built); found += len(built)
    if found: notes.append('%d tool(s) loaded from earlier tool_search results' % found)
    if loaded: notes.append('namespaces exposed: ' + ', '.join(loaded) + ' ~%d chars' % total)
    if skipped: notes.append('%d namespaces not loaded (no trigger)' % len(skipped))
    return out, nsmap, notes

def map_back(o, nsmap, ctx=None):
    """Rewrite model output items back to what Codex expects:
    flattened names -> name + namespace; a tool_search function call -> a client tool_search_call item."""
    ch = False
    if isinstance(o, dict):
        if o.get('type') == 'function_call' and isinstance(o.get('name'), str) and o['name'] in nsmap and not o.get('namespace'):
            ns, nm = nsmap[o['name']]
            if (ns, nm) == SEARCH_SENTINEL:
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
            return self._send_plain(200, catalog_bytes(os.path.join(ROOT, 'models.json')))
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
        try:
            n = int(self.headers.get('Content-Length') or 0)
            body = self.rfile.read(n) if n else b''
            path = self.path
            rewrote = None
            nsmap = {}
            if self.command == 'POST' and path.split('?')[0].rstrip('/') == '/v1/responses' and body:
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
                        notes = []
                        if isinstance(j.get('tools'), list):
                            try:
                                t2, nsmap, tn = flatten_tools(j['tools'], j.get('input'))
                                if tn or t2 != j['tools']:
                                    j['tools'] = t2; notes += tn
                            except Exception as e:
                                log('flatten_tools failed: %r %s' % (e, traceback.format_exc()[-300:]))
                        if isinstance(j.get('input'), list):
                            new, n2 = sanitize_input(j['input'])
                            if n2:
                                j['input'] = new; notes += n2
                        if notes:
                            body = json.dumps(j, ensure_ascii=False).encode('utf-8')
                            rewrote = notes
                            log('REWRITE %s items=%d: %s' % (path, len(j.get('input') or []), '; '.join(sorted(set(notes)))))
                    except Exception as e:
                        log('sanitize skipped (%r)' % (e,))
            headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP and not (rewrote is not None and k.lower() == 'content-encoding')}
            headers['Content-Length'] = str(len(body))
            up = http.client.HTTPConnection(UP_HOST, llama_port(), timeout=10)
            up.connect()
            up.sock.settimeout(1800)
            up.request(self.command, path, body=body if body else None, headers=headers)
            r = up.getresponse()
            if r.status >= 400:
                log('UPSTREAM %d for %s %s' % (r.status, self.command, path))
            ctype = (r.getheader('Content-Type') or '').lower()
            mode = 'pass'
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

class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True; allow_reuse_address = True

if __name__ == '__main__':
    log('proxy start'); load_cfg(); sync_profile_catalog()
    S(('127.0.0.1', int(os.environ.get('QWEN_PROXY_PORT', '8091'))), H).serve_forever()

