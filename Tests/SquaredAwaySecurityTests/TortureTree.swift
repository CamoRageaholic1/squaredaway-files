import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// POOL item: a hostile "torture tree" for manual testing of the app, built in an EMPTY folder you name.
// Nothing outside that folder is created or changed (links point at /System and ~/Library but are never followed
// by the generator).
//
//   SQUAREDAWAY_SEC_CHILD=makeTortureTree SQUAREDAWAY_SEC_ARG=/tmp/sa-torture-$RANDOM \
//     .build/local/test/SquaredAwaySecurityTests --filter makeTortureTree
//
// Then add that folder as a root in a DEBUG build and click around: summaries, previews, Quick Look, rules.

enum TortureTree {
    static func build(at root: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        guard (try fm.contentsOfDirectory(atPath: root.path)).isEmpty else { throw SecError.setup("\(root.path) is not empty") }
        func file(_ rel: String, _ text: String = "torture") throws {
            let u = root.appendingPathComponent(rel)
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: u)
        }
        func link(_ rel: String, _ target: String) throws {
            let u = root.appendingPathComponent(rel)
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: u.path, withDestinationPath: target)
        }
        // Names
        for n in ["...txt", "..txt", ". .txt", "trailing .txt", " leading.txt", "colon:name.txt", "new\nline.txt",
                  "tab\tname.txt", "\u{202E}fdp.exe.txt", "e\u{0301}-nfd.txt", "\u{00E9}-nfc.txt", "\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}.txt",
                  "it's \"quoted\".txt", "'); DROP TABLE runs; --.txt", "-rf.txt", "~.txt", "$HOME.txt", "%2e%2e.txt",
                  String(repeating: "n", count: 251) + ".txt", ".hidden", "._appledouble", ".DS_Store", "Report.TXT", "report.txt.icloud"] {
            try? file("names/" + n, "name test: \(n.debugDescription)")
        }
        try file("names/.fake.pdf.icloud", "fake iCloud stub")
        // Links
        try link("links/loop", ".")
        try link("links/to-system", "/System")
        try link("links/to-library", FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path)
        try link("links/dangling.pdf", "nowhere-\(UUID().uuidString)")
        try link("links/a", "b"); try link("links/b", "a")
        try file("links/real.pdf", "target"); try link("links/alias.pdf", "real.pdf")
        // Hard link to a file inside the tree (tags on one show on the other)
        try file("hardlinks/original.pdf", "shared inode")
        _ = Darwin.link(root.appendingPathComponent("hardlinks/original.pdf").path, root.appendingPathComponent("hardlinks/second-name.pdf").path)
        // Fake packages
        for ext in ["app", "xcodeproj", "photoslibrary", "bundle", "pages"] { try file("packages/Fake.\(ext)/Contents/inside.txt", "inside") }
        // Special files
        _ = mkfifo(root.appendingPathComponent("special/pipe.txt").path.withDir(fm), 0o600)
        // Sparse giants (0 bytes on disk): 600 x 16 PiB overflows an Int64 sum
        try fm.createDirectory(at: root.appendingPathComponent("sparse"), withIntermediateDirectories: true)
        for i in 0..<600 {
            let fd = open(root.appendingPathComponent("sparse/s\(i).bin").path, O_CREAT | O_WRONLY, 0o600)
            if fd >= 0 { _ = ftruncate(fd, 16 << 50); close(fd) }
        }
        // Huge tag list and a big xattr
        try file("xattrs/many-tags.txt", "x")
        try setTags(root.appendingPathComponent("xattrs/many-tags.txt"), (0..<2_000).map { "tag-\($0)" })
        try file("xattrs/big-xattr.txt", "x")
        try setXattr(root.appendingPathComponent("xattrs/big-xattr.txt").path, "com.example.big", Data(count: 1 << 20))
        // Deep nesting (beyond PATH_MAX)
        try fm.createDirectory(at: root.appendingPathComponent("deep"), withIntermediateDirectories: true)
        try makeDeepTree(at: root.appendingPathComponent("deep"), depth: 1_200)
        // Wide folder
        for i in 0..<5_000 { try file("wide/w\(i).txt", "w") }
    }
}

private extension String {
    /// Creates the parent folder of this path and returns the path (for mkfifo).
    func withDir(_ fm: FileManager) -> String {
        try? fm.createDirectory(atPath: (self as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        return self
    }
}

@Suite("Torture tree generator", .enabled(if: Env.child("makeTortureTree")))
struct TortureTreeGenerator {
    @Test func makeTortureTree() throws {
        let path = Env.childArg
        try #require(!path.isEmpty, "set SQUAREDAWAY_SEC_ARG to an empty folder")
        try TortureTree.build(at: URL(fileURLWithPath: path))
        print("torture tree built at \(path). Remove it with: rm -rf \(path) (deep/ needs removeDeepTree or Finder)")
    }
}
