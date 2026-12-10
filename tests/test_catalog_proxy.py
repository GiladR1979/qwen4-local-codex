import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "catalog-server.py"
spec = importlib.util.spec_from_file_location("catalog_server", SCRIPT)
proxy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(proxy)


def fn(name, description=""):
    return {"type": "function", "name": name, "description": description,
            "parameters": {"type": "object", "properties": {}}}


def ns(name, tools):
    return {"type": "namespace", "name": name, "tools": tools}


class ToolProxy(unittest.TestCase):
    def setUp(self):
        cfg = dict(proxy.DEFAULT_CFG, profile="coding")
        self.config = cfg
        self.enterContext(patch.object(proxy, "load_cfg", return_value=cfg))
        self.enterContext(patch.dict(proxy.os.environ, QWEN_TOOL_PROFILE="coding"))

    def test_vision_catalogs_follow_switch_and_projector_existence(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            files = [root / "catalog" / "models.json", root / "codex" / "qwen4-model.json"]
            for file in files:
                file.parent.mkdir()
                file.write_text(json.dumps({"models": [{"slug": "qwen4-35b-a3b", "context_window": 65536}]}))
            self.enterContext(patch.object(proxy, "ROOT", str(files[0].parent)))
            self.enterContext(patch.object(proxy, "INSTALL_ROOT", str(root)))
            proj = root / "mmproj.gguf"
            self.config["vision_projector"] = str(proj)

            def check(modalities):
                served = json.loads(proxy.sync_catalogs())["models"][0]
                for file in files:
                    self.assertEqual(json.loads(file.read_text())["models"][0], served)
                self.assertEqual(served["input_modalities"], modalities)
                self.assertEqual(served["context_window"], 65536)

            check(["text"])
            proj.touch()
            check(["text", "image"])
            del self.config["vision_projector"]
            check(["text"])

    def test_only_proxy_catalogs_advertise_freeform_patch(self):
        # mac/install.sh renders the shared template for a direct llama-server connection.
        template = (SCRIPT.parents[1] / "templates" / "models.json").read_bytes()
        direct = json.loads(template)["models"][0]
        self.assertIsNone(direct.get("apply_patch_tool_type"))
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            catalog = root / "catalog" / "models.json"
            static = root / "codex" / "qwen4-model.json"
            for path in (catalog, static):
                path.parent.mkdir()
                path.write_bytes(template)
            with patch.object(proxy, "ROOT", str(catalog.parent)), patch.object(proxy, "INSTALL_ROOT", str(root)):
                served = json.loads(proxy.sync_catalogs())["models"][0]
            self.assertEqual(served["apply_patch_tool_type"], "freeform")
            for path in (catalog, static):
                self.assertEqual(json.loads(path.read_bytes())["models"][0], served)

    def test_search_appends_without_changing_previous_definitions(self):
        gmail = ns("mcp__codex_apps__gmail", [fn("list"), fn("search")])
        serena = ns("mcp__serena", [fn("refs"), fn("find")])
        tools = [serena, fn("write_stdin"), gmail, {"type": "tool_search"}, fn("exec_command")]
        base, _, _ = proxy.flatten_tools(tools, [])
        self.assertEqual([t["name"] for t in base],
                         ["exec_command", "tool_search", "write_stdin", "mcp_serena__find", "mcp_serena__refs"])
        history = [{"type": "tool_search_output", "tools": [gmail, fn("other")]}]
        reordered = list(reversed(tools))
        reordered[-1] = ns("mcp__serena", list(reversed(serena["tools"])))
        first, _, _ = proxy.flatten_tools(reordered, history)
        self.assertEqual(first[:len(base)], base)
        self.assertEqual([t["name"] for t in first[len(base):]],
                         ["app_gmail__list", "app_gmail__search", "other"])
        history.append({"type": "tool_search_output",
                        "tools": [ns(gmail["name"], [fn("search", "changed"), fn("read")])]})
        second, _, _ = proxy.flatten_tools(tools, history)
        self.assertEqual(second[:-1], first)
        self.assertEqual(second[-1]["name"], "app_gmail__read")

    def test_full_budget_does_not_advertise_discoveries(self):
        native = fn("apply_patch")
        self.config["max_total_chars"] = len(json.dumps([native]))
        history = [{"type": "tool_search_output", "tools": [fn("extra")]}]
        tools, mapping, notes = proxy.flatten_tools([native], history)
        self.assertEqual(tools, [native])
        self.assertIn("dropped over-budget tool extra", notes)
        items, _ = proxy.sanitize_input(history, mapping)
        self.assertNotIn("extra", items[0]["content"][0]["text"])

    def test_explicit_consumer_search_does_not_rewrite_earlier_search(self):
        gmail = ns("mcp__codex_apps__gmail", [fn("list")])
        tools = [{"type": "tool_search"}]
        history = []
        for index, query in enumerate(("find_symbol in serena", "gmail list")):
            cid = str(index)
            history.extend([{"type": "tool_search_call", "call_id": cid, "arguments": {"query": query}},
                            {"type": "tool_search_output", "call_id": cid, "tools": [gmail]}])
            saved = {}
            schema, mapping, _ = proxy.flatten_tools(tools, history, saved)
            visible, _ = proxy.sanitize_input(history, mapping, saved)
            self.assertNotIn("app_gmail", visible[1]["output"])
            self.assertEqual(len(schema), 1 + index)
        self.assertIn("app_gmail__list", visible[3]["output"])

    def test_native_patch_and_multiple_reasoning_parts_round_trip(self):
        native = fn("apply_patch")
        tools, mapping, _ = proxy.flatten_tools([native], [])
        self.assertEqual(tools, [native])
        args = json.dumps({"patch": '*** Begin Patch\n+quote"\\x\n*** End Patch'})
        history = [{"type": "reasoning", "summary": [], "content":
                    [{"type": "reasoning_text", "text": x} for x in ("a", "b")]},
                   {"type": "function_call", "call_id": "c1", "name": "apply_patch", "arguments": args}]
        converted, _ = proxy.sanitize_input(history, mapping)
        self.assertEqual(converted, history)
        self.assertFalse(proxy.map_back(converted, mapping))

    def test_freeform_patch_conversion_stream_and_replay(self):
        tools, mapping, _ = proxy.flatten_tools([{"type": "custom", "name": "apply_patch"}], [])
        self.assertEqual(tools[0]["parameters"]["required"], ["patch"])
        value = '*** Begin Patch\n*** Add File: t\n+quote"\\x\n+שלום\n*** End Patch'
        args = json.dumps({"patch": value})
        item = {"id": "fc1", "call_id": "c1", "type": "function_call", "name": "apply_patch"}
        ctx = {}

        def event(ty, **fields):
            raw = ("event: " + ty + "\ndata: " + json.dumps(dict(fields, type=ty))).encode()
            result = proxy.rewrite_sse_event(raw, mapping, ctx)
            if result is not None:
                return json.loads(result.split(b"data: ")[1])

        first = event("response.output_item.added", item=dict(item, arguments=""))
        self.assertEqual(first["item"]["type"], "custom_tool_call")
        self.assertIsNone(event("response.function_call_arguments.delta", item_id="fc1", delta=args[:2]))
        done = event("response.function_call_arguments.done", item_id="fc1", arguments=args)
        self.assertEqual((done["type"], done["input"]), ("response.custom_tool_call_input.done", value))
        last = event("response.output_item.done", item=dict(item, arguments=args))["item"]
        self.assertEqual(last["input"], value)
        history = [last, {"type": "custom_tool_call_output", "call_id": "c1", "output": "ok"}]
        converted, _ = proxy.sanitize_input(history, mapping)
        self.assertEqual(json.loads(converted[0]["arguments"])["patch"], value)
        self.assertEqual(converted[1], {"type": "function_call_output", "call_id": "c1", "output": "ok"})


if __name__ == "__main__":
    unittest.main()
