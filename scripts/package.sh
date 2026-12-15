#!/bin/zsh
# DRAFT, NOT RUN, NOT PART OF THE GATE. Packages SquaredAway Files for distribution outside the App Store, as TWO builds
# (owner, 2026-12-15: both ship): the sandboxed build and the non-sandboxed build. Each one gets the same treatment:
# Developer ID signing, notarization, stapling, its own DMG, and the checks Gatekeeper makes. Read docs/SIGNING.md first.
#
#   scripts/package.sh --identity "<Developer ID Application: Name (TEAMID)>" --profile <notarytool-keychain-profile> \
#                      --commit <sha> --owner-signoff [--variant both|sandboxed|unsandboxed] [--out DIR] [--no-build] [--dry-run]
#
#   --identity   the exact name of the Developer ID Application certificate in the login keychain (never the
#                "Apple Development" one: that cannot be notarized). Nothing is stored in this repo.
#   --profile    the name given to `xcrun notarytool store-credentials` (the owner created it; the credentials live in
#                the keychain, not in this script and not in any file of the repo).
#   --commit     required: the commit named in the owner's sign-off. The script refuses unless HEAD is that commit, so a
#                later commit can never be the one that is notarized by mistake. Check it out first.
#   --owner-signoff   required. It says the owner has signed off on distributing this commit (docs/OWNER_DECISIONS.md).
#                Without it the script refuses before it signs, uploads or writes anything.
#   --variant    which build to package: both (default), sandboxed or unsandboxed.
#   --out        where the signed apps, the DMGs and the logs go (default .build/package, ignored by git). Each build
#                gets its own folder inside it: sandboxed/ and unsandboxed/.
#   --no-build   use the release bundle already at .build/local/"SquaredAway Files.app" instead of building one. Only
#                with a single --variant, and the bundle's entitlements must match that variant.
#   --dry-run    print every command and run none of them (no keychain, no network, no files written).
#
# Per build: release bundle -> copy under its distinct name -> sign (hardened runtime, secure timestamp, that build's
# entitlements) -> verify the signature -> zip -> notarize and wait -> staple the app -> DMG with an Applications link
# -> sign the DMG -> notarize -> staple the DMG -> spctl and stapler checks on both, and on the app inside the mounted DMG.
# The sandboxed build is packaged first, then the non-sandboxed one; a failure in either stops the script.
# Nothing here deletes a user file: it writes only inside --out (never overwriting) and removes only an empty temporary
# mount point it made. The one exception is the build step: scripts/bundle.sh replaces .build/local/"SquaredAway Files.app",
# once per build (both builds come out of bundle.sh at that same path, which is why each is copied out before the next).
# --dry-run and a real run print the identity and profile names (the identity holds the Team ID): do not paste that
# output into the board or Notion.
# Not called by scripts/build.sh, scripts/bundle.sh or scripts/check.sh, and it must stay that way.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="SquaredAway Files"                 # product name, as bundle.sh writes it (CFBundleName, AppInfo.name)
EXEC=SquaredAwayFiles
BUNDLE_ID=dev.camozeroday.squaredawayfiles
SRC_APP=".build/local/$NAME.app"         # where scripts/bundle.sh leaves either release build
SANDBOX_ENT=Resources/SquaredAwayFiles-sandbox.entitlements
VERSION=${SQUAREDAWAY_VERSION:-0.1.0}    # the same default and variable as scripts/bundle.sh; used in the DMG names

# The two builds. Their DISTINCT NAMES live here and nowhere else. The .app folder name is what Finder and /Applications
# show; renaming that folder does not touch the signature (it seals the contents, not the folder's own name). The
# bundle id, the menu bar name and the window titles stay the same in both builds (they come from Info.plist and
# AppInfo, which this script does not change).
typeset -A APPNAME DMGNAME ENT_FILE WANT_ENT BUNDLE_FLAGS
APPNAME[sandboxed]="$NAME"
DMGNAME[sandboxed]="$NAME $VERSION"
ENT_FILE[sandboxed]=$SANDBOX_ENT
WANT_ENT[sandboxed]="com.apple.security.app-sandbox com.apple.security.files.bookmarks.app-scope com.apple.security.files.user-selected.read-write"
BUNDLE_FLAGS[sandboxed]="--sandbox"
APPNAME[unsandboxed]="$NAME (Not Sandboxed)"
DMGNAME[unsandboxed]="$NAME $VERSION (Not Sandboxed)"
ENT_FILE[unsandboxed]=""                 # no entitlements file at all: the hardened runtime and nothing else
WANT_ENT[unsandboxed]=""                 # exactly no entitlements
BUNDLE_FLAGS[unsandboxed]=""

