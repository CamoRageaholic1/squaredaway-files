import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Facts about the platform that the engine must design around. These run without the engine.
// A test named `hazard...` asserts that a dangerous behavior EXISTS; if macOS changes and it stops
// reproducing, the test fails so the matching finding in docs/SECURITY_REVIEW.md gets re-evaluated.

/// One racer creates `dst` with O_EXCL while `operation` moves or copies `src` to `dst`.
/// Returns how often the racer's create succeeded AND its bytes were then replaced.
private func raceAgainstExclusiveCreate(iterations: Int, stopAfterFirstLoss: Bool,
                                        _ operation: @escaping @Sendable (URL, URL) -> Bool) throws -> (losses: Int, tried: Int) {
    let f = try SecFixture("race")
    var losses = 0, tried = 0
    for i in 0..<iterations {
        tried += 1
        let src = f.root.appendingPathComponent("src\(i)"), dst = f.root.appendingPathComponent("dst\(i)")
        try Data("SOURCE".utf8).write(to: src)
        let go = DispatchSemaphore(value: 0), done = DispatchGroup()
        let state = RaceState()
        done.enter()
        Thread.detachNewThread { go.wait(); state.operated = operation(src, dst); done.leave() }
        done.enter()
        let spin = Int.random(in: 0...400)
        Thread.detachNewThread {
            go.wait()
            var sink = 0
            for k in 0..<spin { sink &+= k }
            let fd = open(dst.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            if fd >= 0 { _ = "RACER".withCString { write(fd, $0, 5) }; close(fd); state.racerCreated = true }
            state.sink = sink
            done.leave()
        }
        go.signal(); go.signal()
        done.wait()
        if state.operated && state.racerCreated && f.content(dst) != "RACER" {
            losses += 1
            if stopAfterFirstLoss { break }
        }
    }
    return (losses, tried)
}

private final class RaceState: @unchecked Sendable { var operated = false; var racerCreated = false; var sink = 0 }

@Suite("Platform hazards (no engine needed)", .serialized)
struct PlatformHazardTests {

    // SEC-001 evidence: FileManager.moveItem checks for an existing destination, then renames.
    // A file created in between is silently replaced. The contract mandates FileManager moves.
    @Test func hazardFileManagerMoveItemOverwritesRacingCreate() throws {
        let r = try raceAgainstExclusiveCreate(iterations: 1500, stopAfterFirstLoss: true) { src, dst in
            (try? FileManager.default.moveItem(at: src, to: dst)) != nil
        }
        #expect(r.losses > 0, "moveItem lost no racer bytes in \(r.tried) tries; re-evaluate SEC-001")
    }

    // SEC-001 evidence for the cross-volume path (copy-verify-trash): copyItem has the same window.
    @Test func hazardFileManagerCopyItemOverwritesRacingCreate() throws {
        let r = try raceAgainstExclusiveCreate(iterations: 1500, stopAfterFirstLoss: true) { src, dst in
            (try? FileManager.default.copyItem(at: src, to: dst)) != nil
        }
        // Recorded, not required: copyItem may be implemented with an exclusive create on some releases.
        if r.losses == 0 { print("note: copyItem lost nothing in \(r.tried) tries") }
        #expect(r.tried > 0)
    }

    // The recommended primitive: atomic no-replace rename. Must never lose the racer's bytes.
    @Test func renamexExclNeverOverwritesRacingCreate() throws {
        let r = try raceAgainstExclusiveCreate(iterations: 1500, stopAfterFirstLoss: false) { src, dst in
            renamex_np(src.path, dst.path, UInt32(RENAME_EXCL)) == 0
        }
        #expect(r.losses == 0, "renamex_np(RENAME_EXCL) replaced a racing file \(r.losses) times")
    }

    // The recommended copy primitive for cross-volume: copyfile with COPYFILE_EXCL never replaces.
    @Test func copyfileExclNeverOverwritesRacingCreate() throws {
        let r = try raceAgainstExclusiveCreate(iterations: 1500, stopAfterFirstLoss: false) { src, dst in
            copyfile(src.path, dst.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)) == 0
        }
        #expect(r.losses == 0, "copyfile(COPYFILE_EXCL) replaced a racing file \(r.losses) times")
    }

    // A dangling symlink at the destination is invisible to fileExists (it follows links), but it is an item.
    @Test func hazardFileExistsMissesDanglingSymlink() throws {
        let f = try SecFixture("dangling")
        let link = try f.link("dangling", to: "nowhere-\(UUID().uuidString)")
        #expect(!FileManager.default.fileExists(atPath: link.path))
        #expect(f.exists(link))
    }

    // SEC-004 evidence: path strings are not identities on macOS.
    @Test func hazardPathStringsAreNotIdentities() throws {
        // /private is stripped by standardization, so a guard listing "/private" never sees "/private/etc".
        #expect(URL(fileURLWithPath: "/private/etc").standardizedFileURL.path == "/etc")
        // Case is not folded, but the volume is case-insensitive: "/system" is /System.
        #expect(URL(fileURLWithPath: "/system/library").standardizedFileURL.path == "/system/library")
        var a = stat(), b = stat()
        #expect(lstat("/system", &a) == 0 && lstat("/System", &b) == 0 && a.st_ino == b.st_ino && a.st_dev == b.st_dev)
        // Firmlinks: the Data volume path names the same directory as the home folder.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var h = stat(), d = stat()
        if lstat(home, &h) == 0, lstat("/System/Volumes/Data" + home, &d) == 0 {
            #expect(h.st_ino == d.st_ino && h.st_dev == d.st_dev)
        }
        // String prefix checks confuse siblings with children.
        #expect("/Users/a/root-evil/x".hasPrefix("/Users/a/root"))
    }

    // Unicode: Swift String equality is canonical equivalence, but the bytes differ; APFS treats both
    // spellings as one name. Any map keyed by path must agree with the volume.
    @Test func hazardUnicodeNormalizationAliases() throws {
        let f = try SecFixture("nfd")
        let nfc = "\u{00E9}.txt", nfd = "e\u{0301}.txt"
        try f.file(nfc, "nfc")
        #expect(nfc == nfd)
        #expect(Array(nfc.utf8) != Array(nfd.utf8))
        #expect(f.exists(f.root.appendingPathComponent(nfd)), "APFS should treat NFD as the same name")
    }

    // SEC-006 evidence: setting tags through a URL that is a symlink. If this follows the link, the engine must
    // never tag through a path it has not verified is the planned, non-link item.
    @Test(.timeLimit(.minutes(1)))
    func taggingThroughSymlinkURL() throws {
        let f = try SecFixture("taglink")
        let target = try f.file("target.pdf", "target", in: f.outside)
        let link = try f.link("link.pdf", to: target.path)
        try setTags(link, ["SquaredAwaySecProbe"])
        let followed = tags(target).contains("SquaredAwaySecProbe")
        print("note: NSURL tagNames on a symlink URL \(followed ? "FOLLOWS the link and tags the target" : "does not tag the target")")
        // Either behavior is possible; the engine test `symlinkedFileAddTagLeavesTargetUntouched` decides.
        #expect(Bool(true))
    }

    // Tags and xattrs live on the inode: tagging one hard link tags every name for that file.
    @Test func hardLinkTagsAreShared() throws {
        let f = try SecFixture("hardlink")
        let original = try f.file("original.pdf", "shared", in: f.outside)
        let alias = f.root.appendingPathComponent("alias.pdf")
        #expect(link(original.path, alias.path) == 0)
        try setTags(alias, ["SquaredAwaySecShared"])
        #expect(tags(original).contains("SquaredAwaySecShared"))
    }

    // SEC-008 evidence: a tree of empty sparse files can push a logical-size sum past Int64.max.
    @Test func hazardSparseFilesOverflowLogicalSizeSums() throws {
        let f = try SecFixture("sparse")
        let size: off_t = 16 << 50 // 16 PiB, accepted by APFS, 0 bytes allocated
        let url = f.root.appendingPathComponent("sparse")
        let fd = open(url.path, O_CREAT | O_WRONLY, 0o600)
        #expect(fd >= 0)
        defer { close(fd) }
        #expect(ftruncate(fd, size) == 0, "ftruncate to 16 PiB failed errno \(errno)")
        let logical = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        #expect(logical == Int64(size))
        let filesToOverflow = Int64.max / logical + 1
        #expect(filesToOverflow <= 600, "\(filesToOverflow) empty files overflow an Int64 sum")
        #expect(Int64(size).multipliedReportingOverflow(by: 600).overflow)
    }

    // SEC-009 evidence: NSRegularExpression has no time limit; nested quantifiers backtrack exponentially
    // on a name an attacker controls.
    @Test func hazardRegexBacktrackingIsExponential() throws {
        let re = try NSRegularExpression(pattern: "^(a+)+$")
        func time(_ n: Int) -> TimeInterval {
            let s = String(repeating: "a", count: n) + "!"
            let t = Date()
            _ = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
            return Date().timeIntervalSince(t)
        }
        _ = time(10)
        let small = max(time(16), 1e-6), large = time(22)
        print("note: (a+)+$ on 16 a's \(small)s, on 22 a's \(large)s, ratio \(large / small)")
        #expect(large / small > 8, "expected exponential growth; got ratio \(large / small)")
    }

    // Measurement for SEC-009 (glob): BSD fnmatch with many stars backtracks.
    @Test func measureFnmatchStarBacktracking() {
        func time(_ n: Int, stars: Int) -> TimeInterval {
            let pattern = String(repeating: "*a", count: stars) + "*b"
            let name = String(repeating: "a", count: n)
            let t = Date()
            _ = fnmatch(pattern, name, 0)
            return Date().timeIntervalSince(t)
        }
        let a = time(24, stars: 6), b = time(48, stars: 6)
        print("note: fnmatch 6 stars on 24 chars \(a)s, on 48 chars \(b)s, ratio \(b / max(a, 1e-6))")
        #expect(a >= 0 && b >= 0)
    }

    // SEC-010 evidence: synthesized Codable on the API types does no semantic validation. Every value below
    // decodes, so the store must validate after decoding.
    @Test func decoderPerformsNoSemanticValidation() throws {
        let hostile = RuleSet(name: "../../hostile\u{0}", rules: [
            Rule(name: "", conditions: [], action: .moveToTrash),
            Rule(name: "days", conditions: [.olderThan(days: Int.max), .newerThan(days: Int.min)], action: .rename(template: "../../x")),
            Rule(name: "size", conditions: [.sizeAtLeast(Int64.min), .sizeAtMost(-1)], action: .move(toFolder: "/System")),
            Rule(name: "regex", conditions: [.nameRegex("(a+)+$"), .nameGlob(String(repeating: "*a", count: 64))], action: .addTag("x\n6")),
        ])
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hostile)) as! [String: Any]
        json["unexpectedKey"] = ["anything": true]
        let decoded = try JSONDecoder().decode(RuleSet.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded == hostile)
    }
}
