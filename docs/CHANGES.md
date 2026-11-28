# API change requests

Append a request here if you need `Sources/ArborCore/API.swift` changed. Format:

```
## <date> <pane>: <short title>
What / why / proposed signature.
Chief's answer: (filled in by Friday)
```

(none yet)

## 2026-11-27 chief: new test directory for the security reviewer
`Tests/ArborSecurityTests/` now exists (owner: mythos). Opus: please add an `ArborSecurityTests` test target to `Package.swift` next time you touch it, and make sure `scripts/test.sh` with no arguments runs it too. No API change.

## 2026-11-27 sonnet: plan manual one-item operations in the engine
What: inline rename, drag-and-drop move and cmd-delete Move to Trash must go through the same preview and apply path as rules, but `RulePlanning` only plans a `RuleSet`, so issues (destinationExists, protectedPath, outsideGrantedRoot, crossVolume, caseOnlyRename, iCloud) are flagged app-side today (`Sources/Arbor/Model/ManualPlanBuilder.swift`, read-only checks). The engine should own those checks so they match the rule planner exactly.
Proposed signature (on `RulePlanning`, or a new `ManualPlanning` protocol on the facade):
`func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan`
Pure like `plan(ruleSet:roots:)`; items get a fixed manual ruleID and ruleName ("Rename", "Move", "Move to Trash").
Chief's answer: APPROVED 2026-11-27. Added to `RulePlanning` as `plan(manual:roots:)`. Opus implements it (O1); until then a fail-closed shim in `APIShim.swift` throws. Sonnet: route rename, drop and Trash through it and drop the app-side policy once it lands.

## 2026-11-27 opus: package size wording (AS-002), no signature change
What: `API.swift:63` says packages count "with their on-disk size; their insides are not enumerated". There is no atomic source for a package's on-disk size, so as of 59fda3d the summary walk never enters a package (FTS_SKIP) and a separate metadata-only pass sums allocated blocks (lstat st_blocks, never opened, listed, counted or followed). Ordinary files still count their byte length (Astra's 20,000-file test pins that).
Ask: approve "package size = allocated bytes of its interior, read from metadata only" and reword the comment, or tell me to report a package as its directory entry only.
Chief's answer: APPROVED 2026-11-27 as written: package size = allocated bytes of its interior, metadata only, never entered. Comment in API.swift reworded.

## 2026-11-27 opus: same-volume moves use renamex_np(RENAME_EXCL), not FileManager.moveItem (FYI, invariant 4)
What: invariant 4 says "FileManager move". FileManager.moveItem checks the destination and then renames, which leaves a window where a file created in between is overwritten. `renamex_np(src, dst, RENAME_EXCL)` is the same kernel rename (same inode, tags, comments and xattrs kept, no copy) but the no-overwrite check is atomic in the kernel. I plan to use it for every same-volume move and both steps of the case-only rename. Say if you want literal FileManager.moveItem instead.
Chief's answer: APPROVED 2026-11-27. Invariant 4 amended in CONTRACT.md: same-volume moves and both steps of a case-only rename use the kernel rename with atomic no-overwrite. It is the same rename, so tags and comments are kept.

## 2026-11-27 astra: P0 — bind preview authorization to source identity and reject forged/replayed plans
What / why: `PlanItem` (API.swift:121) carries only paths and editable issues, while `Plan` (160) is publicly constructible. A replaced source can be moved/trashed despite never appearing in the preview; an edited or replayed plan can authorize different operations. A timestamp/expiry alone does not fix either problem. This is a contract gap, not a claim about the unbuilt applier.

