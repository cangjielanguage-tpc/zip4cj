#!/bin/bash
# Build the zlib FFI glue into a static library linked by cjpm (see
# cjpm.toml link-option) and staged by epub4cj/build.cj. Requires gcc and
# the runtime zlib shared library (libz.so.1); zlib.h is NOT needed — the
# z_stream layout and zlibVersion() usage keep this self-contained.
#
# 架构感知 (产物为架构相关目标码, 换机器/换架构后必须重跑本脚本):
#   libzlib_ffi.a           当前架构产物 (canonical, 机器本地, 不入库;
#                           zip4cj 自身 cjpm link-option 直接使用)
#   libzlib_ffi_<arch>.a    架构标记副本 (x86_64 / aarch64, 可随源码入库,
#                           供 epub4cj/build.cj 在对应架构机器上免编译取用)
# 由 zip4cj/build.cj 在 cjpm 各构建相位自动调用; 亦支持手工执行。
set -e
cd "$(dirname "$0")"
rm -f zlib_ffi.o libzlib_ffi_x86_64.o libzlib_ffi_aarch64.o
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|aarch64) ;;
  *) echo "unsupported arch: $ARCH" >&2; exit 1 ;;
esac
if command -v gcc >/dev/null 2>&1; then
  gcc -O2 -fPIC -c zlib_ffi.c -o "zlib_ffi_${ARCH}.o"
  ar rcs "libzlib_ffi_${ARCH}.a" "zlib_ffi_${ARCH}.o"
  cp "libzlib_ffi_${ARCH}.a" libzlib_ffi.a
  echo "built libzlib_ffi.a (${ARCH})"
elif [ -f "libzlib_ffi_${ARCH}.a" ]; then
  # 无 gcc 环境回退: 直接取随源码入库的架构标记产物
  cp "libzlib_ffi_${ARCH}.a" libzlib_ffi.a
  echo "gcc not found, using prebuilt libzlib_ffi_${ARCH}.a"
else
  echo "ERROR: gcc not found and no prebuilt libzlib_ffi_${ARCH}.a for $ARCH" >&2
  exit 1
fi
