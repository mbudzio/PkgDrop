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
# Colors and the menu bar icon come from the asset catalog, the app icon from both the catalog and a plain .icns.
xcrun actool App/Assets.xcassets --compile $A/Resources --platform macosx --minimum-deployment-target 13.0 \
  --app-icon AppIcon --output-partial-info-plist dist/icon.plist --output-format human-readable-text
test -f $A/Resources/Assets.car
mkdir dist/AppIcon.iconset; cp App/Assets.xcassets/AppIcon.appiconset/*.png dist/AppIcon.iconset/
iconutil -c icns dist/AppIcon.iconset -o $A/Resources/AppIcon.icns; rm -rf dist/AppIcon.iconset dist/icon.plist
plutil -lint $A/Info.plist
codesign --force --sign - --identifier io.github.mbudzio.pkgdrop dist/PkgDrop.app
codesign --verify --strict --verbose=2 dist/PkgDrop.app
lipo -archs $A/MacOS/PkgDrop
(cd dist && ditto -c -k --keepParent PkgDrop.app PkgDrop.zip)
ls -l dist
