import Foundation

/// RulePlanning: a dry run. Reads metadata of each root's top-level items (rules organize what sits in
/// a root; they never reach into subfolders) and writes nothing, ever. Every preview it returns is
/// registered with this engine, which is the only thing apply will accept.
public struct RulePlanner: RulePlanning {
    let grantedRoots: @Sendable () async -> [URL]
    let registry: PlanRegistry

    init(grantedRoots: @escaping @Sendable () async -> [URL], registry: PlanRegistry) {
        self.grantedRoots = grantedRoots
        self.registry = registry
    }

    private struct Draft {
        var item: PlanItem
        var sourceCanonical: String
        var destinationCanonical: String?
        var isDirectory: Bool
    }

    /// A dry run of the enabled rules over each root's top-level items, first matching rule per item.
    /// Writes nothing. Every matched item appears, blocked items with their issues. Throws
    /// `invalidRule`/`invalidRuleSet` if a rule fails validation, and `notFound` for a missing root.
    public func plan(ruleSet: RuleSet, roots: [URL]) async throws -> Plan {
        try RuleValidator.validate(ruleSet)
        let rules = try ruleSet.rules.filter(\.isEnabled).map(CompiledRule.init)
        let gate = SafetyGate(grantedRoots: await grantedRoots())
        let now = Date()
        let budget = RegexBudget()
        var drafts: [Draft] = []
        var seenRoots = Set<String>()

        for root in roots {
            let rootPath = Paths.standardized(root)
            guard seenRoots.insert(Paths.canonicalFolder(rootPath)).inserted else { continue }
            let entries = try FileSystemScanner.listChildren(of: URL(fileURLWithPath: rootPath))
            var sequence: [UUID: Int] = [:]
            for info in entries {
                guard let rule = try rules.first(where: { try $0.matches(info, now: now, budget: budget) }) else { continue }
                sequence[rule.rule.id, default: 0] += 1
                // A matched item is never left out: one that cannot be acted on is shown blocked, with why.
                let (op, impossible) = operation(rule, for: info, root: rootPath, seq: sequence[rule.rule.id]!)
                let verdict = gate.check(op, expectedSource: info.snapshot, current: info)
                var issues = verdict.issues
                if let reason = impossible ?? verdict.refusal { issues.append(.cannotApply(reason: reason)) }
                drafts.append(draft(PlanItem(ruleID: rule.rule.id, ruleName: rule.rule.name, op: op,
                                             issues: issues, expectedSource: info.snapshot), gate))
            }
        }
        return issue(drafts, roots: roots, name: ruleSet.name)
    }

    /// Fixed rule id for operations the user asked for directly.
    public static let manualRuleID = UUID(uuidString: "A4B0A4B0-0000-4000-8000-00000000A4B0")!

    /// The same checks for operations the user asked for directly. Every op comes back as an item, possibly
    /// blocked; `roots` only labels the plan, grants come from the folders the user added.
    public func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan {
        guard ops.count <= RuleValidationLimits.maximumManualOperations else {
            throw SquaredAwayError.invalidPlan(reason: "more than \(RuleValidationLimits.maximumManualOperations) operations at once.")
        }
        let gate = SafetyGate(grantedRoots: await grantedRoots())
        var drafts: [Draft] = []
        for op in ops {
            let name = Self.manualName(op)
            let snapshot = FileSnapshot.of(Paths.standardized(op.source))
            let verdict = gate.check(op, expectedSource: nil)
            var issues = verdict.issues
            if let destination = op.destination, !NameRules.isUsableName(Paths.lastComponent(Paths.standardized(destination)),
                                                                         original: Paths.lastComponent(Paths.standardized(op.source))) {
                issues.append(.cannotApply(reason: "The new name cannot be used: it is empty, longer than 255 bytes, looks like \".\" or \"..\", or would hide the file."))
            } else if let refusal = verdict.refusal {
                issues.append(.cannotApply(reason: refusal))
            }
            drafts.append(draft(PlanItem(ruleID: Self.manualRuleID, ruleName: name, op: op,
                                         issues: issues, expectedSource: snapshot), gate))
        }
        let names = Set(drafts.map(\.item.ruleName))
        return issue(drafts, roots: roots, name: names.count == 1 ? names.first! : "Manual changes")
    }

    static func manualName(_ op: PlanItem.Op) -> String {
        switch op {
        case .rename: return "Rename"
        case .move: return "Move"
        case .trash: return "Move to Trash"
        case .addTag: return "Add Tag"
        }
    }

