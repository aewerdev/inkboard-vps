#!/bin/sh
set -eu

ip=$1
elevate=$2

case "$elevate:$(id -u)" in
    build-only:*) ;;
    sudo:*) sudo -n true ;;
    :0) ;;
    *)
        echo 'FreeBSD service installation requires root or --sudo with existing non-interactive sudo access.' >&2
        exit 1
        ;;
esac

for tool in bash cargo rustup trunk wasm-opt; do
    if ! command -v "$tool" >/dev/null; then
        echo "Missing $tool. See packaging/vps/freebsd/README.md for dependencies." >&2
        exit 1
    fi
done
if [ ! -x /usr/local/bin/caddy ]; then
    echo 'Install the FreeBSD caddy package before deploying.' >&2
    exit 1
fi

bindgen_version=$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/"/, "", $3); print $3; exit }' Cargo.lock)
if [ "$(wasm-bindgen --version 2>/dev/null || true)" != "wasm-bindgen $bindgen_version" ]; then
    cargo install --locked wasm-bindgen-cli --version "=$bindgen_version"
fi
rustup target add wasm32-unknown-unknown

# A versioned LLVM package supplies clang and llvm-ar even on releases without them in base.
: "${CC_wasm32_unknown_unknown:=/usr/local/llvm21/bin/clang}"
: "${AR_wasm32_unknown_unknown:=/usr/local/llvm21/bin/llvm-ar}"
export CC_wasm32_unknown_unknown AR_wasm32_unknown_unknown
if [ ! -x "$CC_wasm32_unknown_unknown" ] || [ ! -x "$AR_wasm32_unknown_unknown" ]; then
    echo 'Install llvm21 or set CC_wasm32_unknown_unknown and AR_wasm32_unknown_unknown to LLVM executable paths.' >&2
    exit 1
fi

cargo build --release --locked -p inkboard-server
bash scripts/build_web.sh

if [ "$elevate" = build-only ]; then
    exit 0
fi
if [ "$elevate" = sudo ]; then
    exec sudo -n /bin/sh packaging/vps/freebsd/install-system.sh "$ip"
fi
exec /bin/sh packaging/vps/freebsd/install-system.sh "$ip"
