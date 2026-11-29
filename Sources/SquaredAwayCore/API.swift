import Foundation

// =============================================================================
// SquaredAwayCore public contract.
//
// Owner: the chief of staff (Friday). Opus implements it, Sonnet builds the UI
// on it, Astra writes adversarial tests against it. Do NOT change a signature
// here without adding an entry to docs/CHANGES.md first; the chief arbitrates.
// New public types are fine in new files. Implementations live in other files.
// =============================================================================

// MARK: - Tree

public struct FileNode: Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case file
        case folder
        /// .app, .photoslibrary, .xcodeproj, .bundle, ... Treated as ONE file, never descended into.
        case package
        /// Never followed by default.
        case symlink
    }

    /// Standardized file URL. Identity of the node.
    public let id: URL
    public var url: URL { id }
    public var name: String
    public var kind: Kind
    /// Files: byte size. Folders: nil until a summary has been computed.
    public var size: Int64?
    /// Folders: recursive item count once summarized, else nil.
    public var itemCount: Int?
    public var modified: Date?
    public var tags: [String]
    /// iCloud Drive item that is not downloaded. Reading it triggers a download, so the engine never reads these.
    public var isICloudPlaceholder: Bool
    /// True for folders that can be expanded (kind == .folder).
    public var isExpandable: Bool { kind == .folder }

    public init(id: URL, name: String, kind: Kind, size: Int64? = nil, itemCount: Int? = nil,
                modified: Date? = nil, tags: [String] = [], isICloudPlaceholder: Bool = false) {
        self.id = id; self.name = name; self.kind = kind; self.size = size
        self.itemCount = itemCount; self.modified = modified; self.tags = tags
        self.isICloudPlaceholder = isICloudPlaceholder
    }
}

public struct FolderSummary: Hashable, Sendable {
    public var url: URL
    public var totalSize: Int64
    public var itemCount: Int
    /// false while still counting; the last element of the stream has isFinal == true.
    public var isFinal: Bool
    public init(url: URL, totalSize: Int64, itemCount: Int, isFinal: Bool) {
        self.url = url; self.totalSize = totalSize; self.itemCount = itemCount; self.isFinal = isFinal
    }
}

public protocol TreeScanning: Sendable {
    /// ONE level of children, lazily. Applies the ignore list (.DS_Store, ._*, Time Machine folders),
    /// marks packages, does not follow symlinks, prefetches resource keys in one pass.
    func children(of folder: URL) async throws -> [FileNode]
    /// Recursive size + count, streamed. Cancellable by cancelling the consuming task.
    /// A package counts as ONE item. The walk never enters it; its size is the allocated bytes of its interior,
    /// read from metadata only (never opened, listed into the tree, or followed). Ordinary files count byte length.
    func summarize(_ folder: URL) -> AsyncThrowingStream<FolderSummary, Error>
}

// MARK: - Rules

public enum Condition: Codable, Hashable, Sendable {
    case extensionIn([String])          // lowercase, no leading dot
    case nameContains(String)           // case-insensitive
    case nameGlob(String)               // fnmatch-style, case-insensitive
    case nameRegex(String)
    case sizeAtLeast(Int64)             // bytes
    case sizeAtMost(Int64)
    case olderThan(days: Int)           // by modification date
    case newerThan(days: Int)
    case hasTag(String)
    case isKind(FileNode.Kind)
}

public enum MatchMode: String, Codable, Hashable, Sendable { case all, any }

public enum RuleAction: Codable, Hashable, Sendable {
    /// Destination folder. Absolute, or relative to the root being organized.
    /// Tokens: {year} {month} {day} {ext} {parent}.
    case move(toFolder: String)
    /// Rename template. Tokens: {name} {ext} {year} {month} {day} {seq} {parent}.
    case rename(template: String)
    case addTag(String)
    /// Trash only. The engine has no code path that deletes outright.
    case moveToTrash
}

public struct Rule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var matchMode: MatchMode
    public var conditions: [Condition]
    public var action: RuleAction
    public init(id: UUID = UUID(), name: String, isEnabled: Bool = true, matchMode: MatchMode = .all,
                conditions: [Condition], action: RuleAction) {
        self.id = id; self.name = name; self.isEnabled = isEnabled
        self.matchMode = matchMode; self.conditions = conditions; self.action = action
    }
}

public struct RuleSet: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var rules: [Rule]          // first matching rule wins per file
    public init(id: UUID = UUID(), name: String, rules: [Rule]) {
        self.id = id; self.name = name; self.rules = rules
    }
}

