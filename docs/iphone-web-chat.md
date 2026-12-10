# Use web chat on an iPhone

Safari connects directly to the model server on the PC. For Codex tools and project files, use [Termius](iphone-termius.md) or the [Codex app](continuing-chats.md).

## Open the chat

1. Complete the [Tailscale connection check](tailscale.md).
2. On the iPhone, open Safari.
3. Enter `http://PC_ADDRESS:8090`. Replace `PC_ADDRESS` with the PC Tailscale name or IPv4 address. Use your server port if you changed it.
4. At the key prompt, enter the API key from the PC installation folder.
5. Send a short message.
6. Check that the model gives a response.

Use HTTP for this address. Tailscale protects the connection between the devices.

## Add the chat to the Home Screen

1. In Safari, open **Share**.
2. Select **Add to Home Screen**.
3. Enter a name for the shortcut.
4. Select **Add**.
5. Open the new icon on the Home Screen.
6. Enter the API key when the page requests it.
7. Send a test message from the Home Screen.

The Home Screen app has its own storage. A key that you enter in Safari applies only to Safari.
