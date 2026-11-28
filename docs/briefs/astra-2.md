# Brief 2: Astra, while the live engine is still being built (pane `astra`)

Your suite is written and committed (the chief commits for you: your sandbox cannot write `.git`). Most of it is gated until `ArborEngine.live` lands. Until then, three jobs, in this order. Same rules: you never edit `Sources/**`; you own `Tests/ArborCoreSafetyTests/**` and `docs/SAFETY_AUDIT.md`, and now also `docs/SAFETY_COVERAGE.md`. Leave work uncommitted and say so in `docs/STATUS.md`.

## 1. Review the contract itself for safety holes: propose changes in `docs/CHANGES.md` (most urgent)
`Sources/ArborCore/API.swift` was written before any code. Opus has not built the planner, applier or undo yet, so a contract change now is cheap and later is expensive. Read it as an adversary and ask whether the types can even express a safe implementation:
- A `Plan` is plain data the UI hands back to `apply`. Nothing ties it to the tree state it was computed from. Should each `PlanItem` carry a source identity (volume + file ID / inode, size, mtime) so apply can refuse a file that changed or was swapped since the preview? Should a `Plan` carry an expiry or a token so a forged or stale plan is rejected?
- `PlanItem.issues` is caller-supplied. Apply must recompute blocking issues rather than trust the list. Does the contract say so? Should it?
- `OperationEntry` stores paths only. Is that enough for undo to know it is restoring the same file and not a different file that now sits at that path?
- Cross-volume moves, trash locations, tag changes: can undo be expressed for each with the current fields?
- Cancellation, concurrent applies, partial failure: what does the contract promise, and what is missing?
- Rule set import: where do size, depth and regex limits live?
For each gap: a concrete proposed signature or field, why, and what breaks without it. Rank them. Keep it to changes that matter; do not redesign the API.

## 2. Audit the app layer for ways around the preview (`Sources/Arbor/**`, read-only)
Invariant 1 says nothing changes on disk without a preview the user applied. Sonnet's app has several paths that end in a change: the Apply button, drag and drop in the tree, inline rename, cmd-delete to Trash, undo, cmd-Z, the Organize menu. For each one, trace the code from the UI event to the engine call and answer: does it always go through `planner.plan` and a visible preview? Can a double click, a held key, a second window, a stale selection or a re-entrant async call apply something the user did not see? Does any app code call `FileManager` mutation APIs directly instead of the engine? Is the Apply button really disabled when the preview is stale (tree changed after planning)? Also check what the app does with blocked items and with the `UndoReport` skipped list. Findings go in `docs/SAFETY_AUDIT.md` with IDs continuing your sequence, file and line, severity, and a suggested fix; name `sonnet` in your `docs/STATUS.md` line so the chief routes them.

## 3. Coverage map: `docs/SAFETY_COVERAGE.md`
A table: each of the ten safety invariants in `docs/CONTRACT.md` and each gotcha in `docs/SPEC.md`, against the tests that prove it (file and test name), whether the test currently runs or is gated, and whether it passes. Mark every invariant or gotcha with no test as a gap, then write the missing tests. Mythos (pane `mythos`) owns security and durability tests in `Tests/ArborSecurityTests/`: read them, do not duplicate, and note in the table where an item is covered there instead.

## Then
When `docs/STATUS.md` says the live engine landed, go back to Phase 2 of your first brief: un-gate the suite, run it, audit the engine source, re-verify AS-001 and AS-002 against Opus's fix commits and mark them fixed or still open with evidence.
