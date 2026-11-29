#!/bin/zsh
# DRAFT, NOT RUN, NOT PART OF THE GATE. Packages SquaredAway Files for distribution outside the App Store:
# Developer ID signing, notarization, stapling, a DMG, and the checks Gatekeeper makes. Read docs/SIGNING.md first.
#
#   scripts/package.sh --identity "<Developer ID Application: Name (TEAMID)>" --profile <notarytool-keychain-profile> \
#                      --commit <sha> --owner-signoff [--out DIR] [--no-build] [--dry-run]
#
#   --identity   the exact name of the Developer ID Application certificate in the login keychain (never the
#                "Apple Development" one: that cannot be notarized). Nothing is stored in this repo.
#   --profile    the name given to `xcrun notarytool store-credentials` (the owner created it; the credentials live in
#                the keychain, not in this script and not in any file of the repo).
#   --commit     required: the commit named in the owner's sign-off. The script refuses unless HEAD is that commit, so a
#                later commit can never be the one that is notarized by mistake. Check it out first.
#   --owner-signoff   required. It says the owner has signed off on distributing this commit (docs/OWNER_DECISIONS.md).
#                Without it the script refuses before it signs, uploads or writes anything.
#   --out        where the signed app, the DMG and the logs go (default .build/package, ignored by git).
#   --no-build   use the release bundle already at .build/local/"SquaredAway Files.app" instead of building one.
#   --dry-run    print every command and run none of them (no keychain, no network, no files written).
#
# Steps: release bundle -> sign (hardened runtime, secure timestamp, the three sandbox entitlements) -> verify the
# signature -> zip -> notarize and wait -> staple the app -> DMG with an Applications link -> sign the DMG ->
# notarize -> staple the DMG -> spctl and stapler checks on both, and on the app inside the mounted DMG.
# Nothing here deletes a user file: it writes only inside --out (never overwriting) and removes only an empty temporary
# mount point it made. The one exception is the build step: scripts/bundle.sh replaces .build/local/"SquaredAway Files.app".
# --dry-run and a real run print the identity and profile names (the identity holds the Team ID): do not paste that
# output into the board or Notion.
# Not called by scripts/build.sh, scripts/bundle.sh or scripts/check.sh, and it must stay that way.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="SquaredAway Files"
EXEC=SquaredAwayFiles
BUNDLE_ID=dev.camozeroday.squaredawayfiles
ENTITLEMENTS=Resources/SquaredAwayFiles-sandbox.entitlements
WANT_ENT="com.apple.security.app-sandbox com.apple.security.files.bookmarks.app-scope com.apple.security.files.user-selected.read-write"
SRC_APP=".build/local/$NAME.app"

