import Foundation
import ArborCore

/// Builds one-item plans for manual actions (inline rename, drag and drop, Move to Trash) so
/// they go through the same preview and apply path as rules.
///
/// Workaround: `RulePlanning` only plans rule sets. A request for an engine-side manual
/// planner is in docs/CHANGES.md; until then the app flags issues itself, read-only.
struct ManualPlanBuilder {
    static let ruleID = UUID(uuidString: "A4B0A4B0-0000-4000-8000-00000000A4B0")!

    var roots: [URL]
    var exists: @Sendable (URL) async -> Bool

    func rename(_ node: FileNode, to newName: String) async -> Plan {
        let dest = node.url.deletingLastPathComponent().appendingPathComponent(newName)
        var issues = await common(node)
        issues += await destination(node, dest)
        return plan(.rename(from: node.url, to: dest), "Rename", issues)
    }

    func move(_ node: FileNode, into folder: URL) async -> Plan {
        let dest = folder.appendingPathComponent(node.name)
        var issues = await common(node)
        issues += await destination(node, dest)
        if !isInsideRoot(dest) { issues.append(.outsideGrantedRoot) }
        if Self.volume(of: node.url) != Self.volume(of: folder), Self.volume(of: folder) != nil { issues.append(.crossVolume) }
        return plan(.move(from: node.url, to: dest), "Move", issues)
    }

    func trash(_ node: FileNode) async -> Plan {
        plan(.trash(url: node.url), "Move to Trash", await common(node, checkPlaceholder: false))
    }

    private func plan(_ op: PlanItem.Op, _ name: String, _ issues: [PlanItem.Issue]) -> Plan {
        var unique: [PlanItem.Issue] = []
        for i in issues where !unique.contains(i) { unique.append(i) }
        return Plan(roots: roots, items: [PlanItem(ruleID: Self.ruleID, ruleName: name, op: op, issues: unique)])
    }

    private func common(_ node: FileNode, checkPlaceholder: Bool = true) async -> [PlanItem.Issue] {
        var issues: [PlanItem.Issue] = []
        if !(await exists(node.url)) { issues.append(.sourceMissing) }
        if ProtectedPaths.isProtected(node.url) || roots.contains(node.url) { issues.append(.protectedPath) }
        if !isInsideRoot(node.url) { issues.append(.outsideGrantedRoot) }
        if checkPlaceholder, node.isICloudPlaceholder { issues.append(.iCloudNotDownloaded) }
        return issues
    }

    private func destination(_ node: FileNode, _ dest: URL) async -> [PlanItem.Issue] {
        let src = node.url.standardizedFileURL.path, dst = dest.standardizedFileURL.path
        if src == dst { return [.noChange] }
        var issues: [PlanItem.Issue] = []
        if src.lowercased() == dst.lowercased() {
            issues.append(.caseOnlyRename)
        } else if await exists(dest) {
            issues.append(.destinationExists(dest))
        }
        if node.kind == .folder, dst.lowercased().hasPrefix(src.lowercased() + "/") { issues.append(.destinationInsideSource) }
        if ProtectedPaths.isProtected(dest) { issues.append(.protectedPath) }
        return issues
    }

    private func isInsideRoot(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.path
        return roots.contains { r in
            let rp = r.standardizedFileURL.path
            return p.hasPrefix(rp + "/")
        }
    }

    private static func volume(of url: URL) -> NSObject? {
        var u = url
        while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u = u.deletingLastPathComponent() }
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        return (try? u.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
    }
}
