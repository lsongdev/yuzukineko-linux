#!/bin/sh
# Run the TLS smoke test with a native build of scripts/build-https.sh.
set -eu
[ "$#" -eq 1 ] || { echo 'Usage: test-https.sh /path/to/native/lighttpd' >&2; exit 2; }
daemon=$1
src=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
pid=
trap 'test -z "$pid" || kill "$pid" 2>/dev/null || true; rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
umask 077
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
    -days 1 -subj /CN=YuzukiNeko-test -addext subjectAltName=IP:127.0.0.1 \
    -keyout "$work/board.key" -out "$work/board.pem" >/dev/null 2>&1
sed -e 's/0[.]0[.]0[.]0/127.0.0.1/' -e "s/server.port = 443/server.port = $port/" \
    -e '/^server.username /d' -e '/^server.groupname /d' \
    -e "s|/run/lighttpd.pid|$work/lighttpd.pid|" -e "s|/var/www|$src/website|" \
    -e "s|/etc/ssl/certs/yuzukineko.pem|$work/board.pem|" \
    -e "s|/etc/ssl/private/yuzukineko.key|$work/board.key|" \
    "$src/rootfs/etc/lighttpd/lighttpd.conf" > "$work/lighttpd.conf"
"$daemon" -tt -f "$work/lighttpd.conf"
"$daemon" -D -f "$work/lighttpd.conf" >"$work/server.log" 2>&1 &
pid=$!
url="https://127.0.0.1:$port"
i=0
until curl -fsS --cacert "$work/board.pem" --max-time 2 "$url/" -o "$work/index" 2>/dev/null; do
    i=$((i+1))
    if [ "$i" -ge 5 ] || ! kill -0 "$pid" 2>/dev/null; then cat "$work/server.log"; exit 1; fi
    sleep 1
done
cmp "$src/website/index.html" "$work/index"
for file in flash.mjs fel.mjs f101-spi.mjs; do
    curl -fsS --cacert "$work/board.pem" --tlsv1.2 --tls-max 1.2 --max-time 5 -D "$work/headers" -o "$work/module" "$url/$file"
    grep -Eiq '^content-type: text/javascript([;[:space:]]|$)' "$work/headers"
    cmp "$src/website/$file" "$work/module"
done
if curl -fsS --cacert "$work/board.pem" --tls-max 1.1 --max-time 3 "$url/" >/dev/null 2>&1; then
    echo 'Unexpected TLS 1.1 success' >&2
    exit 1
fi
echo 'Trusted HTTPS, static homepage, JavaScript MIME and TLS 1.2 minimum: OK'
