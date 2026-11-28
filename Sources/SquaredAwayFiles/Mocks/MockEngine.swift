// DEBUG builds only: the in-memory mock engine never ships in a release build.
#if DEBUG
import Foundation
import SquaredAwayCore

/// An `SquaredAwayEngine` built from fakes over `MockFileSystem`. It exists so the UI can be built
/// before the real engine lands. It never writes to real files: anything outside `/SquaredAwayMock`
/// is browsed read-only and skipped at apply time.
final class MockEngine: Sendable {
    let fileSystem = MockFileSystem()
    let log = MockOperationLog()
    let rootStore = MockRootStore()
    let ruleStore = MockRuleSetStore()

    var engine: SquaredAwayEngine {
        SquaredAwayEngine(scanner: MockScanner(fs: fileSystem),
                    planner: MockPlanner(fs: fileSystem),
                    applier: MockApplier(fs: fileSystem, log: log),
                    undoer: MockUndoer(fs: fileSystem, log: log),
                    roots: rootStore,
                    ruleSets: ruleStore)
    }
}

// MARK: - Scanner

struct MockScanner: TreeScanning {
    let fs: MockFileSystem

    func children(of folder: URL) async throws -> [FileNode] {
        try await Task.sleep(nanoseconds: 60_000_000)   // feel like a disk
        return try await fs.children(of: folder.path)
    }

    func summarize(_ folder: URL) -> AsyncThrowingStream<FolderSummary, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var total: Int64 = 0
                    var count = 0
                    if MockFileSystem.isMock(folder.path) {
                        let sizes = try await fs.descendantSizes(folder.path)
                        for (i, s) in sizes.enumerated() {
                            total += s; count += 1
                            if i % 2_000 == 1_999 {
                                try Task.checkCancellation()
                                continuation.yield(FolderSummary(url: folder, totalSize: total, itemCount: count, isFinal: false))
                                try await Task.sleep(nanoseconds: 40_000_000)
                            }
                        }
                    } else {
                        let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isPackageKey],
                                                               options: [.skipsHiddenFiles, .skipsPackageDescendants])
                        while let u = e?.nextObject() as? URL {
                            try Task.checkCancellation()
                            total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                            count += 1
                            if count % 2_000 == 0 {
                                continuation.yield(FolderSummary(url: folder, totalSize: total, itemCount: count, isFinal: false))
                            }
                        }
                    }
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 150_000_000)
                    continuation.yield(FolderSummary(url: folder, totalSize: total, itemCount: count, isFinal: true))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Planner

struct MockPlanner: RulePlanning {
    let fs: MockFileSystem

    func plan(ruleSet: RuleSet, roots: [URL]) async throws -> Plan {
        var items: [PlanItem] = []
        var claimed: Set<String> = []
        var seq: [UUID: Int] = [:]
        let rules = ruleSet.rules.filter(\.isEnabled)
        let now = Date()
        for root in roots {
            for node in try await fs.walk(root.path) {
                try Task.checkCancellation()
                guard let rule = rules.first(where: { RuleMatcher.matches($0, node, now: now) }) else { continue }
                let parentURL = node.url.deletingLastPathComponent()
                let parent = parentURL.lastPathComponent
                var issues: [PlanItem.Issue] = []
                if node.isICloudPlaceholder { issues.append(.iCloudNotDownloaded) }
                if ProtectedPaths.isProtected(node.url) { issues.append(.protectedPath) }
                let op: PlanItem.Op
                switch rule.action {
                case .move(let template):
                    let rendered = RuleMatcher.render(template, node, parent: parent, seq: 0, now: now)
                    let folder = rendered.hasPrefix("/") ? URL(fileURLWithPath: rendered) : root.appendingPathComponent(rendered)
                    let dest = folder.appendingPathComponent(node.name)
                    op = .move(from: node.url, to: dest)
                    issues += await destinationIssues(from: node, to: dest, roots: roots, claimed: &claimed)
                case .rename(let template):
                    seq[rule.id, default: 0] += 1
                    let newName = RuleMatcher.render(template, node, parent: parent, seq: seq[rule.id]!, now: now)
                    let dest = parentURL.appendingPathComponent(newName)
                    op = .rename(from: node.url, to: dest)
                    issues += await destinationIssues(from: node, to: dest, roots: roots, claimed: &claimed)
                case .addTag(let tag):
                    op = .addTag(url: node.url, tag: tag)
                    if node.tags.contains(tag) { issues.append(.noChange) }
                case .moveToTrash:
                    op = .trash(url: node.url)
                }
                if !MockFileSystem.isMock(node.url.path) { issues.append(.outsideGrantedRoot) }
                items.append(PlanItem(ruleID: rule.id, ruleName: rule.name, op: op, issues: Array(Set(issues)).sorted { "\($0)" < "\($1)" }))
            }
        }
        return Plan(roots: roots, items: items)
    }

