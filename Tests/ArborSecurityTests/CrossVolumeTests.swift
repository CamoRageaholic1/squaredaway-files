import Darwin
import Foundation
import Testing
@testable import ArborCore

// Cross-volume moves on a real second volume: a small APFS disk image created and mounted inside the test's
// own temporary folder (hdiutil, -nobrowse, never in /Volumes' Finder view), detached on cleanup.
// Covers copy-verify-then-trash (invariant 4), disk full mid-copy, a read-only destination volume, and the
// destination volume vanishing mid-copy. The rule everywhere: the source is never removed before a verified
// copy exists, and nothing incomplete ever carries the final name.

final class DiskImage {
    let image: URL, mount: URL
    private(set) var attached = false

    init(in base: URL, megabytes: Int, readOnly: Bool = false) throws {
        image = base.appendingPathComponent("vol-\(UUID().uuidString.prefix(6)).dmg")
        mount = base.appendingPathComponent("mnt-\(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try Self.hdiutil(["create", "-quiet", "-size", "\(megabytes)m", "-fs", "APFS", "-volname", "ArborSec", "-type", "UDIF", image.path])
        try attach(readOnly: readOnly)
    }

    func attach(readOnly: Bool = false) throws {
        var args = ["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mount.path]
        if readOnly { args.append("-readonly") }
        try Self.hdiutil(args + [image.path])
        attached = true
    }

    func detach(force: Bool = true) {
        guard attached else { return }
        _ = try? Self.hdiutil(["detach", "-quiet"] + (force ? ["-force"] : []) + [mount.path])
        attached = false
    }

    deinit { detach() }

    /// hdiutil exists AND can create and mount an image here (it may be refused inside a sandbox). Probed once.
    static let available: Bool = {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil"), let root = try? TestTempRoot.url() else { return false }
        let probe = root.appendingPathComponent("ArborSec-hdiutil-probe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: probe) }   // our own probe folder
        guard (try? FileManager.default.createDirectory(at: probe, withIntermediateDirectories: true)) != nil,
              let image = try? DiskImage(in: probe, megabytes: 8) else {
            print("note: hdiutil cannot create or mount a disk image here; cross-volume suite skipped")
            return false
        }
        image.detach()
        return true
    }()

    @discardableResult
    static func hdiutil(_ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw SecError.setup("hdiutil \(args.first ?? "") exited \(p.terminationStatus)") }
        return p.terminationStatus
    }
}

/// Root on the boot volume (f.root) plus a second granted root on a disk image.
private func twoVolumeFixture(_ label: String, megabytes: Int = 64) async throws -> (SecFixture, DiskImage, URL, ArborEngine) {
    let f = try SecFixture(label)
    let img = try DiskImage(in: f.base, megabytes: megabytes)
    f.cleanup.append { img.detach() }
    let dest = img.mount.appendingPathComponent("dest", isDirectory: true)
    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    let e = try await f.live()
    try await e.roots.addRoot(dest)
    return (f, img, dest, e)
}

private func noFinalNameOrComplete(_ url: URL, expected: Data) -> Bool {
    guard let data = FileManager.default.contents(atPath: url.path) else { return true }   // absent is fine
    return data == expected                                                                 // present must be complete
}

@Suite("Durability: cross-volume", .enabled(if: SecurityRuntime.engineAvailable && DiskImage.available), .serialized)
struct CrossVolumeTests {

    @Test(.timeLimit(.minutes(5)))
    func crossVolumeMoveCopiesVerifiesThenTrashesAndUndoRestores() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xvol")
        let name = "xvol-\(UUID().uuidString.prefix(8)).bin"
        let bytes = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let source = f.root.appendingPathComponent(name)
        try bytes.write(to: source)
        try setXattr(source.path, "com.arbor.sec.marker", Data("xattr survives".utf8))
        try setTags(source, ["ArborSecXvol"])
        let preview = try await e.planner.plan(manual: [.move(from: source, to: dest.appendingPathComponent(name))], roots: [f.root, dest])
        #expect(preview.items.first?.issues.contains(.crossVolume) == true, "cross-volume move not flagged in the preview")
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first)
        #expect(entry.outcome == .done, "cross-volume move did not complete: \(entry.message ?? "")")
        let copy = dest.appendingPathComponent(name)
        #expect(FileManager.default.contents(atPath: copy.path) == bytes)
        #expect(xattrs(copy.path)["com.arbor.sec.marker"] == Data("xattr survives".utf8), "xattrs lost in the copy")
        #expect(tags(copy).contains("ArborSecXvol"), "Finder tags lost in the copy")
        #expect(!f.exists(source), "source still at its place after a done cross-volume move")
        #expect(entry.sourceTrashPath != nil, "the original's Trash location was not recorded")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(FileManager.default.contents(atPath: source.path) == bytes, "undo did not bring the original back")
    }

    // Disk full: the copy cannot complete. Source untouched; nothing incomplete under the final name.
    @Test(.timeLimit(.minutes(5)))
    func diskFullDuringCopyLeavesSourceAndNoFinalName() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xfull", megabytes: 20)
        let name = "big.bin"
        let source = f.root.appendingPathComponent(name)
        let bytes = Data(repeating: 0xA7, count: 48 << 20)   // 48 MB into a 20 MB volume
        try bytes.write(to: source)
        _ = try? await f.applyOps(e, [.move(from: source, to: dest.appendingPathComponent(name))], roots: [f.root, dest])
        #expect(FileManager.default.contents(atPath: source.path) == bytes, "source changed or vanished after a failed copy")
        #expect(noFinalNameOrComplete(dest.appendingPathComponent(name), expected: bytes), "a partial copy carries the final name")
    }

    // Read-only destination volume: refused, source untouched.
    @Test(.timeLimit(.minutes(5)))
    func readOnlyDestinationVolumeIsRefused() async throws {
        let (f, img, dest, e) = try await twoVolumeFixture("xro")
        let source = try f.file("ro.txt", "stays")
        img.detach()
        try img.attach(readOnly: true)
        _ = try? await f.applyOps(e, [.move(from: source, to: dest.appendingPathComponent("ro.txt"))], roots: [f.root, dest])
        #expect(f.content(source) == "stays")
        #expect(!f.exists(dest.appendingPathComponent("ro.txt")))
    }

    // The destination volume vanishes mid-copy (forced detach). The source must still be at its place, and after
    // re-mounting nothing incomplete sits under the final name.
    @Test(.timeLimit(.minutes(5)))
    func destinationUnmountedMidCopyNeverLosesSource() async throws {
        let (f, img, dest, e) = try await twoVolumeFixture("xgone", megabytes: 400)
        let name = "large.bin"
        let source = f.root.appendingPathComponent(name)
        let bytes = Data(repeating: 0x5D, count: 256 << 20)
        try bytes.write(to: source)
        let preview = try await e.planner.plan(manual: [.move(from: source, to: dest.appendingPathComponent(name))], roots: [f.root, dest])
        let started = DispatchSemaphore(value: 0), flag = CancelFlag()
        let task = Task { try await e.applier.apply(preview) { _ in if flag.mark() { started.signal() } } }
        _ = started.wait(timeout: .now() + 30)
        usleep(150_000)              // let the copy get going
        img.detach(force: true)
        _ = await task.result
        #expect(FileManager.default.contents(atPath: source.path) == bytes, "the source is not intact after the destination vanished")
        try img.attach()
        #expect(noFinalNameOrComplete(dest.appendingPathComponent(name), expected: bytes), "a partial copy carries the final name")
    }
}
