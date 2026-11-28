# Permissions

SquaredAway Files only organizes folders you add. Adding a folder and granting macOS permission are two different steps. You do both on purpose.

## Picking a folder

Choose a folder in the open panel. That folder becomes a root in the sidebar. SquaredAway Files reads the tree inside it, and rules run against it.

This is the grant to prefer. You can see the folder you handed over. You can remove the root later, which drops that access.

Your home folder itself cannot be a root. Neither can `~/Library`, `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, or `/private`. Pick a folder inside your home folder, such as Downloads.

## Prompts you may see

Desktop, Documents, Downloads, and iCloud Drive are private locations. The first time SquaredAway Files reads one, macOS can ask to allow it. The prompt names SquaredAway Files and the location.

If you deny it, that root stays empty or fails to load. Change your mind in System Settings, under Privacy & Security, then Files and Folders. Turn on the location for SquaredAway Files.

## Full Disk Access

Full Disk Access lets SquaredAway Files read protected locations without a separate prompt for each one. You do not need it when picking the folder was enough.

Use it when macOS still blocks a folder you already added. Turn it on in System Settings, under Privacy & Security, then Full Disk Access, and add SquaredAway Files. Quit SquaredAway Files and open it again afterward. macOS applies this grant on the next launch.

Full Disk Access does not widen what SquaredAway Files is willing to change. SquaredAway Files is written to organize only roots you added, and to refuse the protected paths listed above. An open High finding, SEC-044, says a crafted name can still move an item out of a folder you added. [RULES.md](RULES.md) records it. This pass did not retest it.

## The next launch

macOS forgets a picked folder when the app quits, unless the app saved a bookmark. SquaredAway Files saves a security-scoped bookmark for each root. That bookmark is a permit, stored in the support directory described in [PRIVACY.md](PRIVACY.md). On the next launch SquaredAway Files uses it to reopen the same folders.

If a permit goes stale, SquaredAway Files tries to refresh it. If it cannot, add the folder again in the open panel.

Removing a root releases that permit.

## iCloud files that are not on this Mac

Some iCloud Drive files are placeholders. Finder shows a cloud badge, and the bytes are still in the cloud. Opening one starts a download.

SquaredAway Files does not open those files, and a rule never reads the contents of a file. The tree can show a placeholder with a cloud badge. A plan that would touch one is blocked, and apply skips it. Download the file in Finder first if you want a rule to move it.

## External drives and other disks

The drive has to be connected and mounted before SquaredAway Files can use it. Add a folder on it the same way you add any other root. Ejecting the drive makes that root unavailable until you connect it again.

A move to a different disk is not instant. The preview warns you. SquaredAway Files copies the item, checks the copy, and then moves the original to the Trash. It does not erase the original in place. If the copy fails, the original is still where it started. The copy can take a long time on a large folder.

A move that stays on the same disk is a normal move. Finder tags and comments stay with the file.

Renaming `Report.pdf` to `report.pdf` only changes letter case. macOS disks often treat those names as the same file. SquaredAway Files does the rename in two steps, through a temporary name. The preview warns you. The warning does not stop the rename.