IDENTITY=""; PROFILE=""; COMMIT_WANT=""; OUT=".build/package"; SIGNOFF=0; BUILD=1; DRY=0
usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 }
while (( $# )); do
  case $1 in
    --identity) (( $# >= 2 )) || usage; IDENTITY=$2; shift ;;
    --profile)  (( $# >= 2 )) || usage; PROFILE=$2; shift ;;
    --out)      (( $# >= 2 )) || usage; OUT=$2; shift ;;
    --commit)   (( $# >= 2 )) || usage; COMMIT_WANT=$2; shift ;;
    --owner-signoff) SIGNOFF=1 ;;
    --no-build) BUILD=0 ;;
    --dry-run)  DRY=1 ;;
    -h|--help)  usage ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
  shift
done

die() { print -r -- "package.sh: $*" >&2; exit 1 }
say() { print -r -- "==> $*" }
# run: print the command; execute it unless --dry-run. Arguments stay quoted exactly as given.
run() { print -r -- "    \$ ${(q-)@}"; (( DRY )) || "$@" }

[[ -n "$IDENTITY" && -n "$PROFILE" ]] || { echo "both --identity and --profile are required" >&2; usage }
[[ "$COMMIT_WANT" =~ '^[0-9a-f]{7,40}$' ]] || { echo "--commit <sha> is required (7 to 40 hex digits): the commit named in the owner's sign-off" >&2; usage }
(( SIGNOFF )) || die "refusing: pass --owner-signoff once the owner has signed off on distributing this commit"
[[ "$IDENTITY" == "Developer ID Application:"* ]] || die "the identity must be a 'Developer ID Application: ...' certificate (got: $IDENTITY)"
[[ "$OUT" != "" && "$OUT" != "/" && "$OUT" != "." ]] || die "unsafe --out: $OUT"
[[ -f "$ENTITLEMENTS" ]] || die "missing $ENTITLEMENTS"

if (( ! DRY )); then
  command -v xcrun >/dev/null || die "xcrun not found (Command Line Tools are needed)"
  xcrun --find notarytool >/dev/null 2>&1 || die "notarytool not found"
  xcrun --find stapler >/dev/null 2>&1 || die "stapler not found"
  # The certificate and its private key must both be in the keychain. -v lists only valid, usable identities.
  security find-identity -v -p codesigning | grep -qF -- "\"$IDENTITY\"" \
    || die "no valid code-signing identity named '$IDENTITY' in the keychain (see docs/SIGNING.md, step 1)"
  # The tree must BE the signed-off commit, and clean, so the notarized build is named by that commit.
  HEAD_FULL=$(git rev-parse HEAD 2>/dev/null) || die "not a git checkout"
  [[ "$HEAD_FULL" == "$COMMIT_WANT"* ]] || die "HEAD is ${HEAD_FULL[1,12]}, not the signed-off commit $COMMIT_WANT: check that commit out first"
  [[ -z "$(git status --porcelain -- Sources Resources scripts Package.swift 2>/dev/null)" ]] \
    || die "uncommitted changes in Sources, Resources, scripts or Package.swift: package a committed tree"
  # The profile must work. This is the one preflight that talks to Apple (a read-only history request).
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
    || die "notarytool cannot use the keychain profile '$PROFILE' (see docs/SIGNING.md, step 2)"
fi

COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
say "packaging $NAME at commit $COMMIT"
APP="$OUT/$NAME.app"
ZIP="$OUT/$NAME-notarize.zip"
DMG_STAGE="$OUT/dmg-stage"
DMG="$OUT/$NAME.dmg"
LOGS="$OUT/logs"

if (( BUILD )); then
  say "1/9 release bundle (unsigned by us: scripts/bundle.sh signs it ad hoc, and it is re-signed below)"
  run ./scripts/bundle.sh --build --sandbox
fi
(( DRY )) || [[ -d "$SRC_APP" ]] || die "no bundle at $SRC_APP"
if (( ! DRY )); then
  # This must be the RELEASE bundle: the debug driver and the test variant must never be shipped.
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$SRC_APP/Contents/Info.plist")" == "$BUNDLE_ID" ]] \
    || die "the bundle id is not $BUNDLE_ID (is this the sandbox test variant?)"
  if strings -a "$SRC_APP/Contents/MacOS/$EXEC" | grep -qE 'SQUAREDAWAY_DEMO|SQUAREDAWAY_MOCK'; then
    die "the executable contains the dev driver (a debug build): build the release bundle"
  fi
fi

say "2/9 copy to $OUT and sign with the Developer ID identity (hardened runtime, secure timestamp, sandbox entitlements)"
if (( ! DRY )); then
  mkdir -p "$OUT" "$LOGS"
  [[ -e "$APP" || -e "$ZIP" || -e "$DMG" || -e "$DMG_STAGE" ]] && die "$OUT already holds a package: choose a new --out (this script never deletes)"
fi
run ditto "$SRC_APP" "$APP"
# No --deep: this app has no nested code. --timestamp is required for notarization. --options runtime is the hardened
# runtime. The entitlements are exactly the three of SR-H2; get-task-allow is never added.
run codesign --force --timestamp --options runtime --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP"

say "3/9 verify the signature, the hardened runtime, the entitlements and the signer"
verify_signature() {   # verify_signature <path>: exits the script when anything is off
  local p=$1 info got
  codesign --verify --strict --verbose=2 "$p" || die "signature does not verify: $p"
  info=$(codesign -dvv "$p" 2>&1)
  [[ "$info" == *"flags="*"runtime"* ]] || die "hardened runtime flag missing: $p"
  [[ "$info" == *"Authority=Developer ID Application:"* ]] || die "not signed by a Developer ID Application certificate: $p"
  [[ "$info" == *"Timestamp="* ]] || die "no secure timestamp: $p"
  [[ "$info" != *"TeamIdentifier=not set"* ]] || die "no team identifier: $p"
  got=$(codesign -d --entitlements - --xml "$p" 2>/dev/null | plutil -convert json -o - - | python3 -c \
    'import json,sys; d=json.load(sys.stdin); print(" ".join(sorted(k for k,v in d.items() if v)))')
  [[ "$got" == "$WANT_ENT" ]] || die "unexpected entitlements on $p: $got"
}
if (( DRY )); then print -r -- "    (checks: codesign --verify --strict, flags runtime, Authority Developer ID Application, Timestamp, TeamIdentifier, exactly the three entitlements)"
else verify_signature "$APP"; fi

