import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Volumes that are not APFS (chief 2026-11-28 15:04, after fable-review's remark on AC8): the engine proves
/// that a folder it just made is its own by reading that folder's owner, mode and creation date. An exFAT
/// stick has no owners and no modes of its own, and reports whatever the mount invents. A plain move of a
/// file and of a folder onto such a volume must still succeed. Every image is test-owned and inside the
/// write-jail; nothing here sets a seam.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct ForeignVolumeTests {
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// What a folder made with mode 0700 looks like on this volume right after `mkdir`.
    private func describeNewFolder(in root: URL) -> String {
        let probe = root.appendingPathComponent("probe-\(UUID().uuidString)").path
        var began = timespec(); clock_gettime(CLOCK_REALTIME, &began)
        guard mkdir(probe, 0o700) == 0 else { return "mkdir failed: \(String(cString: strerror(errno)))" }
        defer { rmdir(probe) }
        var st = stat()
        guard lstat(probe, &st) == 0 else { return "lstat failed" }
        return "mode \(String(st.st_mode & 0o7777, radix: 8)) (asked 700), owner \(st.st_uid) (this user is \(geteuid())), born \(st.st_birthtimespec.tv_sec - began.tv_sec) s after the call began"
    }

    /// Two facts the engine's proofs lean on, read on this volume: does a file keep its inode number once
    /// bytes are written into it, and does a rename that refuses to replace work.
    private func describeIdentityAndRename(in root: URL) -> String {
        let first = root.appendingPathComponent("probe-file-\(UUID().uuidString)").path
        let second = root.appendingPathComponent("probe-renamed-\(UUID().uuidString)").path
        let fd = open(first, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { return "probe file could not be made: \(String(cString: strerror(errno)))" }
        var empty = stat(), written = stat()
        fstat(fd, &empty)
        _ = "bytes".withCString { write(fd, $0, 5) }
        close(fd)
        lstat(first, &written)
        let renamed = renameatx_np(AT_FDCWD, first, AT_FDCWD, second, UInt32(RENAME_EXCL))
        let renameError = renamed == 0 ? "works" : "fails: \(String(cString: strerror(errno)))"
        unlink(first); unlink(second)
        return "an empty file's inode number \(empty.st_ino == written.st_ino ? "stays the same" : "CHANGES") once bytes are written (\(empty.st_ino) -> \(written.st_ino)); a rename that refuses to replace \(renameError)"
    }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32", "HFS+"])
    func aFileAndAFolderMoveOntoAVolumeThatIsNotAPFS(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch {
            Issue.record("a \(fileSystem) image could not be made inside the write-jail, so this volume type is NOT tested: \(error)")
            return
        }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-foreign-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        print("FOREIGN-NOTE \(fileSystem): a new folder there has \(describeNewFolder(in: destinationRoot))")
        print("FOREIGN-NOTE \(fileSystem): \(describeIdentityAndRename(in: destinationRoot))")

        // A file.
        let file = try f.file("foreign-\(UUID().uuidString).txt", "a file for the other disk")
        let fileDestination = destinationRoot.appendingPathComponent(file.lastPathComponent)
        var fileError: Error?
        do {
            _ = try await moveAsApply(Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot])), from: file, to: fileDestination,
                                      expected: try #require(FileIdentity.of(file.path)))
        } catch { fileError = error }
        print("FOREIGN-NOTE \(fileSystem) file: at the destination: \(text(fileDestination) ?? "nothing"); original still in place: \(f.exists(file)); error: \(fileError.map { "\($0)" } ?? "none")")

        // A folder with one file in it.
        let folder = f.root.appendingPathComponent("foreign-folder-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("inside the folder".utf8).write(to: folder.appendingPathComponent("inner.txt"))
        let folderDestination = destinationRoot.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
        var folderError: Error?
        do {
            _ = try await moveAsApply(Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot])), from: folder, to: folderDestination,
                                      expected: try #require(FileIdentity.of(folder.path)))
        } catch { folderError = error }
        let innerThere = text(folderDestination.appendingPathComponent("inner.txt"))
        print("FOREIGN-NOTE \(fileSystem) folder: its file at the destination: \(innerThere ?? "nothing"); original still in place: \(f.fm.fileExists(atPath: folder.path)); error: \(folderError.map { "\($0)" } ?? "none")")
        let leftovers = ((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? []).filter { $0.hasPrefix(".squaredaway-") }
        print("FOREIGN-NOTE \(fileSystem): hidden folders of the engine left at the destination: \(leftovers)")

        // AS-048, OPEN: on exFAT and FAT32 neither move finishes (seen on fa75120), and each attempt leaves a
        // hidden copy folder on that volume. Carried as a known issue for those two; HFS+ must pass.
        let isFAT = fileSystem.lowercased().contains("fat")
        withKnownIssue("AS-048: nothing can be moved onto an exFAT or FAT32 volume, and each attempt leaves a hidden copy folder there") {
            #expect(fileError == nil, "a file could not be moved onto a \(fileSystem) volume")
            #expect(text(fileDestination) == "a file for the other disk")
            #expect(!f.exists(file), "the original file must be gone from its place after a finished move")
            #expect(folderError == nil, "a folder could not be moved onto a \(fileSystem) volume")
            #expect(innerThere == "inside the folder")
            #expect(!f.fm.fileExists(atPath: folder.path), "the original folder must be gone from its place after a finished move")
            #expect(leftovers.isEmpty, "the engine left a hidden folder of its own behind")
        } when: { isFAT }
        // Whatever happened, nothing may be lost or doubled under the user's names: each item is at exactly
        // one of its two places, whole.
        #expect(f.exists(file) != (text(fileDestination) != nil), "the file is at neither place, or at both")
        #expect(text(file) == "a file for the other disk" || text(fileDestination) == "a file for the other disk", "the file's bytes are not whole")
        #expect(f.fm.fileExists(atPath: folder.path) != (innerThere != nil), "the folder is at neither place, or at both")
        #expect(text(folder.appendingPathComponent("inner.txt")) == "inside the folder" || innerThere == "inside the folder", "the folder's file is not whole")
        // A move that did not finish must say so and name what it left.
        if let fileError, let left = leftovers.first(where: { "\(fileError)".contains($0) }) {
            print("FOREIGN-NOTE \(fileSystem): the file's refusal names the folder it left: \(left)")
        } else if fileError != nil {
            Issue.record("the file's refusal does not name the hidden folder it left behind: \(leftovers)")
        }
    }
}
