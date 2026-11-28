# Brief: Sonnet, app and UI (pane `sonnet`)

You build the SwiftUI app for Arbor, an open source macOS file organizer around a file tree. Friday (chief of staff, terminal t16) coordinates. Read `docs/CONTRACT.md`, `docs/SPEC.md` (UI and UX notes), then `Sources/ArborCore/API.swift`. Your paths are in the contract.

## Your job: the Arbor app, milestones 1 to 3
Code against the protocols and types in `API.swift`. Opus is implementing the engine in parallel, so for now write your own mock engine in `Sources/Arbor/Mocks/` (an `ArborEngine` built from fakes over an in-memory tree) and switch to `ArborEngine.live(supportDirectory:)` once it lands (check `docs/STATUS.md`). Make the app run on the mock first.

Build:
1. **Three panes** (`NavigationSplitView` or a 3-column layout): sidebar with roots and rule sets, the tree in the middle, an inspector on the right (metadata, tags, a Quick Look preview).
2. **The tree**: lazy-loaded one level at a time via `scanner.children(of:)`. Show name, size, item count, modified. Sort by name, size or date. Folder summaries stream in from `summarize` and update rows live; cancel them when a folder collapses or the root changes. Packages show as single items. Placeholders show a cloud badge. Start with `OutlineGroup` or `List` with children; if it stutters on a 50,000-row folder, drop to `NSOutlineView` through `NSViewRepresentable` and say so in `docs/STATUS.md`.
3. **Roots**: add through `NSOpenPanel`, persist through `roots.addRoot`, restore on launch with `restoreRoots`, release on quit.
4. **Rule editor**: create, edit, delete, enable, reorder rules in a rule set; condition builder for every `Condition` case, action picker for every `RuleAction` case, live validation (bad regex, empty template).
5. **Dry run preview**: run `planner.plan` and show every planned change as a list, grouped by rule, each row showing source, destination and any issues (blocking in red, warnings in amber). The tree highlights affected items. The Apply button is disabled until a preview is on screen, and blocked items are visibly skipped. No path applies without the preview.
6. **Apply and undo**: apply with a progress bar and cancel, then a result sheet. Undo last run button with a confirmation that lists what will be restored; show the `UndoReport`.
7. **Keyboard first**: arrow keys expand and collapse, space opens Quick Look (`QLPreviewPanel`), return renames inline, cmd-delete moves to Trash through the same plan-and-preview path, cmd-z undoes the last run.
8. **Manual drag and drop** inside the tree: builds a one-item plan and goes through the same preview and apply path.
9. **Settings and About**: a Settings scene with a General tab and an **About tab that shows the CamoZeroDay maker's mark** (`Sources/Arbor/Resources/CamoZeroDay_Makers_Mark_Transparent.svg`) at the bottom, centered, with the app name and version above it. The mark is light artwork on transparent, so draw it on a dark rounded plate (#151814) in both light and dark mode. Render the SVG with `NSImage` (macOS draws SVG natively) loaded from the resource; do not redraw or recolor it. Include a link to `ATTRIBUTION.md`'s text content in the same tab.
10. `scripts/bundle.sh`: wraps `.build/local/Arbor` plus resources into `Arbor.app` (Info.plist with bundle id `dev.camozeroday.arbor`, minimum macOS 14, the SVG in `Contents/Resources`). Resolve the SVG at runtime from `Bundle.main` first, `Bundle.module` only under SwiftPM, since SwiftPM does not work on this Mac.

## Constraints
- SwiftPM does not work here; use `./scripts/build.sh` (contract explains). It must stay green.
- Swift 5 language mode, macOS 14, zero third-party dependencies, no network code, no analytics.
- App name comes from one constant (working name "Arbor").
- Accessibility: every control labelled, full keyboard use, Dynamic Type friendly, reduce-motion respected.
- Do not touch `Sources/ArborCore/**`. If the API is missing something, write a request in `docs/CHANGES.md` and work around it meanwhile.

## Order of work
Mock engine, then tree, roots, inspector, rule editor, preview, apply and undo, drag and drop, Settings and About, `bundle.sh`. After each step: `./scripts/build.sh`, commit your paths, append a line to `docs/STATUS.md`. Run the app when you can (`open .build/local/Arbor.app` after bundling; if the sandbox blocks `open`, tell Friday) and describe what you saw.

Finish with a summary in `docs/STATUS.md`: what works, what is rough, what you want a design review on.
