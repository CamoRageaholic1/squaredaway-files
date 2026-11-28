# Brief 2: Grok, research and launch kit (pane `grok`)

Your docs pass is done. Second assignment, same rules as before (`docs/CONTRACT.md`): prose only, never code in `Sources/` or `Tests/`. You now also own `docs/research/**`, `docs/launch/**` and `docs/examples/**`. Nothing you write gets posted anywhere: these are drafts and reports in the repo. Do not post, publish, register, or sign up for anything. Do not put the owner's real name or any private detail in a search query or a file; the author is "CamoZeroDay".

Do these in order. Commit after each (`git add <paths> && git commit -m "grok: <what>"`) and add a line to `docs/STATUS.md`.

## 1. Name check: `docs/research/NAME_CHECK.md` (most urgent)
"Arbor" is only a working name, and renaming gets expensive once the repo is public. Find out whether it is safe to keep:
- Existing macOS or iOS apps named Arbor or close to it (App Store, direct-download apps, Setapp), especially file managers, organizers and developer tools.
- GitHub repositories and organizations named arbor, Homebrew formulae and casks named `arbor`, Swift packages named Arbor (name collisions matter for `brew install` and SwiftPM).
- Well-known software products or companies using Arbor in a nearby field (file management, developer tools, security, networking).
- Obvious trademark exposure: say what you found in public sources and state plainly that this is not a legal clearance.
Give a verdict (keep / keep with a qualifier such as "Arbor Files" / rename) with the evidence, each claim with its source URL and the date you checked. If the verdict is not a clean keep, propose eight alternative names that fit a tree-based file organizer, each checked the same way against GitHub, Homebrew and the App Store, in a table.

## 2. Landscape: `docs/research/LANDSCAPE.md`
Who else does rule-based file organizing on the Mac, paid and free, open and closed source: what each one does, price, whether it is local-only, whether it has preview and undo, whether it is maintained (last release date). Then: the ten features users of those tools ask for or complain about most (cite the threads, issues or reviews), and where Arbor's promise (local only, preview before every change, undo, Trash only, open source, no telemetry) is a real difference versus where it is table stakes. End with a short list of gaps Arbor should not ignore, ranked. Sources with URLs; mark anything you could not verify as unverified.

## 3. Launch kit drafts: `docs/launch/`
- `REPO_METADATA.md`: GitHub repository description (under 350 characters), 10 to 15 topics, social preview text.
- `RELEASE_NOTES_0.1.0.md`: first release notes. Read `docs/STATUS.md`, `docs/SAFETY_AUDIT.md` and `docs/SECURITY_REVIEW.md` (if present) first and describe only what works. Include a "Known limitations" section and say the build is unsigned and what Gatekeeper will show.
- `ANNOUNCE.md`: three drafts of an announcement (a short post, a Show HN style post, a post for a Mac apps community). Plain language, no hype, no claims the code cannot back. Each must say it moves files only after a preview and can undo.
- `RELEASE_CHECKLIST.md`: steps to cut a release: tests green, safety and security findings at zero open High or Critical, version bump, build, Developer ID signing and notarization (mark as needing a paid Apple Developer account), checksum, GitHub Release, Homebrew cask. Mark every step that needs the owner personally.

## 4. Later, when `docs/STATUS.md` says `ArborEngine.live` landed
- Re-check `README.md`, `docs/RULES.md`, `docs/PRIVACY.md` and `docs/PERMISSIONS.md` against the real engine: the JSON shape of a rule set as the code actually encodes it, the real file names in Application Support, real behavior of each condition and action. Fix every mismatch.
- `docs/examples/`: six starter rule sets as JSON files that import cleanly (Downloads by type, old installers to Trash, screenshots by date, invoices tagged, large old files flagged, project archives). Ask Friday in `docs/STATUS.md` to have them import-tested before you call them done.

Rules for all of it: only claim what a source or the code shows; never invent a URL, a price, a date or a quote; where you are unsure say so. When finished, list in `docs/STATUS.md` what you delivered and anything you could not determine.
