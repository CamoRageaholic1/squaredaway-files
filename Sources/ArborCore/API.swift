import Foundation

// =============================================================================
// ArborCore public contract.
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
    /// Recursive size + count, streamed. Cancellable by cancelling the consuming task. Skips packages' insides? No:
    /// packages count as one item with their on-disk size; their insides are not enumerated.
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
        // warnings
        case caseOnlyRename                   // needs the two-step rename
        case crossVolume                      // copy-then-delete semantics, slow, can fail halfway
        case noChange
        public var isBlocking: Bool {
            switch self {
            case .destinationExists, .destinationInsideSource, .outsideGrantedRoot,
                 .protectedPath, .iCloudNotDownloaded, .sourceMissing: return true
            case .caseOnlyRename, .crossVolume, .noChange: return false
            }
        }
    }
    public var id: UUID
    public var ruleID: UUID
    public var ruleName: String
    public var op: Op
    public var issues: [Issue]
    public var isBlocked: Bool { issues.contains(where: \.isBlocking) }
    public init(id: UUID = UUID(), ruleID: UUID, ruleName: String, op: Op, issues: [Issue] = []) {
        self.id = id; self.ruleID = ruleID; self.ruleName = ruleName; self.op = op; self.issues = issues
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
    public enum Outcome: String, Codable, Hashable, Sendable { case done, skipped, failed, undone }
    public var id: UUID
    public var kind: String                // "move" | "rename" | "addTag" | "trash"
    public var fromPath: String
    public var toPath: String?             // destination, or the Trash location for trash
    public var tag: String?
    public var outcome: Outcome
    public var message: String?
    public init(id: UUID = UUID(), kind: String, fromPath: String, toPath: String? = nil,
                tag: String? = nil, outcome: Outcome, message: String? = nil) {
        self.id = id; self.kind = kind; self.fromPath = fromPath; self.toPath = toPath
        self.tag = tag; self.outcome = outcome; self.message = message
    }
}

public struct OperationRun: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var ruleSetName: String
    public var entries: [OperationEntry]
    public var isUndone: Bool
    public init(id: UUID = UUID(), date: Date = Date(), ruleSetName: String,
                entries: [OperationEntry], isUndone: Bool = false) {
        self.id = id; self.date = date; self.ruleSetName = ruleSetName
        self.entries = entries; self.isUndone = isUndone
    }
}

public struct UndoReport: Sendable {
    public var restored: Int
    public var skipped: [OperationEntry]   // could not be restored (moved again, missing, destination now occupied)
    public init(restored: Int, skipped: [OperationEntry]) { self.restored = restored; self.skipped = skipped }
}

public protocol PlanApplying: Sendable {
    /// Writes the intent to the operation log BEFORE touching the disk, uses FileManager moves only
    /// (keeps tags and comments), never deletes (Trash only), skips blocked items, never stops the whole run
    /// on one failure, and returns the finished run.
    func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun
}

public protocol OperationUndoing: Sendable {
    func lastRun() async throws -> OperationRun?
    func recentRuns(limit: Int) async throws -> [OperationRun]
    /// Reverses the run in reverse order. Never overwrites: if the original spot is occupied, the entry is reported as skipped.
    func undo(_ run: OperationRun) async throws -> UndoReport
}

// MARK: - Root access (security-scoped bookmarks)

public protocol RootAccessing: Sendable {
    /// Call with a URL the user picked in NSOpenPanel. Persists a security-scoped bookmark.
    func addRoot(_ url: URL) async throws
    func removeRoot(_ url: URL) async throws
    /// Resolves stored bookmarks (refreshing stale ones). Starts access; balanced by `stopAccessingAll()`.
    func restoreRoots() async throws -> [URL]
    func stopAccessingAll() async
}

// MARK: - Rule set import / export (JSON)

public protocol RuleSetStoring: Sendable {
    func loadAll() async throws -> [RuleSet]
    func save(_ ruleSet: RuleSet) async throws
    func delete(_ ruleSet: RuleSet) async throws
    func export(_ ruleSet: RuleSet, to url: URL) async throws
    func importRuleSet(from url: URL) async throws -> RuleSet
}

// MARK: - Facade

/// One object the app holds. `ArborEngine.live(supportDirectory:)` is implemented by Opus in ArborEngine.swift.
public struct ArborEngine: Sendable {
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
