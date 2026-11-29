# Threat model (SquaredAway, internal name Arbor)

Owner: Mythos. Short by design; requirements live in `docs/SECURITY_REQUIREMENTS.md`, findings in
`docs/SECURITY_REVIEW.md`. Updated 2026-11-28 (evening: the journal forger, the engine's own name, disks that
cannot keep the engine's promises, a volume that lies; requirements in section I).

## What we protect
1. **The user's files**: names, bytes, folder structure, Finder tags and other extended attributes, dates.
   Losing, overwriting, or moving one somewhere the user did not preview is the worst outcome.
2. **The operation log** (`<support>/…sqlite`): the only way back. If it is wrong, undo is wrong.
3. **Root grants** (security-scoped bookmarks in the support directory): they define what the app may touch.
4. **Rule sets** (JSON in the support directory): they decide what happens on the next apply.
5. **Privacy of the tree**: file paths reveal a lot. They stay on the machine, readable only by the user.

## Trust boundaries
| Boundary | Trusted side | Untrusted side |
|---|---|---|
| File system → engine | engine code | every name, link, hard link, package, xattr, tag, size, date and file type in a scanned tree |
| Import → rule store | validated `RuleSet` | the bytes of an imported JSON file (often downloaded) |
| Plan → apply | the engine's own registry of issued plans | anything the caller passes in `Plan` (roots, issues, snapshots); the disk, which changes between preview and apply |
| Support directory → engine | nothing (re-validated on open) | log, bookmarks and rule set files, which another process of the same user can edit |
| Other apps → app | the app's own drags | pasteboard and drop payloads, Apple events, launch arguments, environment |
| App → engine | the engine | the app UI (a bug there must not bypass engine checks) |

## Attackers worth caring about
- **Hostile tree** (downloaded archive, shared or external drive, cloned repo, disk image). Can choose any name APFS
  accepts (255 bytes, `:`, newlines, RTL overrides, NFC/NFD twins, names whose stem is `..`), symlinks (to `/System`,
  to `~/Library`, loops, dangling), hard links to the user's files elsewhere, fake packages, FIFOs, 16 PiB sparse
  files, 10,000-deep folders, huge tag lists and xattrs, fake iCloud stubs. Goal: make an apply escape the root,
  tag or trash something outside it, crash or hang the app, or make undo lose data.
- **Hostile rule set** the user imports. Can contain traversal templates, absolute and protected destinations,
  catastrophic regexes and globs, extreme numbers, empty condition lists, huge or deeply nested JSON, an ID that
  collides with the user's own set, names meant to become file paths. Goal: same as above, or quietly replace a
  trusted rule set with a destructive one.
- **Local racer** (another process of the same user, a sync client, a browser finishing a download). Changes the disk
  between preview and apply, or between a check and the syscall: creates the destination, swaps the source, swaps a
  parent folder or the root for a symlink. Goal: make Arbor overwrite, or act on something never previewed.
- **Support-directory tamperer**: edits or corrupts the log, bookmarks, rule sets; locks the database; leaves a log
  from a "future" version. Goal: unlogged changes, lost undo history, crashes, wider grants.
  Added 2026-11-28, after four findings of this kind (SEC-048, SEC-052, SEC-053, SEC-055): the sharpest form is a
  **journal forger**, who writes true volume and inode numbers of the user's own items into the log so that undo,
  recovery at launch, or the recovery sheet acts on them. The engine must treat every journal field as a claim to
  be proved against the disk and the folders added right now (SR-I5, SR-I6). What a forger can still reach is
  stated exactly in SR-I5 and held by a test: an engine-named leftover folder, in place, empty or with one regular
  file, goes to the Trash.
- **The engine's own name** (added 2026-11-28): the fault found most often in this project was not an outside
  attacker's trick but the engine proving something about an item and then acting on its name, or trusting an
  identity read back by name after its own act. A racer needs only that one gap. Hence one place that changes
  user files and proves place, identity and containment itself each time (SR-I1 to SR-I4).
- **A disk that cannot keep the engine's promises** (added 2026-11-28): exFAT and FAT change a new file's number
  once bytes are written and cannot rename without replacing; network shares answer the same way. Identity and
  never-replace are what every proof rests on, so such a volume is refused whole in v1, by asking the volume what
  it can do and refusing on no answer (SR-I8). A pipe, device or placeholder in the tree must never be opened,
  not even to ask about its volume: an open releases a writer waiting on a pipe (seen in a test), and for a
  placeholder the only thing between an open and a download is the process policy of SR-A1 (SR-I7, SR-I9).
  And a volume NUMBER is an identity only while the disk stays mounted: after an unplug and a plug-in the same disk
  can come back under another number, and another disk can come up under the old one. The first half is AS-051
  (found by the data-integrity lead by test, 18:03, after the tag: undo then leaves the copy on the disk and reports
  a clean undo). The second half, a different disk matching a journaled volume number and inode, is reasoning of
  mine and untested. A journal that named the volume by its UUID would answer both.
  (Later the same evening: the second half is proved, SEC-057 and the audit's AS-052. And a residual to name even
  with the UUID, from the first reader at 19:00: a block-level clone of a disk, or a copied disk image, has the same
  UUID and the same inodes, so UUID plus inode survives an unplug but does not tell clones apart.)
- **Crash and power loss** (not an attacker, the same effect): SIGKILL, panic, power cut, full disk, volume unmount,
  read-only volume, permission denied mid-run. Goal of the design: every file in exactly one known place, and undo works.
- **Foreign app** sending a drag, pasteboard data, Apple events or launch arguments.

## Out of scope, and why
- **Malware already running as the user.** It can move or delete the files directly; Arbor cannot defend files from
  their own owner's processes. Arbor only promises not to be the tool that does it (no escalation, no confused deputy).
  The sandboxed build narrows this further.
- **Root / kernel compromise, physical access, a malicious macOS update.** Below our layer.
- **Supply chain of Apple's SDK and toolchain.** Zero third-party dependencies removes package-registry risk; it does not
  remove trust in Apple's frameworks and the Command Line Tools.
- **Network attackers.** There is no network code (tripwire tests enforce it), so nothing to attack. Bookmark
  resolution must not auto-mount network volumes (SR-F2).
- **Quick Look and icon decoders for hostile files.** These run in Apple's sandboxed extensions, as in Finder. Arbor
  limits exposure (no placeholders, no links previewed) but does not harden Apple's parsers.
- **Other local users.** Covered only by file modes (support dir 0700, files 0600) and the user's home permissions.
- **A volume that lies** (added 2026-11-28). A file system that answers "yes" to both capability questions and then
  changes identities or replaces on rename (a hostile user-space file system or server) defeats the proofs on that
  volume. Not defended and not tested. The damage stays on what is moved to or from that volume: an original moved
  to it goes to its own volume's Trash only after the copy read back equal, so a lying disk can lose the copy but
  not the original until the Trash is emptied.
- **Content-level duplicates and hashing** (milestone 5) and **folder watching** (milestone 4): not built yet; they
  add new surface (reading file contents, unattended applies) and need their own review before they land.
