# Inkboard on a VPS

This fork adds SSH deployment, browser access over HTTPS at a public IPv4 address, and Obsidian Canvas imports. It uses Inkboard's board registry and web editor.

For a FreeBSD VPS, follow the [native FreeBSD installation](freebsd/README.md).

## Install on Linux

On the VPS, use Linux with Docker Engine, the Compose plugin, Python 3 and `flock`. The SSH user needs permission to run Docker. Allow incoming TCP on ports 80 and 443 for Caddy and keep them available for this deployment. On your computer you need Git, Python 3 and OpenSSH.

```sh
git clone https://github.com/aewerdev/inkboard-vps.git
cd inkboard-vps
python3 packaging/vps/deploy.py YOUR_PUBLIC_IPV4 --user YOUR_SSH_USER --password
```

OpenSSH asks for the password in your terminal. Verify the server's host fingerprint through your VPS provider before accepting a new host key. Omit `--password` if you sign in with an SSH key. For a different SSH port, pass `--port PORT`.

The script uploads the committed source, builds Inkboard on the VPS and starts the Compose stack. It prints the access token after startup. Open `https://YOUR_PUBLIC_IPV4` after Caddy obtains its certificate and paste the entire token into the login field. Caddy requests and renews a short-lived Let's Encrypt certificate for the IP. Only Caddy publishes ports on the host.

The token encodes a version byte, the server IPv4 address and 32 random bytes in unpadded Base64URL. SSH credentials stay with OpenSSH. Keep the token and board invite links private. From the board's **Links** page, choose **Open here** to edit in the browser. View and edit links grant their corresponding access to anyone who has them.

## Import from Obsidian

In the dashboard choose the `.canvas` file and click **Import**. The server converts it into an editable Inkboard board with a new name. It refuses to overwrite existing boards. File and URL cards become text labels containing their paths or addresses. Keep the original `.canvas` and attachments if you need the full Obsidian board.

## Updates and data

Pull updates locally and rerun the installation command. Board data and TLS state live in Docker volumes `inkboard-vps_boards` and `inkboard-vps_tls`. Back up the boards volume, including its hidden files and board link state. The existing token is reused for the same IP.

From the VPS, run `docker compose ps` or `docker compose logs --tail=80` in `~/.local/share/inkboard-vps/packaging/vps`. Browser editing uses Inkboard's relay transport. This setup uses the upstream default public relay and needs outbound access to it. For the transport, private relay configuration and restore procedures, see [the upstream server guide](../../docs/SERVER.md).
