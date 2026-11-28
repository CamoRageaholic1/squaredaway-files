import Darwin
import Foundation

// RuleSetStoring: rule sets as versioned JSON files in the support directory.
//
// Owner: sonnet (delegated engine file, S2). Reviewed by Opus.
//
// - Files: `rulesets/<lowercase rule set id>.json` in the support directory. The file name comes from the UUID and
//   never from the rule set's name, so no user text becomes a path. Folder 0700, files 0600, every write is
//   atomic (temp file, fsync, rename).
// - Format: `{"formatVersion": 1, "ruleSet": { ...the RuleSet... }}`. A version this build does not know is
//   refused (`unsupportedFormatVersion`). A bare RuleSet JSON without `formatVersion` (what docs/RULES.md described before
//   versioning) is still accepted on import as version 1.
// - One policy for every way a rule set arrives: save, import and load all go through `RuleValidator` and the
//   shared `RuleValidationLimits`. Bad input is rejected whole; nothing partial is ever saved.
// - Reads are bounded BEFORE decoding: the opened object must be a regular file (a FIFO or device is refused
//   without blocking), at most `maximumImportBytes`, re-checked while reading in case it grows; JSON nesting
//   depth is checked on the raw bytes (iteratively, so hostile depth cannot overflow the stack) before any
//   decoder sees it.
// - Import never replaces: the imported set and its rules always get NEW ids. Export never overwrites a file.
// - `loadAll` skips files it cannot trust (corrupt, too large, links, names that do not match their id,
//   invalid rules) and leaves them on disk untouched; it never throws because of one bad file.

