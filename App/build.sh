#!/bin/bash
# Builds dist/PkgDrop.app for Apple Silicon and Intel, plus a ZIP.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product PkgDrop --arch arm64 --arch x86_64
BIN=$(swift build -c release --product PkgDrop --arch arm64 --arch x86_64 --show-bin-path)
A=dist/PkgDrop.app/Contents
rm -rf dist; mkdir -p $A/MacOS $A/Resources
cp "$BIN/PkgDrop" $A/MacOS/
sed -e "s/>VERSION</>$(cat VERSION)</" -e "s/>BUILD</>${GITHUB_RUN_NUMBER:-1}</" App/Info.plist > $A/Info.plist
cp -R App/pl.lproj App/en.lproj $A/Resources/
I=dist/AppIcon.iconset; mkdir -p $I
for s in 16 32 128 256 512; do
  sips -z $s $s App/icon.png --out $I/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) App/icon.png --out $I/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $I -o $A/Resources/AppIcon.icns; rm -rf $I
plutil -lint $A/Info.plist
codesign --force --sign - --identifier io.github.mbudzio.pkgdrop dist/PkgDrop.app
codesign --verify --strict --verbose=2 dist/PkgDrop.app
lipo -archs $A/MacOS/PkgDrop
(cd dist && ditto -c -k --keepParent PkgDrop.app PkgDrop.zip)
ls -l dist