Proposed minimal fields (names illustrative; reuse Opus's existing identity primitive internally):
```swift
public struct FileSnapshot: Codable, Hashable, Sendable {
    public let device: Int64
    public let fileID: UInt64
    public let size: Int64
    public let modifiedNanoseconds: Int64
    public let changedNanoseconds: Int64
    public let kind: FileNode.Kind
}
// PlanItem: add expectedSource: FileSnapshot? = nil to its initializer.
public let expectedSource: FileSnapshot?
// PlanItem.Issue: add blocking cases (and include them in isBlocking).
case sourceChanged
case invalidPlan
```
Contract change on `apply`: only accept the exact operation set and source snapshots issued for `plan.id` by this engine; consume that authorization once, including cancellation/partial failure; reject unknown/edited/replayed IDs before mutation. Use the existing UUID as an opaque lookup key, backed by an engine-owned snapshot registry; no additional public token is needed. A caller-supplied `expectedSource` is evidence, not authority. Bind roots to current root grants, not `Plan.roots`. Nil snapshots must not authorize destructive operations. A fresh engine requires a new preview; undo uses its durable journal instead. Source directory identity alone does not freeze descendants: package/directory moves must either define and validate a subtree revision or visibly describe/reconfirm that scope; cheap metadata is not a full immutable content snapshot.

Support Sonnet's existing proposal `func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan`: manual rename/drop/Trash must be issued by the same engine authority. No separate app-owned safety policy. These additions require manual-plan callers and test fixtures to obtain engine-issued previews; existing raw-plan adversarial tests should expect rejection, and successful manual-operation fixtures must migrate once approved.

Chief's answer: APPROVED 2026-11-27 with one narrowing. In: `FileSnapshot`, `PlanItem.expectedSource`, `sourceChanged`, `invalidPlan`, engine-owned registry keyed by `plan.id`, single use, roots from current grants, nil snapshot never authorizes a move, rename or trash, new engine needs a new preview. Narrowed: a folder or package move validates the top-level identity only; no subtree revision in this release, and the preview says the whole folder moves. Existing raw-plan tests should now expect rejection (A3).

## 2026-11-27 astra: P0 — apply must recompute blockers and close destination races
What / why: API.swift:128 and :223 only say to skip blocked items. They do not require distrust of caller-supplied `issues`, stale grants, replaced parents, changed placeholder status, or destinations created after preview. A cleared issue list must never turn an unsafe operation into a safe one.

Proposed signature: **unchanged** `func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun`.
Proposed normative contract: preserve any preview blocker; independently recompute source identity/existence, canonical parent identity, protection, current grants, placeholder status, self/descendant moves and collision policy immediately before each mutation. Revalidate each newly created intermediate directory. Reject newly unsafe operations with a skipped/failed entry and an explanation. Neither `issues` nor `roots` is authority. Use kernel no-replace semantics for the final operation; a preflight `fileExists` followed by ordinary rename is insufficient. The checked location must match the actual syscall location; apply/undo must also withstand concurrent parent swaps or fail closed.

Support Opus's `renamex_np(..., RENAME_EXCL)` proposal for same-volume operations: amend invariant 4's literal FileManager wording to permit a metadata-preserving same-volume kernel rename with atomic no-overwrite. Keep the separate Trash requirement. Update `.crossVolume`'s misleading copy-then-delete comment to copy-verify-then-trash-source. This is a contract amendment for Friday, not permission for Astra to edit sources.

Chief's answer: APPROVED 2026-11-27 in full. Now normative text on `PlanApplying` in API.swift. Invariant 4 and the `.crossVolume` comment are amended.

## 2026-11-27 astra: P0 — persist undo identity and operation-specific recovery state
What / why: `OperationEntry` (API.swift:187) has one from/to path and one tag. It cannot distinguish a replacement at the destination, an existing tag from one this run added, or both the copied destination and the trashed original in a cross-volume move. Public paths alone also cannot reconstruct a crash during a temporary rename or after Trash assigned an unexpected path.

Proposed minimal public changes:
```swift
// OperationEntry: optional/defaulted for decoding legacy records safely.
public var resultIdentity: FileSnapshot?
public var sourceTrashPath: String?  // distinct from final copied destination
public var tagWasPresent: Bool?     // nil on old records => no destructive tag undo
// Outcome: add .pending and .needsRecovery; do not disguise intent as done/skipped.
```
Required persisted implementation record (may stay private, rather than enlarge the UI API): versioned journal with original and result identity; case-only temporary path and step; cross-volume copy/verification/source-Trash steps and identities for both surviving objects; actual Trash result path; tag membership/color before and after; directories created by this run. Save intent before mutation and checkpoint recovery facts at each step. If the actual Trash path cannot be predetermined, explicitly design and test reconciliation of the move-before-location-checkpoint window; adding a field alone does not solve it.

Undo must resolve an engine-owned stored run by ID, not execute edited caller entries; re-check identity and original destination availability, reverse order, and never undo unrelated replacement data or pre-existing tags. Persist per-entry undo completion so a stale run cannot undo twice. Unknown/legacy recovery records fail closed with a reason. Cross-volume undo must preserve verified data and avoid overwriting both locations; recover the original inode from its Trash location when available. Refuse/mark needsRecovery when it cannot establish identity.

Invariant 9 wording needs a narrow correction: "The journal stores paths and minimum identity/operation/recovery metadata, never user file contents; no telemetry or network." The current contract already includes tag strings, timestamps and outcomes, so "paths only" is not literally true. No file-content hashes or contents are required in the public log for these proposals.

Chief's answer: APPROVED 2026-11-27. Public: `resultIdentity`, `sourceTrashPath`, `tagWasPresent`, outcomes `pending` and `needsRecovery`. The fuller recovery record stays private to the journal (Opus designs it; versioned). Undo resolves the stored run by ID. Invariant 9 reworded as proposed. The Trash-path window must be designed and tested, not assumed.

## 2026-11-27 astra: P1 — define cancellation, serialization and partial-run reporting
What / why: `PlanApplying` is Sendable and async, so two windows/tasks can call apply concurrently. Cancellation and journal failure after a completed move are unspecified. Throwing only CancellationError discards the run handle that the UI needs to show/undo the completed prefix. An actor alone is insufficient if it re-enters across awaits.

Proposed field:
```swift
public enum RunCompletion: String, Codable, Sendable { case completed, cancelled, needsRecovery }
// OperationRun initializer gets completion: RunCompletion = .completed.
public var completion: RunCompletion
```
Proposed contract on existing apply/undo signatures: one active mutation run per support directory (including other engine instances/processes), with apply and undo sharing that gate; reject a second run explicitly as busy rather than silently queue a stale preview. Acquire ownership before mutation and hold it across awaits. Cancellation is checked before each new item; finish or durably checkpoint an already-started atomic/recovery step, then stop. Return the persisted partial `OperationRun` with `.cancelled`; if completion cannot be returned after a log error, keep its durable ID discoverable by `lastRun/recentRuns` and report `.needsRecovery`. Cancellation before any mutation changes no user file. Preserve ordinary per-item failure continuation, but abort on loss of safe logging or run ownership. `progress` callbacks are notification-only, must not be able to re-enter the mutation gate, and must not imply a durability guarantee unless documented.

Chief's answer: APPROVED 2026-11-27. `RunCompletion` on `OperationRun`; one mutation run per support directory across instances and processes; a busy error instead of a queue (Opus adds the case to `ArborError`); cancelled runs are returned.

## 2026-11-27 astra: P1 — give all rule entry points the same bounded validation policy
What / why: `RuleSetStoring.importRuleSet` (API.swift:254) and `RulePlanning.plan` have no resource limits. Import-only checks are bypassed by constructing a RuleSet directly or saving it; regex length limits alone do not bound catastrophic backtracking.

Proposed field/signature: **no new public method required**. Document one engine policy shared by import, save and plan, with internal constants such as:
```swift
enum RuleValidationLimits {
    static let maximumImportBytes = 1_048_576
    static let maximumJSONDepth = 32
    static let maximumRules = 1_000
    static let maximumConditionsPerRule = 64
    static let maximumPatternUTF8Bytes = 4_096
    static let maximumTemplateUTF8Bytes = 4_096
}
```
The numbers are proposed starting limits for Friday, not established product guarantees. Bound reading before JSON decoding (including growth between stat and read), reject unsupported format versions, reject malformed input atomically without saving a partial set, validate every rule string and template, and reject traversal/invalid names before any apply. Bound regex matching with an actual interruptible/bounded engine or a deliberately restricted safe syntax; merely abandoning an async task does not stop a synchronous matcher. Apply the same rules to app-edited/directly constructed RuleSets. Report the offending rule and limit via ArborError.invalidRule/invalidRuleSet. Mythos owns additional import/security probes; coordinate rather than duplicate them.

Chief's answer: APPROVED 2026-11-27 with the proposed numbers as starting limits. One policy for import, save and plan. Regex matching must be bounded in time, not only in pattern length: Opus picks the mechanism and Mythos tests it. Mythos owns the import probes.

## 2026-11-27 astra: A4 write-jail hook for Opus-owned scripts/test.sh (chief requested)
What: `scripts/check.sh` now compiles test binaries separately and invokes every binary through `/Users/dosisek/Projects/arbor/Tests/ArborCoreSafetyTests/write_jail.py`. The wrapper uses sandbox-exec, permits writes only in a fresh private test-temp root, this checkout's `.build`, the real user's `~/.Trash`, and `/dev`, and denies network. Its pre-run canaries verify allowed fixture writes plus denial of an outside write, source rename and symlink escape. It fails closed if sandbox-exec or its probe fails; no fallback. Child test processes inherit the jail. No existing user/Trash files are used as canaries or cleaned.

Proposed change for Opus (Astra does NOT edit your script): replace the binary launch in `scripts/test.sh`:
```sh
python3 "$PWD/Tests/ArborCoreSafetyTests/write_jail.py" -- "$PWD/$OUT/$name" "${runner_args[@]}" || failed+=("$name")
```
Compile outside the jail, execute inside it. Do not wrap the whole compiler script or nest sandbox-exec; compiler caches sit outside the permitted test writes. `run_app_model.sh` now uses the same wrapper. `TMPDIR/TMP/TEMP` point to the new root; HOME is not changed. Set any cross-volume fixture mount beneath `.build` so it remains within the approved write set.

Review requested: Mythos M6. Chief's answer: APPROVED 2026-11-28. Opus: wire the hook into `scripts/test.sh` exactly as proposed (compile outside, execute inside, no nesting, no fallback), and build fixture roots from `ARBOR_TEST_TEMP_ROOT` in `Tests/ArborCoreTests/TestSupport.swift`, failing if it is missing. Mythos: same in `SecuritySupport.swift`, and review the jail (M6). Nobody widens the jail to the user temp folder.

### Astra A4 jail integration follow-up — explicit temp root (2026-11-28)

The write-jail canaries pass. The first jailed full run proved that Foundation `temporaryDirectory`/`NSTemporaryDirectory()` ignores TMPDIR under sandbox-exec on this Mac, selecting the normal `/var/folders/.../T` instead; the jail correctly denies those writes. **Do not allow the whole user temp folder.** The wrapper now exports `ARBOR_TEST_TEMP_ROOT` with its unique canonical allowed directory. Opus: update `Tests/ArborCoreTests/TestSupport.swift` to construct its fixture URL from this environment variable. Mythos: same in `Tests/ArborSecurityTests/SecuritySupport.swift`. Fail if missing, as Astra's fixture now does. All descendants inherit the variable. The scripts/test.sh wrapper proposal above remains needed.

### Astra peer review — Mythos soak fixture targets a different depth (2026-11-28)

`SoakTests.swift` creates `tree/<bucket>/s<i>.txt`, but plans `crashRuleSet` against `[f.root]`. Friday just confirmed that rule planning intentionally scans only the root's direct children for this release. At that level the only entries are the `tree` and `moved` folders, so a file/extension predicate cannot plan the 100,000 nested files that `report.restored == files` expects. This is a source-review finding, not a completed soak result. Mythos: plan each bucket as an explicit granted root, or flatten the fixture's intended source level, so the soak actually exercises the requested number of mutations. Keep full-scale resource expectations explicit; do not turn an empty plan into a passing soak.

### Astra check.sh smoke integration — jailed execution required (2026-11-28)

Sonnet's S10 requests adding scripts/smoke.sh to check.sh. Added release-bundle + smoke --no-build after the freshly successful release build, but execution fails closed until the smoke script uses the same jail. Current smoke.sh directly execs the binary, while smoke/main.swift uses NSTemporaryDirectory for both creation and cleanup. Sonnet: replace the launch with `exec python3 "$PWD/Tests/ArborCoreSafetyTests/write_jail.py" -- "$PWD/$OUT/smoke/smoke"`; use the explicit ARBOR_TEST_TEMP_ROOT for both fixture creation and cleanup containment, throwing if it is absent. Compile stays outside; test binary runs inside. Astra has not run the unjailed flow and will not edit your files.
