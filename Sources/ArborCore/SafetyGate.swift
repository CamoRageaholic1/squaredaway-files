import Foundation

/// The one place that decides whether a step may run. The planner asks it to fill a preview's issues;
/// the applier asks again immediately before each step, because the disk may have changed since the
/// preview. Grants come only from the roots the user added (RootAccessing): a plan's own `roots` list
/// grants nothing, so a hand-built plan cannot invent access.
struct SafetyGate: Sendable {
    /// Canonical granted root folders.
    let grants: [String]

    init(grantedRoots: [URL]) {
        grants = grantedRoots.map { Paths.canonicalFolder(Paths.standardized($0)) }
    }

    /// Strictly inside a granted root. Compared byte-exactly on canonical paths: realpath restores the
    /// on-disk spelling of every existing component, and on a case-sensitive volume "Root" and "root"
    /// are different folders.
    func isGranted(canonical path: String) -> Bool {
        grants.contains { root in
            root == "/" ? path != "/" : path.utf8.starts(with: (root + "/").utf8)
        }
    }

    func isGrantedFolder(canonical path: String) -> Bool {
        isGranted(canonical: path) || grants.contains { Paths.sameBytes($0, path) }
    }

    struct Verdict {
        var issues: [PlanItem.Issue] = []
        /// A reason the step cannot run that no `Issue` case describes (for example a name over 255
        /// bytes). The planner leaves such items out; the applier records them as skipped.
        var refusal: String?
        var source: ItemInfo?

        var isBlocked: Bool { refusal != nil || issues.contains(where: \.isBlocking) }
        var isNoChange: Bool { issues.contains(.noChange) }

        mutating func add(_ issue: PlanItem.Issue) { if !issues.contains(issue) { issues.append(issue) } }
    }

    /// `expectedSource` is what the preview saw. If something else now sits at the source path, the
    /// previewed item is gone and the step is blocked (`sourceChanged`) rather than acting on the newcomer.
    func check(_ op: PlanItem.Op, expectedSource: FileSnapshot?) -> Verdict {
        switch op {
        case .move(let from, let to), .rename(let from, let to):
            return checkMove(from: from, to: to, expected: expectedSource)
        case .trash(let url):
            return checkSource(url, expected: expectedSource)
        case .addTag(let url, let tag):
            var v = checkSource(url, expected: expectedSource)
            if v.refusal == nil, !TagStore.isValid(tag) { v.refusal = "\"\(tag)\" is not a usable tag." }
            // Tagging goes through a no-follow handle on the item itself: links and special files are refused.
            if v.refusal == nil, let item = v.source, item.kind == .symlink || item.isSpecial {
                v.refusal = "Tags are only set on files and folders, not on links or special files."
            }
            if let item = v.source, item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                v.add(.noChange)
            }
            return v
        }
    }

    private func checkSource(_ url: URL, expected: FileSnapshot?) -> Verdict {
        var v = Verdict()
        let spelled = Paths.standardized(url)
        guard spelled != "/", let item = try? ItemReader.read(path: spelled, name: Paths.lastComponent(spelled)) else {
            v.add(.sourceMissing); return v
        }
        if let expected, !expected.isSameObject(as: item.snapshot) {
            v.add(.sourceChanged); return v
        }
        v.source = item
        if ProtectedPaths.isProtectedItem(spelled) { v.add(.protectedPath) }
        if !Paths.isTrustworthyFolder(Paths.parent(spelled)) || !isGranted(canonical: Paths.canonicalItem(spelled)) {
            v.add(.outsideGrantedRoot)
        }
        if item.isPlaceholder { v.add(.iCloudNotDownloaded) }
        return v
    }

    private func checkMove(from: URL, to: URL, expected: FileSnapshot?) -> Verdict {
        var v = checkSource(from, expected: expected)
        guard let item = v.source else { return v }
        let sourceCanonical = Paths.canonicalItem(Paths.standardized(from))
        let spelled = Paths.standardized(to)
        guard spelled != "/" else { v.add(.protectedPath); return v }
        let name = Paths.lastComponent(spelled)
        let folderCanonical = Paths.canonicalFolder(Paths.parent(spelled))
        let destCanonical = Paths.join(folderCanonical, name)

        if Paths.sameBytes(sourceCanonical, destCanonical) {
            return Verdict(issues: [.noChange], source: item)
        }
        if name.utf8.count > 255 || !NameRules.validFolder(destCanonical) {
            v.refusal = "The new name or one of its folders is longer than 255 bytes."
        }
        if ProtectedPaths.isProtectedDestination(spelled) { v.add(.protectedPath) }
        if !Paths.isTrustworthyFolder(Paths.parent(spelled)) || !isGranted(canonical: destCanonical) {
            v.add(.outsideGrantedRoot)
        }
        if item.identity.isDirectory, Paths.isInside(destCanonical, sourceCanonical) {
            v.add(.destinationInsideSource)
        }
        if let existing = FileIdentity.of(destCanonical) {
            let sameItem = existing.device == item.identity.device && existing.inode == item.identity.inode
            if sameItem && Paths.sameKey(sourceCanonical, destCanonical) {
                v.add(.caseOnlyRename)   // same file under another case or normalization: two-step rename
            } else {
                v.add(.destinationExists(to))
            }
        }
        if let destDevice = FileIdentity.device(ofNearestExisting: folderCanonical), destDevice != item.identity.device {
            v.add(.crossVolume)
            // Copying would open it; a FIFO would block and a device would read hardware (SR-C7).
            if item.isSpecial { v.refusal = "Special files (pipes, devices, sockets) are not copied to another disk." }
        }
        return v
    }
}
