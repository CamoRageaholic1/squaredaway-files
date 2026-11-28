# SquaredAway Files

SquaredAway Files is an open source macOS app that shows your folders as a file tree. You write rules that move, rename, tag, or trash files, and SquaredAway Files lists every change before it writes anything.

SquaredAway Files stays on this Mac. It previews every change before applying it. You can undo the last run. The only removal is the Trash. There is no telemetry and no network use.

## In this release

This release is milestones 1 to 3. A release build runs that flow on the on-disk engine: apply is written to change the folders you added, and only after the preview. `docs/SECURITY_REVIEW.md` marks SEC-044 fixed and retested at commit `2377c23`: a name that hid `..` behind a combining character could move an item out of a folder you added, and the path split is now on the slash byte. The same review answers "Would I ship today? Not yet, and it is close." Its opening says one Medium is open, SEC-048: Undo trusts the journal for where a file comes from, so a journal another process of the same user rewrote can bring a file in from outside the folders you added. Nothing is overwritten or deleted. Every other engine finding in that opening is fixed and retested. The last full run it records is engine `086c402`, 114 tests, no race reports. This pass did not repeat that run. The same file's "What stops me" paragraph still names SEC-047. The status table marks SEC-047 fixed at `5cac8ca` by reading: the sandbox test is its own app. One cleanup check in `scripts/sandbox-test.sh` still compares the container path with the real bundle id, so that test container is not removed. This pass did not run the script. Two residuals still need written acceptance, the app's own slash check is not yet verified, and nobody has used the app on real folders. The safety audit is not cleared. It marks AS-001 through AS-019 fixed and independently verified. Its header still lists AS-021 Medium open, as if a cut-short run is never reported. The app code now asks before quitting during Apply and shows a banner, "The last run did not finish". Fable has not verified that. This pass did not repeat it. The app's typed-rename check is assigned to the app pane and is not yet verified. This pass did not repeat the retest. This checkout is not a published release. A debug build does the same unless `ARBOR_MOCK=1`, which uses an in-memory engine and does not write real folders. That switch is absent from a release build.

- A tree of one or more folders you choose. Each row shows the name, size, item count, and modified date. You can sort by name, size, or date.
- The tree loads one level at a time. A package (`.app`, `.photoslibrary`, `.xcodeproj`, `.bundle`, and the same kind of bundle) is one item. Symlinks are listed and never followed. An iCloud file that is not downloaded is marked and never read. `.DS_Store`, `._` files, and Time Machine folders are skipped.
- Rules match items directly inside a folder you added. They do not search subfolders. They match on extension, name, size, age, Finder tag, or kind. A match can move, rename, add a tag, or move the item to the Trash. Rename and move paths can use the template tokens listed in [docs/RULES.md](docs/RULES.md).
- A dry run lists every planned change. Blocked items are skipped. Nothing is overwritten.
- Apply writes an operation log before the first change. The log stores paths and the minimum identity, operation, and recovery metadata. It does not store file contents. Undo reverses the last run and will not overwrite.
- Drag and drop inside the tree uses the same preview and apply path.
- Rule sets are saved, imported, and exported as JSON.
- Quick Look, an inspector, and the shortcuts in [docs/KEYBOARD.md](docs/KEYBOARD.md).

## Planned

- Watch folders, so rules can run when files arrive. A menu bar helper belongs with that work.
- A duplicate finder.
- A disk usage view of the selected folder.

## Build

SquaredAway Files needs macOS 14 or later.

With Xcode, SwiftPM works:

```sh
swift build
```

The executable is `.build/debug/Arbor`.

With only the Command Line Tools, SwiftPM cannot link package manifests on every Mac. Use the local script, which compiles for Apple silicon:

```sh
./scripts/build.sh
```

The executable is `.build/local/Arbor`.

`Package.swift` is kept for contributors who have Xcode. It lists no third-party dependencies.

## Run

With the Command Line Tools:

```sh
./scripts/build.sh
./scripts/bundle.sh
open ".build/local/SquaredAway Files.app"
```

`./scripts/bundle.sh --build` runs the build first. The bundle identifier is `dev.camozeroday.squaredawayfiles`. The script signs the app ad hoc, with the hardened runtime, so it can launch on this Mac. That signature is not a Developer ID signature. The built executable is still `.build/local/Arbor` (and `.build/debug/Arbor` after `swift build`). Inside the bundle the executable has no space in its name:

```sh
".build/local/SquaredAway Files.app/Contents/MacOS/SquaredAwayFiles"
```

`./scripts/bundle.sh --sandbox` is a release-only variant that adds the app sandbox. The default bundle does not.

Export writes only the JSON file you choose, and it will not replace a file that is already there.

## Permissions

You normally grant SquaredAway Files a folder by picking it in the open panel. macOS may also ask to read Desktop, Documents, Downloads, or iCloud Drive. Full Disk Access is the wider grant, for when those prompts are not enough. SquaredAway Files is written to organize only folders you added, and to refuse protected system paths. [docs/RULES.md](docs/RULES.md) records SEC-044, which the security review marks fixed and retested, and the checks that review still leaves open.

Details are in [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Testing](docs/TESTING.md)
- [Non-goals](docs/NON_GOALS.md)
- [First trial](docs/FIRST_TRIAL.md)
- [Glossary](docs/GLOSSARY.md)
- [Rules](docs/RULES.md)
- [Privacy](docs/PRIVACY.md)
- [Permissions](docs/PERMISSIONS.md)
- [Keyboard](docs/KEYBOARD.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security](.github/SECURITY.md)

## License

SquaredAway Files is released under the MIT license. See [LICENSE](LICENSE). The maker's mark is not covered by that license. See [ATTRIBUTION.md](ATTRIBUTION.md).

<p align="center">
  <img src="assets/attribution/CamoZeroDay_Makers_Mark_Dark.png" alt="Engineered by CamoZeroDay. Engineered with intent." width="420">
</p>

Engineered by CamoZeroDay. Engineered with intent.

[ATTRIBUTION.md](ATTRIBUTION.md)
