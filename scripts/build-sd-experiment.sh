#!/bin/sh
# Build the isolated replacement module; never alter the default NOR release.
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
[ "$#" -eq 3 ] || { echo 'Usage: build-sd-experiment.sh KERNEL_SRC KERNEL_OUT OUTPUT_DIR' >&2; exit 2; }
kernel=$(CDPATH= cd -- "$1" && pwd)
kout=$(CDPATH= cd -- "$2" && pwd)
[ -n "${CROSS_COMPILE:-}" ] || { echo 'Set CROSS_COMPILE to the Xuantie GCC prefix.' >&2; exit 2; }
pin=19af183557d96c176fa37cbb3788a089c1129dfd
[ "$(git -C "$kernel" rev-parse HEAD)" = "$pin" ] ||
	{ echo "Expected YuzukiHD kernel commit $pin" >&2; exit 2; }
[ -s "$kout/Module.symvers" ] || { echo 'Build the matching SD kernel first (Module.symvers required).' >&2; exit 2; }
for config in 'CONFIG_ARCH_RV32I=y' 'CONFIG_MODULES=y' 'CONFIG_MMC=m' 'CONFIG_MMC_SUNXI=m' '# CONFIG_RISCV_ISA_SVPBMT is not set'; do
	grep -Fxq "$config" "$kout/.config" || { echo "Missing: $config" >&2; exit 2; }
done
mkdir -p "$3"
out=$(CDPATH= cd -- "$3" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
path=drivers/mmc/host/sunxi-mmc.c
# Apply to a copy of the exact upstream source, not to the caller's checkout.
git -C "$kernel" show "$pin:$path" > "$work/sunxi-mmc.c"
patch -s -d "$work" -p4 < "$src/kernel/patches/0001-f101-sync-sd-idma-descriptors.patch"
printf '%s\n' 'obj-m := sunxi-mmc.o' > "$work/Makefile"
make -C "$kernel" O="$kout" M="$work" ARCH=riscv CROSS_COMPILE="$CROSS_COMPILE" modules
cp "$work/sunxi-mmc.ko" "$out/sunxi-mmc.ko"
