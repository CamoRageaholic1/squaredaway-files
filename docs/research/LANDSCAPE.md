# Landscape

Checked 2026-11-28. This note stays in the repo. It is not a post.

It compares the stated promise of SquaredAway Files with pages opened that day. None of these apps was installed or run. A price, a date, or a quote is here only when it was on a page or an API response opened that day. The ten items later in the note are those pages. They are not a count of what users ask for most, and they are not a market survey.

SquaredAway Files, in this checkout, is the local macOS app described in `README.md`, `docs/PRIVACY.md`, and the safety invariants in `docs/CONTRACT.md`. The release build uses the on-disk engine. A debug build does too, unless `ARBOR_MOCK=1`. This note did not launch the app.

## Comparison

| Product | What the opened source says it does | Price on that source | Local-only | Preview | Undo | Last release this check could date |
| --- | --- | --- | --- | --- | --- | --- |
| Hazel (Noodlesoft) | Closed-source Mac rules app. Matches include file contents and on-the-fly text recognition. Actions include move, rename, tags, archive, copy, sync, upload, import into Music/Photos/TV, and running automations. | $42 USD single user, $65 family pack, $20 to upgrade from any previous version. Not a subscription. Free upgrades for that major version. | Not established. The manual lists an Upload action. A telemetry page was not opened. | One item at a time. It reports whether conditions match. It does not run the actions. | Per file, from the Finder menu, and only for some actions. | 6.1 release notes have no date. A forum post names 6.1.1; that is the poster, not a release note. |
| File Arbor | Rule-based organizer for Windows and macOS. Homepage title: "Automatic File Organizer for Windows & Mac \| File Arbor". Version 1.4. Free tier is manual and extension-only. Pro adds regex, size, date, values read from documents, subfolders, auto mode, schedules, permanent delete, and shell commands. | Free $0. Pro $24.99 one-time. | Files are not uploaded. The app sends anonymous usage statistics. | Homepage line "See it before it runs", and an image described as a preview of destination and new name. | Action History can undo a single move or rename. | Version 1.4 on the homepage. No date on that page. |
| Putaway | Mac app that groups files by what is in them, not by rules the user writes. macOS 26 Tahoe or later, Apple silicon and Intel. | $19 one-time, up to 3 Macs. No subscription. | Page says on-device Vision, no account, no cloud, no uploads, and no internet connection needed to sort. | Nothing moves until Move. The plan is shown first. | Command-Z before or after the move, and it removes folders the app made. | No version and no release date on the page. |
| AutoShelf (Mac) | Rules app. Watches folders and acts when a file lands. Conditions include type, source URL, download app, size, age, name, text inside documents, and EXIF. Actions: move, copy, rename, tag, trash, archive, optimize. macOS 14 or later. | Vendor site: free with 1 rule, $19.99 once, no subscription. iTunes Search API price for the Mac app is Free. | Mac page: no account, no analytics, no tracking, and no network calls. | Before a rule is switched on, it shows which files match and what would happen. After that it runs unattended. | Homepage: deleted items wait 30 days in a bin, and "you can undo a run from Activity". | API: version 2.6.1, `currentVersionReleaseDate` 2026-10-21T20:28:20Z. The App Store page was not opened. |
| Folder Tidy | Mac App Store utility. 22 built-in rules plus custom rules. Sorts a chosen folder into subfolders. | Page shows $2.99 and also says "On sale for 50% off". No second price on the page. API `formattedPrice` is $2.99. | Privacy label "Data Not Collected". Apple says this has not been verified. | The listing does not describe a preview of every move before the tidy. | Undo restores files. Historical undo is described. Version 2.9.7 notes say folders created during a tidy are removed after undo, and undo restores hidden files. | Version 2.9.7. Page date 10/10/2025. API `currentVersionReleaseDate` 2025-10-10T21:13:43Z. |
| organize (tfeldmann) | Command-line tool. README: "a command line, open-source alternative to apps like Hazel (macOS) or File Juggler (Windows)." `organize sim` simulates. `organize run` applies. Filters and actions include file content, EXIF, duplicates, inline Python, and shell. macOS, Windows, and Linux. | Free. MIT license. | Not claimed as a no-network app. Shell actions can do whatever the shell can do. | `organize sim` shows the run without applying it. | The command list on the README has no undo command. | GitHub release v3.4.0, published 2026-11-15T13:53:05Z. The repo `pushed_at` was 2026-11-23T23:17:06Z. 3222 stars. Release body: Python >= 3.11 is required. |
| SquaredAway Files (this repo) | Local macOS app. Rules match extension, name, size, age, Finder tag, or kind. Actions are move, rename, add a tag, or Trash. Watch folders, a duplicate finder, and a disk usage view are listed as planned. | Not for sale. No price is set. The repo is private until the owner signs off. | README and the contract: no telemetry and no network use. | Nothing is written until the user applies a preview. The planner does not write. | Undo reverses the last run and does not overwrite. | No release has been published. `scripts/bundle.sh` defaults `ARBOR_VERSION` to 0.1.0. That default is not a published release. |

