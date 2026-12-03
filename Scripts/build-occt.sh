#!/bin/bash
# Builds a static, universal OpenCascade into vendor/occt (macOS 15+), only the modules PeekForge needs.
# One-time; takes a while. Xcode links against vendor/occt.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${OCCT_VERSION:-7.9.3}"
TAG="V${VERSION//./_}"
ROOT="$PWD/vendor"
SRC="$ROOT/src/OCCT-${TAG#V}"   # GitHub archives drop the leading V
PREFIX="$ROOT/occt"
mkdir -p "$ROOT/src"

if [ ! -d "$SRC" ]; then
  curl -fsSL "https://github.com/Open-Cascade-SAS/OCCT/archive/refs/tags/$TAG.tar.gz" | tar -xz -C "$ROOT/src"
fi

cmake -S "$SRC" -B "$ROOT/build-occt" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" \
  -DBUILD_LIBRARY_TYPE=Static \
  -DBUILD_MODULE_Draw=OFF \
  -DBUILD_MODULE_DETools=OFF \
  -DBUILD_DOC_Overview=OFF \
  -DBUILD_SAMPLES_QT=OFF \
  -DUSE_FREETYPE=OFF -DUSE_FREEIMAGE=OFF -DUSE_TK=OFF -DUSE_TBB=OFF \
  -DUSE_OPENGL=OFF -DUSE_GLES2=OFF -DUSE_VTK=OFF -DUSE_RAPIDJSON=OFF -DUSE_DRACO=OFF \
  -DUSE_OPENVR=OFF -DUSE_FFMPEG=OFF -DUSE_TCL=OFF -DUSE_XLIB=OFF
cmake --build "$ROOT/build-occt"
cmake --install "$ROOT/build-occt"
echo "OpenCascade $VERSION installed to $PREFIX"

# Link flags for every built toolkit; ld only pulls the members PeekForge uses.
{
  printf 'OCCT_LIBS ='
  for lib in "$PREFIX"/lib/libTK*.a; do name="$(basename "$lib" .a)"; printf ' -l%s' "${name#lib}"; done
  printf '\n'
} > "$PREFIX/occt.xcconfig"
echo "wrote $PREFIX/occt.xcconfig"
