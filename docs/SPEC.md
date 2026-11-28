# File Organizer: spec (working name: Arbor)

Source: Google Sheet "macOS Project Specs", tab "File Organizer" (copied 2026-11-27). The sheet is the origin; this copy is what the team builds from.

A macOS app that shows folders as an expandable file tree and moves, renames and sorts files by rules you define, with a preview before anything changes.

## Overview and goal
Turn messy folders (Downloads, Desktop, project dumps) into a predictable structure. The tree view is the main screen: you browse, see what each rule would do, and apply it. Nothing moves without a preview, and every run can be undone.

## Target users
David first. Later, anyone on GitHub who wants a free, local-only alternative to paid folder automation tools. This project is open source.

## Core features (MVP)
- Tree view of one or more chosen root folders, lazy-loaded so big trees open fast
- Size, item count and last-modified date per folder; sort by name, size or date
- Rules that match by extension, name pattern, size, age or Finder tag, with actions: move, rename, tag, or move to Trash
- Dry run: a preview list of every planned change before applying
- Undo for the last run, backed by an operation log
- Manual drag and drop within the tree

## Later features
- Watch folders and apply rules automatically when files arrive
- Duplicate finder (match on size first, then hash)
- **AI insights (owner's request, 2026-11-28; version 2, NOT in version 1).** The user supplies their own key for Anthropic, OpenAI or Gemini, or points the app at a local model. The model helps find temporary and stale files and suggests what is safe to remove and what is not, using how the files are used (workload) and logs. Chief's guard rails for the design, to be confirmed by the owner: off by default and opt-in; a local model is the first-class path; it SUGGESTS only, and every suggestion becomes an ordinary plan that goes through the same preview, apply and undo (Trash, never delete); file names, sizes, dates and kinds may be sent, file contents never without a separate explicit choice; keys live in the macOS Keychain; all network code sits in one separate module so version 1's "no network code" check keeps holding for the core and the app without the feature. Design note: `docs/V2_AI_INSIGHTS.md` (draft, grok).
- Rename templates (date, sequence numbers, parent folder name)
- Saved rule sets exported and imported as JSON
- Disk usage view (treemap or sunburst) for the selected folder

## UI and UX notes
- Three panes: sidebar of roots and rule sets, tree in the middle, inspector on the right
- Preview highlights each changed item and shows its destination path
- Keyboard first: arrow keys expand and collapse, space opens Quick Look
- Never delete outright; Trash only

## Suggested tech stack
- Swift and SwiftUI (List with children or OutlineGroup); drop to NSOutlineView through NSViewRepresentable if SwiftUI is slow on very large trees
- FileManager and URL resource values for metadata; FSEvents for change watching
- QuickLookUI for previews
- SQLite (GRDB) or SwiftData for rules and the operation log

## Data sources and APIs
Local file system only. FileManager enumerator with prefetched resource keys (size, dates, isPackage, tag names), FSEventStream for live updates, NSWorkspace for icons, Finder tags through URLResourceValues.tagNames.

## Security and privacy
- Runs fully offline, no telemetry
- Asks for each root folder through the open panel and keeps access with security-scoped bookmarks
- The operation log stores paths only, kept in Application Support

## Gotchas and macOS constraints
- Desktop, Documents, Downloads and iCloud Drive are behind privacy controls; expect permission prompts, or grant Full Disk Access
- A sandboxed or App Store build can only touch folders the user picked; save security-scoped bookmarks or access is lost on relaunch
- Treat packages (.app, .photoslibrary, .xcodeproj, .bundle) as single files and never descend into them
- iCloud Drive files may be placeholders; reading one starts a download, so check download status first
- The disk is case-insensitive by default: renaming Report.pdf to report.pdf needs a two-step rename
- Moving across volumes is a copy then a delete, which is slow and can fail halfway; moves on the same volume are instant
- Symlinks can loop; do not follow them by default
- Use FileManager move rather than a manual copy, or Finder tags and comments can be lost
- Skip .DS_Store, ._ files on external drives, and Time Machine folders

## Open questions (team defaults chosen by the chief of staff; David can overrule)
- Single app, or a menu bar helper? DEFAULT: single app for the MVP. A menu bar helper belongs with the watch-folders milestone.
- Which folders on day one? DEFAULT: any root the user picks; Downloads is the suggested first one.
- Should rules ever run without a preview? DEFAULT: NO. Every apply goes through a preview in the MVP.

## Milestones
1. Read-only tree with sizes and Quick Look
2. Rule editor plus dry run preview
3. Apply and undo with the operation log
4. Folder watching
5. Duplicate finder and disk usage view

This build covers milestones 1 to 3. Milestones 4 and 5 are out of scope until David says so.

## Rough effort
30 to 50 hours for milestones 1 to 3; another 20 to 30 for watching and duplicates.

## Shared decisions from the Summary tab
- Swift and SwiftUI, macOS 14 or later.
- Direct distribution (GitHub Releases, Homebrew cask) is fine; no App Store requirement for this app. A sandboxed build must still work with picked folders and security-scoped bookmarks.
- Secrets in Keychain: this app has none.
- Sparkle for in-app updates is a later concern, not in this build.
