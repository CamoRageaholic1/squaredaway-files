#!/bin/zsh
# Runs the SANDBOXED app for real and exercises it. TEST ONLY: it builds the --sandbox-debug variant (a debug build, so
# the dev driver exists, signed with the same minimal sandbox entitlements as the release sandbox variant).
#
#   scripts/sandbox-test.sh [--no-build]
#
# Launch 1: a temp folder is handed to the app the way the system hands a folder to a sandboxed app (open -a, as a
#           Dock drop does). The app saves an app-scope bookmark, previews and applies a rule set.
# Launch 2: a NEW process with no folder given. The folder must come back from the bookmark with access intact, the
#           undo history must still be there, and undo must restore the tree exactly.
# Launch 3: what the sandbox must refuse: scanning or adding a folder that was never granted.
# Everything uses a temporary tree; nothing real is touched. The app's container is removed afterwards only if this
# run created it. Output: a report on stdout, exit 0 only if every expectation holds.
set -uo pipefail
cd "$(dirname "$0")/.."

BID=dev.camozeroday.squaredawayfiles.sandboxtest      # its own app and container: never the real app (SEC-047)
APP="$PWD/.build/local/SquaredAway Files Sandbox Test.app"   # absolute: open -a needs it
CONTAINER="$HOME/Library/Containers/$BID"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/SquaredAwayFilesSandbox.XXXXXX")
TREE="$WORK/tree"; OUTSIDE="$WORK/outside"
fail=0
ok()  { print -r -- "ok:   $1" }
bad() { print -r -- "FAIL: $1"; fail=1 }
had_container=0; [[ -d "$CONTAINER/Data" ]] && had_container=1   # is there app data already? (the bare container skeleton does not count)

cleanup() {
  pkill -x SquaredAwayFilesSandboxTest 2>/dev/null || true       # only the process this script launches
  [[ "$WORK" == */SquaredAwayFilesSandbox.* ]] && rm -rf "$WORK"
  # The container's own metadata file is protected by macOS (it cannot be removed from a shell), so only the Data
  # folder this run created is removed; a 32 KB system file stays. Never touched if the container already existed.
  if (( !had_container )) && [[ "$CONTAINER" == "$HOME/Library/Containers/dev.camozeroday.squaredawayfiles" ]]; then rm -rf "$CONTAINER/Data"; fi
}
trap cleanup EXIT

[[ "${1:-}" == --no-build ]] || ./scripts/bundle.sh --sandbox-debug >/dev/null || { print "bundle failed"; exit 1 }
[[ -d "$APP" ]] || { print "no bundle"; exit 1 }
codesign --verify --strict "$APP" 2>/dev/null && ok "bundle signature verifies" || bad "signature"
GOT=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o - - | python3 -c 'import json,sys; d=json.load(sys.stdin); print(" ".join(sorted(k for k,v in d.items() if v)))')
[[ "$GOT" == "com.apple.security.app-sandbox com.apple.security.files.bookmarks.app-scope com.apple.security.files.user-selected.read-write" ]] \
  && ok "entitlements are exactly the three allowed" || bad "entitlements: $GOT"

mkdir -p "$TREE/Docs/pdf" "$TREE/sub" "$OUTSIDE"
for f in a.pdf b.PDF notes.txt IMG_1.jpg "Keep Me.md" sub/c.pdf; do print -n "x$f" > "$TREE/$f"; done
print -n "secret" > "$OUTSIDE/private.txt"
listing() { (cd "$1" && find . -mindepth 1 | sort | while read -r p; do print "$p|$(stat -f %z "$p")|$(xattr -p com.apple.metadata:_kMDItemUserTags "$p" 2>/dev/null | wc -c | tr -d ' ')"; done) }
BEFORE=$(listing "$TREE")

launch() {   # launch <label> <demo script> [folder...]
  local label=$1 script=$2; shift 2
  pkill -x SquaredAwayFilesSandboxTest 2>/dev/null || true       # only the process this script launches
  open -n -W -a "$APP" --env "SQUAREDAWAY_DEMO=$script" --env "SQUAREDAWAY_SNAPSHOT_DIR=$WORK" \
       --stdout "$WORK/$label.out" --stderr "$WORK/$label.err" "$@"
}

