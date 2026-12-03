#!/bin/sh
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
testdir=$(mktemp -d)
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$testdir"' EXIT
export NEKO_SYS="$testdir/sys" NEKO_RUN="$testdir/run"
export NEKO_KEYS="$testdir/keys" NEKO_PROGRAMS="$testdir/bin" NEKO_WWW="$testdir/www"
export NEKO_DHCP="$NEKO_PROGRAMS/dhcp" NEKO_HTTPD="$NEKO_PROGRAMS/httpd"
export NEKO_DROPBEAR="$NEKO_PROGRAMS/dropbear" NEKO_DROPBEARKEY="$NEKO_PROGRAMS/dropbearkey"
export TRACE="$testdir/trace"
mkdir -p "$NEKO_SYS/class/net/usb0" "$NEKO_RUN" "$NEKO_PROGRAMS"
: >"$TRACE"
printf '02:00:00:00:00:00\n' >"$NEKO_SYS/class/net/usb0/address"
cat >"$NEKO_PROGRAMS/ifconfig" <<'STUB'
#!/bin/sh
echo 'inet addr:169.254.194.200  Mask:255.255.0.0'
STUB
cat >"$NEKO_PROGRAMS/sleep" <<'STUB'
#!/bin/sh
/bin/sleep 0.025
STUB
cat >"$NEKO_PROGRAMS/dhcp" <<'STUB'
#!/bin/sh
printf 'dhcp %s\n' "$*" >>"$TRACE"
STUB
cat >"$NEKO_PROGRAMS/httpd" <<'STUB'
#!/bin/sh
printf 'httpd %s\n' "$*" >>"$TRACE"
STUB
cat >"$NEKO_PROGRAMS/dropbearkey" <<'STUB'
#!/bin/sh
printf 'dropbearkey %s\n' "$*" >>"$TRACE"
for keyfile do :; done
printf 'mock host key\n' >"$keyfile"
STUB
cat >"$NEKO_PROGRAMS/dropbear" <<'STUB'
#!/bin/sh
printf 'dropbear %s\n' "$*" >>"$TRACE"
STUB
chmod +x "$NEKO_PROGRAMS"/*
PATH="$NEKO_PROGRAMS:$PATH" sh "$base/rootfs/usr/libexec/yuzukineko/usb-services" &
pid=$!
sleep 0.1
test ! -s "$TRACE"
printf '02:4e:45:4b:4f:01\n' >"$NEKO_SYS/class/net/usb0/address"
n=0
while ! grep -q '^httpd .*0[.]0[.]0[.]0:80' "$TRACE"; do
    n=$((n+1)); test "$n" -lt 40; sleep 0.05
done
wait "$pid"
pid=
grep -Fx 'dhcp start' "$TRACE"
grep -Fx "httpd -f -p 0.0.0.0:80 -h $NEKO_WWW -u www-data:www-data" "$TRACE"
test -s "$NEKO_KEYS/dropbear_ed25519_host_key"
grep -q '^dropbear .*0[.]0[.]0[.]0:22 .*dropbear_ed25519_host_key -j -k ' "$TRACE"
grep -q '^dropbearkey -t ed25519 -f .*dropbear_ed25519_host_key[.]new[.]' "$TRACE"
if grep -Eq '^dropbear .* (-B|-s|-g)([[:space:]]|$)' "$TRACE"; then exit 1; fi
echo 'USB-only startup trigger and standard Dropbear authentication flags: OK'
