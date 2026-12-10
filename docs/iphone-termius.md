# Connect to the PC with Termius on an iPhone

Complete the [Tailscale connection check](tailscale.md) first. The PC must have OpenSSH and psmux for this procedure.

## Create the phone key

1. Install Termius from the App Store.
2. Open **Keychain** in Termius. Some versions use the label **Keys**.
3. Add an **ED25519** key.
4. Copy the public key line that starts with `ssh-ed25519`. Keep the private key on the iPhone.
5. On the PC, follow steps 3 through 7 in [Add the Mac public key for SSH](ssh-from-mac.md#add-the-mac-public-key-for-ssh). At the public key prompt, use the phone key.
6. In PowerShell, run `whoami`.
7. Record the Windows account name after the backslash.

## Connect to the PC

1. In Termius, create a host under **Hosts**.
2. Set the hostname to the PC Tailscale name or IPv4 address.
3. Set the SSH port to `22`, or to your configured SSH port.
4. Set the username to the Windows account name.
5. Select the ED25519 key from the phone.
6. Save the host.
7. Connect to the host.
8. On the first connection, verify the server fingerprint with the PC. See [Test SSH](ssh-from-mac.md#test-ssh).
9. At the remote prompt, run `whoami`. Check that the result shows the Windows account.

## Start a persistent session

1. At the Windows prompt, run `tm`.
2. Go to the project folder on the PC.
3. Run `qwen`.
4. If the phone disconnects, connect to the same Termius host again.
5. Run `tm` to return to the session.

For named sessions and the detach procedure, see [Use psmux](psmux.md).