print -r -- "--- launch 1: folder handed over by the system, preview, apply"
launch l1 "wait 4; where; roots; smokerules; preview; wait 4; apply; wait 5; roots; quit" "$TREE"
cat "$WORK/l1.out" | grep -E "demo: (where|roots)" | cut -c1-220
grep -q "sandboxed=true" "$WORK/l1.out" && ok "the process really is sandboxed (APP_SANDBOX_CONTAINER_ID set)" || bad "not sandboxed"
grep -q "roots n=1" "$WORK/l1.out" && ok "the handed-over folder became a root" || bad "root not added"
AFTER=$(listing "$TREE")
[[ "$AFTER" != "$BEFORE" && -f "$TREE/Docs/pdf/a.pdf" && -f "$TREE/notes-old.txt" ]] && ok "apply changed the tree inside the sandbox" || bad "apply did not change the tree as expected"
[[ -d "$CONTAINER" ]] && ok "the app's data lives in its container" || bad "no container"
SUPPORT="$CONTAINER/Data/Library/Application Support/SquaredAway Files"
[[ -f "$SUPPORT/roots.plist" ]] && ok "roots.plist saved in the container" || bad "roots.plist missing at $SUPPORT"

print -r -- "--- launch 2: new process, no folder given: bookmark must restore, undo history must survive"
launch l2 "wait 4; roots; lsselected; undo; wait 3; confirm; wait 4; quit"
grep -E "demo: (roots|files)" "$WORK/l2.out" | cut -c1-260
grep -q "roots n=1" "$WORK/l2.out" && ok "after relaunch the folder is restored from its bookmark" || bad "folder NOT restored after relaunch"
grep -E "demo: roots" "$WORK/l2.out" | grep -qv "rows=0" && ok "and the tree can be read (access survived)" || bad "tree unreadable after relaunch"
FINAL=$(listing "$TREE")
[[ "$FINAL" == "$BEFORE" ]] && ok "undo after relaunch restored the tree exactly" || bad "tree differs after undo"

print -r -- "--- launch 3: what the sandbox must refuse"
launch l3 "wait 3; scan $OUTSIDE; addroot $OUTSIDE; scan /private/etc; where; quit"
grep -E "demo: (scan|addroot)" "$WORK/l3.out" | cut -c1-200
grep -q "scan $OUTSIDE refused" "$WORK/l3.out" && ok "a never-granted folder cannot be read" || bad "sandbox let the app read a folder nobody granted"
grep -q "addroot $OUTSIDE refused" "$WORK/l3.out" && ok "adding a never-granted folder as a root is refused, not saved" || bad "a root the sandbox never granted was accepted"
[[ "$(cat "$OUTSIDE/private.txt")" == secret ]] && ok "the ungranted folder was not touched" || bad "ungranted file changed"
grep -q "scan /private/etc refused" "$WORK/l3.out" && ok "a system folder is refused" || bad "the sandbox let the app read /private/etc"

print -r -- "--- launch 4 and 5: a Move to Trash step, applied and then undone in the sandboxed app (its Trash is the real one)"
# ONE tiny file with an unmistakable name passes through the user's real Trash. If undo does not bring it back it is
# LEFT in the Trash and named here; this script never deletes anything from the Trash.
TNAME="SquaredAwaySandboxTrashProbe-$(date +%Y-%m-%d).txt"
TTREE="$WORK/trashtree"; mkdir -p "$TTREE"
print -n "probe" > "$TTREE/$TNAME"; print -n "keep" > "$TTREE/keep.txt"
launch l4 "wait 4; trashrules $TNAME; preview; wait 4; apply; wait 5; quit" "$TTREE"
[[ ! -e "$TTREE/$TNAME" && -e "$TTREE/keep.txt" && -e "$HOME/.Trash/$TNAME" ]] \
  && ok "apply moved the probe file to the Trash and left the other file" || bad "Move to Trash did not behave in the sandbox"
launch l5 "wait 4; roots; undo; wait 3; undorows; confirm; wait 4; quit"
grep -E "demo: undo confirmation" "$WORK/l5.out" | cut -c1-200
grep -q "can be put back 1 of 1, blocked 0" "$WORK/l5.out" && ok "the undo preview in the sandbox says the trashed file can be put back" || bad "the undo preview in the sandbox did not clear the Trash step"
if [[ -e "$TTREE/$TNAME" && ! -e "$HOME/.Trash/$TNAME" ]]; then ok "undo brought the file back out of the Trash"
else bad "undo did NOT bring $TNAME back; it is left in ~/.Trash (do not delete it from a script)"; fi

print -r -- "--- what the sandbox logged for the app"
log show --last 10m --predicate 'process == "SquaredAwayFilesSandboxTest" AND eventMessage CONTAINS[c] "deny"' --style compact 2>/dev/null | grep -v "^Timestamp" | sed -E 's/^[0-9-]+ [0-9:.+-]+ +//' | sort | uniq -c | sort -rn | head -12

print -r -- "--- support folder in the container"
ls -la "$SUPPORT" 2>/dev/null | sed 's/^/    /'

(( fail )) && { print "SANDBOX TEST FAILED"; exit 1 }
print "SANDBOX TEST PASSED"