    // MARK: Manual operations (the mock stands in for the engine's manual planner)

    static let manualRuleID = UUID(uuidString: "A4B0A4B0-0000-4000-8000-00000000A4B0")!

    func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan {
        var items: [PlanItem] = []
        for op in ops {
            var issues: [PlanItem.Issue] = []
            let source: URL
            let name: String
            switch op {
            case .rename(let f, _): source = f; name = "Rename"
            case .move(let f, _): source = f; name = "Move"
            case .trash(let u): source = u; name = "Move to Trash"
            case .addTag(let u, _): source = u; name = "Tag"
            }
            let node = await fs.node(source.path)
            if node == nil { issues.append(.sourceMissing) }
            if ProtectedPaths.isProtected(source) || roots.contains(source) { issues.append(.protectedPath) }
            if !Self.isInside(source, roots) { issues.append(.outsideGrantedRoot) }
            if node?.isICloudPlaceholder == true, !isTrash(op) { issues.append(.iCloudNotDownloaded) }
            if let node, let dest = op.destination {
                var claimed: Set<String> = []
                issues += await destinationIssues(from: node, to: dest, roots: roots, claimed: &claimed)
                if case .move = op, !Self.isInside(dest, roots) { issues.append(.outsideGrantedRoot) }
            }
            var unique: [PlanItem.Issue] = []
            for i in issues where !unique.contains(i) { unique.append(i) }
            items.append(PlanItem(ruleID: Self.manualRuleID, ruleName: name, op: op, issues: unique))
        }
        return Plan(roots: roots, items: items)
    }

    private func isTrash(_ op: PlanItem.Op) -> Bool { if case .trash = op { return true } else { return false } }

    private static func isInside(_ url: URL, _ roots: [URL]) -> Bool {
        let p = url.standardizedFileURL.path
        return roots.contains { p.hasPrefix($0.standardizedFileURL.path + "/") }
    }

    private func destinationIssues(from node: FileNode, to dest: URL, roots: [URL], claimed: inout Set<String>) async -> [PlanItem.Issue] {
        var issues: [PlanItem.Issue] = []
        let src = node.url.path, dst = dest.path
        if src == dst { return [.noChange] }
        if src.lowercased() == dst.lowercased() {
            issues.append(.caseOnlyRename)
        } else if await fs.exists(dst) || claimed.contains(dst.lowercased()) {
            issues.append(.destinationExists(dest))
        }
        if node.kind == .folder, dst.lowercased().hasPrefix(src.lowercased() + "/") { issues.append(.destinationInsideSource) }
        if ProtectedPaths.isProtected(dest) { issues.append(.protectedPath) }
        claimed.insert(dst.lowercased())
        return issues
    }
}

enum RuleMatcher {
    static func matches(_ rule: Rule, _ node: FileNode, now: Date) -> Bool {
        guard !rule.conditions.isEmpty else { return false }
        switch rule.matchMode {
        case .all: return rule.conditions.allSatisfy { matches($0, node, now: now) }
        case .any: return rule.conditions.contains { matches($0, node, now: now) }
        }
    }

