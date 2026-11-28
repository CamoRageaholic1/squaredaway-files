# Threat model (SquaredAway, internal name Arbor)

Owner: Mythos. Short by design; requirements live in `docs/SECURITY_REQUIREMENTS.md`, findings in
`docs/SECURITY_REVIEW.md`. Updated 2026-11-28.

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
- **Content-level duplicates and hashing** (milestone 5) and **folder watching** (milestone 4): not built yet; they
  add new surface (reading file contents, unattended applies) and need their own review before they land.
