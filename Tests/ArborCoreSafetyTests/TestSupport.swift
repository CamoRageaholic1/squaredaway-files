import Foundation
import Testing
@testable import ArborCore

// Live factory landed in cb0b006. Execute these tests only through the write-jail runner.
enum SafetyRuntime {
    static let engineAvailable = true
    static func engine(supportDirectory: URL) throws -> ArborEngine {
        ArborEngine.live(supportDirectory: supportDirectory)
    }
}

enum FixtureError: Error { case engineNotLanded, missingSummary, missingWriteJail }

/// Each test owns an isolated tree. No fixture points at a user's existing files.
final class SafetyFixture: @unchecked Sendable {
    let base: URL
    let root: URL
    let support: URL
    let outside: URL
    let fm = FileManager.default

    init() throws {
        // Foundation ignores TMPDIR under sandbox-exec on this Mac. Never broaden the jail to
        // the entire user temp folder: select the runner's dedicated root explicitly.
        guard let temp = ProcessInfo.processInfo.environment["ARBOR_TEST_TEMP_ROOT"] else {
            throw FixtureError.missingWriteJail
        }
        base = URL(fileURLWithPath: temp, isDirectory: true).resolvingSymlinksInPath()
            .appendingPathComponent("ArborSafety-\(UUID().uuidString)").standardizedFileURL
        root = base.appendingPathComponent("root")
        support = base.appendingPathComponent("support")
        outside = base.appendingPathComponent("outside")
        for url in [root, support, outside] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    deinit { try? fm.removeItem(at: base) } // Test fixture cleanup only; never engine behavior.

    func file(_ name: String, _ text: String = "payload", under directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(name)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func live() async throws -> ArborEngine {
        let engine = try SafetyRuntime.engine(supportDirectory: support)
        try await engine.roots.addRoot(root)
        return engine
    }

    func content(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
    func exists(_ url: URL) -> Bool {
        // lstat-like existence: a dangling symlink is still an item.
        (try? fm.attributesOfItem(atPath: url.path)) != nil
    }

    func item(_ op: PlanItem.Op, issues: [PlanItem.Issue] = []) -> PlanItem {
        PlanItem(ruleID: UUID(), ruleName: "Adversarial manual preview", op: op, issues: issues)
    }

    func apply(_ engine: ArborEngine, _ items: [PlanItem],
               progress: @escaping @Sendable (ApplyProgress) -> Void = { _ in }) async throws -> OperationRun {
        // Legitimate fixtures obtain authority from the manual planner. Never hand-build a successful plan.
        // An adversarial caller-owned plan must bypass this helper and call applier.apply directly.
        let preview = try await engine.planner.plan(manual: items.map(\.op), roots: [root])
        return try await engine.applier.apply(preview, progress: progress)
    }

    func plan(_ engine: ArborEngine, _ action: RuleAction,
              conditions: [Condition] = [.isKind(.file)]) async throws -> Plan {
        try await engine.planner.plan(ruleSet: RuleSet(name: "Safety", rules: [
            Rule(name: "Safety", conditions: conditions, action: action)
        ]), roots: [root])
    }

    /// Includes bytes, link text, permissions, mtime and empty directories, without following links.
    func snapshot(_ directory: URL? = nil) throws -> [String: SnapshotEntry] {
        let start = directory ?? base
        var result: [String: SnapshotEntry] = [:]
        func visit(_ url: URL, _ relative: String) throws {
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let type = attrs[.type] as? FileAttributeType
            let link = type == .typeSymbolicLink ? try fm.destinationOfSymbolicLink(atPath: url.path) : nil
            let bytes = type == .typeRegular ? try Data(contentsOf: url) : nil
            result[relative] = SnapshotEntry(type: type?.rawValue ?? "?", bytes: bytes, link: link,
                permissions: (attrs[.posixPermissions] as? NSNumber)?.intValue,
                modified: attrs[.modificationDate] as? Date)
            if type == .typeDirectory {
                for child in try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                    try visit(child, relative + "/" + child.lastPathComponent)
                }
            }
        }
        try visit(start, ".")
        return result
    }
}

struct SnapshotEntry: Equatable {
    let type: String
    let bytes: Data?
    let link: String?
    let permissions: Int?
    let modified: Date?
}

func finalSummary(_ engine: ArborEngine, _ folder: URL) async throws -> FolderSummary {
    var last: FolderSummary?
    for try await summary in engine.scanner.summarize(folder) { last = summary }
    return try #require(last)
}

func operationSource(_ op: PlanItem.Op) -> URL {
    switch op {
    case .move(let from, _), .rename(let from, _): return from
    case .addTag(let url, _), .trash(let url): return url
    }
}

/// Ignore run IDs and timestamps when comparing two independently computed previews.
func equivalentPlans(_ lhs: Plan, _ rhs: Plan) -> Bool {
    lhs.roots == rhs.roots && lhs.items.count == rhs.items.count && zip(lhs.items, rhs.items).allSatisfy {
        $0.op == $1.op && $0.ruleID == $1.ruleID && $0.ruleName == $1.ruleName && $0.issues == $1.issues
    }
}