    private func draft(_ item: PlanItem, _ gate: SafetyGate) -> Draft {
        let kind = item.expectedSource?.kind
        func canonical(_ url: URL) -> String {
            let spelled = Paths.standardized(url)
            return Paths.join(gate.facts.get(Paths.parent(spelled)).canonical, Paths.lastComponent(spelled))
        }
        return Draft(item: item, sourceCanonical: canonical(item.op.source),
                     destinationCanonical: item.op.destination.map(canonical),
                     isDirectory: kind == .folder || kind == .package)
    }

    private func issue(_ drafts: [Draft], roots: [URL], name: String) -> Plan {
        var drafts = drafts
        resolveConflicts(&drafts)
        let plan = Plan(roots: roots, items: drafts.map(\.item))
        registry.register(plan, name: name)
        return plan
    }

    /// The operation, plus a reason when the template gives this item no usable name (empty, over 255
    /// bytes, looks like "." or "..", newly hidden). Such an item is still shown, blocked with that reason.
    private func operation(_ rule: CompiledRule, for item: ItemInfo, root: String, seq: Int) -> (PlanItem.Op, String?) {
        let isDir = item.kind == .folder || item.kind == .package
        let unchanged = PlanItem.Op.rename(from: item.url, to: item.url)
        switch rule.rule.action {
        case .moveToTrash:
            return (.trash(url: item.url), nil)
        case .addTag(let tag):
            return (.addTag(url: item.url, tag: tag), nil)
        case .rename:
            guard let template = rule.template else { return (unchanged, "The rule has no new name.") }
            let expanded = template.expand(Template.Values(item: item, seq: seq))
            let shown = expanded.isEmpty || expanded.utf8.contains(0x2F) ? item.name : expanded
            let to = URL(fileURLWithPath: Paths.join(Paths.parent(item.path), shown), isDirectory: isDir)
            guard let name = NameRules.validNewName(expanded, original: item.name) else {
                return (.rename(from: item.url, to: to),
                        "The new name \"\(expanded)\" cannot be used: it is empty, longer than 255 bytes, looks like \".\" or \"..\", or would hide the file.")
            }
            return (.rename(from: item.url, to: URL(fileURLWithPath: Paths.join(Paths.parent(item.path), name), isDirectory: isDir)), nil)
        case .move:
            guard let template = rule.template else { return (unchanged, "The rule has no destination.") }
            var folder = template.expand(Template.Values(item: item, seq: seq))
            // Byte tests: "/" or "~/" followed by a combining mark is still a slash to the kernel (SEC-044).
            if folder == "~" || Paths.hasBytePrefix(folder, "~/") { folder = Paths.realHome + String(decoding: folder.utf8.dropFirst(), as: UTF8.self) }
            else if !Paths.hasBytePrefix(folder, "/") { folder = Paths.join(root, folder) }
            folder = Paths.standardized(folder)
            let to = URL(fileURLWithPath: Paths.join(folder, item.diskName), isDirectory: isDir)
            guard NameRules.validFolder(folder) else {
                return (.move(from: item.url, to: to), "A folder name in the destination is longer than 255 bytes or looks like \".\" or \"..\".")
            }
            return (.move(from: item.url, to: to), nil)
        }
    }