    static func matches(_ c: Condition, _ node: FileNode, now: Date) -> Bool {
        let name = node.name
        let ext = node.kind == .folder ? "" : (name as NSString).pathExtension.lowercased()
        switch c {
        case .extensionIn(let list): return list.contains(ext)
        case .nameContains(let s): return name.localizedCaseInsensitiveContains(s)
        case .nameGlob(let g): return fnmatch(g.lowercased(), name.lowercased(), 0) == 0
        case .nameRegex(let r):
            guard let re = try? NSRegularExpression(pattern: r) else { return false }
            return re.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
        case .sizeAtLeast(let b): return (node.size ?? -1) >= b && node.size != nil
        case .sizeAtMost(let b): return node.size.map { $0 <= b } ?? false
        case .olderThan(let d): return node.modified.map { now.timeIntervalSince($0) > Double(d) * 86_400 } ?? false
        case .newerThan(let d): return node.modified.map { now.timeIntervalSince($0) <= Double(d) * 86_400 } ?? false
        case .hasTag(let t): return node.tags.contains { $0.caseInsensitiveCompare(t) == .orderedSame }
        case .isKind(let k): return node.kind == k
        }
    }

    static func render(_ template: String, _ node: FileNode, parent: String, seq: Int, now: Date) -> String {
        let date = node.modified ?? now
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let base = node.kind == .folder ? node.name : (node.name as NSString).deletingPathExtension
        let ext = node.kind == .folder ? "" : (node.name as NSString).pathExtension
        let map: [String: String] = [
            "{name}": base, "{ext}": ext, "{parent}": parent,
            "{year}": String(format: "%04d", comps.year ?? 0),
            "{month}": String(format: "%02d", comps.month ?? 0),
            "{day}": String(format: "%02d", comps.day ?? 0),
            "{seq}": String(format: "%03d", seq),
        ]
        var out = template
        for (k, v) in map { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }
}

// MARK: - Apply and undo

actor MockOperationLog {
    private(set) var runs: [OperationRun] = []
    func append(_ run: OperationRun) { runs.append(run) }
    func replace(_ run: OperationRun) {
        if let i = runs.firstIndex(where: { $0.id == run.id }) { runs[i] = run }
    }
}

struct MockApplier: PlanApplying {
    let fs: MockFileSystem
    let log: MockOperationLog

    func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun {
        let ruleSetName = Set(plan.items.map(\.ruleName)).sorted().joined(separator: ", ")
        // Intent first: the run exists in the log before anything changes.
        var run = OperationRun(ruleSetName: ruleSetName.isEmpty ? "Manual" : ruleSetName, entries: [])
        await log.append(run)
        let total = plan.items.count
        let delay: UInt64 = total > 200 ? 2_000_000 : 120_000_000
        var cancelled = false
        for (i, item) in plan.items.enumerated() {
            progress(ApplyProgress(completed: i, total: total, current: item))
            if Task.isCancelled { cancelled = true }
            var entry = Self.entry(for: item)
            if cancelled {
                entry.outcome = .skipped; entry.message = "Cancelled before this item."
            } else if item.isBlocked {
                entry.outcome = .skipped; entry.message = "Blocked in the preview."
            } else {
                do {
                    switch item.op {
                    case .move(let from, let to), .rename(let from, let to):
                        try await fs.move(from.path, to: to.path)
                    case .addTag(let url, let tag):
                        try await fs.addTag(url.path, tag: tag)
                    case .trash(let url):
                        entry.toPath = try await fs.trash(url.path)
                    }
                    entry.outcome = .done
                } catch {
                    entry.outcome = error is MockError ? .skipped : .failed
                    entry.message = error.localizedDescription
                }
                try? await Task.sleep(nanoseconds: delay)
            }
            run.entries.append(entry)
            await log.replace(run)
        }
        progress(ApplyProgress(completed: total, total: total, current: nil))
        run.completion = cancelled ? .cancelled : .completed
        await log.replace(run)
        return run
    }

    static func entry(for item: PlanItem) -> OperationEntry {
        switch item.op {
        case .move(let f, let t): return OperationEntry(kind: "move", fromPath: f.path, toPath: t.path, outcome: .skipped)
        case .rename(let f, let t): return OperationEntry(kind: "rename", fromPath: f.path, toPath: t.path, outcome: .skipped)
        case .addTag(let u, let tag): return OperationEntry(kind: "addTag", fromPath: u.path, tag: tag, outcome: .skipped)
        case .trash(let u): return OperationEntry(kind: "trash", fromPath: u.path, outcome: .skipped)
        }
    }
}

struct MockUndoer: OperationUndoing {
    let fs: MockFileSystem
    let log: MockOperationLog