// MARK: - Plan (dry run)

/// Identity of a file at preview time. Evidence the engine re-checks at apply time, never authority by itself.
/// Cheap metadata only: it is not a content hash and does not freeze a folder's descendants.
/// `volume` (contract change 2026-11-28, AS-051/AS-052): the UUID of the volume the item is on, read in the same
/// observation as `fileID`. An item is the same item only by `volume` AND `fileID`; `device` is the number this
/// mount happens to have (it changes when a disk is plugged in again, and is handed to another disk). A snapshot
/// without a volume (encoded before this field, or from a volume that reports none) never matches anything.
public struct FileSnapshot: Codable, Hashable, Sendable {
    public let device: Int64
    public let fileID: UInt64
    public let size: Int64
    public let modifiedNanoseconds: Int64
    public let changedNanoseconds: Int64
    public let kind: FileNode.Kind
    public let volume: UUID?
    public init(device: Int64, fileID: UInt64, size: Int64, modifiedNanoseconds: Int64,
                changedNanoseconds: Int64, kind: FileNode.Kind, volume: UUID? = nil) {
        self.device = device; self.fileID = fileID; self.size = size
        self.modifiedNanoseconds = modifiedNanoseconds; self.changedNanoseconds = changedNanoseconds; self.kind = kind
        self.volume = volume
    }
}

public struct PlanItem: Identifiable, Hashable, Sendable {
    public enum Op: Hashable, Sendable {
        case move(from: URL, to: URL)
        case rename(from: URL, to: URL)
        case addTag(url: URL, tag: String)
        case trash(url: URL)
    }
    /// Anything in `blocking` makes the item skipped at apply time. `warnings` are shown but do not block.
    public enum Issue: Hashable, Sendable {
        // blocking
        case destinationExists(URL)
        case destinationInsideSource          // moving a folder into itself
        case outsideGrantedRoot               // no security-scoped access
        case protectedPath                    // system / home-root guard list
        case iCloudNotDownloaded
        case sourceMissing
        case sourceChanged                    // the file at the source is not the one that was previewed
        case invalidPlan                      // plan not issued by this engine, edited, already used, or expired
        /// The rule matched this item but the change can never be made (name over 255 bytes, a name that is or
        /// renders as "." or "..", a tag on a link or special file, ...). Shown blocked with the engine's own
        /// sentence. A matched item is NEVER left out of a preview: both planners return it with this issue.
        case cannotApply(reason: String)
        // warnings
        case caseOnlyRename                   // needs the two-step rename
        case crossVolume                      // copy, verify, then trash the source: slow, can fail halfway
        case noChange
        public var isBlocking: Bool {
            switch self {
            case .destinationExists, .destinationInsideSource, .outsideGrantedRoot,
                 .protectedPath, .iCloudNotDownloaded, .sourceMissing,
                 .sourceChanged, .invalidPlan, .cannotApply: return true
            case .caseOnlyRename, .crossVolume, .noChange: return false
            }
        }
    }
    public var id: UUID
    public var ruleID: UUID
    public var ruleName: String
    public var op: Op
    public var issues: [Issue]
    /// What the planner saw at the source. nil never authorizes a move, rename or trash.
    public var expectedSource: FileSnapshot?
    public var isBlocked: Bool { issues.contains(where: \.isBlocking) }
    public init(id: UUID = UUID(), ruleID: UUID, ruleName: String, op: Op, issues: [Issue] = [],
                expectedSource: FileSnapshot? = nil) {
        self.id = id; self.ruleID = ruleID; self.ruleName = ruleName; self.op = op; self.issues = issues
        self.expectedSource = expectedSource
    }
}

public struct Plan: Identifiable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var roots: [URL]
    public var items: [PlanItem]
    public init(id: UUID = UUID(), createdAt: Date = Date(), roots: [URL], items: [PlanItem]) {
        self.id = id; self.createdAt = createdAt; self.roots = roots; self.items = items
    }
}

public protocol RulePlanning: Sendable {
    /// PURE with respect to the file system: reads metadata, writes nothing, ever.
    /// Resolves conflicts between rules (first match wins) and between items (two files to one destination).
    func plan(ruleSet: RuleSet, roots: [URL]) async throws -> Plan
    /// Same checks, same authority, for operations the user asked for directly (inline rename, drag and drop,
    /// Move to Trash). Pure like the rule planner. Items carry a fixed manual ruleID and a ruleName of
    /// "Rename", "Move" or "Move to Trash". The app must not keep its own safety policy for these.
    func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan
}

