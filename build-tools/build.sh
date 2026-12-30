#!/bin/bash
# Fixed by AI (Claude): builds the programs in firmware_mod/bin again from
# their sources, for the MIPS processor of the Dafang (static, musl).
#
# Needs a Linux PC with: git curl make cmake autoconf automake libtool
# pkg-config perl gcc python3 and "pip install ziglang==0.17.1".
# Usage:  build-tools/build.sh [work folder]        (default: /tmp/dafang-build)
# Takes about 10 minutes on two processor cores.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
WORK=${1:-/tmp/dafang-build}
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)
SRC=$WORK/src B=$WORK/bld P=$WORK/out S=$WORK/tools
rm -rf "$SRC" "$B" "$P" "$S" "$WORK/zig" "$WORK/zig-cache"
mkdir -p "$SRC" "$B" "$P/bin" "$S"
J=$(nproc)

step() { echo "== $* ($(date +%T))"; }

step "compiler (a private copy, because its C library is patched)"
cp -a "$(python3 -c 'import ziglang, os; print(os.path.dirname(ziglang.__file__))')" "$WORK/zig"
grep -q /etc/TZ "$WORK/zig/lib/libc/musl/src/time/__tz.c" || patch -d "$WORK/zig/lib/libc/musl" -p1 < "$HERE/patches/musl-etc-tz.patch"
export ZIG_GLOBAL_CACHE_DIR=$WORK/zig-cache ZIG_LOCAL_CACHE_DIR=$WORK/zig-cache
printf '#!/bin/sh\nexec %s cc -target mipsel-linux-musleabihf -mcpu=mips32r2 -fno-sanitize=undefined "$@"\n' "$WORK/zig/zig" > "$S/mcc"
printf '#!/bin/sh\nexec %s ar "$@"\n' "$WORK/zig/zig" > "$S/mar"
printf '#!/bin/sh\nexec %s ranlib "$@"\n' "$WORK/zig/zig" > "$S/mranlib"
chmod +x "$S"/*
CC=$S/mcc AR=$S/mar RANLIB=$S/mranlib
SMALL="-Os -ffunction-sections -fdata-sections"

step "sources"
G=https://github.com
get() { curl -sSfL --retry 2 -o "$SRC/$2" "$G/$1"; }
get openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz openssl.tar.gz
get madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz zlib.tar.gz
get PCRE2Project/pcre2/releases/download/pcre2-10.50/pcre2-10.50.tar.gz pcre2.tar.gz
get curl/curl/releases/download/curl-8_24_0/curl-8.24.0.tar.xz curl.tar.xz
get jqlang/jq/releases/download/jq-1.8.2/jq-1.8.2.tar.gz jq.tar.gz
(cd "$SRC" && sha256sum -c "$HERE/sources.sha256")
for n in openssl zlib pcre2 curl jq; do
  mkdir "$SRC/$n" && tar xf "$SRC"/$n.tar.* -C "$SRC/$n" --strip-components=1
done
clone() { # repository tag folder commit
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "$G/$1.git" "$SRC/$3"
  [ "$(git -C "$SRC/$3" rev-parse HEAD)" = "$4" ] || { echo "$3: tag $2 is not the expected commit"; exit 1; }
}
clone mkj/dropbear DROPBEAR_2026.95 dropbear c83774d6d8271172def0d430af521b4605133e0d
clone lighttpd/lighttpd1.4 lighttpd-1.4.85 lighttpd 4852959e67ef51ea68084984400d3264b854c97d
clone eclipse-mosquitto/mosquitto v2.0.23 mosquitto 4a757270c88123d2ea24614e6aea49ed993cca84
clone vda-linux/busybox_mirror 1_37_0 busybox be7d1b7b1701d225379bc1665487ed0871b592a5
git -C "$SRC/busybox" apply "$HERE/patches/busybox.patch"
git -C "$SRC/lighttpd" apply "$HERE/patches/lighttpd.patch"

step OpenSSL
mkdir "$B/openssl" && cd "$B/openssl"
CC=$CC AR=$AR RANLIB=$RANLIB "$SRC/openssl/Configure" linux-mips32 no-asm no-shared no-module no-tests no-docs no-engine no-legacy no-ssl3 no-comp \
  no-idea no-mdc2 no-rc5 no-weak-ssl-ciphers no-afalgeng no-ktls no-quic --prefix="$P" --libdir=lib \
  --openssldir=/system/sdcard/config/ssl $SMALL -DBROKEN_CLANG_ATOMICS > configure.log
make -j"$J" build_sw > make.log 2>&1
make install_sw > install.log 2>&1

step "zlib and PCRE2"
mkdir "$B/zlib" && cd "$B/zlib"
CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$SMALL" CHOST=mipsel-linux-musl "$SRC/zlib/configure" --static --prefix="$P" > configure.log 2>&1
make install > make.log 2>&1
mkdir "$B/pcre2" && cd "$B/pcre2"
"$SRC/pcre2/configure" CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$SMALL" --host=mipsel-linux-musl --prefix="$P" \
  --disable-shared --enable-static --disable-pcre2grep-libz --disable-pcre2grep-libbz2 --disable-jit > configure.log 2>&1
make -j"$J" install > make.log 2>&1
sed -i 's/-DPCRE2_STATIC//' "$P/bin/pcre2-config"

step "Dropbear (SSH)"
(cd "$SRC/dropbear" && autoreconf -i > /dev/null 2>&1) || [ -x "$SRC/dropbear/configure" ]
mkdir "$B/dropbear" && cp "$HERE/dropbear-localoptions.h" "$B/dropbear/localoptions.h" && cd "$B/dropbear"
"$SRC/dropbear/configure" CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$SMALL" LDFLAGS="-static -s -Wl,--gc-sections" \
  --host=mipsel-linux-musl --enable-static --disable-zlib --disable-harden > configure.log 2>&1
make -j"$J" PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" MULTI=1 > make.log 2>&1
cp dropbearmulti "$P/bin/"

step curl
mkdir "$B/curl" && cd "$B/curl"
PKG_CONFIG_LIBDIR="$P/lib/pkgconfig" "$SRC/curl/configure" CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$SMALL" \
  CPPFLAGS="-I$P/include" LDFLAGS="-L$P/lib -static" --host=mipsel-linux-musl --prefix="$P" --disable-shared --enable-static \
  --with-openssl="$P" --with-zlib="$P" --disable-ldap --disable-ldaps --without-libpsl --without-libidn2 --without-brotli \
  --without-zstd --without-nghttp2 --disable-docs --disable-manual \
  --with-ca-bundle=/system/sdcard/config/ssl/cacert/cacert.pem --without-ca-path > configure.log 2>&1
make -j"$J" LDFLAGS="-L$P/lib -static -all-static -s -Wl,--gc-sections" > make.log 2>&1
cp src/curl "$P/bin/"

step jq
mkdir "$B/jq" && cd "$B/jq"
"$SRC/jq/configure" CC=$CC AR=$AR RANLIB=$RANLIB CFLAGS="$SMALL" --host=mipsel-linux-musl --disable-docs \
  --with-oniguruma=builtin --disable-shared --enable-static --enable-all-static > configure.log 2>&1
make -j"$J" LDFLAGS="-all-static -s -Wl,--gc-sections" > make.log 2>&1
cp jq "$P/bin/"

step "Mosquitto (MQTT)"
mkdir "$B/mosquitto" && cd "$B/mosquitto"
cmake "$SRC/mosquitto" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=mipsel -DCMAKE_C_COMPILER=$CC -DCMAKE_AR=$AR -DCMAKE_RANLIB=$RANLIB \
  -DCMAKE_BUILD_TYPE=MinSizeRel -DCMAKE_C_FLAGS="-ffunction-sections -fdata-sections" -DCMAKE_EXE_LINKER_FLAGS="-static -s -Wl,--gc-sections" \
  -DOPENSSL_ROOT_DIR="$P" -DOPENSSL_INCLUDE_DIR="$P/include" -DOPENSSL_SSL_LIBRARY="$P/lib/libssl.a" -DOPENSSL_CRYPTO_LIBRARY="$P/lib/libcrypto.a" \
  -DWITH_STATIC_LIBRARIES=ON -DWITH_PIC=OFF -DWITH_BROKER=OFF -DWITH_APPS=OFF -DWITH_PLUGINS=OFF -DWITH_LIB_CPP=OFF -DDOCUMENTATION=OFF \
  -DWITH_CJSON=OFF -DWITH_TLS=ON -DWITH_SRV=OFF > configure.log 2>&1
make -j"$J" mosquitto_pub mosquitto_sub > make.log 2>&1
cp client/mosquitto_pub client/mosquitto_sub "$P/bin/"

step "lighttpd (web server)"
# Fixed by AI (Claude): the camera has Linux 3.10; without the next two options
# files larger than a few kB cannot be sent over HTTPS (preadv2 needs Linux 4.6)
mkdir "$B/lighttpd" && cd "$B/lighttpd"
PKG_CONFIG_LIBDIR="$P/lib/pkgconfig" PATH="$P/bin:$PATH" cmake "$SRC/lighttpd" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=mipsel \
  -DCMAKE_C_COMPILER=$CC -DCMAKE_AR=$AR -DCMAKE_RANLIB=$RANLIB -DCMAKE_FIND_ROOT_PATH="$P" -DCMAKE_PREFIX_PATH="$P" \
  -DHAVE_PREADV2=0 -DHAVE_COPY_FILE_RANGE=0 \
  -DCMAKE_BUILD_TYPE=MinSizeRel -DBUILD_STATIC=ON -DWITH_OPENSSL=ON -DWITH_PCRE2=ON -DWITH_ZLIB=OFF \
  -DCMAKE_C_FLAGS="-ffunction-sections -fdata-sections -I$P/include" -DCMAKE_EXE_LINKER_FLAGS="-static -s -Wl,--gc-sections -L$P/lib" \
  -DOPENSSL_ROOT_DIR="$P" -DOPENSSL_INCLUDE_DIR="$P/include" -DOPENSSL_SSL_LIBRARY="$P/lib/libssl.a" -DOPENSSL_CRYPTO_LIBRARY="$P/lib/libcrypto.a" > configure.log 2>&1
make -j"$J" lighttpd > make.log 2>&1
cp build/lighttpd "$P/bin/"

step BusyBox
mkdir "$B/busybox" && cp "$HERE/busybox.config" "$B/busybox/.config"
cd "$SRC/busybox"
(yes "" || true) | make O="$B/busybox" oldconfig > "$B/busybox/oldconfig.log" 2>&1
make -j"$J" O="$B/busybox" CC="$CC" AR="$AR" HOSTCC=gcc STRIP=/bin/true SKIP_STRIP=y CONFIG_EXTRA_CFLAGS="-mno-madd4" > "$B/busybox/make.log" 2>&1
cp "$B/busybox/busybox" "$P/bin/"

step "rtsptalk (two-way audio)"
$CC $SMALL -Wl,--gc-sections -static -s -o "$P/bin/rtsptalk" "$HERE/src/rtsptalk.c"

step "recorder (recording all the time)"
$CC $SMALL -Wl,--gc-sections -static -s -o "$P/bin/recorder" "$HERE/src/recorder.c"

step "copy into firmware_mod/bin"
D=$REPO/firmware_mod/bin
cp "$P/bin/busybox" "$P/bin/dropbearmulti" "$P/bin/jq" "$P/bin/openssl" "$P/bin/rtsptalk" "$P/bin/recorder" "$D/"
for n in curl lighttpd mosquitto_pub mosquitto_sub; do cp "$P/bin/$n" "$D/$n.bin"; done
step done
