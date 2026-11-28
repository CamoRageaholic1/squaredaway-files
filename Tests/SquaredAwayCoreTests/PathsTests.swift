import Foundation
import Testing
@testable import SquaredAwayCore

@Suite struct PathsTests {
    @Test func pathWithoutDotsKeepsItsSpelling() {
        #expect(Paths.standardized("/var//folders/x/") == "/var/folders/x")
        #expect(Paths.standardized("/") == "/")
    }

    @Test func dotDotIsResolvedInKernelOrder() throws {
        let d = try TempDir(); defer { d.remove() }
        try d.folder("outside/inner"); try d.folder("root")
        try d.link("root/alias", to: d.p("outside/inner"))
        let real = Paths.canonicalFolder(d.p("outside"))
        // The kernel follows alias first, so alias/.. is outside/, not root/.
        #expect(Paths.standardized(d.p("root/alias/..")) == real)
        #expect(Paths.standardized(d.p("root/alias/../new/file")) == real + "/new/file")
        #expect(Paths.canonicalItem(d.p("root/alias/../x")) == real + "/x")
        #expect(Paths.parent(d.p("root/alias/../x")) == real)
    }

    @Test func missingComponentsBecomePlainFolders() throws {
        let d = try TempDir(); defer { d.remove() }
        let base = Paths.canonicalFolder(d.path)
        #expect(Paths.canonicalFolder(d.p("new/deeper")) == base + "/new/deeper")
        #expect(Paths.canonicalFolder(d.p("new/../kept")) == base + "/kept")
        #expect(Paths.isTrustworthyFolder(d.p("new/deeper")))
    }

    @Test func danglingOrLoopingLinkOnTheWayFailsClosed() throws {
        let d = try TempDir(); defer { d.remove() }
        try d.link("dangling", to: d.p("absent"))
        try d.link("loopA", to: d.p("loopB")); try d.link("loopB", to: d.p("loopA"))
        #expect(!Paths.isTrustworthyFolder(d.p("dangling/sub")))
        #expect(!Paths.isTrustworthyFolder(d.p("loopA/x")))
        #expect(ProtectedPaths.isProtectedDropFolder(d.p("dangling")))
        #expect(ProtectedPaths.isProtectedDestination(d.p("loopA/x")))
        // The link itself is an ordinary item: its parent is a real folder.
        #expect(!ProtectedPaths.isProtectedItem(d.p("dangling")))
    }

    @Test func byteEqualityDistinguishesNormalizationForms() {
        let nfc = "caf\u{e9}", nfd = "cafe\u{301}"
        #expect(nfc == nfd)                       // Swift's == hides the difference...
        #expect(!Paths.sameBytes(nfc, nfd))       // ...which a rename must not
        #expect(Paths.sameKey("/A/Caf\u{e9}", "/a/cafe\u{301}"))
    }

    @Test func protectedLocations() throws {
        let d = try TempDir(); defer { d.remove() }
        let home = Paths.realHome
        for p in ["/System/x", "/Library/x", "/Applications/Safari.app", "/usr/bin/x", home + "/Library/Prefs",
                  home + "/.Trash/x", "/", home, home + "/Desktop", "/Volumes/Disk", "/private"] {
            #expect(ProtectedPaths.isProtectedItem(p), "\(p)")
        }
        for folder in ["/", home, "/Users", "/Volumes", "/private", "/System/Library", home + "/Library"] {
            #expect(ProtectedPaths.isProtectedDropFolder(folder), "\(folder)")
        }
        // iCloud Drive lives inside ~/Library but holds user documents.
        let icloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        #expect(!ProtectedPaths.isProtectedItem(icloud + "/Notes/a.txt"))
        #expect(!ProtectedPaths.isProtectedDropFolder(icloud))
        #expect(ProtectedPaths.isProtectedItem(icloud))
        // Spelling tricks resolve to the same guard.
        #expect(ProtectedPaths.isProtectedItem("/SYSTEM/Library"))
        #expect(ProtectedPaths.isProtectedDestination(d.p("../../../../../../../../System/x")))
        // Ordinary temp locations are fine.
        #expect(!ProtectedPaths.isProtectedItem(d.p("a.txt")))
        #expect(!ProtectedPaths.isProtectedDestination(d.p("Sub/a.txt")))
    }

    @Test(arguments: ["\u{0301}", "\u{1A18}", "\u{20DD}", "\u{FE0F}", "\u{200D}"])
    func pathsSplitOnBytesNotCharacters(mark: String) {
        // "/" + a combining mark is ONE Character; the kernel still sees the slash.
        #expect(Paths.components("/a/../" + mark + "x").count == 3)
        #expect(Paths.standardized("/a/b/../" + mark + "x").utf8.elementsEqual(("/a/" + mark + "x").utf8))
        #expect(Paths.parent("/a/b/" + mark + "x").utf8.elementsEqual("/a/b".utf8))
        #expect(Paths.lastComponent("/a/b/" + mark + "x").utf8.elementsEqual((mark + "x").utf8))
        #expect(Paths.isInside("/a/b/" + mark + "x", "/a/b") && !Paths.isInside("/a/bc", "/a/b"))
        #expect(ProtectedPaths.isProtectedItem("/System/" + mark + "x"))
    }

    @Test func dotLookalikesAreRefusedAsNames() {
        for name in [".", "..", "\u{2025}", "\u{FF0E}\u{FF0E}", "..\u{0301}", ".\u{200D}.", "\u{2024}"] {
            #expect(NameRules.looksLikeDots(name), "\(name.debugDescription)")
            #expect(NameRules.validNewName(name, original: "a") == nil)
        }
        for name in ["...", ".env", "a..b", "\u{0301}x"] { #expect(!NameRules.looksLikeDots(name), "\(name.debugDescription)") }
        #expect((try? Template("../\u{0301}x", purpose: .rename)) == nil)
        #expect((try? Template("\u{2025}/x", purpose: .moveFolder)) == nil)
        #expect((try? Template("../x", purpose: .moveFolder)) != nil)      // a real ".." is resolved and contained
    }
}
