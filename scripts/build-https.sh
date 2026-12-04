#!/bin/sh
# Build a standalone static lighttpd with mbedTLS for the board's HTTPS port.
set -eu
[ "$#" -eq 2 ] || { echo 'Usage: build-https.sh CC OUTPUT_DIR' >&2; exit 2; }
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cc=$1
mkdir -p "$2"
out=$(CDPATH= cd -- "$2" && pwd)
work=$(mktemp -d)
trap 'result=$?; if [ "$result" -ne 0 ] && [ -f "$work/build.log" ]; then tail -120 "$work/build.log" >&2; fi; rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
fetch() {
    if [ -n "${NEKO_DOWNLOAD_CACHE:-}" ] && [ -r "$NEKO_DOWNLOAD_CACHE/$2" ]; then
        cp "$NEKO_DOWNLOAD_CACHE/$2" "$2"
    else
        curl -fLsS --retry 2 "$1" -o "$2"
    fi
    printf '%s  %s\n' "$3" "$2" | sha256sum -c -
}
fetch https://download.lighttpd.net/lighttpd/releases-1.4.x/lighttpd-1.4.85.tar.xz lighttpd-1.4.85.tar.xz 18de51b393bac4a6827879e1a7ff377c169e414bae92cd245091d80fc2601d13
fetch https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.8/mbedtls-3.6.8.tar.bz2 mbedtls-3.6.8.tar.bz2 bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b
tar -xf lighttpd-1.4.85.tar.xz
tar -xf mbedtls-3.6.8.tar.bz2
# Upstream CMake does not generate the static plugin registry. Register
# only the static file handlers and the TLS provider we actually load.
cat >lighttpd-1.4.85/src/plugin-static.h <<'PLUGINS'
PLUGIN_INIT(mod_indexfile)
PLUGIN_INIT(mod_staticfile)
PLUGIN_INIT(mod_mbedtls)
PLUGINS
# Match the feature macro consumed by upstream sys-crypto.h.
sed -i 's/HAVE_MBEDCRYPTO$/HAVE_LIBMBEDCRYPTO/' lighttpd-1.4.85/src/config.h.cmake
printf '\n%s\n' 'target_sources(lighttpd PRIVATE mod_mbedtls.c)' 'target_link_libraries(lighttpd mbedtls mbedx509 mbedcrypto)' >>lighttpd-1.4.85/src/CMakeLists.txt
(
    cmake -S mbedtls-3.6.8 -B tls-build -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_C_COMPILER="$cc" \
        -DCMAKE_BUILD_TYPE=MinSizeRel -DCMAKE_INSTALL_PREFIX="$work/tls" \
        -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_C_FLAGS="-ffunction-sections -fdata-sections" \
        -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF
    cmake --build tls-build --parallel "${JOBS:-4}"
    cmake --install tls-build
    "$cc" -Os -Wall -Wextra -Werror -static -ffunction-sections -fdata-sections \
        -I"$work/tls/include" "$src/https/make-https-pem.c" -L"$work/tls/lib" \
        -Wl,--gc-sections -lmbedx509 -lmbedcrypto -o make-https-pem
    "$("$cc" -print-prog-name=strip)" make-https-pem
    install -m 755 make-https-pem "$out/make-https-pem"
    cmake -S lighttpd-1.4.85 -B http-build -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_C_COMPILER="$cc" \
        -DCMAKE_BUILD_TYPE=MinSizeRel -DBUILD_STATIC=ON -DWITH_MBEDTLS=ON \
        -DWITH_PCRE2=OFF -DWITH_PCRE=OFF -DWITH_ZLIB=OFF \
        -DCMAKE_C_FLAGS="-I$work/tls/include -ffunction-sections -fdata-sections" \
        -DCMAKE_EXE_LINKER_FLAGS="-L$work/tls/lib -static -Wl,--gc-sections"
    grep -q '^HAVE_LIBMBEDTLS:INTERNAL=1$' http-build/CMakeCache.txt
    cmake --build http-build --target lighttpd --parallel "${JOBS:-4}"
    "$("$cc" -print-prog-name=strip)" http-build/build/lighttpd
    install -m 755 http-build/build/lighttpd "$out/lighttpd"
    install -m 644 lighttpd-1.4.85/COPYING "$out/lighttpd.LICENSE"
    install -m 644 mbedtls-3.6.8/LICENSE "$out/mbedtls.LICENSE"
) >build.log 2>&1
