# Rules

A rule describes one change. SquaredAway Files does not run it when you save it. You preview the run, then you apply. The preview lists every item the run would touch. Apply skips anything the preview marked as blocked.

Rules live in a rule set. The set is an ordered list. For each item, SquaredAway Files walks that list and uses the first enabled rule that matches. Later rules do not see that item.

Rules act on items directly inside a folder you added. They do not search subfolders.

A rule has a match mode:

- `all` means every condition must match.
- `any` means one condition is enough.

Turn a rule off with `isEnabled` set to false. A disabled rule is skipped.

## Conditions

Extensions in `extensionIn` are lowercase and have no leading dot. `nameContains` and `nameGlob` ignore case. `nameGlob` is an fnmatch pattern: `*` is any run of characters, `?` is one character, a bracket set such as `[a-z]` matches one character from the set, and a backslash escapes the next character.

| Condition | Matches when |
|---|---|
| `extensionIn` | The extension is one of the given strings. Example values: `pdf`, `png`. |
| `nameContains` | The name contains the given text, ignoring case. |
| `nameGlob` | The name matches the fnmatch pattern, ignoring case. |
| `nameRegex` | The name matches the regular expression. The match is case-sensitive, and a match anywhere in the name is enough. |
| `sizeAtLeast` | The size in bytes is at least this number. |
| `sizeAtMost` | The size in bytes is at most this number. |
| `olderThan` | The modification time is more than this many days ago. |
| `newerThan` | The modification time is less than this many days ago. |
| `hasTag` | The item has this Finder tag, ignoring case. |
| `isKind` | The item's kind is `file`, `folder`, `package`, or `symlink`. |

The extension comparison ignores case. A leading dot on a value is stripped. A folder never matches an extension. A name that is only a dot and an extension, such as `.pdf`, does not match `pdf`.

A size condition uses the size the planner read for that item. Only a regular file that is not an iCloud placeholder has one. A folder, a package, a symlink, a placeholder, or any item with no size does not match `sizeAtLeast` or `sizeAtMost`. A folder summary in the tree is a different number, and rules do not use it.

`olderThan` matches when the modification time is more than `days` times 86400 seconds before the preview. `newerThan` matches when it is less than that. Exactly that many seconds does not match. A missing modification date does not match. The scanner fills the modification time from the file, so a listed item has one.

`nameRegex` uses the system regular-expression engine with its default options. A pattern that does not compile is refused, and so is one that backtracks catastrophically. One match is stopped after 10 milliseconds. All regular-expression matching in one preview is stopped after 2 seconds. Use `^` and `$` when the pattern must cover the whole name.

## Actions

Each rule has one action.

| Action | Effect |
|---|---|
| `move` | Move the item into a folder. An absolute path is used as written. A relative path is resolved from the root that item belongs to. `~` and a path that starts with `~/` expand from the real home folder. |
| `rename` | Rename the item in place, using a template. The item stays in the same folder. A template that contains the `/` character is refused. |
| `addTag` | Add a Finder tag. This does not remove tags the item already has. The comparison ignores case, so a tag that is already there is left as it is. |
| `moveToTrash` | Move the item to the Trash. SquaredAway Files has no action that deletes outright. |

A missing folder on the way to a move destination is created when you apply, one folder at a time. Each new folder has to sit inside a folder you added. The same step is written to refuse a protected path. The preview does not create those folders. Each one that apply creates is recorded in the operation log. A destination outside the folders you added is blocked by the grant check.

SEC-044 was the High finding that a name hiding `..` behind a combining character was not seen as `..` or as a slash, so apply could move the item out of the folder you added. `docs/SECURITY_REVIEW.md` marks it fixed at commit `2377c23` and retested. That commit, read here, changed `Paths.components`, `parent`, and `lastComponent` to split on the `/` byte, and `Paths.isInside` to compare bytes. `Template.swift` refuses a rename whose UTF-8 contains that byte. This pass did not repeat the retest. The app's own rename check, in `AppModel.requestRename` and in the rule editor, still searches for the `/` character. The review assigns that check to the app pane and says it is not yet verified. A combining character can hide a slash from the app's check. The engine is what decides the destination.

SEC-040 was the Medium finding that a name starting with a combining character could get past the protected-path check and the check that a folder is not moved into itself. The same review marks it fixed at `2377c23` and retested, because `Paths.isInside` now compares bytes. This pass did not repeat that retest. The outline's check that a drop is not into a descendant still uses a character prefix, in `TreeController.swift`. That filter runs before the engine is asked. This pass did not retest that filter.

The same review leaves SEC-046 open and Low. `FileOps` can still accept a name that is more than one component if something calls it that way. The review says no caller reaches that today. This pass did not retest it.

## Template tokens

`move` accepts `{year}`, `{month}`, `{day}`, `{ext}`, and `{parent}`. `{name}` and `{seq}` in a move destination are refused.

`rename` accepts `{name}`, `{ext}`, `{year}`, `{month}`, `{day}`, `{seq}`, and `{parent}`. The engine refuses a rename whose UTF-8 contains the `/` byte. The app's editor still looks for the `/` character. The SEC-044 paragraph says the security review has retested the engine check and has not verified the app check.

