# Set up Tailscale

Use this procedure for SSH or web chat from another device. First, select **Yes** for remote access in the [Windows installation](windows.md).

## Connect the PC

1. Install [Tailscale for Windows](https://tailscale.com/download).
2. Sign in to your Tailscale network.
3. To keep Tailscale available before Windows sign-in, open PowerShell as an administrator.
4. Run `tailscale set --unattended=true`.
5. Run `tailscale ip -4`.
6. Record the PC address that starts with `100.`.

You can use the PC name in place of the address if MagicDNS is active. Find the name on the **Machines** page in the [Tailscale admin console](https://login.tailscale.com/admin/machines).

Unattended mode keeps the network connection available. The default Qwen tasks start when a user signs in to Windows. Keep the PC awake during use.

## Connect the Mac or iPhone

1. Install Tailscale on the device.
2. Sign in to the same Tailscale network as the PC.
3. Turn on the Tailscale connection. If iOS requests permission for a VPN configuration, select **Allow**.
4. Check that the device list shows the PC online.

## Check the connection

1. On the PC, run `qwen-start` in PowerShell.
2. On the remote device, open a browser.
3. Enter `http://PC_ADDRESS:8090/health`. Replace `PC_ADDRESS` with the address from the PC. Use your server port if you changed it.
4. Check that the response contains `"status":"ok"`. The browser can show spaces between these fields.

If the page does not open, use the [remote connection checks](troubleshooting.md). If it opens, continue with [Mac setup](ssh-from-mac.md), [Termius](iphone-termius.md), or [Safari web chat](iphone-web-chat.md).

## Device key expiry

Tailscale can require a device to sign in again when its device key expires. To review this setting, open the PC entry on the **Machines** page. **Disable key expiry** keeps that device authorized until you revoke access.
