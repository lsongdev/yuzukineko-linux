#!/bin/sh
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap '[ ! -s "$NEKO_RUN/usb-dhcp/pid" ] || sh "$base/rootfs/usr/libexec/yuzukineko/usb-dhcp" stop; rm -rf "$tmp"' EXIT
export NEKO_RUN="$tmp/run" NEKO_SYS="$tmp/sys" NEKO_PROC="$tmp/proc"
export TRACE="$tmp/trace" NEKO_DHCP_HOOK="$tmp/bin/hook"
mkdir -p "$NEKO_SYS/class/net/usb0" "$NEKO_PROC/net" "$tmp/bin"
printf '02:4e:45:4b:4f:01\n' >"$NEKO_SYS/class/net/usb0/address"
printf 'Iface Destination Gateway\n' >"$NEKO_PROC/net/route"
touch "$NEKO_PROC/net/packet"
printf '#!/bin/sh\necho 0\n' >"$tmp/bin/id"
cat >"$tmp/bin/udhcpc" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >>"$TRACE"
trap 'exit 0' TERM
while :; do sleep 1; done
STUB
cat >"$NEKO_DHCP_HOOK" <<'STUB'
#!/bin/sh
printf 'hook %s %s\n' "$interface" "$1" >>"$TRACE"
STUB
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
sh "$base/rootfs/usr/libexec/yuzukineko/usb-dhcp" start
tries=0
while [ ! -s "$TRACE" ]; do
    tries=$((tries + 1))
    [ "$tries" -lt 20 ]
    sleep 0.05
done
grep -F -- "-f -i usb0 -p $NEKO_RUN/usb-dhcp/udhcpc.pid -s $NEKO_DHCP_HOOK -t 3 -T 3 -A 20" "$TRACE"
sh "$base/rootfs/usr/libexec/yuzukineko/usb-dhcp" start | grep 'already running'
test "$(wc -l <"$TRACE")" -eq 1
sh "$base/rootfs/usr/libexec/yuzukineko/usb-dhcp" status | grep 'No DHCP lease applied'
sh "$base/rootfs/usr/libexec/yuzukineko/usb-dhcp" stop
grep -Fx 'hook usb0 deconfig' "$TRACE"
test ! -e "$NEKO_RUN/usb-dhcp/pid"
echo 'Background DHCP, late-server retry flags, single client, and stop: OK'
