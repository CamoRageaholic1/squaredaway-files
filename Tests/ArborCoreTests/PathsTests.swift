import Foundation
import Testing
@testable import ArborCore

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
}