// MARK: - Apply and undo

public struct ApplyProgress: Sendable {
    public var completed: Int
    public var total: Int
    public var current: PlanItem?
    public init(completed: Int, total: Int, current: PlanItem?) {
        self.completed = completed; self.total = total; self.current = current
    }
}

public struct OperationEntry: Identifiable, Codable, Hashable, Sendable {
    /// `pending`: intent logged, not finished. `needsRecovery`: the engine cannot prove what state the file is in.
    public enum Outcome: String, Codable, Hashable, Sendable { case done, skipped, failed, undone, pending, needsRecovery }
    public var id: UUID
    public var kind: String                // "move" | "rename" | "addTag" | "trash"
    public var fromPath: String
    public var toPath: String?             // destination, or the Trash location for trash
    public var tag: String?
    public var outcome: Outcome
    public var message: String?
    /// Identity of the object the operation left behind, so undo restores that file and not a later replacement.
    public var resultIdentity: FileSnapshot?
    /// Cross-volume moves: where the ORIGINAL went in the Trash (distinct from `toPath`, the verified copy).
    public var sourceTrashPath: String?
    /// addTag: whether the tag was already there. nil (old records) means undo must not remove the tag.
    public var tagWasPresent: Bool?
    public init(id: UUID = UUID(), kind: String, fromPath: String, toPath: String? = nil,
                tag: String? = nil, outcome: Outcome, message: String? = nil,
                resultIdentity: FileSnapshot? = nil, sourceTrashPath: String? = nil, tagWasPresent: Bool? = nil) {
        self.id = id; self.kind = kind; self.fromPath = fromPath; self.toPath = toPath
        self.tag = tag; self.outcome = outcome; self.message = message
        self.resultIdentity = resultIdentity; self.sourceTrashPath = sourceTrashPath; self.tagWasPresent = tagWasPresent
    }
}

public enum RunCompletion: String, Codable, Hashable, Sendable { case completed, cancelled, needsRecovery }

public struct OperationRun: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var ruleSetName: String
    public var entries: [OperationEntry]
    public var isUndone: Bool
    /// A cancelled run is still returned (never thrown away) so the UI can show and undo the finished part.
    public var completion: RunCompletion
    public init(id: UUID = UUID(), date: Date = Date(), ruleSetName: String,
                entries: [OperationEntry], isUndone: Bool = false, completion: RunCompletion = .completed) {
        self.id = id; self.date = date; self.ruleSetName = ruleSetName
        self.entries = entries; self.isUndone = isUndone; self.completion = completion
    }
}

public struct UndoReport: Sendable {
    public var restored: Int
    public var skipped: [OperationEntry]   // could not be restored (moved again, missing, destination now occupied)
    /// Paths of empty folders this run had created and undo moved to the Trash (never a folder that existed before
    /// the run, never a non-empty one). The app tells the user; nothing disappears silently.
    public var removedFolders: [String]
    public init(restored: Int, skipped: [OperationEntry], removedFolders: [String] = []) {
        self.restored = restored; self.skipped = skipped; self.removedFolders = removedFolders
    }
}

public protocol PlanApplying: Sendable {
    /// NORMATIVE (see docs/CHANGES.md, approved 2026-11-27):
    /// - Authority: accepts only a plan this engine instance issued, matched by `plan.id` against an engine-owned
    ///   registry of the exact operations and source snapshots. One use only, including after cancel or partial
    ///   failure. Unknown, edited or replayed plans are rejected before any change (`invalidPlan`). A new engine
    ///   instance needs a new preview. `plan.issues`, `plan.roots` and `expectedSource` from the caller are never
    ///   authority: roots come from current grants.
    /// - Re-check immediately before EACH change: source identity and existence, canonical parent identity,
    ///   protected paths, current grants, placeholder status, self/descendant moves, destination absence. Preserve
    ///   every preview blocker; add new ones; newly unsafe items become skipped/failed entries with a reason.
    /// - Mutation: intent is durably logged BEFORE the first change. Same-volume moves and both steps of a
    ///   case-only rename use the kernel rename with atomic no-overwrite (renamex_np RENAME_EXCL): same inode,
    ///   tags and comments kept. Cross-volume: copy, verify, then TRASH the source. Never delete. Never overwrite.
    ///   A folder or package move validates the top-level identity only; its contents move with it.
    /// - One active mutation run (apply or undo) per support directory, across engine instances and processes.
    ///   A second caller gets an explicit busy error, never a silent queue.
    /// - Cancellation is checked before each new item; a started step is finished or durably checkpointed. The
    ///   partial run is RETURNED with `completion == .cancelled`. One item failing never stops the run; losing the
    ///   ability to log safely does (`needsRecovery`, still discoverable through `recentRuns`).
    /// - `progress` is notification only and must not be able to re-enter the mutation gate.
    func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun
}

