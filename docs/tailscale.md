# Tailscale

Tailscale is the private network between the PC, the Mac, and the iPhone. The tested setup used it on all three, with MagicDNS. The installer does not log you into Tailscale. You do that once on each device.

Do this after the Windows installer, and only if you answered yes to remote access (or you are about to). The firewall rule allows port 8090 only from `100.64.0.0/10`, which is Tailscale's range. A normal home IP will not connect, and that is the point.

## 1. Install it on the PC

1. Install Tailscale for Windows from [tailscale.com/download](https://tailscale.com/download).
2. Sign in. Use the same account you will use on the Mac and the iPhone.
3. Turn on unattended mode so the PC stays on the network after a restart, before anyone signs in to Windows. Tailscale's own steps, last checked against their unattended-mode page:
   1. Right-click the Tailscale icon in the system tray.
   2. Hover over **Preferences**.
   3. Select **Run unattended**.
   4. Confirm when it asks.
   Or, in PowerShell:

```powershell
tailscale set --unattended=true
```

4. In the [Tailscale admin console](https://login.tailscale.com/admin/machines), open **Machines**, open the menu on the PC's row, and choose **Disable key expiry**. Keys otherwise expire (often at 180 days) and the PC drops off the network until someone signs in again. Only do this for a machine you trust. You can revoke it later in the same menu.

The tested notes said unattended mode was on, and key expiry was disabled or extended.

## 2. Check MagicDNS

In the admin console, DNS, MagicDNS should be on. The PC then has a name that ends in `ts.net`. You will type that name on the Mac and the iPhone. This page does not include a real name from the tested network.

From the PC you can also run:

```powershell
tailscale ip -4
tailscale status
```

The IPv4 address starts with `100.`. Either that address or the MagicDNS name works. Prefer the name.

## 3. Install it on the Mac

1. Install Tailscale from the Mac App Store or from Tailscale's download page.
2. Sign in to the same account.
3. Confirm the PC shows as connected.

macOS Tailscale runs in the user session. It is not the same unattended mode as Windows. Leave the Mac app running when you want to reach the PC.

## 4. Install it on the iPhone

1. Install Tailscale from the App Store.
2. Sign in to the same account.
3. Connect. iOS will ask to add a VPN configuration. Allow it.
4. Leave the VPN connected when you use SSH or the web chat.

## 5. Prove the PC is reachable

On the Mac, after `mac/install.sh` has stored the key:

```bash
curl -s -m 5 -o /dev/null -w "%{http_code}\n" \
  -H "Authorization: Bearer $(security find-generic-password -s qwen-local -a "$USER" -w)" \
  "http://YOUR-PC-NAME:8090/v1/models"
```

Replace `YOUR-PC-NAME` with the MagicDNS name. `200` means the server is up and the key matches. `000` means the PC was not reached. `401` means the PC was reached and the key was rejected.

The PC has to be awake, the Qwen server has to be running, and Tailscale has to be connected on both sides.
