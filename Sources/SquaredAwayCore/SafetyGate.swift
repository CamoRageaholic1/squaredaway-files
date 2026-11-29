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

    /// What one check learns about a folder. A planner gate checks thousands of items in the same few
    /// folders, so it remembers these for the life of the gate (one plan); the applier builds a new gate
    /// for every step, so nothing it acts on is ever remembered from before that step.
    struct FolderFact {
        var canonical: String
        var trustworthy: Bool
        var protectedDrop: Bool
        var device: Int64?
    }

    final class Facts: @unchecked Sendable {
        private let lock = NSLock()
        private var folders: [String: FolderFact] = [:]
        func get(_ spelled: String) -> FolderFact {
            lock.lock(); if let f = folders[spelled] { lock.unlock(); return f }; lock.unlock()
            let resolution = Paths.resolve(Paths.components(spelled))
            let fact = FolderFact(canonical: resolution.path, trustworthy: resolution.isTrustworthy,
                                  protectedDrop: !resolution.isTrustworthy ||
                                      ProtectedPaths.isProtectedDropFolder(spelled: spelled, canonical: resolution.path),
                                  device: FileIdentity.device(ofNearestExisting: resolution.path))
            lock.lock(); folders[spelled] = fact; lock.unlock()
            return fact
        }
    }

    let facts = Facts()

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
    /// `current` lets the planner pass metadata it read a moment ago; the applier always reads afresh.
    func check(_ op: PlanItem.Op, expectedSource: FileSnapshot?, current: ItemInfo? = nil) -> Verdict {
        switch op {
        case .move(let from, let to), .rename(let from, let to):
            return checkMove(from: from, to: to, expected: expectedSource, current: current)
        case .trash(let url):
            var v = checkSource(url, expected: expectedSource, current: current)
            if v.refusal == nil, v.source != nil, let refusal = Self.uncheckableVolume(of: url) { v.refusal = refusal }   // X4
            return v
        case .addTag(let url, let tag):
            var v = checkSource(url, expected: expectedSource, current: current)
            if v.refusal == nil, !TagStore.isValid(tag) { v.refusal = "\"\(tag)\" is not a usable tag." }
            // Tagging goes through a no-follow handle on the item itself: links and special files are refused.
            if v.refusal == nil, let item = v.source, item.kind == .symlink || item.isSpecial {
                v.refusal = "Tags are only set on files and folders, not on links or special files."
            }
            if let item = v.source, item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                v.add(.noChange)
            }
            if v.refusal == nil, v.source != nil, let refusal = Self.uncheckableVolume(of: url) { v.refusal = refusal }   // X4
            return v
        }
    }

    /// X4: the volume an item is on, asked through the folder it is in (never through the item, which may be a link).
    private static func uncheckableVolume(of url: URL) -> String? {
        FileOps.uncheckableVolume(atPath: Paths.parent(Paths.standardized(url)))
    }

    private func checkSource(_ url: URL, expected: FileSnapshot?, current: ItemInfo?) -> Verdict {
        var v = Verdict()
        let spelled = Paths.standardized(url)
        guard spelled != "/", let item = current ?? (try? ItemReader.read(path: spelled, name: Paths.lastComponent(spelled))) else {
            v.add(.sourceMissing); return v
        }
        if let expected, !expected.isSameObject(as: item.snapshot) {
            v.add(.sourceChanged); return v
        }
        v.source = item
        let parent = facts.get(Paths.parent(spelled))
        let canonical = Paths.join(parent.canonical, Paths.lastComponent(spelled))
        if !parent.trustworthy || ProtectedPaths.isProtectedItem(spelled: spelled, canonical: canonical) { v.add(.protectedPath) }
        if !parent.trustworthy || !isGranted(canonical: canonical) { v.add(.outsideGrantedRoot) }
        if item.isPlaceholder { v.add(.iCloudNotDownloaded) }
        return v
    }

    private func checkMove(from: URL, to: URL, expected: FileSnapshot?, current: ItemInfo?) -> Verdict {
        var v = checkSource(from, expected: expected, current: current)
        guard let item = v.source else { return v }
        let fromSpelled = Paths.standardized(from)
        let sourceCanonical = Paths.join(facts.get(Paths.parent(fromSpelled)).canonical, Paths.lastComponent(fromSpelled))
        let spelled = Paths.standardized(to)
        guard spelled != "/" else { v.add(.protectedPath); return v }
        let name = Paths.lastComponent(spelled)
        let folder = facts.get(Paths.parent(spelled))
        let folderCanonical = folder.canonical
        let destCanonical = Paths.join(folderCanonical, name)

        if Paths.sameBytes(sourceCanonical, destCanonical) {
            return Verdict(issues: [.noChange], source: item)
        }
        if name.utf8.count > 255 || !NameRules.validFolder(destCanonical) {
            v.refusal = "The new name or one of its folders is longer than 255 bytes."
        }
        if folder.protectedDrop || ProtectedPaths.isProtectedItem(spelled: spelled, canonical: destCanonical) { v.add(.protectedPath) }
        if !folder.trustworthy || !isGranted(canonical: destCanonical) { v.add(.outsideGrantedRoot) }
        if item.identity.isDirectory, Paths.isInside(destCanonical, sourceCanonical) {
            v.add(.destinationInsideSource)
        }
        if let existing = FileIdentity.of(destCanonical) {
            let sameItem = existing.isSameItem(item.identity)   // AS-052: by the volume's UUID and the inode
            if sameItem && Paths.sameKey(sourceCanonical, destCanonical) {
                v.add(.caseOnlyRename)   // same file under another case or normalization: two-step rename
            } else {
                v.add(.destinationExists(to))
            }
        }
        if let destDevice = folder.device, destDevice != item.identity.device {
            v.add(.crossVolume)
            // Copying would open it; a FIFO would block and a device would read hardware (SR-C7).
            if item.isSpecial { v.refusal = "Special files (pipes, devices, sockets) are not copied to another disk." }
        }
        // AS-048/X4: the same refusal in the preview and at apply, for the volume the item is on and the one it goes to.
        if v.refusal == nil, let refusal = Self.uncheckableVolume(of: from) ?? FileOps.uncheckableVolume(atPath: folderCanonical) {   // X5: the source's folder
            v.refusal = refusal
        }
        return v
    }
}
