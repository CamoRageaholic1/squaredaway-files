import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Live factory landed in cb0b006. Execute these tests only through the write-jail runner.
enum SafetyRuntime {
    static let engineAvailable = true
    static func engine(supportDirectory: URL) throws -> SquaredAwayEngine {
        SquaredAwayEngine.live(supportDirectory: supportDirectory)
    }
}

enum FixtureError: Error { case engineNotLanded, missingSummary, missingWriteJail, diskImage(String, Int32), spawn(Int32) }

/// Each test owns an isolated tree. No fixture points at a user's existing files.
final class SafetyFixture: @unchecked Sendable {
    let base: URL
    let root: URL
    let support: URL
    let outside: URL
    let fm = FileManager.default

    /// `volume`: build the fixture on a test-owned disk image, so anything the engine sends to the
    /// Trash lands in that volume's own .Trashes and never in the user's real ~/.Trash.
    init(on volume: SafetyDiskImage? = nil) throws {
        // Foundation ignores TMPDIR under sandbox-exec on this Mac. Never broaden the jail to
        // the entire user temp folder: select the runner's dedicated root explicitly.
        guard let temp = ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"] else {
            throw FixtureError.missingWriteJail
        }
        let parent = volume?.mount ?? URL(fileURLWithPath: temp, isDirectory: true).resolvingSymlinksInPath()
        base = parent.appendingPathComponent("SquaredAwaySafety-\(UUID().uuidString)").standardizedFileURL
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

