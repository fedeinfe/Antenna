#!/bin/bash
# Build the macOS dependencies with the Apple Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=14.0
mkdir -p build/mac-universal
cd build
download() {
  local url="$1" file="$2" sha="$3"
  if ! test -f "$file"; then
    curl -fL --retry 3 "$url" -o "$file.part"
    mv "$file.part" "$file"
  fi
  printf '%s  %s\n' "$sha" "$file" | shasum -a 256 -c -
}
download https://github.com/libusb/libusb/releases/download/v1.0.29/libusb-1.0.29.tar.bz2 libusb.tar.bz2 5977fc950f8d1395ccea9bd48c06b3f808fd3c2c961b44b0c2e6e29fc3a70a85
if ! test -f mac-universal/libusb-1.0.29/libusb/.libs/libusb-1.0.a; then
  tar xjf libusb.tar.bz2 -C mac-universal
  (cd mac-universal/libusb-1.0.29 &&
    ac_cv_func_pipe2=no CFLAGS="-O2 -arch arm64 -arch x86_64 -Werror=unguarded-availability-new" \
      ./configure --disable-shared && make -j4)
fi
if ! test -d VLC.app; then
  file=vlc-3.0.24-arm64.dmg
  download "https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/$file" "$file" 64a89d93cdd30b0e97131743e246373db82d6826ea882d265d46d74b136da2b7
  hdiutil attach -nobrowse -readonly -mountpoint "$PWD/disc" "$file"
  trap 'hdiutil detach "$PWD/disc"' EXIT
  ditto disc/VLC.app VLC.app
  hdiutil detach "$PWD/disc"
  trap - EXIT
fi
codesign -v --deep --strict VLC.app
cd ..
make mac-zip
