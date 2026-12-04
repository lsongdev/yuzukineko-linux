#!/bin/sh
# Run with the directory produced by a native build of build-https.sh.
set -eu
[ "$#" -eq 1 ] || { echo 'Usage: test-https.sh /path/to/native/services' >&2; exit 2; }
bin=$(CDPATH= cd -- "$1" && pwd)
src=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'if [ -f "$work/init" ]; then sh "$work/init" stop || true; fi; rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
ip=169.254.194.200
umask 077
mkdir "$work/private"
pem="$work/private/yuzukineko.pem"
sed -e 's/0[.]0[.]0[.]0/127.0.0.1/' -e "s/server.port = 443/server.port = $port/" \
    -e '/^server.username /d' -e '/^server.groupname /d' \
    -e "s|/run/lighttpd.pid|$work/lighttpd.pid|" -e "s|/var/www|$src/website|" \
    -e "s|/etc/ssl/private/yuzukineko.pem|$pem|" \
    "$src/rootfs/etc/lighttpd/lighttpd.conf" > "$work/lighttpd.conf"
sed -e "s|/usr/sbin/lighttpd|$bin/lighttpd|" \
    -e "s|/usr/libexec/yuzukineko/make-https-pem|$bin/make-https-pem|" \
    -e "s|/etc/lighttpd/lighttpd.conf|$work/lighttpd.conf|" \
    -e "s|/etc/ssl/private|$work/private|g" \
    -e "s|/run/lighttpd|$work/lighttpd|g" \
    "$src/rootfs/etc/init.d/S96lighttpd" > "$work/init"
test ! -e "$pem"
sh "$work/init" start
test "$(stat -c %a "$pem")" = 600
openssl x509 -in "$pem" -out "$work/board.crt"
test "$(openssl x509 -in "$work/board.crt" -noout -ext subjectAltName | tail -n 1 | tr -d ' ')" = "IPAddress:$ip"
openssl verify -CAfile "$work/board.crt" -verify_ip "$ip" "$work/board.crt"
"$bin/make-https-pem" > "$work/another.pem"
if [ "$(openssl x509 -in "$pem" -noout -pubkey)" = "$(openssl x509 -in "$work/another.pem" -noout -pubkey)" ]; then
    echo 'Two certificates have the same key' >&2
    exit 1
fi
before=$(sha256sum "$pem")
sh "$work/init" stop
i=0
while [ -s "$work/lighttpd.pid" ]; do
    i=$((i+1))
    [ "$i" -lt 5 ]
    sleep 1
done
sh "$work/init" start
test "$(sha256sum "$pem")" = "$before"

request() {
    curl --noproxy '*' --connect-to "$ip:$port:127.0.0.1:$port" \
        --cacert "$work/board.crt" -fsS --max-time 5 "$@"
}
url="https://$ip:$port"
request "$url/" -o "$work/index"
cmp "$src/website/index.html" "$work/index"
for file in flash.mjs fel.mjs f101-spi.mjs; do
    request --tlsv1.2 --tls-max 1.2 -D "$work/headers" -o "$work/module" "$url/$file"
    grep -Eiq '^content-type: text/javascript([;[:space:]]|$)' "$work/headers"
    cmp "$src/website/$file" "$work/module"
done
if request --tls-max 1.1 "$url/" >/dev/null 2>&1; then
    echo 'Unexpected TLS 1.1 success' >&2
    exit 1
fi
echo 'First boot, single-IP SAN, unique keys, reuse, verified HTTPS and static site: OK'
