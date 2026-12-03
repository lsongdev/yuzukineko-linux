#!/bin/sh
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
testdir=$(mktemp -d)
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$testdir"' EXIT
export NEKO_SYS="$testdir/sys" NEKO_RUN="$testdir/run" NEKO_SHADOW="$testdir/shadow"
export NEKO_KEYS="$testdir/keys" NEKO_PROGRAMS="$testdir/bin" NEKO_WWW="$testdir/www"
export NEKO_DHCP="$NEKO_PROGRAMS/dhcp"
export TRACE="$testdir/trace"
mkdir -p "$NEKO_SYS/class/net/usb0" "$NEKO_RUN" "$NEKO_PROGRAMS"
: >"$TRACE"
printf 'root::0:0:99999:7:::\n' >"$NEKO_SHADOW"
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
cat >"$NEKO_PROGRAMS/dropbearmulti" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >>"$TRACE"
if [ "$1" = dropbearkey ]; then
    for keyfile do :; done
    printf 'mock host key\n' >"$keyfile"
fi
STUB
chmod +x "$NEKO_PROGRAMS"/*
PATH="$NEKO_PROGRAMS:$PATH" sh "$base/neko-services" &
pid=$!
sleep 0.1
test ! -s "$TRACE"
printf '02:4e:45:4b:4f:01\n' >"$NEKO_SYS/class/net/usb0/address"
n=0
while ! grep -q '^httpd .*0[.]0[.]0[.]0:80' "$TRACE"; do
    n=$((n+1)); test "$n" -lt 40; sleep 0.05
done
! grep -q '^dropbear' "$TRACE"
printf 'root:!\$6\$mock\$locked:0:0:99999:7:::\n' >"$NEKO_SHADOW"
sleep 0.1
! grep -q '^dropbear' "$TRACE"
printf '%s\n' 'root:$6$mock$not_a_real_password_hash:0:0:99999:7:::' >"$NEKO_SHADOW"
wait "$pid"
pid=
grep -Fx 'dhcp start' "$TRACE"
test -s "$NEKO_KEYS/host_ed25519"
grep -q '^dropbear .*0[.]0[.]0[.]0:22 .* -j -k ' "$TRACE"
! grep -q 'not_a_real_password_hash' "$TRACE"
echo 'USB bind, blank/locked password exclusion, and post-password SSH startup: OK'