`{name}` is the file name without its extension. A folder's `{name}` is the whole folder name, and its `{ext}` is empty. `{ext}` is the extension without a dot, and it is always lowercase, so `Report.PDF` and `report.pdf` use `pdf`. In a rename written as `{name}.{ext}`, an empty extension does not leave a trailing dot.

`{year}`, `{month}`, and `{day}` come from the modification date. If that date is missing they come from the creation date, and if that is missing they come from the time of the preview. The calendar is Gregorian, in the Mac's current time zone. The year is four digits. The month and day are two digits, with a leading zero. An unknown component is written as zero.

`{seq}` starts at 1 and is not padded. Each rule counts on its own, and each folder you preview counts on its own. Items are ordered by name with `localizedStandardCompare`. The count advances for every item that matches the rule, including one whose new name cannot be used, so a number in the preview can skip.

`{parent}` is the name of the folder the item is in now. Any other `{token}` is refused when the rule is saved or imported.

## What the preview will refuse

A blocked item is shown and then skipped. SquaredAway Files does not overwrite.

- The destination already exists.
- A folder would be moved into itself.
- The destination is outside a folder you granted. SEC-044, above, is marked fixed and retested in the security review. This list was not part of that retest.
- The path is protected. `ProtectedPaths.swift` keeps three lists. Whole trees cannot be touched at all, including `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/sbin`, `/opt`, `/etc`, `/dev`, `/cores`, `/private/etc`, `/private/var/db`, `/private/var/root`, `/Network`, `~/Library`, `~/Applications`, and `~/.Trash`. Some folders cannot themselves be moved, including `/`, `/private`, `/tmp`, `/Users`, `/Volumes`, your home folder, Desktop, Documents, Downloads, Movies, Music, Pictures, and Public, while items inside them can. Nothing may be placed directly into `/` or your home folder. iCloud Drive and `~/Library/CloudStorage` sit inside `~/Library`, and items inside them are allowed. The file is the full list. SEC-040, above, is marked fixed and retested in the security review. This pass did not repeat that retest.
- The item is an iCloud file that is not downloaded. SquaredAway Files does not read it, because reading it starts a download.
- The source is gone.

These are warnings. They do not block the item:

- The rename changes only letter case. SquaredAway Files renames in two steps, through a temporary name, because the disk may treat the two names as the same.
- The move goes to another volume. SquaredAway Files copies, checks the copy, then moves the original to the Trash. It does not delete the original. The copy can be slow and can fail partway. A move on the same volume is a normal move, and Finder tags and comments stay with the file.
- The action would not change the item.

Two items that would land on the same path are a conflict. The planner blocks that collision. It does not pick a winner by overwriting.

Packages are one item. A rule can match the package. It cannot see the files inside it. A symlink is the link itself. SquaredAway Files does not follow it.

## Worked examples

The snippets show the fields that matter for that example. A file you import still needs every field from the JSON section, including `id`, `name`, and `isEnabled` on each rule.

### 1. Sort Downloads by type

Point the rule set at your Downloads folder. Order matters. A PDF that is also large matches the first rule and is not moved again by a later one.

1. Extension `pdf`: move to `Documents/PDFs`.
2. Extensions `png`, `jpg`, `jpeg`, `heic`, `gif`: move to `Pictures/From Downloads`.
3. Extensions `zip`, `gz`: move to `Archives`.

```json
{
  "extensionIn": { "_0": ["pdf"] }
}
```

```json
{
  "move": { "toFolder": "Documents/PDFs" }
}
```

The folder `Documents/PDFs` is relative to the Downloads root, so the file lands at `Downloads/Documents/PDFs/`. Use an absolute path when you want a different disk location.

### 2. Trash old installers

Match `dmg` and `pkg` that were modified more than 90 days ago. Both conditions are required (`all`). Move those items to the Trash.

```json
{
  "matchMode": "all",
  "conditions": [
    { "extensionIn": { "_0": ["dmg", "pkg"] } },
    { "olderThan": { "days": 90 } }
  ],
  "action": { "moveToTrash": {} }
}
```

### 3. Rename screenshots by date

Match the fnmatch pattern `Screen Shot*`. Rename with a template:

```json
{
  "nameGlob": { "_0": "Screen Shot*" }
}
```

```json
{
  "rename": { "template": "{year}-{month}-{day}-{seq}.{ext}" }
}
```

### 4. Tag invoices and receipts

`any` means either condition is enough. The action adds the Finder tag `Taxes`.

```json
{
  "matchMode": "any",
  "conditions": [
    { "nameContains": { "_0": "invoice" } },
    { "nameContains": { "_0": "receipt" } }
  ],
  "action": { "addTag": { "_0": "Taxes" } }
}
```

### 5. Move large files aside

100 MiB is `104857600` bytes. Move a file at least that size to a folder on another disk. The preview will warn that the move crosses volumes.

```json
{
  "sizeAtLeast": { "_0": 104857600 }
}
```

```json
{
  "move": { "toFolder": "/Volumes/Archive/Large" }
}
```

