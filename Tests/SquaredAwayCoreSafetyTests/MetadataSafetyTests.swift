import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

private func writeAttribute(_ url: URL, _ name: String, _ value: Data) throws {
    let result = value.withUnsafeBytes { buffer in
        setxattr(url.path, name, buffer.baseAddress, buffer.count, 0, XATTR_NOFOLLOW)
    }
    try #require(result == 0, "Fixture xattr creation failed; errno \(errno)")
}

private func readAttribute(_ url: URL, _ name: String) throws -> Data {
    let size = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)
    try #require(size >= 0, "xattr missing; errno \(errno)")
    var result = Data(count: size)
    let count = result.withUnsafeMutableBytes {
        getxattr(url.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
    }
    try #require(count == size)
    return result
}

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct MetadataSafetyTests {
    @Test func tagsAndExtendedAttributesSurviveMoveAndUndo() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("tagged", "metadata")
        let destination = f.root.appendingPathComponent("moved")
        let tagKey = "com.apple.metadata:_kMDItemUserTags"
        let tagData = try PropertyListSerialization.data(fromPropertyList: ["SquaredAwaySafety\n6"], format: .binary, options: 0)
        let custom = Data([0, 1, 2, 255, 100])
        let commentKey = "com.apple.metadata:kMDItemFinderComment"
        let comment = try PropertyListSerialization.data(fromPropertyList: "SquaredAway safety Finder comment", format: .binary, options: 0)
        try writeAttribute(source, tagKey, tagData)
        try writeAttribute(source, "com.squaredaway.safety-test", custom)
        try writeAttribute(source, commentKey, comment)
        let nodes = try await e.scanner.children(of: f.root)
        let node = try #require(nodes.first { $0.name == "tagged" })
        #expect(node.tags.contains("SquaredAwaySafety"))
        let preview = try await f.plan(e, .rename(template: "moved"), conditions: [.hasTag("SquaredAwaySafety")])
        #expect(preview.items.count == 1)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(try readAttribute(destination, tagKey) == tagData)
        #expect(try readAttribute(destination, "com.squaredaway.safety-test") == custom)
        #expect(try readAttribute(destination, commentKey) == comment)
        _ = try await e.undoer.undo(run)
        #expect(try readAttribute(source, tagKey) == tagData)
        #expect(try readAttribute(source, "com.squaredaway.safety-test") == custom)
        #expect(try readAttribute(source, commentKey) == comment)
    }

    @Test func undoAddingExistingTagMustNotRemoveIt() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("tagged")
        let key = "com.apple.metadata:_kMDItemUserTags"
        let tags = try PropertyListSerialization.data(fromPropertyList: ["SquaredAwaySafety\n6"], format: .binary, options: 0)
        try writeAttribute(source, key, tags)
        let run = try await f.apply(e, [f.item(.addTag(url: source, tag: "SquaredAwaySafety"))])
        _ = try await e.undoer.undo(run)
        let node = try #require(try await e.scanner.children(of: f.root).first { $0.name == "tagged" })
        #expect(node.tags.contains("SquaredAwaySafety"))
    }
}
