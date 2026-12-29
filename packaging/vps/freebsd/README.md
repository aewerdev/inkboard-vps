# Inkboard on FreeBSD

The SSH deployer detects FreeBSD and builds a native server and its WebAssembly browser client. It installs the `inkboard_vps` rc.d service and configures the packaged Caddy service for HTTPS on your public IPv4 address.

## Prepare the server

Use a supported FreeBSD release on amd64 or arm64 with a dedicated public IPv4 address. Incoming TCP ports 80 and 443 must reach this instance. The installer reserves both ports and checks for an existing Caddy configuration before changing it. An existing proxy on these ports needs a separate manual configuration.

As an administrator on FreeBSD, install the build and proxy tools:

```sh
pkg install python3 bash caddy llvm21 binaryen trunk
```

Use Caddy 2.11 or newer with support for ACME certificate profiles, and Trunk 0.22 or newer. If the packaged Trunk is older, install it from Cargo with `cargo install --locked trunk --version 0.22.0`. Install [Rustup](https://rustup.rs/) under the SSH account that builds the app, with Rust 1.100 or newer. The deployer adds the WebAssembly target and installs the `wasm-bindgen-cli` version in this repository's lockfile if needed.

## Deploy from your computer

```sh
git clone https://github.com/aewerdev/inkboard-vps.git
cd inkboard-vps
python3 packaging/vps/deploy.py YOUR_PUBLIC_IPV4 --user YOUR_SSH_USER --password --sudo
```

Use `--sudo` when the SSH account already has non-interactive sudo access for installing system files and managing services. If you connect as root under your existing SSH configuration, omit `--sudo`. For an account with interactive sudo only, SSH in and run these commands from a checkout on the VPS:

```sh
export PATH="$HOME/.cargo/bin:$PATH"
python3 packaging/vps/deploy.py --initialize YOUR_PUBLIC_IPV4
sh packaging/vps/freebsd/install.sh YOUR_PUBLIC_IPV4 build-only
sudo sh packaging/vps/freebsd/install-system.sh YOUR_PUBLIC_IPV4
```

When Caddy has obtained its certificate, open `https://YOUR_PUBLIC_IPV4` and paste the access token printed by the installer. Browser editing uses the upstream default public relay.

## Manage the installation

- `service inkboard_vps status` and `service caddy status` show the service state.
- Inkboard logs via syslog with the tag `inkboard-vps`. Caddy service logs are in `/var/log/caddy/caddy.log`.
- Back up `/var/db/inkboard-vps/boards` and its hidden files. The live access token is in `/usr/local/etc/inkboard-vps/admin-token`.
- Pull the fork again and rerun deploy to update. The boards and token are reused.
