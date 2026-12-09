# iPhone web chat

The tested iPhone also used the web page built into llama-server. That page is not the Codex app. It is a chat box that talks to the model directly. Codex tool use, file edits, and approvals are the CLI and the Codex app, not this page.

## 1. Address

With Tailscale connected on the phone, open Safari and go to:

```text
http://YOUR-PC-NAME:8090
```

`YOUR-PC-NAME` is the PC's MagicDNS name. You can use the `100.` address instead. Use `http`, not `https`. The tested server does not terminate TLS. Tailscale is the private path.

The server must be running (`qwen-start` on the PC, or the logon task). The page asks for the API key.

This page is llama-server on port 8090. It does not go through the Codex proxy on port 8091. Goal-mode fixes and app-tool translation apply to Codex, not to this page.

## 2. Put it on the Home Screen

1. In Safari, open the Share sheet.
2. Choose **Add to Home Screen**.
3. Name it and add it.
4. Open the new icon. Do this even if Safari already has the key.

## 3. The separate-storage gotcha

A Home Screen web app keeps its own storage. It does not share saved data with the Safari tab, or with Chrome. If you type the API key in Safari, the icon still does not have it.

Open the **icon**, and enter the API key there, once. After that the icon remembers it.

The tested notes moved the key file to the phone with Taildrop. Any method that gets the key onto the phone is fine: read `api-key.txt` on the PC and type it, or AirDrop a copy you delete afterwards. The key is a password. The server requires it on every request.

## 4. What this page cannot do

It does not open your repos, and it does not show up as a Codex thread. For coding, use SSH and `qwen`, or the Codex app path on the [continuing chats](continuing-chats.md) page.
