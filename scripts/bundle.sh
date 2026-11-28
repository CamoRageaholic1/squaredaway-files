#!/bin/zsh
# Wraps .build/local/Arbor (the binary scripts/build.sh builds; internal name) into .build/local/SquaredAway.app.
# Usage: ./scripts/bundle.sh [--build] [--debug]
#   --build  run scripts/build.sh first (release: -O, no DEBUG flag)
#   --debug  also recompile the app executable with -DDEBUG -Onone -g. Only DEBUG builds contain the
#            dev UI driver (ARBOR_DEMO) and honor ARBOR_MOCK. Default is release (C-001).
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=SquaredAway                 # product name; keep in step with AppInfo.name
BIN=Arbor                        # the compiled executable, still named after the internal module
BUNDLE_ID=dev.camozeroday.squaredaway
VERSION=${ARBOR_VERSION:-0.1.0}
BUILD=${ARBOR_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}
OUT=.build/local
APP=$OUT/$NAME.app

DO_BUILD=0; DEBUG=0
for arg in "$@"; do
  case $arg in
    --build) DO_BUILD=1 ;;
    --debug) DEBUG=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done
(( DO_BUILD || DEBUG )) && ./scripts/build.sh
[[ -x $OUT/$BIN ]] || { echo "missing $OUT/$BIN; run ./scripts/build.sh first" >&2; exit 1; }
EXE=$OUT/$BIN
if (( DEBUG )); then
  # Same inputs as scripts/build.sh, plus the DEBUG condition. Links against the libArborCore.a it just built.
  APPSRC=(Sources/Arbor/*.swift(N) Sources/Arbor/**/*.swift(N))
  swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -Onone -g -DDEBUG \
    -I $OUT -L $OUT -lArborCore ${(u)APPSRC} -o $OUT/$BIN-debug
  EXE=$OUT/$BIN-debug
fi

rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp $EXE $APP/Contents/MacOS/$NAME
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
echo "bundled $APP ($( (( DEBUG )) && echo debug || echo release ))"
