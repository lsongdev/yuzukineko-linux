#!/bin/sh
# Build the exact RV32 Linux service binaries from pinned upstream archives.
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
out=$1
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
fetch() {
    url=$1 name=$2 digest=$3
    if [ -n "${NEKO_DOWNLOAD_CACHE:-}" ] && [ -r "$NEKO_DOWNLOAD_CACHE/$name" ]; then
        cp "$NEKO_DOWNLOAD_CACHE/$name" "$name"
    else
        curl -fLsS --retry 2 "$url" -o "$name"
    fi
    printf '%s  %s\n' "$digest" "$name" | sha256sum -c -
}
sdk=riscv32-ilp32d--musl--stable-2026.08-1
fetch "https://toolchains.bootlin.com/downloads/releases/toolchains/riscv32-ilp32d/tarballs/$sdk.tar.xz" "$sdk.tar.xz" 0ac6a31fcd10c67a8345c7200b20cb2ef26636b28effcb863fb9e8b398d9ff17
fetch https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.94.tar.bz2 dropbear-2026.94.tar.bz2 e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81
fetch https://deb.debian.org/debian/pool/main/b/busybox/busybox_1.37.0.orig.tar.bz2 busybox-1.37.0.tar.bz2 3311dff32e746499f4df0d5df04d7eb396382d7e108bb9250e7b519b837043a4
tar -xJf "$sdk.tar.xz"
tar -xjf dropbear-2026.94.tar.bz2
tar -xjf busybox-1.37.0.tar.bz2
cc="$work/$sdk/bin/riscv32-buildroot-linux-musl-gcc"
prefix=${cc%gcc}
(
    cd dropbear-2026.94
    CC="$cc" ./configure --host=riscv32-buildroot-linux-musl --enable-static --disable-zlib --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx --disable-lastlog CFLAGS="-Os -ffunction-sections -fdata-sections" LDFLAGS="-Wl,--gc-sections"
    make -j"${JOBS:-4}" PROGRAMS="dropbear dropbearkey" MULTI=1
    "${prefix}strip" dropbearmulti
    install -m 755 dropbearmulti "$out/dropbearmulti"
    install -m 644 LICENSE "$out/dropbear.LICENSE"
) >dropbear.log 2>&1 || { tail -100 dropbear.log >&2; exit 1; }
(
    cd busybox-1.37.0
    make ARCH=riscv CROSS_COMPILE="$prefix" allnoconfig
    sed -i 's/^# CONFIG_LFS is not set/CONFIG_LFS=y/;s/^# CONFIG_SHOW_USAGE is not set/CONFIG_SHOW_USAGE=y/;s/^# CONFIG_HTTPD is not set/CONFIG_HTTPD=y/;s/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
    yes '' | make ARCH=riscv CROSS_COMPILE="$prefix" oldconfig
    sed -i 's/^# CONFIG_FEATURE_HTTPD_SETUID is not set/CONFIG_FEATURE_HTTPD_SETUID=y/' .config
    yes '' | make ARCH=riscv CROSS_COMPILE="$prefix" oldconfig
    for option in STATIC LFS HTTPD FEATURE_HTTPD_SETUID; do
        grep -Fx "CONFIG_$option=y" .config
    done
    grep -Fx '# CONFIG_FEATURE_HTTPD_CGI is not set' .config
    grep -Fx '# CONFIG_FEATURE_HTTPD_PROXY is not set' .config
    make ARCH=riscv CROSS_COMPILE="$prefix" -j"${JOBS:-4}"
    install -m 755 busybox "$out/httpd"
    install -m 644 LICENSE "$out/busybox.LICENSE"
    install -m 644 .config "$out/busybox-httpd.config"
) >busybox.log 2>&1 || { tail -100 busybox.log >&2; exit 1; }
sh "$src/build-https.sh" "$cc" "$out"
for file in "$out/dropbearmulti" "$out/httpd" "$out/lighttpd" "$out/make-https-pem"; do
    "${prefix}readelf" -h "$file" | grep -E 'Class: +ELF32|Machine: +RISC-V'
    if "${prefix}readelf" -l "$file" | grep -q INTERP; then exit 1; fi
done
