#!/bin/sh
set -eu
umask 077
export PATH="/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin"

ip=$1
config=/usr/local/etc/inkboard-vps
app=/usr/local/libexec/inkboard-vps
data=/var/db/inkboard-vps
web=crates/inkboard-app/web/dist
proxy="$config/Caddyfile"
if [ "$(uname -s)" != FreeBSD ] || [ "$(id -u)" -ne 0 ]; then
    echo 'This step requires root on FreeBSD.' >&2
    exit 1
fi
case "$ip" in
    ''|*[!0-9.]*) echo 'Expected a public IPv4 address.' >&2; exit 1 ;;
esac
if [ -f "$config/ip" ] && [ "$(cat "$config/ip")" != "$ip" ]; then
    echo 'Another Inkboard public IP is already configured on this host.' >&2
    exit 1
fi

configured_proxy=$(sysrc -n caddy_config 2>/dev/null || true)
if [ "$configured_proxy" != "$proxy" ]; then
    if [ -n "$configured_proxy" ] || service caddy enabled >/dev/null 2>&1 || service caddy onestatus >/dev/null 2>&1; then
        echo 'Caddy already has a service or custom configuration. Use a dedicated host or jail with its own IP.' >&2
        exit 1
    fi
    sockets=$(sockstat -46l -P tcp -p 80,443)
    if [ "$(printf '%s\n' "$sockets" | wc -l)" -gt 1 ]; then
        echo 'Another process occupies TCP port 80 or 443.' >&2
        exit 1
    fi
fi

# Validate the candidate config before changing services or their files.
candidate=$(mktemp)
stage=
cleanup()
{
    rm -f "$candidate"
    if [ -n "$stage" ]; then
        rm -rf "$stage"
    fi
}
trap cleanup EXIT
sed -e 's/{\$INKBOARD_IP}/'"$ip"'/g' -e 's/inkboard:8090/127.0.0.1:8090/g' packaging/vps/Caddyfile > "$candidate"
caddy validate --config "$candidate" --adapter caddyfile

if ! pw usershow inkboard_vps >/dev/null 2>&1; then
    pw useradd inkboard_vps -d "$data" -s /usr/sbin/nologin -c 'Inkboard VPS'
fi
group=$(id -gn inkboard_vps)
install -d -m 0755 "$config" "$app" "$data"
install -d -m 0700 -o inkboard_vps -g "$group" "$data/boards"

# Stage the new web client before stopping the running service.
stage=$(mktemp -d "$app/web.XXXXXXXX")
cp -R "$web/." "$stage"
chmod -R a+rX "$stage"
test -f "$stage/index.html"
test -f "$stage/inkboard-version.txt"

if service inkboard_vps onestatus >/dev/null 2>&1; then
    service inkboard_vps onestop
fi
install -m 0644 /dev/null "$config/ip"
printf '%s\n' "$ip" > "$config/ip"
if [ ! -f "$config/admin-token" ]; then
    install -m 0640 -o root -g "$group" packaging/vps/.secrets/admin-token "$config/admin-token"
fi
install -m 0644 "$candidate" "$proxy"
install -m 0555 target/release/inkboard-server "$app/inkboard-server"
install -d -m 0755 "$app/web"
mv "$app/web" "$stage.old"
mv "$stage" "$app/web"
rm -rf "$stage.old"
stage=
install -m 0555 packaging/vps/freebsd/inkboard_vps /usr/local/etc/rc.d/inkboard_vps

sysrc inkboard_vps_enable=YES caddy_enable=YES "caddy_config=$proxy"
service inkboard_vps start
python3 - "$ip" <<'PYTHON'
import http.client
import sys
import time

deadline = time.monotonic() + 45
while time.monotonic() < deadline:
    connection = http.client.HTTPConnection("127.0.0.1", 8090, timeout=2)
    try:
        connection.request("GET", "/", headers={"Host": sys.argv[1]})
        response = connection.getresponse()
        if response.status == 200 and b"Inkboard boards" in response.read(16384):
            break
    except (OSError, http.client.HTTPException):
        pass
    finally:
        connection.close()
    time.sleep(1)
else:
    sys.exit("Inkboard did not start listening on 127.0.0.1:8090. Check syslog for inkboard-vps.")
PYTHON
if service caddy onestatus >/dev/null 2>&1; then
    service caddy reload
else
    service caddy start
fi
service caddy status
printf '\nInkboard: https://%s\n' "$ip"
printf 'Access token (copy it into Inkboard):\n'
cat "$config/admin-token"