### 6. Archive old files by year

Files only, modified more than 365 days ago, move into a year folder under the root:

```json
{
  "matchMode": "all",
  "conditions": [
    { "isKind": { "_0": "file" } },
    { "olderThan": { "days": 365 } }
  ],
  "action": { "move": { "toFolder": "Archive/{year}" } }
}
```

### 7. File camera dumps

`nameRegex` against names like `IMG_1234`. The backslash is escaped once for JSON.

```json
{
  "nameRegex": { "_0": "^IMG_\\d+" }
}
```

```json
{
  "move": { "toFolder": "Photos/Camera" }
}
```

### 8. File work PDFs that are already tagged

Both the tag and the extension are required.

```json
{
  "matchMode": "all",
  "conditions": [
    { "hasTag": { "_0": "Work" } },
    { "extensionIn": { "_0": ["pdf"] } }
  ],
  "action": { "move": { "toFolder": "Work/Inbox" } }
}
```

### 9. Collect new screenshots

Modified within the last 2 days, name matching `Screen Shot*`:

```json
{
  "matchMode": "all",
  "conditions": [
    { "newerThan": { "days": 2 } },
    { "nameGlob": { "_0": "Screen Shot*" } }
  ],
  "action": { "move": { "toFolder": "Recent" } }
}
```

### 10. Trash small old logs

At most 4096 bytes, and older than 30 days:

```json
{
  "matchMode": "all",
  "conditions": [
    { "nameGlob": { "_0": "*.log" } },
    { "sizeAtMost": { "_0": 4096 } },
    { "olderThan": { "days": 30 } }
  ],
  "action": { "moveToTrash": {} }
}
```

## What a run records

Apply writes an operation log before the first change. The log stores paths and the minimum identity, operation, and recovery metadata. It does not store the contents of your files. [PRIVACY.md](PRIVACY.md) lists the fields.

## JSON shape

Export writes a JSON file and does not replace a file that is already at the destination. The file is an envelope: `formatVersion` is 1, and `ruleSet` holds the rule set. A file with no format version is refused, including a file that is only the object below. Every field in that object is required. `RuleSet` itself has no version field.

`id` values are UUID strings. `matchMode` is `all` or `any`. `isKind` is `file`, `folder`, `package`, or `symlink`.

Unlabeled values are nested under the key `_0`. That includes `extensionIn`, `nameContains`, `nameGlob`, `nameRegex`, `sizeAtLeast`, `sizeAtMost`, `hasTag`, `isKind`, and `addTag`. Labeled values use the label: `days` on `olderThan` and `newerThan`, `toFolder` on `move`, and `template` on `rename`. `moveToTrash` is an object with no fields.

These shorter forms look natural and do not decode: `"extensionIn": ["pdf"]`, `"addTag": "Taxes"`, `"moveToTrash"` as a bare string, `"isKind": "file"`, and `"olderThan": 90`.

Export pretty-prints the file, sorts the keys, and does not escape slashes, so a path is written with `/`. A file that writes `\/` still decodes. The example below is the inner `ruleSet` object only, in reading order, not the key order export writes. Six importable envelopes are in [docs/examples/](examples/).

```json
{
  "id": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
  "name": "Downloads",
  "rules": [
    {
      "id": "11111111-2222-3333-4444-555555555555",
      "name": "PDFs",
      "isEnabled": true,
      "matchMode": "all",
      "conditions": [
        { "extensionIn": { "_0": ["pdf"] } }
      ],
      "action": { "move": { "toFolder": "Documents/PDFs" } }
    },
    {
      "id": "22222222-2222-3333-4444-555555555555",
      "name": "Old installers",
      "isEnabled": true,
      "matchMode": "all",
      "conditions": [
        { "extensionIn": { "_0": ["dmg", "pkg"] } },
        { "olderThan": { "days": 90 } }
      ],
      "action": { "moveToTrash": {} }
    },
    {
      "id": "33333333-2222-3333-4444-555555555555",
      "name": "Screenshots",
      "isEnabled": true,
      "matchMode": "all",
      "conditions": [
        { "nameGlob": { "_0": "Screen Shot*" } }
      ],
      "action": { "rename": { "template": "{year}-{month}-{day}-{seq}.{ext}" } }
    },
    {
      "id": "44444444-2222-3333-4444-555555555555",
      "name": "Invoices",
      "isEnabled": false,
      "matchMode": "any",
      "conditions": [
        { "nameContains": { "_0": "invoice" } },
        { "nameContains": { "_0": "receipt" } }
      ],
      "action": { "addTag": { "_0": "Taxes" } }
    }
  ]
}
```

## Empty conditions

The editor will not save a rule with no condition. The importer refuses a rule set the validator rejects. A rule with no condition matches nothing if one were ever planned.

## Where this was read

The token, condition, and folder-creation behavior on this page was read from the engine on 2026-11-28, in `Sources/SquaredAwayCore/Template.swift`, `RulePlanner.swift`, `RuleValidator.swift`, `ItemInfo.swift`, `FileOps.swift`, `Glob.swift`, and `RuleSetStore.swift`. It was not re-run as a test in this pass.