    func lastRun() async throws -> OperationRun? {
        await log.runs.last { !$0.isUndone && $0.entries.contains { $0.outcome == .done } }
    }

    func recentRuns(limit: Int) async throws -> [OperationRun] {
        Array(await log.runs.suffix(limit).reversed())
    }

    func undoPreview(for run: OperationRun) async throws -> UndoPreview {
        UndoPreview(runID: run.id, entries: run.entries.filter { $0.outcome == .done }.reversed(), blocked: [:])
    }

    func undo(_ run: OperationRun) async throws -> UndoReport {
        var run = run
        var restored = 0
        var skipped: [OperationEntry] = []
        for i in run.entries.indices.reversed() where run.entries[i].outcome == .done {
            let e = run.entries[i]
            do {
                switch e.kind {
                case "move", "rename", "trash":
                    guard let to = e.toPath else { throw MockError.missing(e.fromPath) }
                    let caseOnly = to.lowercased() == e.fromPath.lowercased()
                    if !caseOnly, await fs.exists(e.fromPath) { throw MockError.exists(e.fromPath) }
                    try await fs.move(to, to: e.fromPath)
                case "addTag":
                    try await fs.removeTag(e.fromPath, tag: e.tag ?? "")
                default:
                    throw MockError.missing(e.fromPath)
                }
                run.entries[i].outcome = .undone
                restored += 1
            } catch {
                var s = e
                s.message = error.localizedDescription
                skipped.append(s)
            }
        }
        run.isUndone = true
        await log.replace(run)
        return UndoReport(restored: restored, skipped: skipped)
    }
}

// MARK: - Roots and rule sets

actor MockRootStore: RootAccessing {
    private var roots: [URL] = [
        URL(fileURLWithPath: MockFileSystem.base + "/Downloads"),
        URL(fileURLWithPath: MockFileSystem.base + "/Desktop"),
    ]
    func addRoot(_ url: URL) async throws { if !roots.contains(url) { roots.append(url) } }
    func removeRoot(_ url: URL) async throws { roots.removeAll { $0 == url } }
    func restoreRoots() async throws -> [URL] { roots }
    func stopAccessingAll() async {}
}

actor MockRuleSetStore: RuleSetStoring {
    private var sets: [RuleSet] = [MockRuleSetStore.sample]

    static let sample = RuleSet(name: "Tidy Downloads", rules: [
        Rule(name: "PDFs by year", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "Documents/PDF/{year}")),
        Rule(name: "Screenshots", conditions: [.nameGlob("Screenshot *")],
             action: .rename(template: "Screenshot {year}-{month}-{day} {seq}.{ext}")),
        Rule(name: "Photos by month", conditions: [.extensionIn(["jpg", "jpeg", "heic", "png"])],
             action: .move(toFolder: "Pictures/{year}-{month}")),
        Rule(name: "Old installers", conditions: [.extensionIn(["dmg", "pkg"]), .olderThan(days: 30)],
             action: .moveToTrash),
        Rule(name: "Flag big files", isEnabled: false, conditions: [.sizeAtLeast(50_000_000)], action: .addTag("Big")),
    ])

    func loadAll() async throws -> [RuleSet] { sets }
    func save(_ ruleSet: RuleSet) async throws {
        if let i = sets.firstIndex(where: { $0.id == ruleSet.id }) { sets[i] = ruleSet } else { sets.append(ruleSet) }
    }
    func delete(_ ruleSet: RuleSet) async throws { sets.removeAll { $0.id == ruleSet.id } }
    func export(_ ruleSet: RuleSet, to url: URL) async throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(ruleSet).write(to: url, options: .withoutOverwriting)
    }
    func importRuleSet(from url: URL) async throws -> RuleSet {
        var set = try JSONDecoder().decode(RuleSet.self, from: Data(contentsOf: url))
        set.id = UUID()
        sets.append(set)
        return set
    }
}

/// Invariant 8: these can never be a source or destination.
enum ProtectedPaths {
    static func isProtected(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let exact: Set<String> = ["/", home]
        if exact.contains(p) { return true }
        let trees = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/private", home + "/Library"]
        return trees.contains { p == $0 || p.hasPrefix($0 + "/") }
    }
}
#endif