public protocol OperationUndoing: Sendable {
    func lastRun() async throws -> OperationRun?
    func recentRuns(limit: Int) async throws -> [OperationRun]
    /// Reverses the run in reverse order. Never overwrites: if the original spot is occupied, the entry is reported as skipped.
    /// Resolves the engine's own stored run by `run.id`; entries passed in by the caller are never executed.
    /// Re-checks `resultIdentity` so it never moves a later replacement, never removes a tag that was already there,
    /// records per-entry undo completion so a run cannot be undone twice, and fails closed (skipped, with a reason)
    /// on records it cannot prove.
    func undo(_ run: OperationRun) async throws -> UndoReport
    /// Read-only. Looks for each uncertain entry's item by identity; changes nothing, not even the journal.
    func recoveryReport(for run: OperationRun) async throws -> RecoveryReport
    /// Takes the run lease, looks again, and settles each entry that is now provable (found in exactly one place),
    /// so undo can act on it. Writes only the journal, never a user file. Undo still never acts on an unproven entry.
    func checkAgain(_ run: OperationRun) async throws -> RecoveryReport
    /// Read-only advice for the undo confirmation (approved 2026-11-28, docs/CHANGES.md S17.1a). Takes no lease,
    /// writes nothing (not even the journal) and never touches a user file. Resolves the STORED run by `run.id`;
    /// entries passed in by the caller are never used. Uses the same per-entry check as `undo`, so the two cannot
    /// disagree at the same moment; `undo` still re-checks every step when it acts.
    func undoPreview(for run: OperationRun) async throws -> UndoPreview
}

/// What `undo` would do to a run right now. The app shows `entries`, never its own copy of the run.
/// It is a check made at one moment, not a guarantee: `undo` re-checks every step when it acts. The engine blocks
/// what it can see will fail (place occupied, item gone or replaced, outside the added folders, a locked item or a
/// folder it may not change) and blocks when in doubt. It cannot see everything the system may refuse (access
/// lists, system protection, a disk that goes away), so the app must not word an unblocked entry as certain.
public struct UndoPreview: Sendable {
    public var runID: UUID
    /// The stored entries undo would act on now, in undo order (last change first).
    public var entries: [OperationEntry]
    /// Subset of `entries`, by entry id: one plain sentence why it cannot be put back right now.
    public var blocked: [UUID: String]
    public init(runID: UUID, entries: [OperationEntry], blocked: [UUID: String]) {
        self.runID = runID; self.entries = entries; self.blocked = blocked
    }
}

// MARK: - Recovery (runs the engine could not finish proving)

/// Where the engine found the items of a run that ended `needsRecovery`, by the identity it journaled before each
/// step. Read by the app so the user is told where things are, not just that something went wrong.
public struct RecoveryReport: Sendable {
    public struct Item: Identifiable, Sendable {
        public enum Place: Hashable, Sendable {
            case original(String)      // still where it was before the run: nothing happened to it
            case destination(String)   // where the run was taking it: the step finished
            case temporary(String)     // under one of the engine's own temporary names
            case trash(String)
            case notFound              // none of the known places (or the Trash could not be read)
        }
        public var id: UUID            // the entry id
        public var entry: OperationEntry
        public var places: [Place]     // every place the journaled identity was found; usually one
        public var explanation: String // one plain sentence: where it is and what can still be done
        /// True when Check Again can settle this entry from the one place it was found. For `.original` it settles
        /// as skipped (nothing happened, nothing to undo); otherwise as done, so Undo can then reverse it. Never true
        /// for `.notFound` or for more than one place. It does NOT mean "Undo will put something back".
        public var canUndoAfterCheck: Bool
        public init(id: UUID, entry: OperationEntry, places: [Place], explanation: String, canUndoAfterCheck: Bool) {
            self.id = id; self.entry = entry; self.places = places
            self.explanation = explanation; self.canUndoAfterCheck = canUndoAfterCheck
        }
    }
    public var runID: UUID
    public var items: [Item]           // only the uncertain entries (outcome needsRecovery or pending)
    public init(runID: UUID, items: [Item]) { self.runID = runID; self.items = items }
}

