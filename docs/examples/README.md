# Starter rule sets

DRAFT, NOT FOR POSTING. These files are examples in the repo. They are not a release, and they have not been import-tested in the app.

Each file is an envelope: `formatVersion` is 1, and `ruleSet` holds the rule set. A file that is only the inner object is refused. Import assigns a new id to the set and to every rule, then saves. The ids in these files are placeholders.

The JSON was encoded on 2026-11-28 with Swift 6.4.2, using the same case names as `Sources/SquaredAwayCore/API.swift` and the same encoder options as `RuleSetStore.encode`: pretty-printed, sorted keys, slashes not escaped. A round trip through that encoder and decoder succeeded. The app's importer was not run.

A relative move folder is created inside the folder you preview, when you apply. `~` is not used here. `{ext}` is always lowercase. `{year}` is four digits from the modification date. `olderThan` counts days of 86400 seconds, and the comparison is strict. Rules see only the items directly inside the folder you preview.

| File | What it does |
|---|---|
| `downloads-by-type.json` | Moves `pdf` into `PDFs`, `png`/`jpg`/`jpeg`/`heic`/`gif` into `Images`, `mov`/`mp4` into `Video`, and `zip` into `Archives`. Anything else stays. The first matching rule wins. |
| `old-installers-to-trash.json` | Moves `dmg` and `pkg` files modified more than 90 days ago to the Trash. |
| `screenshots-by-date.json` | One rule, match mode `any`: renames names matching `Screen Shot*` or `Screenshot*` to `{year}-{month}-{day}-{seq}.{ext}`. One rule means one `{seq}` count, so two screenshots from the same day do not both try to become the same name. On this Mac, macOS 27.2.1, `com.apple.screencapture` had no custom name on 2026-11-28. No screenshot was taken, so the system default string was not observed. |
| `invoices-tagged.json` | Adds the Finder tag `Taxes` when the name contains `invoice` or `receipt`, ignoring case. |
| `large-old-files-flagged.json` | Adds the Finder tag `Large` when a regular file is at least 100000000 bytes and was modified more than 365 days ago. 100000000 bytes is 100 MB in the rule editor, whose MB is 1,000,000 bytes. Folders have no size for a rule, so they do not match. |
| `project-archives.json` | Moves `zip` files modified more than 30 days ago into `Archives/{year}`. It does not match other archive types. |

The status board on 2026-11-28 records an import test of all six files through `RuleSetStore.importRuleSet`. That test passed. This note did not run it. The app's importer was not run.
