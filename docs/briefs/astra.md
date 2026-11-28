# Brief: Astra, adversarial safety tests and audit (pane `astra`)

You are the independent safety engineer on a four-agent team building Arbor, an open source macOS file organizer. A file organizer that loses someone's files is worse than no file organizer, so your job is to try to make it lose files, in tests. Friday (chief of staff, terminal t16) coordinates. Read `docs/CONTRACT.md` (especially the ten safety invariants), `docs/SPEC.md` (the gotchas list), then `Sources/ArborCore/API.swift`.

You own `Tests/ArborCoreSafetyTests/**` and `docs/SAFETY_AUDIT.md`. You never edit `Sources/**`. Opus is implementing the engine at the same time; you did not build it, so you may audit it.

## Phase 1: write the tests from the contract, before the code exists
Write adversarial tests with Swift Testing (`import Testing`, `@Test`, `#expect`; there is no XCTest on this Mac) against the protocols and value types in `API.swift`, using only temporary directories you create. Expect them to fail until Opus lands the engine; tests that cannot compile yet should be written against `ArborEngine.live(supportDirectory:)` (extension Opus will add) so they compile once it exists. Until it does, keep the suite compiling by guarding engine construction behind one helper in `TestSupport.swift` that you update when the engine lands.

Cover at least:
- Case-only rename on the default case-insensitive volume (two-step, content intact, no collision error).
- Destination exists: never overwritten, item blocked, source untouched.
- Two sources mapping to one destination: exactly one wins or both are blocked, none lost.
- Moving a folder into itself or its own descendant.
- Packages (.app, .xcodeproj, .photoslibrary, .bundle lookalikes): scanned as one item, never descended, summed by on-disk size, moved whole.
- Symlink loops and symlinks to folders: never followed, never produce infinite scans; moving a symlink moves the link, not the target.
- Protected paths as source or destination (`/System`, `/Library`, `/Applications`, home root, `~/Library`) are blocked even if a rule or manual plan targets them.
- Trash only: no code path removes a file; after a `moveToTrash` the file exists in the Trash and undo restores it.
- Undo: reverse order, partial failure mid-run, destination re-occupied after the run, source moved again by the user, undo twice, undo after relaunch (new engine over the same support directory).
- Crash safety: the intent is logged before the first change; simulate a run killed halfway and verify the log reflects it and undo still works.
- Planner purity: planning twice gives the same plan and changes nothing on disk (compare a full directory snapshot before and after).
- Rule semantics: first match wins, disabled rules skipped, `any` vs `all`, regex edge cases, glob case-insensitivity, size and age boundaries, tag matching, token expansion with odd characters (slashes, dots, leading dots, very long names, unicode normalization NFC vs NFD, emoji).
- Names that macOS treats specially: trailing spaces, `:` shown as `/`, 255-byte limit, hidden files.
- iCloud placeholders: a fake `.name.icloud` stub is flagged and never read.
- Finder tags and extended attributes survive a move.
- Large trees: 20,000 files scan quickly; cancelling `summarize` stops work promptly.
- Hostile rule set JSON on import (huge regex, catastrophic backtracking pattern, deeply nested or malformed data, template with path traversal `../`): rejected or contained, never crashes, never escapes the root.

## Phase 2: audit
Once `docs/STATUS.md` says the engine landed, run the suite with Opus's `scripts/test.sh`, then read the engine source as an auditor looking for data-loss paths, TOCTOU races (check-then-act between plan and apply: the plan can be stale), path traversal in templates, unbounded recursion, and anything touching the network (there must be none). Write `docs/SAFETY_AUDIT.md`: findings ranked by severity, each with the failing test or the file and line, and a suggested fix. Do not fix engine code yourself; post findings in the audit doc and tell Friday in `docs/STATUS.md` so they route to Opus.

Commit only your paths. After each batch: `git add Tests/ArborCoreSafetyTests docs/SAFETY_AUDIT.md && git commit`, then append one line to `docs/STATUS.md`.
