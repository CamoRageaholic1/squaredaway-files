#!/bin/zsh
# End-to-end smoke test. Exit status 0 only if everything checks out.
#
#   scripts/smoke.sh              build, check the release bundle, run the engine flow
#   scripts/smoke.sh --no-build   reuse what is in .build/local
#
# Two parts:
#  1. The release bundle itself: right name and bundle id, signed, hardened runtime, no debug switches or
#     network symbols in the binary, SVG and attribution inside it.
#  2. (inside the write-jail) The engine flow in scripts/smoke/main.swift: the same SquaredAwayEngine.live(supportDirectory:) the app calls,
#     on a temporary tree and a disposable support folder (plan, apply, replay refused, relaunch, undo history,
#     undo, manual rename). It never touches a real folder and never creates a folder (nothing reaches the Trash).
# The release app has no scripting hooks by design (no SQUAREDAWAY_DEMO), so the UI itself is not driven here.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=.build/local
APP="$OUT/SquaredAway Files.app"
fail=0
bad() { print -u2 "SMOKE FAIL: $1"; fail=1 }

if [[ "${1:-}" != --no-build ]]; then
  ./scripts/build.sh >/dev/null
  ./scripts/bundle.sh >/dev/null
fi
[[ -d "$APP" ]] || { print -u2 "SMOKE FAIL: $APP is missing (run without --no-build)"; exit 1 }

# 1. Release bundle checks.
plist="$APP/Contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == dev.camozeroday.squaredawayfiles ]] || bad "bundle id"
[[ "$(plutil -extract CFBundleName raw "$plist")" == "SquaredAway Files" ]] || bad "bundle name"
[[ -x "$APP/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")" ]] || bad "executable missing"
[[ -f "$APP/Contents/Resources/CamoZeroDay_Makers_Mark_Transparent.svg" ]] || bad "maker's mark missing from the bundle"
[[ -f "$APP/Contents/Resources/ATTRIBUTION.md" ]] || bad "ATTRIBUTION.md missing from the bundle"
codesign --verify --strict "$APP" 2>/dev/null || bad "signature does not verify"
info=$(codesign -dv "$APP" 2>&1) || true
[[ "$info" == *runtime* ]] || bad "hardened runtime flag missing"
exe="$APP/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$plist")"
syms=$(strings "$exe")
for marker in SQUAREDAWAY_DEMO SQUAREDAWAY_MOCK SQUAREDAWAY_SUPPORT_DIR StubDraggingInfo MockEngine URLSession NWConnection Sparkle; do
  [[ "$syms" == *"$marker"* ]] && bad "release binary contains $marker"
done
(( fail )) && { print -u2 "SMOKE FAILED (bundle)"; exit 1 }
print "ok:   release bundle: name, id, signature, hardened runtime, resources, no debug or network strings"

# 2. Engine flow.
mkdir -p "$OUT/smoke"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O -I "$OUT" -L "$OUT" -lSquaredAwayCore \
  scripts/smoke/main.swift -o "$OUT/smoke/smoke"
# The flow drives the live engine, so it runs inside the write-jail like every other engine test: it may write only to
# its own unique temp root (and .build, and the real Trash, which it never uses). write_jail.py refuses to fall back to
# running unjailed. It sets SQUAREDAWAY_TEST_TEMP_ROOT and TMPDIR for the child.
exec python3 "$PWD/Tests/SquaredAwayCoreSafetyTests/write_jail.py" -- "$PWD/$OUT/smoke/smoke"