## Hazel

Sources opened 2026-11-28:

- [Hazel 6 FAQ](https://www.noodlesoft.com/kb/hazel-6-faq/). Hazel 6 is $42 for a single user and $65 for a family pack. Upgrade from any previous version is $20. It is not a subscription: a license gets free upgrades for that major version, and an older license still unlocks the purchased major version. The FAQ says version 6.0 requires macOS 13.0 (Ventura) or later, and that Hazel 6 supports Apple Silicon.
- [Hazel 6.0 release notes](https://www.noodlesoft.com/kb/hazel-6-0-release-notes/). The note on that page says Hazel 6.0 requires macOS 12 (Monterey) or later. That disagrees with the FAQ. The same page says revert is available from a Finder contextual menu, and that it only reverts attributes on the file. It will not undo effects on other apps or locations, including Music, Photos, copies, and servers.
- [Hazel 6.1 release notes](https://www.noodlesoft.com/kb/hazel-6-1-release-notes/). The note says Hazel 6.1 requires macOS 13 or later. New folder options cover cloud-only files. One fix is "Fixed rare case where preview may show different results than when actually run." No date is on that page.
- [Preview a Rule](https://www.noodlesoft.com/manual/hazel/work-with-folders-rules/create-edit-rules/preview-a-rule/). Live preview is one item at a time (Rule > Preview Rule, Command-Option-P). It only tells whether the conditions match. It does not run the actions. Rule Status, which shows which rules match files in the folder, is linked from that page. The Rule Status page itself was not opened.
- [Revert a File](https://www.noodlesoft.com/manual/hazel/work-with-folders-rules/manage-rules/revert-a-file/). Revert applies to Move, Rename, Sort into subfolder, Add tags, Remove tags, Set color label, Add comment, Toggle extension, Toggle lock, Archive, and Unarchive. It does not apply to Copy, Sync, Upload, Make alias, Import into Music/Photos/TV, or running automations.

## File Arbor

[https://filearbor.com/](https://filearbor.com/) was opened 2026-11-28. Version 1.4, Windows and macOS. No release date on the homepage.

Free is $0: 1 folder, 2 rules, 100 files on day one then 20 a day, extension filter only, Move to Recycle Bin, rename, and manual mode only. Pro is $24.99 one-time: unlimited folders and rules, regex, size, and date filters, values read from documents, subfolder scanning, auto mode, scheduled runs, delete files permanently, and shell commands.

The homepage says "See it before it runs". One image is described as "A File Arbor rule with a preview of where each invoice will go and its new name". Action History can undo a single move or rename.

The privacy text on the page says files are never uploaded, and that the app sends anonymous usage statistics, such as which features are used and how many files a run moved. That is not "no telemetry", and it is not local-only in the sense SquaredAway Files uses.

An iTunes Search API query for `File Arbor` (`entity=macSoftware`, limit 5) did not return File Arbor in the five results. Those other listings were not opened.

## Putaway

[https://getputaway.app/](https://getputaway.app/) was opened 2026-11-28.

The page lists $19 as a one-time purchase, for up to 3 Macs, on macOS 26 Tahoe or later, Apple silicon and Intel. It groups files by what is in them. The user does not write the rules. Nothing moves until Move. Command-Z puts files back before or after the move and removes folders the app made. Photos are read by on-device Vision. The page says there is no account, no cloud, no uploads, and that sorting does not need an internet connection.

It sorts the newest 1,000 items and says if there are more. The free download can show the plan. Moving, auto-tidy, and Free Up Space need a license. The figures "640" loose files and "~10 sec" are the page's own claims.

The page has a Mac App Store control. [macSoftware search, term Putaway, limit 8](https://itunes.apple.com/search?term=Putaway&entity=macSoftware&limit=8) returned `resultCount` 1, and the title was SuperDepot, not Putaway. This check does not show a Mac App Store listing. No version or release date was on the page.

## AutoShelf

Opened 2026-11-28:

- [https://useautoshelf.com/](https://useautoshelf.com/)
- [https://useautoshelf.com/mac](https://useautoshelf.com/mac)

The Mac page says the app is free with 1 rule, $19.99 once, no subscription, and requires macOS 14 or later. It watches folders and acts when a file lands. Before a rule goes live it shows which files match and what would happen. Until the rule is switched on, nothing is touched. After that it runs on its own. The Mac page says the app has no analytics, no tracking, and makes no network calls.

The homepage says deleted items wait 30 days in a bin, and that you can undo a run from Activity. It also quotes an App Store review. The review page on the App Store was not opened, so the quote below is what the vendor site shows.

[iTunes Search API, term AutoShelf, macSoftware, limit 5](https://itunes.apple.com/search?term=AutoShelf&entity=macSoftware&limit=5) returned "AutoShelf - File Organizer", seller Orcun Ilbeyli, version 2.6.1, `currentVersionReleaseDate` 2026-10-21T20:28:20Z, `formattedPrice` Free, track view URL `https://apps.apple.com/us/app/autoshelf-file-organizer/id6762361021?mt=12&uo=4`. That App Store page was not opened. The $19.99 figure is the vendor site. The API price is Free.

## Folder Tidy

[The Mac App Store listing](https://apps.apple.com/us/app/folder-tidy/id486626129) was opened 2026-11-28. Seller Tunabelly Software Inc. Category Utilities. The page shows $2.99 and also says "On sale for 50% off". It does not give the other price. Version 2.9.7 is dated 10/10/2025 on the page. Requires macOS 10.13 or later. The description says 22 built-in rules plus custom rules, and that Undo restores files to their original locations, including a historical undo.

The privacy section says "Data Not Collected" and that Apple has not verified the developer's answers.

[iTunes Search API, term Folder Tidy, macSoftware, limit 5](https://itunes.apple.com/search?term=Folder%20Tidy&entity=macSoftware&limit=5) returned Folder Tidy, Tunabelly Software Inc., version 2.9.7, `currentVersionReleaseDate` 2025-10-10T21:13:43Z, `formattedPrice` $2.99.

The 2.9.7 notes on the listing say the app supports macOS 26 Tahoe, that folders created during a tidy are removed after undo, and that undo restores hidden files.

## organize

[https://github.com/tfeldmann/organize](https://github.com/tfeldmann/organize) was opened 2026-11-28. The README calls it a command-line, open-source alternative to Hazel or File Juggler. `organize sim` simulates. `organize run` applies. The command list has no undo command. One example action is `delete` for empty directories, which is not the Trash. Shell and Python actions are documented. It runs on macOS, Windows, and Linux. The README does not describe a menu-bar app or a folder watcher, so this note does not claim either.

[The repository API](https://api.github.com/repos/tfeldmann/organize) returned `stargazers_count` 3222, description "The file management automation tool.", license MIT, `pushed_at` 2026-11-23T23:17:06Z.

[The latest-release API](https://api.github.com/repos/tfeldmann/organize/releases/latest) returned tag v3.4.0, `published_at` 2026-11-15T13:53:05Z, HTML `https://github.com/tfeldmann/organize/releases/tag/v3.4.0`. The body says Python >= 3.11 is required.

## Ten things the opened pages say

These are ten specific pages, in the order they were useful, not a ranking of frequency.

1. A failed move can retry and fill the disk. On [MPU Talk, 12 April 2025](https://talk.macpowerusers.com/t/caught-by-hazel-endless-loop/40424), tomalmy wrote that a locked Desktop folder was copied to the destination and not deleted, so Hazel retried and the drive filled with over 100GB of repetitive files. A reply says to check "Is Locked" and to skip the move if the destination already has the item.
2. Cloud-only files cannot be moved to the Trash until they are kept local. On the [Noodlesoft forum, 23 November 2024](https://www.noodlesoft.com/forums/viewtopic.php?t=16753&view=print), kingshill reported that a move to `~/.Trash` failed for OneDrive cloud-only files, and that the same happened with iCloud, with Hazel given Full Disk Access. The poster then said keeping the OneDrive folder local fixed it. Hazel 6.1's notes add folder options for cloud-only files.
3. Replacing a file in Google Drive can fail because the old file cannot be trashed. On the [Noodlesoft forum, 5 February 2026](https://www.noodlesoft.com/forums/viewtopic.php?t=17255), jakesm, on Tahoe 26.2 and Hazel 6.1.1, reported `NSCocoaErrorDomain` code 513, "you don't have permission to access '.Trash'." The poster would rather overwrite. Use 6.1.1 only as what that user reported.
4. Custom rules can do something unintended, and an undo of the whole tidy is the safety net. On the Folder Tidy listing, mortonmanor, dated 03/09/2024 on the page, wrote that a folder of over 45,000 items took several tries, and that Undo Tidy made the retries safe.
5. Renaming files from their contents with vague titles makes them hard to find. On the same listing, no_ope, dated 11/09/2025, wrote that AI organizers retitle PDFs with vague names, and that Folder Tidy sorts by type into a date-stamped folder.
6. iCloud sync can create duplicates and redundant folders. On the same listing, jonx03, dated 02/08/2021, wrote that. The organize README lists duplicate detection as a feature of that tool. That is a feature claim, not a user complaint.
7. Hand-rolled shell is brittle. On the same listing, Benandthecapredocians, dated 10/02/2021, wrote about maintaining `find` and `rsync`, and that one regex mistake costs a morning.
8. Other organizers are described as too complicated, too expensive, or not doing the job. The AutoShelf homepage quotes an App Store review from Xiondewah, United Kingdom, October 2026, with that wording. The quote is vendor-hosted. The App Store review page was not opened.
9. Hazel's preview is one file's conditions, and it does not show or run the actions. That is the manual page above. The 6.1 notes say a preview can disagree with the run. This is a documented limit, not a user poll.
10. Hazel's revert is per file and skips copy, upload, import, and scripts. That is the revert page above. Folder Tidy, Putaway, and AutoShelf each claim a way to undo a run. File Arbor claims undo of a single move or rename.

## Where the promise is different, and where it is ordinary

The promise used here is the one in the current README, the privacy note, and contract invariants 1, 2, 3, 7, and 9: local only, a preview before every change, undo, Trash only, open source, no telemetry. Contract invariant 9 also says the journal stores paths and the minimum identity, operation, and recovery metadata, never the contents of user files. `docs/PRIVACY.md` still describes the log as paths, kind, outcome, and tag name. The longer journal wording is not yet written into that user page.

Local-only and no telemetry is also what AutoShelf's Mac page claims, what Putaway's page claims, and what Folder Tidy's unverified privacy label says. It is different from File Arbor, which states that it sends anonymous usage statistics. It is not something this note can claim against Hazel: Hazel documents an Upload action, and a telemetry page was not opened.

A preview of the whole run before any write is different from Hazel's one-item condition preview, and different from AutoShelf once a rule is live. Putaway is the closest "see the plan, then move" product in this set, and it does not use rules the user writes. File Arbor's homepage shows a preview, and this note did not run the app to see whether auto mode still requires that preview.

Trash only, never overwrite, and no permanent delete are different from File Arbor Pro, which lists permanent delete, from organize's `delete` example, and from the Hazel user who wanted an overwrite. They are closer to Folder Tidy's undo-the-tidy model than to a tool that offers shell or upload actions.

Open source, among the tools above, is shared with organize. That project is a cross-platform command-line tool. SquaredAway Files is a Mac app.

Watching a folder and acting when a file arrives is ordinary in this set. Hazel does it, File Arbor Pro's auto mode does it, and AutoShelf's Mac page says it does it. The SquaredAway Files README lists watch folders as planned, not as part of this release.

Reading inside a file is also ordinary here. Hazel documents text recognition, File Arbor Pro documents values from documents, AutoShelf documents document text and EXIF, Putaway documents on-device Vision, and organize documents file content and EXIF. The current SquaredAway Files rule list is extension, name, size, age, tag, and kind.

## Gaps worth not ignoring

Ranked from the comparison above. This is not a request to copy unsafe actions.

1. Watch folders are not in this release. The README lists them under Planned. Hazel, File Arbor Pro, and AutoShelf treat "act when a file lands" as the normal way the tool works.
2. Rules do not read inside files. The opened tools use contents, OCR, EXIF, or on-device vision for the cases their pages describe. The current rule list does not.
3. There is no duplicate finder. The README lists one as planned. One opened review (jonx03, Folder Tidy) describes iCloud duplicates as the mess the app was bought to fix.
4. There are no starter rule sets in the repo yet. Folder Tidy's listing says 22 built-in rules. AutoShelf and File Arbor describe presets. Writing examples is a later docs task, after the rule JSON is checked against the engine.
5. This release is specified to plan only the direct children of a root. The status board on 2026-11-28 records that as intended. File Arbor Pro and the organize README both describe subfolder scanning. This note did not measure either app.
6. A disk-usage view is listed as planned. The pages opened here were about moves, undo, and cloud files. A usage map was not the complaint on those pages, so it stays below the items above.
7. Permanent delete, shell or upload actions, and silent overwrite showed up in other products or in one request. They are not gaps to copy. The contract forbids delete, overwrite, and network use.

## What this check does not show

- No competitor was installed or run. "Preview" and "undo" above are the vendor's description.
- Hazel's telemetry was not opened. Do not read the Upload action as a finding that Hazel phones home, or as a finding that it does not.
- The Hazel Rule Status page was not opened. The preview page only links to it.
- The Hazel 6.0 and 6.1 notes disagree with each other, or with the FAQ, about the minimum macOS version. This note does not pick a winner.
- File Arbor's homepage did not show a release date. A sale price was not on the page opened today.
- Putaway's Mac App Store button was not confirmed by the iTunes query above.
- AutoShelf's $19.99 and its review quotes are from the vendor site. The App Store page was not opened.
- Folder Tidy's "50% off" line has no second price. The privacy label is the developer's answer, and Apple says it is unverified.
- iTunes Search is a ranked query with a small limit. It is not the whole store. Titles returned for "Hazel" and "File Arbor" that are not those products were not opened and are not in the table.
- Not opened, and so not compared: Keyboard Maestro, Apple Shortcuts, Folder Actions, Setapp, DEVONthink, File Juggler, and DropIt.
- The organize README contains donation addresses. They are omitted here on purpose.
- This is not a legal opinion and not a statement about market size.
