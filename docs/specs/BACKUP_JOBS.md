# Spec: Backup Jobs (from the owner's sheet "macOS Project Specs", tab "Backup Jobs", titled "Automatic Backup Scripts")

Copied from the sheet by the chief on 2026-11-28 so every pane can read it. The sheet stays the source; if they differ, the sheet wins.
Named backup jobs: pick the files and folders, pick a destination, give the job a name, and it runs on a schedule and tells you when it
fails.

## Overview and goal
A small app (or menu bar tool) that builds and schedules backup jobs. Each job has a name, a source list, exclusions, a destination and
a schedule. Under the hood each job is a script run by launchd, so jobs keep running when the app is closed.

## Target users
The owner, for the MacBook Pro and the Mac mini, backing up to the UNAS, an external drive or cloud storage.

## Core features (first version)
- Create a job: name, source files and folders, exclusions, destination, schedule
- Destinations: local or external drive, and an SMB share (the UNAS)
- Snapshot-style folders named by job and timestamp, with unchanged files hard-linked so each snapshot costs little space
- Retention policy (keep N daily, N weekly)
- Run now, last run status, log viewer
- macOS notification on failure

## Later features
- Encrypted, deduplicated backups by wrapping restic, which also covers S3-compatible and Backblaze B2 storage
- Pre and post hooks (dump a database, pause a VM)
- Restore browser with file-level restore
- Weekly integrity check that reads files back and compares checksums
- Export a job as a standalone shell script plus launchd plist for use on other Macs

## UI and UX notes
- Job list with status dots: ok, warning, failed, never run
- Wizard for new jobs; an advanced tab shows the exact command that will run
- Dry run button that lists what would be copied

## Suggested tech stack
- Swift and SwiftUI front end
- Engine: rsync 3.x from Homebrew for plain copies, restic for encrypted jobs
- launchd user agents registered with SMAppService (macOS 13 and later)
- Keychain for SMB and cloud credentials

## Data sources and APIs
Local file system, mounted volumes (DiskArbitration to detect the destination drive), SMB through a mounted share or NetFS, S3 API
through restic or rclone.

## Security and privacy
- Credentials in Keychain, never in plist files or scripts
- Offer encryption for anything leaving the house
- Logs record file paths, not contents
- Keep at least one copy the Mac cannot overwrite (a snapshot on the UNAS or object lock on cloud storage) as ransomware protection

## Gotchas and macOS constraints
- The rsync that ships with macOS is either the very old 2.6.9 or, on recent versions, openrsync, which lacks some flags; pin the
  Homebrew rsync path or bundle your own
- Extended attributes and ACLs need -X and -A on rsync 3.x, and the destination must support them (SMB shares often drop them)
- Use launchd, not cron: cron needs Full Disk Access and skips runs while the Mac sleeps, while launchd runs a missed calendar job on
  wake
- Whatever runs the copy needs Full Disk Access to read protected folders; with launchd that is the helper binary, not Terminal
- Identify the external drive by volume UUID, not by name, or two drives called Backup will get mixed up
- If the destination is not mounted, fail loudly instead of writing into an empty /Volumes folder on the boot disk
- Laptops sleep mid-run; hold a power assertion (IOPMAssertion or caffeinate) during the job
- Files change during a copy; for consistency take an APFS local snapshot (`tmutil localsnapshot`) and copy from that
- Exclude caches, node_modules, .Trash, VM disk images unless wanted, and cloud placeholder files
- A backup is only proven by a restore; schedule a test restore

## Open questions (the sheet's)
- Plain file copies you can browse, encrypted restic repositories, or both?
- Which destinations first: UNAS over SMB, external drive, or cloud?
- Does Time Machine stay as the base layer with this on top?

## Milestones
1. One hard-coded job that runs from launchd and logs
2. Job editor and job list
3. Retention and failure notifications
4. Restic engine and a cloud destination
5. Restore browser and integrity checks

## Rough effort (the sheet's, for one person)
20 to 35 hours for an rsync-based first version; 15 to 25 more for restic and restores.