IDENTITY=""; PROFILE=""; COMMIT_WANT=""; OUT=".build/package"; SIGNOFF=0; BUILD=1; DRY=0; VARIANT=both
usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 }
while (( $# )); do
  case $1 in
    --identity) (( $# >= 2 )) || usage; IDENTITY=$2; shift ;;
    --profile)  (( $# >= 2 )) || usage; PROFILE=$2; shift ;;
    --out)      (( $# >= 2 )) || usage; OUT=$2; shift ;;
    --commit)   (( $# >= 2 )) || usage; COMMIT_WANT=$2; shift ;;
    --variant)  (( $# >= 2 )) || usage; VARIANT=$2; shift ;;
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
case $VARIANT in
  both)        VARIANTS=(sandboxed unsandboxed) ;;
  sandboxed)   VARIANTS=(sandboxed) ;;
  unsandboxed) VARIANTS=(unsandboxed) ;;
  *) echo "--variant must be both, sandboxed or unsandboxed (got: $VARIANT)" >&2; usage ;;
esac
(( SIGNOFF )) || die "refusing: pass --owner-signoff once the owner has signed off on distributing this commit"
[[ "$IDENTITY" == "Developer ID Application:"* ]] || die "the identity must be a 'Developer ID Application: ...' certificate (got: $IDENTITY)"
[[ "$OUT" != "" && "$OUT" != "/" && "$OUT" != "." ]] || die "unsafe --out: $OUT"
[[ "$VERSION" =~ '^[0-9]+(\.[0-9]+){0,2}$' ]] || die "SQUAREDAWAY_VERSION must look like 1.2.3 (got: $VERSION)"
(( BUILD || ${#VARIANTS} == 1 )) || die "--no-build packages the one bundle already built: name its build with --variant sandboxed or --variant unsandboxed"
[[ -f "$SANDBOX_ENT" ]] || die "missing $SANDBOX_ENT"

if (( ! DRY )); then
  command -v xcrun >/dev/null || die "xcrun not found (Command Line Tools are needed)"
  xcrun --find notarytool >/dev/null 2>&1 || die "notarytool not found"
  xcrun --find stapler >/dev/null 2>&1 || die "stapler not found"
  # The certificate and its private key must both be in the keychain. -v lists only valid, usable identities.
  security find-identity -v -p codesigning | grep -qF -- "\"$IDENTITY\"" \
    || die "no valid code-signing identity named '$IDENTITY' in the keychain (see docs/SIGNING.md, step 1)"
  # The tree must BE the signed-off commit, and clean, so the notarized builds are named by that commit.
  HEAD_FULL=$(git rev-parse HEAD 2>/dev/null) || die "not a git checkout"
  [[ "$HEAD_FULL" == "$COMMIT_WANT"* ]] || die "HEAD is ${HEAD_FULL[1,12]}, not the signed-off commit $COMMIT_WANT: check that commit out first"
  [[ -z "$(git status --porcelain -- Sources Resources scripts Package.swift 2>/dev/null)" ]] \
    || die "uncommitted changes in Sources, Resources, scripts or Package.swift: package a committed tree"
  # The profile must work. This is the one preflight that talks to Apple (a read-only history request).
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
    || die "notarytool cannot use the keychain profile '$PROFILE' (see docs/SIGNING.md, step 2)"
  # Nothing is overwritten: every build's folder must be new, checked for all of them before anything is built.
  for v in $VARIANTS; do
    if [[ -e "$OUT/$v" ]]; then die "$OUT/$v already exists: choose a new --out (this script never deletes)"; fi
  done
fi

COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)

# entitlements_of <app>: the names of the entitlements that are true, sorted, space separated; empty when there are none.
entitlements_of() {
  local xml
  xml=$(codesign -d --entitlements - --xml "$1" 2>/dev/null || true)
  [[ -n "$xml" ]] || { print -r -- ""; return 0 }
  print -r -- "$xml" | plutil -convert json -o - - | python3 -c \
    'import json,sys; d=json.load(sys.stdin); print(" ".join(sorted(k for k,v in d.items() if v)))'
}

# verify_signature <path> <variant>: exits the script when anything is off.
verify_signature() {
  local p=$1 v=$2 info got
  codesign --verify --strict --verbose=2 "$p" || die "signature does not verify: $p"
  info=$(codesign -dvv "$p" 2>&1)
  [[ "$info" == *"flags="*"runtime"* ]] || die "hardened runtime flag missing: $p"
  [[ "$info" == *"Authority=Developer ID Application:"* ]] || die "not signed by a Developer ID Application certificate: $p"
  [[ "$info" == *"Timestamp="* ]] || die "no secure timestamp: $p"
  [[ "$info" != *"TeamIdentifier=not set"* ]] || die "no team identifier: $p"
  got=$(entitlements_of "$p")
  [[ "$got" == "${WANT_ENT[$v]}" ]] || die "unexpected entitlements on the $v build ($p): '${got}', wanted '${WANT_ENT[$v]}'"
}

# notarize <file> <label> <logdir>: upload, wait for the verdict, keep the log, stop unless "Accepted".
notarize() {
  local file=$1 label=$2 logs=$3 json id status
  say "$label: submitting to the notary service (waits for the verdict; usually a few minutes)"
  if (( DRY )); then
    run xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait --output-format json
    return 0
  fi
  json="$logs/notarytool-$label.json"
  print -r -- "    \$ xcrun notarytool submit ${(q-)file} --keychain-profile ${(q-)PROFILE} --wait --output-format json"
  xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait --output-format json > "$json" \
    || { cat "$json" >&2; die "notarytool submit failed for $label"; }
  id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$json")
  status=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$json")
  if [[ "$status" != "Accepted" ]]; then
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" "$logs/notary-log-$label.json" 2>/dev/null || true
    die "notarization of $label ended '$status' (submission $id); the notary's log is in $logs"
  fi
  say "$label: Accepted (submission $id)"
}

COMPILED=0
typeset -A RESULT   # variant -> "DMG path  sha256", printed at the end

# package_variant <variant>: steps 1 to 9 for one build. Identical for both builds except the names and entitlements.
package_variant() {
  local v=$1
  local dir="$OUT/$v" app_name="${APPNAME[$v]}" dmg_name="${DMGNAME[$v]}" ent="${ENT_FILE[$v]}"
  local app="$dir/${APPNAME[$v]}.app" zip="$dir/$v-notarize.zip" stage="$dir/dmg-stage" dmg="$dir/${DMGNAME[$v]}.dmg" logs="$dir/logs"
  local -a sign_ent bundle_flags
  if [[ -n "$ent" ]]; then sign_ent=(--entitlements "$ent"); fi
  bundle_flags=(${=BUNDLE_FLAGS[$v]})

  say "[$v] packaging '$app_name' at commit $COMMIT"

  if (( BUILD )); then
    # The executable is the same release binary for both builds (they differ only in how they are signed), so it is
    # compiled once, for the first build; the second build only re-bundles it.
    say "[$v] 1/9 release bundle (scripts/bundle.sh signs it ad hoc; it is re-signed below)"
    if (( ! COMPILED )); then run ./scripts/bundle.sh --build $bundle_flags; COMPILED=1
    else run ./scripts/bundle.sh $bundle_flags; fi
  fi
  if (( ! DRY )); then
    [[ -d "$SRC_APP" ]] || die "no bundle at $SRC_APP"
    # This must be the RELEASE bundle: the debug driver and the test variant must never be shipped.
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$SRC_APP/Contents/Info.plist")" == "$BUNDLE_ID" ]] \
      || die "the bundle id is not $BUNDLE_ID (is this the sandbox test variant?)"
    if strings -a "$SRC_APP/Contents/MacOS/$EXEC" | grep -qE 'SQUAREDAWAY_DEMO|SQUAREDAWAY_MOCK'; then
      die "the executable contains the dev driver (a debug build): build the release bundle"
    fi
    # The bundle must be the build we are about to package (matters most with --no-build): bundle.sh's ad hoc signature
    # carries the sandbox entitlements only for --sandbox.
    [[ "$(entitlements_of "$SRC_APP")" == "${WANT_ENT[$v]}" ]] \
      || die "the bundle at $SRC_APP is not the $v build (its entitlements: '$(entitlements_of "$SRC_APP")')"
  fi

  say "[$v] 2/9 copy to $dir as '$app_name.app' and sign with the Developer ID identity (hardened runtime, secure timestamp, ${ent:-no entitlements})"
  if (( ! DRY )); then
    if [[ -e "$dir" ]]; then die "$dir already exists: choose a new --out (this script never deletes)"; fi
    mkdir -p "$dir" "$logs"
  fi
  run ditto "$SRC_APP" "$app"
  # No --deep: this app has no nested code. --timestamp is required for notarization. --options runtime is the hardened
  # runtime. The sandboxed build gets exactly the three entitlements of SR-H2; the other gets none. get-task-allow never.
  run codesign --force --timestamp --options runtime $sign_ent --sign "$IDENTITY" "$app"

  say "[$v] 3/9 verify the signature, the hardened runtime, the entitlements and the signer"
  if (( DRY )); then print -r -- "    (checks: codesign --verify --strict, flags runtime, Authority Developer ID Application, Timestamp, TeamIdentifier, entitlements exactly: '${WANT_ENT[$v]:-none}')"
  else verify_signature "$app" "$v"; fi

  say "[$v] 4/9 notarize the app (a zip of the signed app is what is uploaded)"
  run ditto -c -k --keepParent "$app" "$zip"
  notarize "$zip" "$v-app" "$logs"

  say "[$v] 5/9 staple the ticket to the app"
  run xcrun stapler staple "$app"
  run xcrun stapler validate "$app"

  say "[$v] 6/9 build the DMG '$dmg_name.dmg': the app and a link to /Applications"
  run mkdir -p "$stage"
  run ditto "$app" "$stage/$app_name.app"
  run ln -s /Applications "$stage/Applications"
  run hdiutil create -volname "$dmg_name" -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"   # no -ov: an existing image is an error, never overwritten

  say "[$v] 7/9 sign the DMG"
  run codesign --force --timestamp --sign "$IDENTITY" "$dmg"
  if (( DRY )); then print -r -- "    (check: codesign --verify --strict, Authority Developer ID Application)"
  else
    codesign --verify --strict --verbose=2 "$dmg" || die "the DMG signature does not verify: $dmg"
    [[ "$(codesign -dvv "$dmg" 2>&1)" == *"Authority=Developer ID Application:"* ]] || die "the DMG is not signed by a Developer ID Application certificate: $dmg"
  fi

  say "[$v] 8/9 notarize and staple the DMG"
  notarize "$dmg" "$v-dmg" "$logs"
  run xcrun stapler staple "$dmg"
  run xcrun stapler validate "$dmg"

  say "[$v] 9/9 the checks Gatekeeper makes"
  # spctl: the app must be 'accepted' with source 'Notarized Developer ID'; the DMG likewise with the open context.
  run spctl --assess --type execute --verbose=4 "$app"
  run spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg"
  run xcrun stapler validate "$app"
  run xcrun stapler validate "$dmg"
  if (( ! DRY )); then
    # The app as a user gets it: open the DMG read-only and assess the copy inside. Detached again afterwards.
    local mnt rc=0
    mnt=$(mktemp -d "${TMPDIR:-/tmp}/SquaredAwayFilesPackage.XXXXXX")
    hdiutil attach -readonly -nobrowse -mountpoint "$mnt" "$dmg" >/dev/null || die "could not open the DMG: $dmg"
    spctl --assess --type execute --verbose=4 "$mnt/$app_name.app" || rc=$?
    codesign --verify --strict "$mnt/$app_name.app" || rc=$?
    [[ "$(entitlements_of "$mnt/$app_name.app")" == "${WANT_ENT[$v]}" ]] || rc=1
    if hdiutil detach "$mnt" >/dev/null; then rmdir "$mnt" 2>/dev/null || true
    else rc=1; print -r -- "    the image is still mounted at $mnt: eject it with: hdiutil detach ${(q-)mnt}" >&2; fi
    (( rc == 0 )) || die "the app inside the $v DMG failed its check"
    RESULT[$v]="$dmg  sha256 $(shasum -a 256 "$dmg" | awk '{print $1}')"
    say "[$v] DONE: $dmg"
  fi
}

for v in $VARIANTS; do package_variant "$v"; done

if (( ! DRY )); then
  say "ALL DONE at commit $COMMIT"
  for v in $VARIANTS; do print -r -- "    $v: ${RESULT[$v]}"; done
  print -r -- "    Gatekeeper's own verdict on a fresh download is checked by opening each DMG on another Mac (docs/SIGNING.md, last step)."
else
  say "DRY RUN: nothing was run, signed, uploaded or written"
fi