    /// Items that would collide with each other. Plan order is apply order, so the earlier item keeps
    /// the destination and later ones are blocked; the preview then shows exactly what apply will do.
    /// Each check walks a destination's ancestors through hash sets: cost grows with path depth, not
    /// with the number of items (50,000 items once took minutes here).
    private func resolveConflicts(_ drafts: inout [Draft]) {
        func active(_ d: Draft) -> Bool { !d.item.isBlocked && !d.item.issues.contains(.noChange) }
        func block(_ i: Int, _ issue: PlanItem.Issue) {
            if !drafts[i].item.issues.contains(issue) { drafts[i].item.issues.append(issue) }
        }
        func ancestors(_ key: String) -> [String] {
            var out: [String] = []
            var bytes = Array(key.utf8)
            while let slash = bytes.lastIndex(of: 0x2F), slash > 0 {
                bytes = Array(bytes[..<slash])
                out.append(String(decoding: bytes, as: UTF8.self))
            }
            return out
        }
        let destKeys = drafts.map { $0.destinationCanonical.map(Paths.key) }

        // Two items, one destination (compared case- and normalization-insensitively).
        var claimed: [String: Int] = [:]
        for i in drafts.indices where active(drafts[i]) {
            guard let key = destKeys[i], let url = drafts[i].item.op.destination else { continue }
            if claimed[key] != nil { block(i, .destinationExists(url)) } else { claimed[key] = i }
        }
        // A destination inside a folder that another item moves, renames or trashes.
        var changing: [String: Int] = [:]
        for i in drafts.indices where active(drafts[i]) && drafts[i].isDirectory && !drafts[i].item.op.isTag {
            changing[Paths.key(drafts[i].sourceCanonical)] = i
        }
        for j in drafts.indices where active(drafts[j]) {
            guard let key = destKeys[j] else { continue }
            if ancestors(key).contains(where: { changing[$0].map { $0 != j } ?? false }) { block(j, .destinationInsideSource) }
        }
        // A destination inside an earlier item's destination: that place will be taken by then.
        for j in drafts.indices where active(drafts[j]) {
            guard let key = destKeys[j] else { continue }
            for up in ancestors(key) {
                if let i = claimed[up], i < j, active(drafts[i]), let url = drafts[i].item.op.destination {
                    block(j, .destinationExists(url)); break
                }
            }
        }
    }
}

extension PlanItem.Op {
    var source: URL {
        switch self {
        case .move(let from, _), .rename(let from, _): return from
        case .addTag(let url, _), .trash(let url): return url
        }
    }

    var destination: URL? {
        switch self {
        case .move(_, let to), .rename(_, let to): return to
        case .addTag, .trash: return nil
        }
    }

    var isTag: Bool { if case .addTag = self { return true } else { return false } }

    var kindName: String {
        switch self {
        case .move: return "move"
        case .rename: return "rename"
        case .addTag: return "addTag"
        case .trash: return "trash"
        }
    }
}

/// Every preview this engine issued, as a fingerprint per item (SEC-049: never the items themselves).
/// Apply accepts a plan only if its id is here and every item it hands over matches a fingerprint, and
/// consumes the entry, so a preview is used once (also when that apply fails or is cancelled). Entries
/// older than 24 hours are dropped, and the total kept is bounded, so previews that are never applied
/// (the app re-plans on every activation) cannot pile up. A new engine instance starts empty.
final class PlanRegistry: @unchecked Sendable {
    struct Issued {
        var name: String
        var createdAt: Date
        var seals: [UUID: PlanSeal]
    }

    static let maximumAge: TimeInterval = 24 * 3600
    private let lock = NSLock()
    private var issued: [UUID: Issued] = [:]
    private var order: [UUID] = []
    private var storedItems = 0
    /// Previews waiting to be applied. The newest is never evicted, so the preview on screen stays valid (O9).
    private let capacity: Int
    /// Fingerprints kept across all waiting previews: about 100 bytes each, so about 40 MB at the default
    /// (four waiting 100,000-file previews).
    private let maximumItems: Int

    init(capacity: Int = 4_096, maximumItems: Int = 400_000) {
        self.capacity = capacity
        self.maximumItems = maximumItems
    }

    func register(_ plan: Plan, name: String) {
        var seals: [UUID: PlanSeal] = [:]
        seals.reserveCapacity(plan.items.count)
        for (i, item) in plan.items.enumerated() { seals[item.id] = PlanSeal(item, position: i) }
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        while let oldest = order.first, let entry = issued[oldest], now.timeIntervalSince(entry.createdAt) > Self.maximumAge {
            drop(oldest)
        }
        issued[plan.id] = Issued(name: name, createdAt: plan.createdAt, seals: seals)
        order.append(plan.id)
        storedItems += seals.count
        while order.count > 1, order.count > capacity || storedItems > maximumItems { drop(order[0]) }
    }

    /// Removes and returns the issued plan, or nil if it is unknown, already used or expired.
    func consume(_ id: UUID) -> Issued? {
        lock.lock(); defer { lock.unlock() }
        guard let entry = issued[id] else { return nil }
        drop(id)
        return Date().timeIntervalSince(entry.createdAt) <= Self.maximumAge ? entry : nil
    }

    /// Fingerprints currently kept (tests and diagnostics).
    var storedItemCount: Int { lock.lock(); defer { lock.unlock() }; return storedItems }

    private func drop(_ id: UUID) {
        guard let entry = issued.removeValue(forKey: id) else { return }
        storedItems -= entry.seals.count
        order.removeAll { $0 == id }
    }
}
