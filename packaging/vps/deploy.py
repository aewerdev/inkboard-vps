#!/usr/bin/env python3
"""Install or update Inkboard over OpenSSH. The SSH client owns the password prompt."""

import argparse
import ipaddress
from pathlib import Path
import re
import shlex
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
REMOTE_INSTALL = r"""
set -eu
umask 077
platform=$(uname -s)
case "$platform" in
    Linux|FreeBSD) ;;
    *) echo "Only Linux and FreeBSD VPS hosts are supported." >&2; exit 1 ;;
esac
install_dir="$HOME/.local/share/inkboard-vps"
mkdir -p "$install_dir"
cd "$install_dir"
case "$platform" in
    Linux) exec flock "$PWD/.deploy.lock" sh -c "$3" inkboard-vps "$1" "$2" "$platform" ;;
    FreeBSD) exec lockf -k -t 0 "$PWD/.deploy.lock" sh -c "$3" inkboard-vps "$1" "$2" "$platform" ;;
esac
"""
LOCKED_INSTALL = r"""
set -eu
export PATH="$HOME/.cargo/bin:/usr/local/bin:/usr/local/sbin:$PATH"
command -v python3 >/dev/null
if [ "$3" = Linux ]; then
    docker compose version >/dev/null
fi
tar -xzf -
python3 packaging/vps/deploy.py --initialize "$1"
if [ "$3" = FreeBSD ]; then
    exec sh packaging/vps/freebsd/install.sh "$1" "$2"
fi
cd packaging/vps
export INKBOARD_IP="$1"
docker compose config --quiet
docker compose up -d --build --force-recreate --wait --wait-timeout 120
printf '\nInkboard: https://%s\n' "$1"
printf 'Access token (copy it into Inkboard):\n'
cat .secrets/admin-token
"""


def public_ipv4(value):
    try:
        address = ipaddress.IPv4Address(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError("Enter the public IPv4 address of your VPS.") from error
    if not address.is_global or address.is_multicast or address.is_reserved:
        raise argparse.ArgumentTypeError("A publicly reachable IPv4 address is required for TLS.")
    return str(address)


def initialize(ip):
    import base64
    import secrets

    config_dir = ROOT / "packaging" / "vps"
    config = config_dir / ".env"
    setting = f"INKBOARD_IP={ip}\n"
    if config.exists() and config.read_text() != setting:
        raise SystemExit("This installation is already configured for another IP.")
    if not config.exists():
        config.write_text(setting)

    secret_dir = config_dir / ".secrets"
    secret_dir.mkdir(mode=0o700, exist_ok=True)
    secret_dir.chmod(0o700)
    secret_file = secret_dir / "admin-token"
    if not secret_file.exists():
        payload = b"\x01" + ipaddress.IPv4Address(ip).packed + secrets.token_bytes(32)
        token = base64.urlsafe_b64encode(payload).rstrip(b"=")
        with tempfile.NamedTemporaryFile(dir=secret_dir, delete=False) as handle:
            handle.write(token + b"\n")
        Path(handle.name).replace(secret_file)
    # Compose bind-mounts the file for the non-root container user. On the host
    # the enclosing 0700 directory restricts access to the deployment account.
    secret_file.chmod(0o444)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ip", type=public_ipv4)
    parser.add_argument("--user", help="SSH user on the VPS")
    parser.add_argument("--port", type=int, default=22)
    parser.add_argument("--password", action="store_true", help="ask OpenSSH to use password authentication")
    parser.add_argument("--sudo", action="store_true", help="use non-interactive sudo for FreeBSD service installation")
    parser.add_argument("--initialize", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.initialize:
        initialize(args.ip)
        return
    if not args.user or not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*", args.user):
        parser.error("--user must be a valid SSH username")
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")

    ssh = ["ssh", "-T", "-o", "StrictHostKeyChecking=ask", "-p", str(args.port)]
    if args.password:
        ssh += ["-o", "PreferredAuthentications=keyboard-interactive,password", "-o", "PubkeyAuthentication=no"]
    # OpenSSH passes the command through the account's login shell. Keep that
    # outer command on one line so it also works with FreeBSD csh accounts.
    launcher = (
        'install=$(printf %b "$1"); locked=$(printf %b "$2"); '
        'exec sh -c "$install" inkboard-vps "$3" "$4" "$locked"'
    )
    encoded_scripts = [script.replace("\\", "\\\\").replace("\n", "\\n") for script in (REMOTE_INSTALL, LOCKED_INSTALL)]
    remote_command = shlex.join(["sh", "-c", launcher, "inkboard-vps", *encoded_scripts, args.ip, "sudo" if args.sudo else ""])
    with tempfile.TemporaryFile() as bundle:
        subprocess.run(["git", "archive", "--format=tar.gz", "HEAD"], cwd=ROOT, stdout=bundle, check=True)
        bundle.seek(0)
        result = subprocess.run([*ssh, f"{args.user}@{args.ip}", remote_command], stdin=bundle, check=False)
    raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
