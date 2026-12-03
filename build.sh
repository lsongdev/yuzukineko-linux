#!/bin/sh
# Build an RV32 NOR image with both the USB kernel support and the login script.
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/dist"}
profile=${2:-serial}
case "$profile" in
    serial) image=YuzukiNeko-F101S3-Linux-RV32-USB-Console.img ;;
    ecm) image=YuzukiNeko-F101S3-Linux-RV32-USB-Console-ECM.img ;;
    *) echo "Usage: sh build.sh [output-directory] [serial|ecm]" >&2; exit 2 ;;
esac
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
for cmd in git curl tar sha256sum python3 make gcc bison flex bc perl; do
    command -v "$cmd" >/dev/null || { echo "Missing build dependency: $cmd" >&2; exit 1; }
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
sh "$src/build-rootfs.sh" "$work/base" "$profile"
commit=19af183557d96c176fa37cbb3788a089c1129dfd
git init -q "$work/linux"
git -C "$work/linux" fetch -q --depth=1 https://github.com/YuzukiHD/linux-mainline.git "$commit"
git -C "$work/linux" checkout -q --detach FETCH_HEAD
test "$(git -C "$work/linux" rev-parse HEAD)" = "$commit"
baseline=95cd7466c948927af159c58593f7bca519f4c8a3
curl -fLsS --retry 2 "https://raw.githubusercontent.com/YuzukiHD/linux-mainline/$baseline/arch/riscv/configs/sun252i_f101_yuzukineko_defconfig" -o "$work/baseline.config"
(cd "$work" && printf '%s  %s\n' 85ad6d1c683592f10fccacfdc0b309aabb6c38bb28b4ec258e2be7333c6f44f5 baseline.config | sha256sum -c -)
if [ -z "${CROSS_COMPILE:-}" ]; then
    [ "$(uname -m)" = x86_64 ] || { echo 'Set CROSS_COMPILE to the Xuantie GCC prefix on a non-x86_64 host.' >&2; exit 1; }
    url='https://occ-oss-prod.oss-cn-hangzhou.aliyuncs.com/resource//1755679709552/Xuantie-900-gcc-linux-6.6.0-glibc-x86_64-V3.2.0-20250627.tar.gz'
    curl -fLsS --retry 2 "$url" -o "$work/xuantie.tar.gz"
    (cd "$work" && printf '%s  %s\n' a5a6a5e517a738baffed091efce984ffa215f78bb11e296d6175bf5896778fdd xuantie.tar.gz | sha256sum -c -)
    mkdir "$work/toolchain"
    tar -xzf "$work/xuantie.tar.gz" -C "$work/toolchain"
    cc=$(find "$work/toolchain" -name riscv64-unknown-linux-gnu-gcc -path '*/bin/*' -print -quit)
    [ -n "$cc" ]
    CROSS_COMPILE=${cc%gcc}
fi
export ARCH=riscv CROSS_COMPILE
export KBUILD_BUILD_USER=yuzukineko KBUILD_BUILD_HOST=build
export KBUILD_BUILD_TIMESTAMP='2026-12-03 00:00:00 UTC'
mkdir "$work/kout"
cd "$work/linux"
cp "$work/baseline.config" "$work/kout/.config"
scripts/kconfig/merge_config.sh -m -O "$work/kout" "$work/kout/.config" "$src/kernel-usb.fragment"
if [ "$profile" = ecm ]; then
    scripts/kconfig/merge_config.sh -m -O "$work/kout" "$work/kout/.config" "$src/kernel-ecm.fragment"
fi
make O="$work/kout" olddefconfig
for key in ARCH_RV32I CC_OPTIMIZE_FOR_PERFORMANCE USB_MUSB_HDRC USB_MUSB_SUNXI USB_MUSB_DUAL_ROLE USB_GADGET USB_CONFIGFS USB_CONFIGFS_ACM CONFIGFS_FS PHY_SUN4I_USB IKCONFIG_PROC; do
    grep -Fx "CONFIG_$key=y" "$work/kout/.config"
done
grep -Fx '# CONFIG_RISCV_ISA_SVPBMT is not set' "$work/kout/.config"
if [ "$profile" = ecm ]; then
    for key in NET INET USB_CONFIGFS_ECM USB_U_ETHER; do
        grep -Fx "CONFIG_$key=y" "$work/kout/.config"
    done
fi
make O="$work/kout" -j"${JOBS:-8}" Image allwinner/sun252i-f101-yuzukineko.dtb
boot="$work/kout/arch/riscv/boot"
base="$work/base/YuzukiNeko-F101S3-Linux-RV32-USB-Console.img"
python3 "$src/make-usb-dtb.py" "$work/kout/scripts/dtc/dtc" "$base" "$work" "$src/usb-nodes.dtsi"
python3 "$src/replace-kernel.py" "$base" "$boot/Image" "$work/board.dtb" "$work/board.dts" "$out/$image"
cd "$out"
sha256sum "$image" | tee SHA256SUMS
