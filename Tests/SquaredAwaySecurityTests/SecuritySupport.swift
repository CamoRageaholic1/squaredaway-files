import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Shared harness for the security and durability suite (owner: mythos).
// Everything here works on temporary directories created per test. Nothing points at user folders.

// MARK: - Engine gate

/// The one construction gate. Enabled 2026-11-28: `SquaredAwayEngine.live(supportDirectory:)` landed in cb0b006.
enum SecurityRuntime {
    static let engineAvailable = true
    static func engine(supportDirectory: URL) throws -> SquaredAwayEngine {
        SquaredAwayEngine.live(supportDirectory: supportDirectory)
    }
}

/// Every fixture lives under the write jail's private root (Astra's write_jail.py exports it; scripts/check.sh
/// runs suites inside the jail). Foundation's temporaryDirectory ignores TMPDIR under sandbox-exec, so it is
/// never used. Missing => fail, never fall back to a broader folder.
enum TestTempRoot {
    static func url() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"], !path.isEmpty else {
            throw SecError.setup("SQUAREDAWAY_TEST_TEMP_ROOT is not set: run through Tests/SquaredAwayCoreSafetyTests/write_jail.py (scripts/check.sh)")
        }
        guard let real = realPath(path) else { throw SecError.setup("SQUAREDAWAY_TEST_TEMP_ROOT does not exist: \(path)") }
        return URL(fileURLWithPath: real, isDirectory: true)
    }
}

enum SecError: Error, CustomStringConvertible {
    case engineNotLanded, noExecutable, setup(String)
    var description: String {
        switch self {
        case .engineNotLanded: return "SquaredAwayEngine.live(supportDirectory:) has not landed"
        case .noExecutable: return "cannot locate the test binary to spawn a child"
        case .setup(let s): return "fixture setup failed: \(s)"
        }
    }
}

// MARK: - Environment knobs (all optional)

enum Env {
    static func string(_ key: String) -> String? { ProcessInfo.processInfo.environment[key] }
    static func int(_ key: String, _ fallback: Int) -> Int { string(key).flatMap(Int.init) ?? fallback }
    static var isChild: Bool { string("SQUAREDAWAY_SEC_CHILD") != nil }
    static func child(_ name: String) -> Bool { string("SQUAREDAWAY_SEC_CHILD") == name }
    static var childArg: String { string("SQUAREDAWAY_SEC_ARG") ?? "" }
    static var keepFixtures: Bool { string("SQUAREDAWAY_SEC_KEEP") == "1" }
}

// MARK: - Fixture

/// base/root (granted), base/support (engine state), base/outside (never granted).
/// The base path is resolved with realpath so the fixture itself contains no symlinked ancestors
/// (/var -> /private/var), which keeps containment checks honest.
final class SecFixture: @unchecked Sendable {
    let base: URL
    let root: URL
    let support: URL
    let outside: URL
    let fm = FileManager.default
    private let owned: Bool
    var cleanup: [() -> Void] = []

