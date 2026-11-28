# SquaredAway

SquaredAway is an open source macOS app that shows your folders as a file tree. You write rules that move, rename, tag, or trash files, and SquaredAway lists every change before it writes anything.

SquaredAway stays on this Mac. It previews every change before applying it. You can undo the last run. The only removal is the Trash. There is no telemetry and no network use.

## In this release

This release is milestones 1 to 3. The app in this checkout runs that flow on an in-memory engine: you can browse a real folder, and apply does not change it. Real-file apply starts when the on-disk engine is connected.

- A tree of one or more folders you choose. Each row shows the name, size, item count, and modified date. You can sort by name, size, or date.
- The tree loads one level at a time. A package (`.app`, `.photoslibrary`, `.xcodeproj`, `.bundle`, and the same kind of bundle) is one item. Symlinks are listed and never followed. An iCloud file that is not downloaded is marked and never read. `.DS_Store`, `._` files, and Time Machine folders are skipped.
- Rules match on extension, name, size, age, Finder tag, or kind. A match can move, rename, add a tag, or move the item to the Trash. Rename and move paths can use the template tokens listed in [docs/RULES.md](docs/RULES.md).
- A dry run lists every planned change. Blocked items are skipped. Nothing is overwritten.
- Apply writes an operation log of paths, then changes the files. Undo reverses the last run and will not overwrite.
- Drag and drop inside the tree uses the same preview and apply path.
- Rule sets are saved, imported, and exported as JSON.
- Quick Look, an inspector, and the shortcuts in [docs/KEYBOARD.md](docs/KEYBOARD.md).

## Planned

- Watch folders, so rules can run when files arrive. A menu bar helper belongs with that work.
- A duplicate finder.
- A disk usage view of the selected folder.

## Build

SquaredAway needs macOS 14 or later.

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
open .build/local/SquaredAway.app
```

`./scripts/bundle.sh --build` runs the build first. The bundle identifier is `dev.camozeroday.squaredaway`. The script signs the app ad hoc so it can launch on this Mac. The built executable is still `.build/local/Arbor` (and `.build/debug/Arbor` after `swift build`). The bundle names that binary `SquaredAway` inside `SquaredAway.app`.

This checkout still applies changes through an in-memory engine. Browsing a real folder does not write it. Apply skips real files. Export writes only the JSON file you choose, and it will not replace a file that is already there.

## Permissions

You normally grant SquaredAway a folder by picking it in the open panel. macOS may also ask to read Desktop, Documents, Downloads, or iCloud Drive. Full Disk Access is the wider grant, for when those prompts are not enough. SquaredAway still only organizes folders you added, and it refuses protected system paths.

Details are in [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Documentation

- [Rules](docs/RULES.md)
- [Privacy](docs/PRIVACY.md)
- [Permissions](docs/PERMISSIONS.md)
- [Keyboard](docs/KEYBOARD.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security](.github/SECURITY.md)

## License

SquaredAway is released under the MIT license. See [LICENSE](LICENSE). The maker's mark is not covered by that license. See [ATTRIBUTION.md](ATTRIBUTION.md).

<p align="center">
  <img src="assets/attribution/CamoZeroDay_Makers_Mark_Dark.png" alt="Engineered by CamoZeroDay. Engineered with intent." width="420">
</p>

Engineered by CamoZeroDay. Engineered with intent.

[ATTRIBUTION.md](ATTRIBUTION.md)