public actor RuleSetStore: RuleSetStoring {
    static let formatVersion = 1
    static let directoryName = "rulesets"
    static let maximumStoredFiles = 1_000

    private let support: String
    private let folder: String

    public init(supportDirectory: URL) {
        support = Paths.standardized(supportDirectory)
        folder = Paths.join(support, Self.directoryName)
    }

    // MARK: RuleSetStoring

    public func loadAll() async throws -> [RuleSet] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: folder) }
        catch { return [] }                                     // nothing saved yet
        var result: [RuleSet] = []
        for name in names.sorted().prefix(Self.maximumStoredFiles) {
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))),
                  name == Self.fileName(for: id) else { continue }
            guard let data = try? PrivateFiles.readBounded(Paths.join(folder, name),
                                                           maxBytes: RuleValidationLimits.maximumImportBytes,
                                                           followLinks: false),
                  let set = try? Self.decode(data), set.id == id else { continue }
            result.append(set)
        }
        return result.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    public func save(_ ruleSet: RuleSet) async throws {
        try RuleValidator.validate(ruleSet)
        let data = try Self.encode(ruleSet)
        guard data.count <= RuleValidationLimits.maximumImportBytes else {
            throw ArborError.invalidRuleSet(reason: "the rule set is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        }
        do {
            try PrivateFiles.ensureDirectory(support)      // refuses a link or a folder owned by someone else
            try PrivateFiles.ensureDirectory(folder)
            try PrivateFiles.writeAtomic(data, to: path(for: ruleSet.id))
        } catch {
            throw ArborError.invalidRuleSet(reason: "it could not be saved (\(PrivateFiles.describe(error)))")
        }
    }

    public func delete(_ ruleSet: RuleSet) async throws {
        // Only our own file for this id, and only if it is a plain file (SR-F4). Nothing derived from the name;
        // a missing file is not an error.
        let target = path(for: ruleSet.id)
        var st = stat()
        if lstat(target, &st) != 0 {
            if errno == ENOENT { return }
            throw ArborError.invalidRuleSet(reason: "it could not be deleted (\(PrivateFiles.describe(PrivateFiles.Failure.system(errno))))")
        }
        guard st.st_mode & S_IFMT == S_IFREG else {
            throw ArborError.invalidRuleSet(reason: "it could not be deleted (not a regular file)")
        }
        do { try PrivateFiles.removeFile(target) }
        catch { throw ArborError.invalidRuleSet(reason: "it could not be deleted (\(PrivateFiles.describe(error)))") }
    }

    public func export(_ ruleSet: RuleSet, to url: URL) async throws {
        guard url.isFileURL else { throw ArborError.invalidRuleSet(reason: "export needs a file on this Mac") }
        try RuleValidator.validate(ruleSet)
        let data = try Self.encode(ruleSet)
        do {
            // 0644 minus the umask: an exported file is meant to be shared. Never replaces anything.
            try PrivateFiles.writeNew(data, to: Paths.standardized(url), mode: 0o644)
        } catch PrivateFiles.Failure.exists {
            throw ArborError.invalidRuleSet(reason: "a file named \(url.lastPathComponent) is already there; choose a new name")
        } catch {
            throw ArborError.invalidRuleSet(reason: "it could not be exported (\(PrivateFiles.describe(error)))")
        }
    }

    public func importRuleSet(from url: URL) async throws -> RuleSet {
        guard url.isFileURL else { throw ArborError.invalidRuleSet(reason: "import needs a file on this Mac") }
        let data: Data?
        do {
            // The user picked this file, so a link to it is fine; what it opens must still be a plain file.
            data = try PrivateFiles.readBounded(url.path, maxBytes: RuleValidationLimits.maximumImportBytes, followLinks: true)
        } catch PrivateFiles.Failure.tooLarge {
            throw ArborError.invalidRuleSet(reason: "the file is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        } catch PrivateFiles.Failure.notRegular {
            throw ArborError.invalidRuleSet(reason: "it is not a plain file")
        } catch {
            throw ArborError.invalidRuleSet(reason: "it could not be read (\(PrivateFiles.describe(error)))")
        }
        guard let data else { throw ArborError.notFound(path: url.path) }
        var imported = try Self.decode(data)
        // Never replace what the user already has: an import is always a new rule set with new rule ids.
        imported.id = UUID()
        imported.rules = imported.rules.map { var rule = $0; rule.id = UUID(); return rule }
        try await save(imported)
        return imported
    }

    // MARK: Files

    private func path(for id: UUID) -> String { Paths.join(folder, Self.fileName(for: id)) }
    private static func fileName(for id: UUID) -> String { id.uuidString.lowercased() + ".json" }

    // MARK: Encoding and decoding

    private struct Envelope: Codable {
        var formatVersion: Int
        var ruleSet: RuleSet
    }

    private struct Header: Decodable { var formatVersion: Int? }

    static func encode(_ ruleSet: RuleSet) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do { return try encoder.encode(Envelope(formatVersion: formatVersion, ruleSet: ruleSet)) }
        catch { throw ArborError.invalidRuleSet(reason: "it could not be encoded") }
    }

    /// Bounded, versioned, validated. Throws `ArborError` only.
    static func decode(_ data: Data) throws -> RuleSet {
        guard data.count <= RuleValidationLimits.maximumImportBytes else {
            throw ArborError.invalidRuleSet(reason: "the file is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        }
        guard jsonDepth(data) <= RuleValidationLimits.maximumJSONDepth else {
            throw ArborError.invalidRuleSet(reason: "the JSON is nested more than \(RuleValidationLimits.maximumJSONDepth) levels deep")
        }
        let decoder = JSONDecoder()
        let header: Header
        do { header = try decoder.decode(Header.self, from: data) }
        catch { throw ArborError.invalidRuleSet(reason: "it is not a rule set file") }
        let ruleSet: RuleSet
        if let version = header.formatVersion {
            guard version == formatVersion else { throw ArborError.unsupportedFormatVersion(version) }
            do { ruleSet = try decoder.decode(Envelope.self, from: data).ruleSet }
            catch { throw ArborError.invalidRuleSet(reason: "the rule set inside the file is malformed") }
        } else {
            do { ruleSet = try decoder.decode(RuleSet.self, from: data) }   // unversioned file, as docs/RULES.md first described
            catch { throw ArborError.invalidRuleSet(reason: "it is not a rule set file") }
        }
        try RuleValidator.validate(ruleSet)
        return ruleSet
    }

    /// Deepest nesting of `[` and `{` outside strings, counted over the raw bytes without recursion. Stops as
    /// soon as the limit is passed, so a file of a million brackets costs a few dozen steps.
    static func jsonDepth(_ data: Data) -> Int {
        let limit = RuleValidationLimits.maximumJSONDepth
        var depth = 0, deepest = 0
        var inString = false, escaped = false
        for byte in data {
            if inString {
                if escaped { escaped = false }
                else if byte == 0x5C { escaped = true }          // backslash
                else if byte == 0x22 { inString = false }        // closing quote
                continue
            }
            switch byte {
            case 0x22: inString = true
            case 0x5B, 0x7B:                                     // [ {
                depth += 1
                deepest = max(deepest, depth)
                if deepest > limit { return deepest }
            case 0x5D, 0x7D: depth = max(0, depth - 1)           // ] }
            default: break
            }
        }
        return deepest
    }
}