    /// `volume`: build the fixture on a test-owned disk image (see TrashVolume), so anything it trashes lands in
    /// that volume's own Trash and never in the user's real ~/.Trash. nil = the jail's temp root on the boot volume,
    /// for tests whose passing path trashes nothing.
    init(_ label: String = "fx", on volume: DiskImage? = nil) throws {
        let parent = try volume?.mount ?? TestTempRoot.url()
        let tmp = parent.appendingPathComponent("SquaredAwaySec-\(label)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        guard let real = realPath(tmp.path) else { throw SecError.setup("realpath \(tmp.path)") }
        base = URL(fileURLWithPath: real, isDirectory: true)
        root = base.appendingPathComponent("root", isDirectory: true)
        support = base.appendingPathComponent("support", isDirectory: true)
        outside = base.appendingPathComponent("outside", isDirectory: true)
        owned = true
        for url in [root, support, outside] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
    }

    /// A child process reuses the parent's fixture and never deletes it.
    init(existingBase path: String) {
        base = URL(fileURLWithPath: path, isDirectory: true)
        root = base.appendingPathComponent("root", isDirectory: true)
        support = base.appendingPathComponent("support", isDirectory: true)
        outside = base.appendingPathComponent("outside", isDirectory: true)
        owned = false
    }

    deinit {
        for step in cleanup.reversed() { step() }
        if owned && !Env.keepFixtures { try? fm.removeItem(at: base) } // test fixture cleanup only
    }

    @discardableResult
    func file(_ relative: String, _ text: String = "payload", in directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(relative)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    @discardableResult
    func dir(_ relative: String, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(relative, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func link(_ relative: String, to target: String, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(relative)
        try fm.createSymbolicLink(atPath: url.path, withDestinationPath: target)
        return url
    }

    func content(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// lstat existence: a dangling symlink is still an item.
    func exists(_ url: URL) -> Bool { var st = stat(); return lstat(url.path, &st) == 0 }

    func isSymlink(_ url: URL) -> Bool { var st = stat(); return lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK }

    func engine() throws -> SquaredAwayEngine { try SecurityRuntime.engine(supportDirectory: support) }

    func live() async throws -> SquaredAwayEngine {
        let e = try engine()
        try await e.roots.addRoot(root)
        return e
    }

    /// For a fresh process or relaunch: a new engine over the same support directory.
    func relaunch() async throws -> SquaredAwayEngine {
        let e = try engine()
        _ = try await e.roots.restoreRoots()
        return e
    }

    func ruleSet(_ action: RuleAction, _ conditions: [Condition] = [.isKind(.file)], mode: MatchMode = .all) -> RuleSet {
        RuleSet(name: "Security", rules: [Rule(name: "Security", matchMode: mode, conditions: conditions, action: action)])
    }

    func plan(_ e: SquaredAwayEngine, _ action: RuleAction, _ conditions: [Condition] = [.isKind(.file)],
              roots: [URL]? = nil) async throws -> Plan {
        try await e.planner.plan(ruleSet: ruleSet(action, conditions), roots: roots ?? [root])
    }

    /// A hand-built item. Under the approved contract a plan made of these is forged and must be rejected
    /// (`invalidPlan`); use it only to test that rejection. Real manual changes go through `applyOps`.
    func item(_ op: PlanItem.Op, issues: [PlanItem.Issue] = []) -> PlanItem {
        PlanItem(ruleID: UUID(), ruleName: "Security manual item", op: op, issues: issues)
    }

    func applyRaw(_ e: SquaredAwayEngine, _ items: [PlanItem], roots: [URL]? = nil,
                  progress: @escaping @Sendable (ApplyProgress) -> Void = { _ in }) async throws -> OperationRun {
        try await e.applier.apply(Plan(roots: roots ?? [root], items: items), progress: progress)
    }

    /// The real manual path: the engine plans the operations (and registers the plan), then applies it.
    func applyOps(_ e: SquaredAwayEngine, _ ops: [PlanItem.Op], roots: [URL]? = nil,
                  progress: @escaping @Sendable (ApplyProgress) -> Void = { _ in }) async throws -> OperationRun {
        let plan = try await e.planner.plan(manual: ops, roots: roots ?? [root])
        return try await e.applier.apply(plan, progress: progress)
    }

    func move(_ from: URL, _ to: URL) -> PlanItem.Op { .move(from: from, to: to) }

    // MARK: Snapshots (no link following; includes xattrs, so Finder tags are covered)

    func snapshot(_ start: URL, directoryMtimes: Bool = false) throws -> [String: SecEntry] {
        var result: [String: SecEntry] = [:]
        func visit(_ url: URL, _ rel: String) throws {
            var st = stat()
            guard lstat(url.path, &st) == 0 else { throw SecError.setup("lstat \(url.path) errno \(errno)") }
            let type = st.st_mode & S_IFMT
            let typeName: String
            switch type {
            case S_IFREG: typeName = "file"
            case S_IFDIR: typeName = "dir"
            case S_IFLNK: typeName = "link"
            case S_IFIFO: typeName = "fifo"
            default: typeName = "other"
            }
            let bytes = type == S_IFREG ? try Data(contentsOf: url) : nil
            let link = type == S_IFLNK ? try fm.destinationOfSymbolicLink(atPath: url.path) : nil
            let mtime = (type == S_IFDIR && !directoryMtimes) ? nil
                : Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec) + TimeInterval(st.st_mtimespec.tv_nsec) / 1e9)
            result[rel] = SecEntry(type: typeName, bytes: bytes, link: link, xattrs: xattrs(url.path),
                                   mtime: mtime, mode: UInt16(st.st_mode & 0o7777))
            if type == S_IFDIR {
                for child in try fm.contentsOfDirectory(atPath: url.path).sorted() {
                    try visit(url.appendingPathComponent(child), rel + "/" + child)
                }
            }
        }
        try visit(start, ".")
        return result
    }
}

struct SecEntry: Equatable, CustomStringConvertible {
    var type: String
    var bytes: Data?
    var link: String?
    var xattrs: [String: Data]
    var mtime: Date?
    var mode: UInt16
    var description: String {
        "\(type) bytes=\(bytes?.count ?? -1) link=\(link ?? "-") xattrs=\(xattrs.keys.sorted()) mtime=\(mtime.map { "\($0.timeIntervalSince1970)" } ?? "-") mode=\(String(mode, radix: 8))"
    }
}

/// Keys whose entries differ between two snapshots, for readable failure messages.
func snapshotDiff(_ a: [String: SecEntry], _ b: [String: SecEntry]) -> [String] {
    Set(a.keys).union(b.keys).sorted().compactMap { key in
        a[key] == b[key] ? nil : "\(key): \(a[key].map(\.description) ?? "absent") -> \(b[key].map(\.description) ?? "absent")"
    }
}

// MARK: - Low-level file helpers

func realPath(_ path: String) -> String? {
    guard let p = realpath(path, nil) else { return nil }
    defer { free(p) }
    return String(cString: p)
}

func xattrs(_ path: String) -> [String: Data] {
    let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
    guard size > 0 else { return [:] }
    var buffer = [CChar](repeating: 0, count: size)
    let got = listxattr(path, &buffer, size, XATTR_NOFOLLOW)
    guard got > 0 else { return [:] }
    var result: [String: Data] = [:]
    for raw in buffer[0..<got].split(separator: 0) {
        let name = String(decoding: raw.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let length = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard length >= 0 else { continue }
        var data = Data(count: length)
        let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, length, 0, XATTR_NOFOLLOW) }
        if read >= 0 { result[name] = data.prefix(read) }
    }
    return result
}

func setXattr(_ path: String, _ name: String, _ value: Data) throws {
    let rc = value.withUnsafeBytes { setxattr(path, name, $0.baseAddress, value.count, 0, XATTR_NOFOLLOW) }
    if rc != 0 { throw SecError.setup("setxattr \(name) errno \(errno)") }
}

func setTags(_ url: URL, _ tags: [String]) throws {
    try (url as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
}

/// Reads tags of the item itself (the target is passed directly, so no link is involved).
func tags(_ url: URL) -> [String] {
    var copy = url
    copy.removeAllCachedResourceValues()
    return (try? copy.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
}

func inode(_ url: URL) -> UInt64? { var st = stat(); return lstat(url.path, &st) == 0 ? UInt64(st.st_ino) : nil }

/// Resolves the longest existing ancestor with realpath and appends the rest verbatim.
/// Returns nil when a remaining component is empty, "." or "..": such a destination is never acceptable.
func canonicalDestination(_ url: URL) -> String? {
    var tail: [String] = []
    var current = url.path
    while realPath(current) == nil {
        let ns = current as NSString
        let last = ns.lastPathComponent
        if last.isEmpty || current == "/" { return nil }
        tail.insert(last, at: 0)
        current = ns.deletingLastPathComponent
    }
    guard let head = realPath(current) else { return nil }
    for component in tail where component.isEmpty || component == "." || component == ".." || component.contains("\0") {
        return nil
    }
    return tail.isEmpty ? head : head + "/" + tail.joined(separator: "/")
}

/// Byte-wise, on purpose. String.hasPrefix compares grapheme clusters: "/root/" + a name that starts with a
/// combining mark does NOT "have the prefix" "/root/", because the slash and the mark form one character.
/// (This helper had that bug until the fuzzer hit a file named U+1A18…; the engine's Paths.isInside has it too: SEC-040.)
func isInside(_ path: String, _ rootPath: String) -> Bool { path.utf8.starts(with: (rootPath + "/").utf8) }

func opSource(_ op: PlanItem.Op) -> URL {
    switch op {
    case .move(let from, _), .rename(let from, _): return from
    case .addTag(let url, _), .trash(let url): return url
    }
}

func opDestination(_ op: PlanItem.Op) -> URL? {
    switch op {
    case .move(_, let to), .rename(_, let to): return to
    case .addTag, .trash: return nil
    }
}

func finalSummary(_ e: SquaredAwayEngine, _ folder: URL) async throws -> FolderSummary? {
    var last: FolderSummary?
    for try await s in e.scanner.summarize(folder) { last = s }
    return last
}

func openFileDescriptorCount() -> Int {
    (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1
}

func residentBytes() -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? info.resident_size : 0
}

/// What macOS charges this process (phys_footprint: dirty and compressed pages, minus pages malloc marked reusable).
/// It is the number Activity Monitor shows. Unlike resident size it does not fall when pages are compressed.
func footprintBytes() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return kr == KERN_SUCCESS ? info.phys_footprint : 0
}

/// Bytes allocated and not yet freed, summed over every malloc zone: the direct count of what the process still
/// holds. Blind to free pages malloc keeps for reuse and to page compression.
func liveHeapBytes() -> UInt64 {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    return UInt64(stats.size_in_use)
}

/// True in an AddressSanitizer build. Its allocator keeps freed blocks in a quarantine and reports its own
/// reservations, so `liveHeapBytes()` means nothing there (it read 5.8 GB after 24 small previews) and a memory
/// bound cannot be judged. Tests that judge memory say so in their output and judge only in a plain build.
let underAddressSanitizer: Bool = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__asan_init") != nil

/// Bytes malloc has taken from the system across all zones: what is in use plus free space it is keeping.
func heapReservedBytes() -> UInt64 {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    return UInt64(stats.size_allocated)
}

/// One entry per malloc zone: name, MB in use / MB reserved. Shows that the totals above cover every zone.
func heapZones() -> String {
    var addresses: UnsafeMutablePointer<vm_address_t>? = nil
    var count: UInt32 = 0
    guard malloc_get_all_zones(mach_task_self_, nil, &addresses, &count) == KERN_SUCCESS, let addresses else { return "zones unavailable" }
    return (0..<Int(count)).compactMap { index -> String? in
        guard let zone = UnsafeMutablePointer<malloc_zone_t>(bitPattern: addresses[index]) else { return nil }
        var stats = malloc_statistics_t()
        malloc_zone_statistics(zone, &stats)
        let name = malloc_get_zone_name(zone).map { String(cString: $0) } ?? "unnamed"
        return "\(name) \(stats.size_in_use >> 20)/\(stats.size_allocated >> 20)"
    }.joined(separator: ", ")
}

/// Samples phys_footprint every 20 ms on its own thread; `take()` returns the highest value since the last take.
final class FootprintPeak: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: UInt64 = 0
    private var running = true
    private let finished = DispatchSemaphore(value: 0)

    init() {
        Thread { [self] in
            while true {
                let now = footprintBytes()
                lock.lock(); if now > peak { peak = now }; let go = running; lock.unlock()
                if !go { break }
                usleep(20_000)
            }
            finished.signal()
        }.start()
    }

    func take() -> UInt64 {
        let now = footprintBytes()
        lock.lock(); defer { lock.unlock() }
        let result = max(peak, now); peak = 0
        return result
    }

    func stop() { lock.lock(); running = false; lock.unlock(); finished.wait() }
}

/// Unbuffered marker line on stderr so a parent can time a kill.
func childMark(_ text: String) { FileHandle.standardError.write(Data("SQUAREDAWAY_MARK \(text)\n".utf8)) }

// MARK: - Deterministic RNG for fuzzing (seed printed on failure)

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func fuzzSeed() -> UInt64 {
    if let s = Env.string("SQUAREDAWAY_SEC_SEED"), let v = UInt64(s) { return v }
    return UInt64.random(in: 1...UInt64.max)
}

// MARK: - Child processes (crash, hang and kill isolation)

struct ChildOutcome: CustomStringConvertible {
    var exitedNormally: Bool
    var status: Int32
    var timedOut: Bool
    var killedByUs: Bool
    var markerSeen: Bool
    var elapsedAfterMarker: TimeInterval
    var output: String
    var cleanExit: Bool { exitedNormally && status == 0 && !timedOut }
    var description: String {
        "exitedNormally=\(exitedNormally) status=\(status) timedOut=\(timedOut) killed=\(killedByUs) marker=\(markerSeen)\n" +
        output.split(separator: "\n").suffix(25).joined(separator: "\n")
    }
}

enum Child {
    static var executable: URL? {
        if let u = Bundle.main.executableURL, FileManager.default.isExecutableFile(atPath: u.path) { return u }
        let a = ProcessInfo.processInfo.arguments[0]
        let u = URL(fileURLWithPath: a, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
        return FileManager.default.isExecutableFile(atPath: u.path) ? u : nil
    }

    /// Runs one child entry point (a test in ChildEntryPoints gated on SQUAREDAWAY_SEC_CHILD) in a new process.
    /// `killAfter`: SIGKILL the child this long after it prints `SQUAREDAWAY_MARK <marker>`.
    static func run(_ entry: String, arg: String, timeout: TimeInterval,
                    marker: String? = nil, killAfter: TimeInterval? = nil,
                    env extra: [String: String] = [:]) throws -> ChildOutcome {
        guard let exe = executable else { throw SecError.noExecutable }
        let logURL = URL(fileURLWithPath: arg).appendingPathComponent("child-\(entry)-\(UUID().uuidString).log")
        // open(2), not FileManager.createFile: createFile stages through the system temp folder, which the
        // write jail denies, and then fails silently.
        let logFD = open(logURL.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard logFD >= 0 else { throw SecError.setup("cannot create child log \(logURL.path): errno \(errno)") }
        let log = FileHandle(fileDescriptor: logFD, closeOnDealloc: true)
        defer { try? log.close() }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--filter", entry]
        var env = ProcessInfo.processInfo.environment
        env["SQUAREDAWAY_SEC_CHILD"] = entry
        env["SQUAREDAWAY_SEC_ARG"] = arg
        for (k, v) in extra { env[k] = v }
        p.environment = env
        p.standardOutput = log
        p.standardError = log
        try p.run()
        let start = Date()
        var markerAt: Date?
        var killed = false, timedOut = false
        let needle = marker.map { "SQUAREDAWAY_MARK \($0)" }
        while p.isRunning {
            if let needle, markerAt == nil,
               let text = try? String(contentsOf: logURL, encoding: .utf8), text.contains(needle) {
                markerAt = Date()
            }
            if let markerAt, let killAfter, Date().timeIntervalSince(markerAt) >= killAfter {
                kill(p.processIdentifier, SIGKILL); killed = true; break
            }
            if Date().timeIntervalSince(start) > timeout {
                kill(p.processIdentifier, SIGKILL); timedOut = true; break
            }
            usleep(1_000)
        }
        p.waitUntilExit()
        let output = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: logURL) // our own log file
        let elapsed = markerAt.map { Date().timeIntervalSince($0) } ?? 0
        return ChildOutcome(exitedNormally: p.terminationReason == .exit, status: p.terminationStatus,
                            timedOut: timedOut, killedByUs: killed, markerSeen: markerAt != nil || output.contains(needle ?? "\u{1}"),
                            elapsedAfterMarker: elapsed, output: output)
    }
}

/// Sets up an engine-backed fixture in the parent, then drops the engine so the child is the only writer.
func preparedFixture(_ label: String, populate: (SecFixture) throws -> Void) async throws -> SecFixture {
    let f = try SecFixture(label)
    try populate(f)
    let e = try await f.live()
    await e.roots.stopAccessingAll()
    return f
}
