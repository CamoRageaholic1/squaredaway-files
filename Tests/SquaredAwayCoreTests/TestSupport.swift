import Foundation
@testable import SquaredAwayCore

/// A private temporary folder per test. Tests never touch real user folders; only `trash` tests reach the
/// real Trash, and they undo what they put there.
struct TempDir {
    let url: URL
    var path: String { Paths.standardized(url) }

    struct NoTestRoot: Error, CustomStringConvertible {
        var description: String { "SQUAREDAWAY_TEST_TEMP_ROOT is not set: run the tests through scripts/test.sh (the write jail sets it)." }
    }

    /// Fixtures live under the write jail's private root; Foundation's temporary folder is outside the jail.
    init(_ label: String = "t") throws {
        guard let root = ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"], !root.isEmpty else { throw NoTestRoot() }
        url = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("SquaredAwayCoreTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    func at(_ rel: String) -> URL { url.appendingPathComponent(rel) }
    func p(_ rel: String) -> String { Paths.join(path, rel) }

    @discardableResult
    func file(_ rel: String, _ contents: String = "x", modified: Date? = nil, tags: [String] = []) throws -> URL {
        let u = at(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: u)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: u.path) }
        if !tags.isEmpty { try (u as NSURL).setResourceValue(tags, forKey: .tagNamesKey) }
        return u
    }

    @discardableResult
    func bytes(_ rel: String, count: Int) throws -> URL {
        try file(rel, String(repeating: "a", count: count))
    }

    @discardableResult
    func folder(_ rel: String) throws -> URL {
        let u = at(rel)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @discardableResult
    func link(_ rel: String, to target: String) throws -> URL {
        let u = at(rel)
        try FileManager.default.createSymbolicLinkAtPath(u.path, target)
        return u
    }

    func exists(_ rel: String) -> Bool { FileIdentity.exists(p(rel)) }
    func read(_ rel: String) -> String? { try? String(contentsOf: at(rel), encoding: .utf8) }
    func tags(_ rel: String) -> [String] { (try? at(rel).resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? nil ?? [] }

    /// Every path under the folder with its size and mtime: proves a step changed nothing.
    func snapshot() -> [String: String] {
        var out: [String: String] = [:]
        let e = FileManager.default.enumerator(atPath: path)
        while let rel = e?.nextObject() as? String {
            let attrs = try? FileManager.default.attributesOfItem(atPath: p(rel))
            out[rel] = "\(attrs?[.size] ?? "-") \(attrs?[.modificationDate] ?? "-") \(attrs?[.type] ?? "-")"
        }
        return out
    }
}

extension FileManager {
    func createSymbolicLinkAtPath(_ path: String, _ target: String) throws {
        try createSymbolicLink(atPath: path, withDestinationPath: target)
    }
}

func days(_ n: Double) -> TimeInterval { n * 86_400 }
