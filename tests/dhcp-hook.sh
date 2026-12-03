#!/bin/sh
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export NEKO_RUN="$tmp/run" NEKO_SYS="$tmp/sys" NEKO_PROC="$tmp/proc"
export TRACE="$tmp/trace" BASE_ROUTE="$tmp/proc/net/route" interface=usb0
mkdir -p "$NEKO_RUN" "$NEKO_SYS/class/net/usb0" "$NEKO_PROC/net" "$tmp/bin"
printf '02:4e:45:4b:4f:01\n' >"$NEKO_SYS/class/net/usb0/address"
printf 'Iface Destination Gateway\nusb0 0000FEA9 00000000\n' >"$BASE_ROUTE"
printf 'nameserver 10.0.0.10\n' >"$NEKO_RUN/resolv.conf"
cat >"$tmp/bin/ifconfig" <<'STUB'
#!/bin/sh
if [ "$1" = -a ]; then
    printf 'usb0 Link encap:Ethernet\n'; exit 0
fi
case "$1" in usb0:dhcp) :;; *) exit 7;; esac
printf 'ifconfig %s\n' "$*" >>"$TRACE"
STUB
cat >"$tmp/bin/route" <<'STUB'
#!/bin/sh
printf 'route %s\n' "$*" >>"$TRACE"
STUB
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
hook="$base/rootfs/usr/libexec/yuzukineko/udhcpc-hook"
: >"$TRACE"
sh "$hook" leasefail
test ! -s "$TRACE"
export ip=192.168.2.10 subnet=255.255.255.0 router=192.168.2.1 dns="192.168.2.1 1.1.1.1"
sh "$hook" bound
grep -Fx 'ifconfig usb0:dhcp 192.168.2.10 netmask 255.255.255.0 up' "$TRACE"
grep -Fx 'route add default gw 192.168.2.1 dev usb0' "$TRACE"
grep -Fx 'nameserver 1.1.1.1' "$NEKO_RUN/resolv.conf"
before=$(cat "$TRACE")
dns=8.8.8.8 sh "$hook" renew
test "$(cat "$TRACE")" = "$before"
grep -Fx 'nameserver 8.8.8.8' "$NEKO_RUN/resolv.conf"
ip=192.168.2.11 sh "$hook" renew
grep -Fx 'ifconfig usb0:dhcp 192.168.2.11 netmask 255.255.255.0 up' "$TRACE"
sh "$hook" deconfig
grep -Fx 'ifconfig usb0:dhcp down' "$TRACE"
grep -Fx 'route del default gw 192.168.2.1 dev usb0' "$TRACE"
grep -Fx 'nameserver 10.0.0.10' "$NEKO_RUN/resolv.conf"
! grep -Eq '^ifconfig usb0[[:space:]]' "$TRACE"
: >"$TRACE"
if ip=169.254.7.20 sh "$hook" bound; then exit 1; fi
if router=192.168.8.1 sh "$hook" bound; then exit 1; fi
if subnet=255.0.255.0 sh "$hook" bound; then exit 1; fi
printf 'wlan0 00000000 0100000A\n' >>"$BASE_ROUTE"
if sh "$hook" bound; then exit 1; fi
test ! -s "$TRACE"
echo 'DHCP bound/renew/deconfig, link-local preservation, and invalid lease rejection: OK'
