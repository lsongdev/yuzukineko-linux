#!/bin/sh
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/dist"}
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
for cmd in curl python3 unsquashfs mksquashfs sha256sum; do
    command -v "$cmd" >/dev/null || { echo "Missing build dependency: $cmd" >&2; exit 1; }
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
url=https://raw.githubusercontent.com/YuzukiHD/YuzukiNeko/main/02_Firmware/Linux-Buildroot/linux-7.2-YuzukiNeko-sun252i-f101-buildroot-nor.img
curl -fLsS --retry 2 "$url" -o stock.img
cp "$src/upstream.sha256" official-SHA256SUMS
sha256sum -c official-SHA256SUMS
cp "$src/usb-acm-console" "$src/S95neko-services" "$src/neko-services" "$src/neko-dhcp" "$src/dhcp-hook" "$src/docs/index.html" .
for name in usb-acm-console S95neko-services neko-services neko-dhcp dhcp-hook; do sh -n "$name"; done
touch preserve-overlay
sh "$src/build-services.sh" services
rootfs_offset=$((0x6d0000))
unsquashfs -processors 2 -pf stock.pf -offset "$rootfs_offset" stock.img
python3 "$src/repack.py"
mkdir empty
mksquashfs empty new.squashfs -pf new.pf -processors 2 -comp xz -b 131072 \
    -root-uid 0 -root-gid 0 -root-mode 755 -root-time 1788632252 \
    -mkfs-time 1788632356 -no-progress
python3 "$src/repack.py"
image=YuzukiNeko-F101S3-Linux-RV32-USB-Console.img
unsquashfs -cat -offset "$rootfs_offset" "$image" usr/sbin/usb-acm-console | cmp usb-acm-console -
for name in sbin/init sbin/mount-overlayfs.sh etc/init.d/S60overlay; do
    unsquashfs -cat -offset "$rootfs_offset" "$image" "$name" > verify-overlay-script
    sh -n verify-overlay-script
    if grep -Eq '^[[:space:]]*flash_erase([[:space:]]|$)' verify-overlay-script; then
        echo "Unexpected automatic flash erase in $name" >&2
        exit 1
    fi
done
for pair in "services/dropbearmulti:usr/bin/dropbearmulti" "services/httpd:usr/libexec/neko/httpd" "S95neko-services:etc/init.d/S95neko-services" "neko-services:usr/sbin/neko-services" "neko-dhcp:usr/libexec/neko/neko-dhcp" "dhcp-hook:usr/libexec/neko/dhcp-hook" "index.html:usr/share/neko-www/index.html"; do
    unsquashfs -cat -offset "$rootfs_offset" "$image" "${pair#*:}" | cmp "${pair%:*}" -
done
unsquashfs -ll -offset "$rootfs_offset" "$image" usr/sbin/dropbear usr/bin/dropbearkey > verify-dropbear-links
grep -F 'usr/sbin/dropbear -> ../bin/dropbearmulti' verify-dropbear-links
grep -F 'usr/bin/dropbearkey -> dropbearmulti' verify-dropbear-links
shadow=$(unsquashfs -cat -offset "$rootfs_offset" "$image" etc/shadow)
printf '%s
' "$shadow" | awk -F: '$1=="root" && $2=="" { ok=1 } END { exit !ok }'
inittab=$(unsquashfs -cat -offset "$rootfs_offset" "$image" etc/inittab)
printf '%s\n' "$inittab" | grep -q '::respawn:/usr/sbin/usb-acm-console'
printf '%s\n' "$inittab" | grep -q '^ttyS1::respawn:'
mv "$image" "$out/$image"
cd "$out"
sha256sum "$image" | tee "$image.sha256"
