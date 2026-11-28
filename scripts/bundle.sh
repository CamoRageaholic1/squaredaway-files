#!/bin/zsh
# Wraps .build/local/Arbor (from scripts/build.sh) into .build/local/Arbor.app.
# Usage: ./scripts/bundle.sh [--build]   (--build runs scripts/build.sh first)
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=Arbor                       # keep in step with AppInfo.name
BUNDLE_ID=dev.camozeroday.arbor
VERSION=${ARBOR_VERSION:-0.1.0}
BUILD=${ARBOR_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}
OUT=.build/local
APP=$OUT/$NAME.app

[[ "${1:-}" == "--build" ]] && ./scripts/build.sh
[[ -x $OUT/$NAME ]] || { echo "missing $OUT/$NAME; run ./scripts/build.sh first" >&2; exit 1; }

rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp $OUT/$NAME $APP/Contents/MacOS/$NAME
cp Sources/Arbor/Resources/CamoZeroDay_Makers_Mark_Transparent.svg $APP/Contents/Resources/
cp ATTRIBUTION.md $APP/Contents/Resources/ATTRIBUTION.md
[[ -d Resources ]] && cp -R Resources/. $APP/Contents/Resources/ 2>/dev/null || true

cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSHumanReadableCopyright</key><string>Engineered by CamoZeroDay.</string>
  <key>NSDesktopFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
</dict>
</plist>
PLIST
printf 'APPL????' > $APP/Contents/PkgInfo

# Ad-hoc signature so the bundle launches locally. Not a distribution signature.
codesign --force --sign - $APP >/dev/null 2>&1 || echo "note: ad-hoc codesign failed; the app may still launch"
echo "bundled $APP"