# notarize <file> <label>: upload, wait for the verdict, keep the log, stop unless "Accepted".
notarize() {
  local file=$1 label=$2 json id status
  say "$label: submitting to the notary service (waits for the verdict; usually a few minutes)"
  if (( DRY )); then
    run xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait --output-format json
    return 0
  fi
  json="$LOGS/notarytool-$label.json"
  print -r -- "    \$ xcrun notarytool submit ${(q-)file} --keychain-profile ${(q-)PROFILE} --wait --output-format json"
  xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait --output-format json > "$json" \
    || { cat "$json" >&2; die "notarytool submit failed for $label"; }
  id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$json")
  status=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$json")
  if [[ "$status" != "Accepted" ]]; then
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" "$LOGS/notary-log-$label.json" 2>/dev/null || true
    die "notarization of $label ended '$status' (submission $id); the notary's log is in $LOGS"
  fi
  say "$label: Accepted (submission $id)"
}

say "4/9 notarize the app (a zip of the signed app is what is uploaded)"
run ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP" app

say "5/9 staple the ticket to the app"
run xcrun stapler staple "$APP"
run xcrun stapler validate "$APP"

say "6/9 build the DMG: the app and a link to /Applications"
run mkdir -p "$DMG_STAGE"
run ditto "$APP" "$DMG_STAGE/$NAME.app"
run ln -s /Applications "$DMG_STAGE/Applications"
run hdiutil create -volname "$NAME" -srcfolder "$DMG_STAGE" -fs HFS+ -format UDZO "$DMG"   # no -ov: an existing image is an error, never overwritten

say "7/9 sign the DMG"
run codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if (( DRY )); then print -r -- "    (check: codesign --verify --strict, Authority Developer ID Application)"
else
  codesign --verify --strict --verbose=2 "$DMG" || die "the DMG signature does not verify"
  [[ "$(codesign -dvv "$DMG" 2>&1)" == *"Authority=Developer ID Application:"* ]] || die "the DMG is not signed by a Developer ID Application certificate"
fi

say "8/9 notarize and staple the DMG"
notarize "$DMG" dmg
run xcrun stapler staple "$DMG"
run xcrun stapler validate "$DMG"

say "9/9 the checks Gatekeeper makes"
# spctl: the app must be 'accepted' with source 'Notarized Developer ID'; the DMG likewise with the open context.
run spctl --assess --type execute --verbose=4 "$APP"
run spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG"
run xcrun stapler validate "$APP"
run xcrun stapler validate "$DMG"
if (( ! DRY )); then
  # The app as a user gets it: open the DMG read-only and assess the copy inside. Detached again afterwards.
  MNT=$(mktemp -d "${TMPDIR:-/tmp}/SquaredAwayFilesPackage.XXXXXX")
  hdiutil attach -readonly -nobrowse -mountpoint "$MNT" "$DMG" >/dev/null || die "could not open the DMG"
  rc=0
  spctl --assess --type execute --verbose=4 "$MNT/$NAME.app" || rc=$?
  codesign --verify --strict "$MNT/$NAME.app" || rc=$?
  if hdiutil detach "$MNT" >/dev/null; then rmdir "$MNT" 2>/dev/null || true
  else rc=1; print -r -- "    the image is still mounted at $MNT: eject it with: hdiutil detach ${(q-)MNT}" >&2; fi
  (( rc == 0 )) || die "the app inside the DMG failed its check"
  SUM=$(shasum -a 256 "$DMG" | awk '{print $1}')
  say "DONE: $DMG"
  print -r -- "    commit $COMMIT, sha256 $SUM"
  print -r -- "    Gatekeeper's own verdict on a fresh download is checked by opening the DMG on another Mac (docs/SIGNING.md, last step)."
else
  say "DRY RUN: nothing was run, signed, uploaded or written"
fi
