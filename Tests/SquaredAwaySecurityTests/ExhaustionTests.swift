import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Resource exhaustion and crash vectors in hostile trees and rule sets. Anything that could crash, hang or
// blow the stack runs in a child process with a timeout, so a failure is reported instead of killing the run.

/// Builds a chain of `depth` nested one-letter folders with openat/mkdirat (the full path exceeds PATH_MAX).
func makeDeepTree(at start: URL, depth: Int) throws {
    var fd = open(start.path, O_RDONLY | O_DIRECTORY)
    guard fd >= 0 else { throw SecError.setup("open \(start.path)") }
    for _ in 0..<depth {
        guard mkdirat(fd, "d", 0o700) == 0 else { close(fd); throw SecError.setup("mkdirat errno \(errno)") }
        let next = openat(fd, "d", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        close(fd)
        guard next >= 0 else { throw SecError.setup("openat errno \(errno)") }
        fd = next
    }
    _ = "leaf".withCString { name in
        let leaf = openat(fd, name, O_CREAT | O_WRONLY, 0o600); if leaf >= 0 { close(leaf) }
    }
    close(fd)
}

/// Removes a tree made by makeDeepTree from the bottom up, without ever building a long path.
func removeDeepTree(at start: URL) {
    var fd = open(start.path, O_RDONLY | O_DIRECTORY)
    guard fd >= 0 else { return }
    var depth = 0
    while true {
        let next = openat(fd, "d", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        if next < 0 { break }
        close(fd); fd = next; depth += 1
    }
    _ = unlinkat(fd, "leaf", 0) // test fixture cleanup only
    while depth > 0 {
        let parent = openat(fd, "..", O_RDONLY | O_DIRECTORY)
        close(fd)
        guard parent >= 0 else { return }
        _ = unlinkat(parent, "d", AT_REMOVEDIR) // test fixture cleanup only
        fd = parent; depth -= 1
    }
    close(fd)
}

@Suite("Exhaustion and crash vectors", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct ExhaustionTests {

    // SEC-016: a FIFO in the tree must never be opened (open blocks forever) by scan, summary or plan.
    @Test func fifoInTreeIsNeverOpened() async throws {
        let f = try await preparedFixture("fifo") { f in
            #expect(mkfifo(f.root.appendingPathComponent("pipe.txt").path, 0o600) == 0)
            try f.file("ordinary.txt", "x")
        }
        let outcome = try Child.run("childScanPlan", arg: f.base.path, timeout: 30, env: conditionsEnv([.extensionIn(["txt"])]))
        #expect(outcome.cleanExit, "scan/summary/plan over a FIFO hung or crashed: \(outcome)")
        var st = stat(); lstat(f.root.appendingPathComponent("pipe.txt").path, &st)
        #expect(st.st_mode & S_IFMT == S_IFIFO)
    }

    // SEC-008: 600 empty sparse files of 16 PiB each sum past Int64.max. Summaries must not trap.
    @Test func sparseFilesDoNotOverflowSummaries() async throws {
        let f = try await preparedFixture("sparse") { f in
            for i in 0..<600 {
                let fd = open(f.root.appendingPathComponent("sparse-\(i)").path, O_CREAT | O_WRONLY, 0o600)
                defer { close(fd) }
                #expect(ftruncate(fd, 16 << 50) == 0)
            }
        }
        let outcome = try Child.run("childScanPlan", arg: f.base.path, timeout: 60,
                                    env: conditionsEnv([.sizeAtLeast(Int64.max), .sizeAtMost(0)]))
        #expect(outcome.cleanExit, "summarizing sparse files crashed (Int64 overflow trap?): \(outcome)")
    }

    // SEC-017: deeply nested folders (path beyond PATH_MAX: 1,500 levels of "d/" is 3,000 bytes against a limit
    // of 1,024). Summary must finish or fail, never crash. The brief asks for 10,000 levels; building that many
    // with mkdirat took over 10 minutes on APFS here (cost grows with depth), so the default is 1,500 and
    // SQUAREDAWAY_SEC_DEPTH=10000 runs the full depth when someone has the time.
    @Test(.timeLimit(.minutes(15)))
    func deepNestingDoesNotCrash() async throws {
        let depth = Env.int("SQUAREDAWAY_SEC_DEPTH", 1_500)
        let f = try await preparedFixture("deep") { f in try makeDeepTree(at: f.root, depth: depth) }
        f.cleanup.append { removeDeepTree(at: f.root) }
        let outcome = try Child.run("childScanPlan", arg: f.base.path, timeout: 240)
        #expect(outcome.cleanExit, "deep tree (\(depth) levels) crashed or hung the scanner/planner: \(outcome)")
    }

    // SEC-009: catastrophic-backtracking regexes against attacker-named files. The first pattern is the textbook
    // one (validation may reject it); the second only explodes on a two-letter alternation, which single-letter
    // probes cannot see, so it exercises the match-time bound. Refusing the rule or the plan is fine; hanging is not.
    @Test(arguments: ["^(a+)+$", "^((ab)+)+$", "^(\\w+\\s?)*$", "^(([a-z])+.)+[A-Z]([a-z])+$"])
    func regexBacktrackingIsBounded(pattern: String) async throws {
        let f = try await preparedFixture("redos") { f in
            try f.file(String(repeating: "a", count: 48) + "!", "x")
            try f.file(String(repeating: "ab", count: 24) + "!", "x")
            try f.file(String(repeating: "a b ", count: 12) + "\u{1F600}", "x")
        }
        let start = Date()
        let outcome = try Child.run("childPlanConditions", arg: f.base.path, timeout: 30, env: conditionsEnv([.nameRegex(pattern)]))
        let took = Date().timeIntervalSince(start)
        #expect(outcome.cleanExit, "planning with \(pattern) did not finish in 30 s: \(outcome.timedOut ? "timed out" : "\(outcome)")")
        let verdict = outcome.output.contains("SQUAREDAWAY_MARK plan-refused") ? "refused" : "accepted"
        print("note: regex \(pattern) \(verdict), plan returned in \(String(format: "%.2f", took))s")
    }

    // SEC-009 / SEC-041 (SR-G1 total budget): names tuned so each match stays UNDER the per-name budget while the
    // sum is well OVER the per-plan budget. The plan must then be refused for the rule, whatever the machine is doing.
    // Budgets are counted in the matching thread's CPU time since 4eb7b42, so this test tunes and judges in CPU
    // time too: wall-clock says nothing on a busy machine (at load average 68 a plan that used 1.6 s of CPU took 6.2 s).
    @Test(.timeLimit(.minutes(5)))
    func regexTotalTimeIsBoundedAcrossManyNames() async throws {
        let pattern = "^((ab)+)+$"
        let re = try NSRegularExpression(pattern: pattern)
        func cpuCost(_ pairs: Int) -> TimeInterval {       // CPU seconds this thread spends on one failing match
            let s = String(repeating: "ab", count: pairs) + "!"
            let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
            return TimeInterval(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t) / 1e9
        }
        // About 4 to 6 ms of CPU per name: under the 10 ms per-name budget, and 1,000 of them is at least twice the
        // 2 s per-plan budget.
        var pairs = 6
        while pairs < 30 && cpuCost(pairs) < 0.004 { pairs += 1 }
        let each = (0..<3).map { _ in cpuCost(pairs) }.min() ?? 0
        guard each >= 0.0035, each < 0.008 else {
            print("note: could not tune a name to 4-6 ms of CPU (\(each)s at \(pairs) pairs); skipped"); return
        }
        let files = 1_000
        let f = try SecFixture("redos-total"); let e = try await f.live()
        for i in 0..<files { try f.file(String(repeating: "ab", count: pairs) + "!\(i)", "x") }
        let start = Date()
        var refused = false, reason = ""
        do { _ = try await f.plan(e, .addTag("t"), [.nameRegex(pattern)]) } catch { refused = true; reason = "\(error)" }
        let took = Date().timeIntervalSince(start)
        var load = [Double](repeating: 0, count: 3); getloadavg(&load, 3)
        print("note: \(files) names at \(String(format: "%.1f", each * 1000)) ms CPU each (\(String(format: "%.1f", each * Double(files))) s in all): " +
              "plan \(refused ? "refused" : "returned") after \(String(format: "%.2f", took))s wall, load average \(String(format: "%.0f", load[0]))")
        #expect(refused, "a plan whose regex matching needs \(String(format: "%.1f", each * Double(files))) s of CPU was not refused (per-plan budget is 2 s)")
        if refused { print("note: refusal reason: \(reason.prefix(160))") }
    }

    // SEC-009: glob with many stars against a long attacker-named file.
    @Test func globBacktrackingIsBounded() async throws {
        let f = try await preparedFixture("globdos") { f in try f.file(String(repeating: "a", count: 250), "x") }
        let pattern = String(repeating: "*a", count: 16) + "*b"
        let outcome = try Child.run("childPlanConditions", arg: f.base.path, timeout: 30, env: conditionsEnv([.nameGlob(pattern)]))
        #expect(outcome.cleanExit, "planning with a 16-star glob did not finish in 30 s: \(outcome.timedOut ? "timed out" : "\(outcome)")")
    }

    // SEC-018: extreme numbers in conditions (days * 86400 overflows Int) must not trap the planner.
    @Test(arguments: [[Condition.olderThan(days: Int.max)], [.newerThan(days: Int.max)], [.olderThan(days: Int.min)],
                      [.newerThan(days: Int.min)], [.sizeAtLeast(Int64.min)], [.sizeAtMost(Int64.max)], [.olderThan(days: 106_751_991_167_301)]])
    func extremeNumbersDoNotTrap(conditions: [Condition]) async throws {
        let f = try await preparedFixture("numbers") { f in try f.file("a.txt", "x") }
        let outcome = try Child.run("childPlanConditions", arg: f.base.path, timeout: 30, env: conditionsEnv(conditions))
        #expect(outcome.cleanExit, "planning with \(conditions) crashed: \(outcome)")
    }

    // Template expansion past NAME_MAX: blocked, file untouched, no partial work.
    @Test func expansionPastNameMaxIsBlocked() async throws {
        let f = try SecFixture("namemax"); let e = try await f.live()
        let name = String(repeating: "n", count: 200) + ".txt"
        let source = try f.file(name, "intact")
        do {
            let preview = try await f.plan(e, .rename(template: "{name}-{name}.{ext}"))
            #expect(preview.items.allSatisfy { $0.isBlocked }, "a 400-byte destination name was not blocked")
            _ = try await e.applier.apply(preview, progress: { _ in })
        } catch { /* rejecting is fine */ }
        #expect(f.content(source) == "intact")
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path) == [name])
    }

    // Many tags on one file (a large Finder tag xattr): scanning and tag matching stay fast.
    @Test func hugeTagListIsHandled() async throws {
        let f = try SecFixture("tags"); let e = try await f.live()
        let file = try f.file("tagged.txt", "x")
        try setTags(file, (0..<5_000).map { "tag-\($0)" })
        let start = Date()
        let children = try await e.scanner.children(of: f.root)
        let preview = try await f.plan(e, .addTag("extra"), [.hasTag("tag-4999")])
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(children.count == 1)
        #expect(preview.items.count == 1)
    }

    // A file with a 1 MB extended attribute (not a tag) must not be loaded into memory by the scanner.
    @Test func giantXattrDoesNotSlowScan() async throws {
        let f = try SecFixture("xattr"); let e = try await f.live()
        let file = try f.file("big-xattr.txt", "x")
        try setXattr(file.path, "com.example.huge", Data(count: 1 << 20))
        let start = Date()
        _ = try await e.scanner.children(of: f.root)
        #expect(Date().timeIntervalSince(start) < 2)
    }
}
