#!/usr/bin/env bash
# Reproduce the local toolchain (Linux x86_64, Debian/Ubuntu). Idempotent. Ported from HUSH tools/setup.sh.
# Installs nothing system-wide: missing apt packages are printed for you to install.
set -euo pipefail
cd "$(dirname "$0")/../.."

ASAR_TAG=v1.91
FLIPS_TAG=v198
MESEN_TAG=2.2.1

need_apt=()
command -v cmake >/dev/null      || need_apt+=(cmake)
command -v xvfb-run >/dev/null   || need_apt+=(xvfb)
python3 -c 'import venv, ensurepip' 2>/dev/null || need_apt+=(python3-venv)
ldconfig -p | grep -q 'libSDL2-2.0.so.0' || need_apt+=(libsdl2-2.0-0)
if [ ${#need_apt[@]} -gt 0 ]; then
  echo "Missing system packages. Run:  sudo apt-get install -y ${need_apt[*]}" >&2
  exit 1
fi

[ -d .venv ] || python3 -m venv .venv
.venv/bin/pip install -q --upgrade Pillow pytest PyYAML

mkdir -p .tools/bin .tools/src
if [ ! -x .tools/bin/asar ]; then
  [ -d .tools/src/asar ] || git clone -q --depth 1 --branch "$ASAR_TAG" https://github.com/RPGHacker/asar.git .tools/src/asar
  cmake -S .tools/src/asar/src -B .tools/src/asar/build -DCMAKE_BUILD_TYPE=Release \
        -DASAR_GEN_DLL=OFF -DASAR_GEN_EXE_TEST=OFF -DASAR_GEN_DLL_TEST=OFF >/dev/null
  cmake --build .tools/src/asar/build -j"$(nproc)" >/dev/null
  cp .tools/src/asar/build/asar/bin/asar .tools/bin/asar
fi
# flips: CLI-only build from source (the release binary links GTK)
if [ ! -x .tools/bin/flips ]; then
  [ -d .tools/src/flips-src ] || git clone -q --depth 1 --branch "$FLIPS_TAG" --recurse-submodules \
        https://github.com/Sir-Walrus/Flips.git .tools/src/flips-src
  make -C .tools/src/flips-src TARGET=cli -j"$(nproc)" >/dev/null
  cp .tools/src/flips-src/flips .tools/bin/flips
fi
if [ ! -x .tools/mesen/Mesen ]; then
  mkdir -p .tools/mesen
  curl -fsSL -o .tools/mesen/m.zip \
    "https://github.com/nesdev-org/MesenCE/releases/download/${MESEN_TAG}/Mesen_${MESEN_TAG}_Linux_x64.zip"
  unzip -q -o .tools/mesen/m.zip -d .tools/mesen && rm .tools/mesen/m.zip
  chmod +x .tools/mesen/Mesen
fi
# SMW pack toolchain (Lunar Magic, SA-1 Pack, PIXI, GPS, UberASM, AddmusicK): only where wine + dotnet exist
if command -v wine >/dev/null && command -v dotnet >/dev/null; then
  ./rf tools smw
else
  echo "smw pack tools skipped (needs: sudo apt-get install -y wine dotnet-sdk-10.0; then ./rf tools smw)"
fi
[ -d .githooks ] && git rev-parse --git-dir >/dev/null 2>&1 && git config core.hooksPath .githooks
.tools/bin/asar --version | head -1
echo "MesenCE ${MESEN_TAG} at .tools/mesen/Mesen"
echo "ok. Next: ./rf rom add <pack> <your rom>"
