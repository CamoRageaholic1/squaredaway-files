## What

## Safety checklist

- [ ] Nothing changes on disk without a preview that the user applied. The planner never writes.
- [ ] Never delete. The only removal is moving to the Trash (`FileManager.trashItem`).
- [ ] Never overwrite. If the destination exists, the item is blocked, not replaced.
- [ ] Same-volume moves, and both steps of a case-only rename, use the kernel rename with atomic no-overwrite (`renamex_np` with `RENAME_EXCL`). Cross-volume is copy, verify, then Trash the source. Never copy, then delete.
- [ ] Case-only renames go through a temporary name (two steps).
- [ ] Packages are single items. Symlinks are never followed. iCloud placeholders are never read.
- [ ] The intent is written to the operation log before the first change. Undo reverses in reverse order and never overwrites.
- [ ] These paths can never be a source or a destination: `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/private`, the home folder itself, and `~/Library`.
- [ ] Offline. No telemetry. No network code. The operation log stores paths and the minimum identity, operation, and recovery metadata. It never stores file contents.
- [ ] No third-party dependencies.
- [ ] Tests use temporary directories only. They do not touch real user folders.

## How you tested
