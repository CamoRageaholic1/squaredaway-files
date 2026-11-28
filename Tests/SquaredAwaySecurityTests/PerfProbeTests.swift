import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Opt-in timing probe (SQUAREDAWAY_SEC_PERF=1), not a pass/fail gate: how long does the engine take to list one flat
// folder of 100,000 entries, quiet and under CPU load, and where does the time go? Written to settle whether the
// 4 to 7 s seen in the soak is a regression or a busy machine. Knob: SQUAREDAWAY_SEC_PERF_FILES (default 100000).

private final class Burner: @unchecked Sendable {
    private var stop = false
    private let lock = NSLock()
    private var threads = 0
    func start(threads count: Int) {
        for _ in 0..<count {
            Thread.detachNewThread { [self] in
                var x: UInt64 = 1
                while true {
                    for _ in 0..<200_000 { x = x &* 6364136223846793005 &+ 1442695040888963407 }
                    lock.lock(); let done = stop; lock.unlock()
                    if done { break }
                }
                _ = x
            }
        }
    }
    func halt() { lock.lock(); stop = true; lock.unlock() }
}

@Suite("Performance probe (opt-in)", .enabled(if: SecurityRuntime.engineAvailable && Env.string("SQUAREDAWAY_SEC_PERF") == "1"), .serialized)
struct PerfProbeTests {
    @Test(.timeLimit(.minutes(30)))
    func listingOneFlatFolder() async throws {
        let files = Env.int("SQUAREDAWAY_SEC_PERF_FILES", 100_000)
        let f = try SecFixture("perf")
        for i in 0..<files {
            let fd = open(f.root.appendingPathComponent("s\(i).txt").path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            guard fd >= 0 else { throw SecError.setup("create errno \(errno)") }
            close(fd)
        }
        let e = try await f.live()
        func seconds(_ body: () throws -> Void) rethrows -> Double { let t = Date(); try body(); return Date().timeIntervalSince(t) }
        func fmt(_ xs: [Double]) -> String { xs.map { String(format: "%.2f", $0) }.joined(separator: " / ") }

        // Where the time goes, measured with the same primitives the scanner uses.
        var names: [String] = []
        let tNames = try seconds { names = try FileManager.default.contentsOfDirectory(atPath: f.root.path) }
        let tStat = seconds { var st = stat(); for n in names { _ = lstat(f.root.path + "/" + n, &st) } }
        let tXattr = seconds { for n in names { _ = getxattr(f.root.path + "/" + n, "com.apple.metadata:_kMDItemUserTags", nil, 0, 0, XATTR_NOFOLLOW) } }
        let tSort = seconds { _ = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        let tPlainSort = seconds { _ = names.sorted() }
        print("perf: \(files) entries. readdir \(String(format: "%.2f", tNames))s, lstat each \(String(format: "%.2f", tStat))s, " +
              "tag xattr each \(String(format: "%.2f", tXattr))s, Finder-order sort \(String(format: "%.2f", tSort))s (plain byte sort \(String(format: "%.2f", tPlainSort))s)")

        var quiet: [Double] = []
        for _ in 0..<5 { let t = Date(); let c = try await e.scanner.children(of: f.root); quiet.append(Date().timeIntervalSince(t)); #expect(c.count == files) }
        let burner = Burner(); burner.start(threads: ProcessInfo.processInfo.activeProcessorCount * 2)
        var loaded: [Double] = []
        for _ in 0..<5 { let t = Date(); _ = try await e.scanner.children(of: f.root); loaded.append(Date().timeIntervalSince(t)) }
        burner.halt()
        var load = [Double](repeating: 0, count: 3); getloadavg(&load, 3)
        print("perf: engine children(of:) of \(files) entries, 5 runs: \(fmt(quiet)) s with no load from this test; " +
              "\(fmt(loaded)) s with \(ProcessInfo.processInfo.activeProcessorCount * 2) busy threads (\(ProcessInfo.processInfo.activeProcessorCount) cores; system load average \(String(format: "%.1f", load[0])))")
    }
}
