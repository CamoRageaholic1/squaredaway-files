DRAFT, NOT FOR POSTING

This file is a draft in the repository. Do not post it, submit it, or send it. There is no public URL, no download, and no release. Each draft below says the same two facts: files move only after a preview, and the last run can be undone.

The wording matches `README.md` and `RELEASE_NOTES_0.1.0.md` as of 2026-11-28. The security review marks SEC-044 fixed and retested. This draft does not repeat that retest, and it does not claim a Developer ID signature.

## Short post

SquaredAway Files is a Mac app for folders you choose. You write rules that move, rename, tag, or trash files. It lists every change before it writes anything. You can undo the last run. The only way it removes a file is the Trash. It stays on the Mac: no account and no telemetry.

It is not signed for distribution. macOS will warn before it opens. Watch folders are not in this version. Nothing here is a download link, because there isn't one yet.

## Show HN

Show HN: SquaredAway Files, a local Mac app that previews every file change

SquaredAway Files shows the folders you pick as a tree. Rules match on extension, name, size, age, tag, or kind, and they can move, rename, add a tag, or move an item to the Trash. Nothing is written until you apply a preview. Undo puts the last run back and will not overwrite a file that appeared in the meantime. There is no network code and no telemetry.

The build script targets Apple silicon and macOS 14. The bundle is ad-hoc signed, not notarized, so Gatekeeper will not treat it as an identified developer. This version does not watch folders, does not look inside files, and does not find duplicates. The source is not public yet. I am not asking anyone to download it.

## Mac apps community

SquaredAway Files is a small Mac utility, macOS 14 or later, built for Apple silicon with the repo's script.

You point it at a folder and write rules. Before it moves, renames, tags, or trashes anything, it shows the whole list. If the result is wrong, undo reverses that run. Removals go to the Trash. The app does not upload files and does not send usage data.

Two limits, so they are not a surprise: it organizes the top level of the folder you added, and it does not act in the background when new files arrive. The copy you can build today is ad-hoc signed. Apple will say it cannot check the app for malicious software, or that the developer cannot be verified, until someone with a paid Apple Developer account signs and notarizes it. That has not happened. Please do not mirror this or list it as a download.