    func live() async throws -> SquaredAwayEngine {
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

    func apply(_ engine: SquaredAwayEngine, _ items: [PlanItem],
               progress: @escaping @Sendable (ApplyProgress) -> Void = { _ in }) async throws -> OperationRun {
        // Legitimate fixtures obtain authority from the manual planner. Never hand-build a successful plan.
        // An adversarial caller-owned plan must bypass this helper and call applier.apply directly.
        let preview = try await engine.planner.plan(manual: items.map(\.op), roots: [root])
        return try await engine.applier.apply(preview, progress: progress)
    }

    func plan(_ engine: SquaredAwayEngine, _ action: RuleAction,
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

/// T2 (fable-review, 2026-11-28 12:19): the engine's test seams (`UserFiles.between…`) are process-wide
/// variables and the test binary runs suites in parallel. Every suite that SETS a seam is nested in this
/// serialized suite, so no two tests that set a seam ever run at the same time, and `SeamFenceTests` fails
/// if a seam is set anywhere else. What this does NOT do: tests in other suites still call the engine while
/// a seam is set, so each seam closure must act only on its own fixture's paths (they all do), and the
/// variable itself is still read by those calls without a lock.
@Suite(.serialized) enum ChokePointSeamSuites {}

/// The one place the safety tests call the engine-internal Mover the way apply does (source must be
/// inside a granted root), so an internal signature change is a one-line fix here.
func moveAsApply(_ mover: Mover, from: URL, to: URL, expected: FileIdentity) async throws -> String? {
    try await mover.move(from: from.path, to: to.path, expected: expected, source: .granted)
}

/// A child process started with posix_spawn and observed with waitpid only. No run loop and no
/// Foundation task monitoring are involved, so a missed termination notice cannot hang a test
/// (seen 2026-11-28: `Process.waitUntilExit` never returned for an already-exited child when the
/// crash test ran after the disk-image tests in one serial run).
final class ChildProbe: @unchecked Sendable {
    let pid: pid_t
    private let lock = NSLock()
    private var rawStatus: Int32?

    /// Runs this test binary again with `--filter <filter>` plus extra environment; output discarded.
    convenience init(filter: String, environment extra: [String: String]) throws {
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in extra { environment[key] = value }
        try self.init(executable: CommandLine.arguments[0], arguments: ["--filter", filter], environment: environment)
    }

    /// True when the child leads its own process group, so `kill()` also stops what it started.
    private let ownGroup: Bool

    /// `ownGroup`: put the child in a new process group. Used for tools that start helpers of their
    /// own (hdiutil runs newfs_apfs), so stopping a stuck one leaves nothing behind.
    init(executable: String, arguments: [String], environment: [String: String], ownGroup: Bool = false) throws {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        if ownGroup {
            posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
            posix_spawnattr_setpgroup(&attributes, 0)
        }
        let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var child: pid_t = 0
        let rc = posix_spawn(&child, executable, &actions, &attributes, argv, envp)
        guard rc == 0 else { throw FixtureError.spawn(rc) }
        pid = child
        self.ownGroup = ownGroup
    }

    /// Reaps without blocking. True while the child has not exited.
    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        if rawStatus != nil { return false }
        var status: Int32 = 0
        let result = waitpid(pid, &status, WNOHANG)
        if result == pid { rawStatus = status; return false }
        return result == 0
    }

    /// Stops the child; with `ownGroup`, its whole process group (only ever a group this probe created).
    func kill() { _ = Darwin.kill(ownGroup ? -pid : pid, SIGKILL) }

    /// Blocks until the child has exited (call `kill()` first when it may not exit by itself).
    func waitForExit() {
        lock.lock(); defer { lock.unlock() }
        guard rawStatus == nil else { return }
        var status: Int32 = 0
        while true {
            let result = waitpid(pid, &status, 0)
            if result == pid { rawStatus = status; return }
            if result == -1 && errno != EINTR { return }
        }
    }

    /// The exit code after a normal exit; nil while running or when a signal ended the child.
    var exitCode: Int32? {
        lock.lock(); defer { lock.unlock() }
        guard let status = rawStatus, status & 0x7f == 0 else { return nil }
        return (status >> 8) & 0xff
    }
}

/// A sparse APFS disk image created and mounted (-nobrowse) inside the jail's temp root, detached
/// on release. Gives real second-volume coverage and a Trash the tests own. Never mounts, formats or
/// touches any existing volume. nil-returning helpers make dependent tests skip, never fake a pass.
final class SafetyDiskImage: @unchecked Sendable {
    let image: URL, mount: URL
    private var attached = false

    /// `caseSensitive`: format as "Case-sensitive APFS", where `Report.txt` and `report.txt` are two files.
    /// `fileSystem`: any name `hdiutil create -fs` takes, e.g. "ExFAT" or "HFS+", for a volume that is not APFS.
    init(megabytes: Int, caseSensitive: Bool = false, fileSystem: String? = nil) throws {
        (image, mount) = try Self.makeAttachedImage(megabytes: megabytes,
                                                    fileSystem: fileSystem ?? (caseSensitive ? "Case-sensitive APFS" : "APFS"))
        attached = true
    }

    /// Creates and mounts one image, trying up to three times with a fresh folder each time. On this
    /// Mac `hdiutil create` has hung for good inside newfs_apfs (seen 2026-11-28, twice), so every call
    /// has a time limit and a stuck one is stopped with everything it started.
    private static func makeAttachedImage(megabytes: Int, fileSystem: String) throws -> (URL, URL) {
        guard let temp = ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"] else {
            throw FixtureError.missingWriteJail
        }
        var lastError: Error = FixtureError.diskImage("create", -1)
        for attempt in 1...3 {
            let home = URL(fileURLWithPath: temp, isDirectory: true).resolvingSymlinksInPath()
                .appendingPathComponent("SquaredAwaySafety-volume-\(UUID().uuidString)")
            let image = home.appendingPathComponent("vol.sparseimage")
            let mount = home.appendingPathComponent("mnt")
            do {
                try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
                // exFAT and FAT need a partition map hdiutil does not pick by itself for a sparse image, and a
                // short volume name (seen 2026-11-28: "create failed - Operation not permitted" without them).
                let isFAT = fileSystem.lowercased().contains("fat")
                try hdiutil(["create", "-quiet", "-size", "\(megabytes)m", "-fs", fileSystem]
                            + (isFAT ? ["-layout", "MBRSPUD"] : [])
                            + ["-volname", isFAT ? "SQAWAY" : "SquaredAwaySafety", "-type", "SPARSE", image.path])
                try hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mount.path, image.path])
                return (image, mount)
            } catch {
                lastError = error
                print("note: disk image attempt \(attempt) of 3 failed (\(error)); " + (attempt < 3 ? "trying a fresh image" : "giving up"))
                // Nothing half-made may stay mounted. A failure here only means it was never mounted.
                _ = try? hdiutil(["detach", "-quiet", "-force", mount.path], limit: 30)
            }
        }
        throw lastError
    }

    func detach() {
        guard attached else { return }
        _ = try? Self.hdiutil(["detach", "-quiet", "-force", mount.path], limit: 60)
        attached = false
    }

    deinit { detach() }

    /// True when `path` is inside this volume (so not in the user's real Trash).
    func owns(_ path: String) -> Bool {
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return real.hasPrefix(mount.resolvingSymlinksInPath().path + "/")
    }

    /// Runs hdiutil in its own process group with a time limit. A call that does not finish in time
    /// is stopped together with whatever it started, and reported as a failure.
    static func hdiutil(_ args: [String], limit: TimeInterval = 90) throws {
        let p = try ChildProbe(executable: "/usr/bin/hdiutil", arguments: args,
                               environment: ProcessInfo.processInfo.environment, ownGroup: true)
        let deadline = Date().addingTimeInterval(limit)
        while p.isRunning && Date() < deadline { usleep(20_000) }
        if p.isRunning {
            p.kill()
            p.waitForExit()
            throw FixtureError.diskImage((args.first ?? "") + " timed out after \(Int(limit)) s", -1)
        }
        guard p.exitCode == 0 else { throw FixtureError.diskImage(args.first ?? "", p.exitCode ?? -1) }
    }

    /// One shared source volume per test process: the place whose Trash the tests own.
    static let shared: SafetyDiskImage? = {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil") else { return nil }
        guard let image = try? SafetyDiskImage(megabytes: 512) else {
            print("note: hdiutil could not create or mount a disk image; tests needing a fixture-owned Trash are skipped")
            return nil
        }
        atexit { SafetyDiskImage.shared?.detach() }
        return image
    }()
}

struct SnapshotEntry: Equatable {
    let type: String
    let bytes: Data?
    let link: String?
    let permissions: Int?
    let modified: Date?
}

func finalSummary(_ engine: SquaredAwayEngine, _ folder: URL) async throws -> FolderSummary {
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
