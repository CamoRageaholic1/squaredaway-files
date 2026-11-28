# Rules

A rule describes one change. SquaredAway Files does not run it when you save it. You preview the run, then you apply. The preview lists every item the run would touch. Apply skips anything the preview marked as blocked.

Rules live in a rule set. The set is an ordered list. For each item, SquaredAway Files walks that list and uses the first enabled rule that matches. Later rules do not see that item.

A rule has a match mode:

- `all` means every condition must match.
- `any` means one condition is enough.

Turn a rule off with `isEnabled` set to false. A disabled rule is skipped.

## Conditions

Extensions in `extensionIn` are lowercase and have no leading dot. `nameContains` and `nameGlob` are case-insensitive. `nameGlob` is an fnmatch pattern: `*` is any run of characters, `?` is one character.

| Condition | Matches when |
|---|---|
| `extensionIn` | The extension is one of the given strings. Example values: `pdf`, `png`. |
| `nameContains` | The name contains the given text, ignoring case. |
| `nameGlob` | The name matches the fnmatch pattern, ignoring case. |
| `nameRegex` | The name matches the regular expression. Case sensitivity, and whether the pattern must cover the whole name, are not fixed in the contract. Use `^` and `$` when you need the whole name. |
| `sizeAtLeast` | The size in bytes is at least this number. |
| `sizeAtMost` | The size in bytes is at most this number. |
| `olderThan` | The modification date is older than this many days. |
| `newerThan` | The modification date is newer than this many days. |
| `hasTag` | The item has this Finder tag. |
| `isKind` | The item's kind is `file`, `folder`, `package`, or `symlink`. |

A folder's size and item count are filled in when its summary finishes. The contract does not say what a size condition does before that, or when an item has no modification date.

## Actions

Each rule has one action.

| Action | Effect |
|---|---|
| `move` | Move the item into a folder. An absolute path is used as written. A relative path is resolved from the root that item belongs to. |
| `rename` | Rename the item in place, using a template. The item stays in the same folder. A template that points somewhere else is blocked. |
| `addTag` | Add a Finder tag. This does not remove tags the item already has. |
| `moveToTrash` | Move the item to the Trash. SquaredAway Files has no action that deletes outright. |

The contract does not say whether a missing destination folder is created.

## Template tokens

`move` accepts `{year}`, `{month}`, `{day}`, `{ext}`, and `{parent}`.

`rename` accepts `{name}`, `{ext}`, `{year}`, `{month}`, `{day}`, `{seq}`, and `{parent}`.

`{parent}` is the parent folder's name. Any other token is not defined. Which date fills the date tokens, how `{seq}` is numbered, and the exact spelling of `{name}` and `{ext}` are not fixed in the contract. See the last section.

## What the preview will refuse

A blocked item is shown and then skipped. SquaredAway Files does not overwrite.

- The destination already exists.
- A folder would be moved into itself.
- The destination is outside a folder you granted.
- The path is protected. These paths cannot be a source or a destination: `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/private`, your home folder itself, and `~/Library`.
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

`JSONEncoder` writes `/` as `\/` unless told not to. Both forms decode.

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

## Not fixed in the contract yet

The names exist. The contract does not define the details, so this page does not invent them.

- Which date `{year}`, `{month}`, and `{day}` use, and whether the month and day are zero-padded.
- Whether `{name}` includes the extension.
- Whether `{ext}` includes a dot, and which letter case it uses.
- How `{seq}` counts, and how it is padded.
- Whether `nameRegex` is case-sensitive, and whether it searches or must match the whole name.
- Whether `hasTag` ignores case.
- What a size condition does when the size is not known yet.
- What an age condition does when the modification date is missing.
- Whether a missing destination folder is created.
- What a rule with an empty condition list does. The editor will not save a rule with no condition. The importer refuses a rule set the validator rejects.
