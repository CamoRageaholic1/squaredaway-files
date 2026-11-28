import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// These helpers landed before live(). Exercise them now without claiming engine coverage.
@Suite struct PathPrimitiveSafetyTests {
    @Test func canonicalFolderMatchesKernelThroughSymlinkDotDot() throws {
        let f = try SafetyFixture()
        let inner = f.outside.appendingPathComponent("inner")
        try f.fm.createDirectory(at: inner, withIntermediateDirectories: true)
        let link = f.root.appendingPathComponent("alias")
        try f.fm.createSymbolicLink(at: link, withDestinationURL: inner)
        // POSIX follows alias first, then '..': this names outside/, not root/.
        let spelling = f.root.path + "/alias/.."
        let pointer = try #require(realpath(spelling, nil))
        defer { free(pointer) }
        let kernelPath = String(cString: pointer)
        #expect(Paths.canonicalFolder(spelling) == kernelPath)
    }

    @Test func siblingPrefixIsNotInsideGrantedDirectory() {
        #expect(!Paths.isInside("/tmp/granted-evil/file", "/tmp/granted"))
        #expect(Paths.isInside("/tmp/granted/child", "/tmp/granted"))
    }

    @Test func lstatIdentityRecognizesDanglingSymlink() throws {
        let f = try SafetyFixture()
        let link = f.root.appendingPathComponent("dangling")
        try f.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "absent")
        let identity = try #require(FileIdentity.of(link.path))
        #expect(identity.isSymlink)
        #expect(FileIdentity.exists(link.path))
    }

    @Test func protectedGuardsCoverCanonicalAliases() throws {
        let f = try SafetyFixture()
        let link = f.root.appendingPathComponent("system-alias")
        try f.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/System")
        #expect(ProtectedPaths.isProtectedDestination(link.path + "/SquaredAwaySafety-never-created"))
        for path in ["/", "/System", "/Library", "/Applications", "/usr", "/bin", "/private", Paths.realHome, Paths.realHome + "/Library"] {
            #expect(ProtectedPaths.isProtectedItem(path))
            #expect(ProtectedPaths.isProtectedDestination(path + "/SquaredAwaySafety-never-created"))
        }
    }

    @Test func protectedGuardCannotCollapseDotDotBeforeFollowingAlias() throws {
        let f = try SafetyFixture()
        let link = f.root.appendingPathComponent("library-alias")
        try f.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/System/Library")
        // Read-only guard test: kernel resolution names /System, never a writable fixture folder.
        let spelling = link.path + "/.."
        #expect(ProtectedPaths.isProtectedDropFolder(spelling))
        #expect(ProtectedPaths.isProtectedDestination(spelling + "/SquaredAwaySafety-never-created"))
    }
}
