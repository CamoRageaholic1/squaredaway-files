#!/bin/zsh
# Wraps .build/local/SquaredAwayFiles (the binary scripts/build.sh builds; internal name) into ".build/local/SquaredAway Files.app".
# Usage: ./scripts/bundle.sh [--build] [--debug]
#   --build  run scripts/build.sh first (release: -O, no DEBUG flag)
#   --sandbox  release only: sign with Resources/SquaredAwayFiles-sandbox.entitlements (app sandbox, user-selected
#            read-write, app-scope bookmarks: exactly the three keys of SR-H2) and hardened runtime, then verify
#            the signature and that no other entitlement slipped in. Ad-hoc signed: for local testing, not
#            distribution.
#   --sandbox-debug  TEST ONLY, never a release artifact (bundled as "SquaredAway Files Sandbox Test.app" with its own
#            bundle id dev.camozeroday.squaredawayfiles.sandboxtest, so it has its own container): a DEBUG build (so the dev driver exists) signed with the
#            same minimal sandbox entitlements and hardened runtime, so the sandbox itself can be exercised by
#            scripts/sandbox-test.sh. The plain --sandbox and --debug flags still refuse to combine.
#   --debug  also recompile the app executable with -DDEBUG -Onone -g. Only DEBUG builds contain the
#            dev UI driver (SQUAREDAWAY_DEMO) and honor SQUAREDAWAY_MOCK. Default is release (C-001).
set -euo pipefail
cd "$(dirname "$0")/.."

# The product name has a space in it: every path below is quoted.
NAME="SquaredAway Files"         # product name; keep in step with AppInfo.name
EXEC=SquaredAwayFiles            # the executable inside the bundle (no space: friendlier to ps, pkill, scripts)
BIN=SquaredAwayFiles                        # the compiled executable from build.sh, still named after the internal module
BUNDLE_ID=dev.camozeroday.squaredawayfiles
VERSION=${SQUAREDAWAY_VERSION:-0.1.0}
BUILD=${SQUAREDAWAY_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}
# Both are written into Info.plist XML: only plain version numbers are accepted (SEC-037).
[[ "$VERSION" =~ '^[0-9]+(\.[0-9]+){0,2}$' ]] || { echo "SQUAREDAWAY_VERSION must look like 1.2.3 (got: $VERSION)" >&2; exit 2; }
[[ "$BUILD" =~ '^[0-9]+(\.[0-9]+){0,2}$' ]] || { echo "SQUAREDAWAY_BUILD must be a number like 42 (got: $BUILD)" >&2; exit 2; }
OUT=.build/local
APP="$OUT/$NAME.app"
ENTITLEMENTS=Resources/SquaredAwayFiles-sandbox.entitlements

DO_BUILD=0; DEBUG=0; SANDBOX=0; SANDBOX_TEST=0
for arg in "$@"; do
  case $arg in
    --build) DO_BUILD=1 ;;
    --debug) DEBUG=1 ;;
    --sandbox) SANDBOX=1 ;;
    --sandbox-debug) SANDBOX=1; DEBUG=1; SANDBOX_TEST=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done
if (( SANDBOX_TEST )); then
  # SEC-047: the test-only variant is a DIFFERENT app: its own name, executable, bundle id and therefore its own
  # container, so it can never touch the real app's folders list, journal or running process.
  NAME="SquaredAway Files Sandbox Test"
  EXEC=SquaredAwayFilesSandboxTest
  BUNDLE_ID=dev.camozeroday.squaredawayfiles.sandboxtest
  APP="$OUT/$NAME.app"
fi
(( SANDBOX && DEBUG && !SANDBOX_TEST )) && { echo "--sandbox is a release variant; do not combine it with --debug" >&2; exit 2; }
(( DO_BUILD || DEBUG )) && ./scripts/build.sh
[[ -x "$OUT/$BIN" ]] || { echo "missing $OUT/$BIN; run ./scripts/build.sh first" >&2; exit 1; }
EXE="$OUT/$BIN"
if (( DEBUG )); then
  # Same inputs as scripts/build.sh, plus the DEBUG condition. Links against the libSquaredAwayCore.a it just built.
  APPSRC=(Sources/SquaredAwayFiles/*.swift(N) Sources/SquaredAwayFiles/**/*.swift(N))
  swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 -Onone -g -DDEBUG \
    -I "$OUT" -L "$OUT" -lSquaredAwayCore "${(@u)APPSRC}" -o "$OUT/$BIN-debug"
  EXE="$OUT/$BIN-debug"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$EXE" "$APP/Contents/MacOS/$EXEC"
cp Sources/SquaredAwayFiles/Resources/CamoZeroDay_Makers_Mark_Transparent.svg "$APP/Contents/Resources/"
cp ATTRIBUTION.md "$APP/Contents/Resources/ATTRIBUTION.md"
# Resources/ also holds the entitlements file: that is a signing input, never shipped inside the app.
if [[ -d Resources ]]; then
  for f in Resources/*(N); do [[ "${f:e}" == entitlements ]] || cp -R "$f" "$APP/Contents/Resources/"; done
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>$EXEC</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSItemContentTypes</key><array><string>public.folder</string></array>
      <key>LSHandlerRank</key><string>Alternate</string>
    </dict>
  </array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSHumanReadableCopyright</key><string>Engineered by CamoZeroDay.</string>
  <key>NSDesktopFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>$NAME shows and organizes the folders you choose.</string>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signature with the hardened runtime (never get-task-allow, no exceptions). Not a distribution signature.
if (( SANDBOX )); then
  [[ -f "$ENTITLEMENTS" ]] || { echo "missing $ENTITLEMENTS" >&2; exit 1; }
  codesign --force --sign - --options runtime --entitlements "$ENTITLEMENTS" "$APP" \
    || { echo "codesign failed" >&2; exit 1; }
  # Verify: valid signature, hardened runtime on, and exactly the three allowed entitlements.
  codesign --verify --strict "$APP" || { echo "signature does not verify" >&2; exit 1; }
  INFO=$(codesign -dv "$APP" 2>&1)     # captured first: grep -q would close the pipe early and trip pipefail
  [[ "$INFO" == *"runtime"* ]] || { echo "hardened runtime flag missing" >&2; exit 1; }
  GOT=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o - - | python3 -c \
    'import json,sys; d=json.load(sys.stdin); print(" ".join(sorted(k for k,v in d.items() if v)))')
  WANT="com.apple.security.app-sandbox com.apple.security.files.bookmarks.app-scope com.apple.security.files.user-selected.read-write"
  [[ "$GOT" == "$WANT" ]] || { echo "unexpected entitlements: $GOT" >&2; exit 1; }
else
  codesign --force --sign - --options runtime "$APP" >/dev/null 2>&1 || echo "note: ad-hoc codesign failed; the app may still launch"
fi
VARIANT=$( (( DEBUG )) && echo debug || echo release )
(( SANDBOX )) && VARIANT="$VARIANT, sandboxed"
(( SANDBOX_TEST )) && VARIANT="$VARIANT, TEST ONLY: contains the dev driver, never ship this"
echo "bundled $APP ($VARIANT)"