public extension OperationUndoing {
    /// Defaults so test doubles compile. Both are protocol REQUIREMENTS above, so a call through
    /// `any OperationUndoing` reaches the real undoer's implementation, never these.
    func recoveryReport(for run: OperationRun) async throws -> RecoveryReport {
        RecoveryReport(runID: run.id, items: [])
    }
    func checkAgain(_ run: OperationRun) async throws -> RecoveryReport {
        try await recoveryReport(for: run)
    }
    /// Fails closed: a double that cannot preview promises nothing (every entry is listed as blocked).
    func undoPreview(for run: OperationRun) async throws -> UndoPreview {
        let entries = Array(run.entries.reversed())
        return UndoPreview(runID: run.id, entries: entries,
                           blocked: Dictionary(entries.map { ($0.id, "Undo preview is not available.") },
                                               uniquingKeysWith: { first, _ in first }))
    }
}

// MARK: - Root access (security-scoped bookmarks)

public protocol RootAccessing: Sendable {
    /// Call with a URL the user picked in NSOpenPanel. Persists a security-scoped bookmark.
    func addRoot(_ url: URL) async throws
    func removeRoot(_ url: URL) async throws
    /// Resolves stored bookmarks (refreshing stale ones). Starts access; balanced by `stopAccessingAll()`.
    func restoreRoots() async throws -> [URL]
    func stopAccessingAll() async
    /// Roots that the last `restoreRoots()` refused or dropped (bookmark unreadable, folder gone, or it now
    /// resolves to a protected path), with a reason the app can show. Empty when everything was restored.
    func lastRestoreIssues() async -> [RootRestoreIssue]
}

public struct RootRestoreIssue: Hashable, Sendable {
    public var path: String
    public var reason: String
    public init(path: String, reason: String) { self.path = path; self.reason = reason }
}

public extension RootAccessing {
    /// Default so existing conformers keep compiling; the real `RootAccess` must override it.
    func lastRestoreIssues() async -> [RootRestoreIssue] { [] }
}

// MARK: - Rule set import / export (JSON)

/// One bounded validation policy is shared by import, save and plan (limits in the engine's RuleValidationLimits:
/// import size, JSON depth, rule and condition counts, pattern and template length). Regex matching must be bounded
/// in time, not just in pattern length. Bad input is rejected whole; nothing partial is saved.
public protocol RuleSetStoring: Sendable {
    /// Saved rule sets that the last `loadAll()` could not load (no longer valid, unreadable, wrong version), with a
    /// reason the app can show. A saved rule set never vanishes from the app without a word. Default is empty; the
    /// real store must override it.
    func lastLoadIssues() async -> [RuleSetLoadIssue]
    func loadAll() async throws -> [RuleSet]
    func save(_ ruleSet: RuleSet) async throws
    func delete(_ ruleSet: RuleSet) async throws
    func export(_ ruleSet: RuleSet, to url: URL) async throws
    func importRuleSet(from url: URL) async throws -> RuleSet
}

public struct RuleSetLoadIssue: Hashable, Sendable {
    public var fileName: String
    public var ruleSetName: String?
    public var reason: String
    public init(fileName: String, ruleSetName: String? = nil, reason: String) {
        self.fileName = fileName; self.ruleSetName = ruleSetName; self.reason = reason
    }
}

public extension RuleSetStoring {
    func lastLoadIssues() async -> [RuleSetLoadIssue] { [] }
}

// MARK: - Facade

/// One object the app holds. `SquaredAwayEngine.live(supportDirectory:)` is implemented by Opus in SquaredAwayEngine.swift.
public struct SquaredAwayEngine: Sendable {
    public var scanner: any TreeScanning
    public var planner: any RulePlanning
    public var applier: any PlanApplying
    public var undoer: any OperationUndoing
    public var roots: any RootAccessing
    public var ruleSets: any RuleSetStoring
    public init(scanner: any TreeScanning, planner: any RulePlanning, applier: any PlanApplying,
                undoer: any OperationUndoing, roots: any RootAccessing, ruleSets: any RuleSetStoring) {
        self.scanner = scanner; self.planner = planner; self.applier = applier
        self.undoer = undoer; self.roots = roots; self.ruleSets = ruleSets
    }
}
