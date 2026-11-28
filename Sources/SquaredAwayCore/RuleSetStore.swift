import Darwin
import Foundation

// RuleSetStoring: rule sets as versioned JSON files in the support directory.
//
// Owner: sonnet (delegated engine file, S2). Reviewed by Opus.
//
// - Files: `rulesets/<lowercase rule set id>.json` in the support directory. The file name comes from the UUID and
//   never from the rule set's name, so no user text becomes a path. Folder 0700, files 0600, every write is
//   atomic (temp file, full fsync, rename).
// - Format: `{"formatVersion": 1, "ruleSet": { ...the RuleSet... }}`. A version this build does not know is
//   refused (`unsupportedFormatVersion`). A file with no `formatVersion` at all (a bare RuleSet) is refused
//   with a message saying so (SR-F5): export it again from a current version.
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

    private var loadIssues: [RuleSetLoadIssue] = []

    /// Saved rule sets the last `loadAll` could not use, each with a reason the app can show. Files stay on disk.
    public func lastLoadIssues() async -> [RuleSetLoadIssue] { loadIssues }

    public func loadAll() async throws -> [RuleSet] {
        // "Nothing saved yet" is ONLY a folder that does not exist. Any other failure (permissions, a damaged
        // volume, something that is not a folder) is reported, so the user is never told "no rules" about rules
        // that are simply unreadable (AS-014).
        loadIssues = []
        var st = stat()
        if lstat(folder, &st) != 0 {
            if errno == ENOENT { return [] }
            throw SquaredAwayError.invalidRuleSet(reason: "your saved rules could not be read (\(PrivateFiles.describe(PrivateFiles.Failure.system(errno))))")
        }
        guard st.st_mode & S_IFMT == S_IFDIR else {
            throw SquaredAwayError.invalidRuleSet(reason: "your saved rules could not be read (the rules folder is not a folder)")
        }
        let all: [String]
        do { all = try FileManager.default.contentsOfDirectory(atPath: folder) }
        catch {
            throw SquaredAwayError.invalidRuleSet(reason: "your saved rules could not be read (\(error.localizedDescription))")
        }
        Self.sweepStaleTemporaries(in: folder, names: all)
        // Only names that can be rule sets count toward the cap: leftovers and strangers cannot crowd real sets out (AS-015).
        let names = all.filter { name in
            guard name.hasSuffix(".json"), let id = UUID(uuidString: String(name.dropLast(5))) else { return false }
            return name == Self.fileName(for: id)
        }
        var result: [RuleSet] = []
        var issues: [RuleSetLoadIssue] = []
        let sortedNames = names.sorted()
        if sortedNames.count > Self.maximumStoredFiles {
            issues.append(RuleSetLoadIssue(fileName: Self.directoryName, ruleSetName: nil,
                reason: "There are more than \(Self.maximumStoredFiles) saved rule sets; the rest are not shown."))
        }
        for name in sortedNames.prefix(Self.maximumStoredFiles) {
            guard let id = UUID(uuidString: String(name.dropLast(5))) else { continue }
            let data: Data?
            do {
                data = try PrivateFiles.readBounded(Paths.join(folder, name), maxBytes: RuleValidationLimits.maximumImportBytes, followLinks: false)
            } catch {
                issues.append(RuleSetLoadIssue(fileName: name, reason: "It could not be read (\(PrivateFiles.describe(error)))."))
                continue
            }
            guard let data else { continue }                       // removed while we were listing
            let set: RuleSet
            do { set = try Self.parse(data) }
            catch {
                issues.append(RuleSetLoadIssue(fileName: name, reason: Self.sentence(error)))
                continue
            }
            guard set.id == id else {
                issues.append(RuleSetLoadIssue(fileName: name, ruleSetName: set.name,
                    reason: "The file holds a different rule set than its name says, so it was not loaded."))
                continue
            }
            do { try RuleValidator.validate(set); result.append(set) }
            catch {
                // A set that no longer validates (validation can tighten between versions) is reported by name, never dropped
                // silently. The file stays on disk untouched.
                issues.append(RuleSetLoadIssue(fileName: name, ruleSetName: set.name, reason: "It needs fixing: \(Self.sentence(error))"))
            }
        }
        loadIssues = issues
        return result.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    public func save(_ ruleSet: RuleSet) async throws {
        try RuleValidator.validate(ruleSet)
        let data = try Self.encode(ruleSet)
        guard data.count <= RuleValidationLimits.maximumImportBytes else {
            throw SquaredAwayError.invalidRuleSet(reason: "the rule set is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        }
        do {
            try PrivateFiles.ensureDirectory(support)      // refuses a link or a folder owned by someone else
            try PrivateFiles.ensureDirectory(folder)
            try PrivateFiles.writeAtomic(data, to: path(for: ruleSet.id))
        } catch {
            throw SquaredAwayError.invalidRuleSet(reason: "it could not be saved (\(PrivateFiles.describe(error)))")
        }
    }

    public func delete(_ ruleSet: RuleSet) async throws {
        // Only our own file for this id, and only if it is a plain file (SR-F4). Nothing derived from the name;
        // a missing file is not an error.
        let target = path(for: ruleSet.id)
        var st = stat()
        if lstat(target, &st) != 0 {
            if errno == ENOENT { return }
            throw SquaredAwayError.invalidRuleSet(reason: "it could not be deleted (\(PrivateFiles.describe(PrivateFiles.Failure.system(errno))))")
        }
        guard st.st_mode & S_IFMT == S_IFREG else {
            throw SquaredAwayError.invalidRuleSet(reason: "it could not be deleted (not a regular file)")
        }
        do { try PrivateFiles.removeFile(target) }
        catch { throw SquaredAwayError.invalidRuleSet(reason: "it could not be deleted (\(PrivateFiles.describe(error)))") }
    }

    public func export(_ ruleSet: RuleSet, to url: URL) async throws {
        guard url.isFileURL else { throw SquaredAwayError.invalidRuleSet(reason: "export needs a file on this Mac") }
        try RuleValidator.validate(ruleSet)
        let data = try Self.encode(ruleSet)
        do {
            // 0644 minus the umask: an exported file is meant to be shared. Never replaces anything.
            try PrivateFiles.writeNew(data, to: Paths.standardized(url), mode: 0o644)
        } catch PrivateFiles.Failure.exists {
            throw SquaredAwayError.invalidRuleSet(reason: "a file named \(url.lastPathComponent) is already there; choose a new name")
        } catch {
            throw SquaredAwayError.invalidRuleSet(reason: "it could not be exported (\(PrivateFiles.describe(error)))")
        }
    }

    public func importRuleSet(from url: URL) async throws -> RuleSet {
        guard url.isFileURL else { throw SquaredAwayError.invalidRuleSet(reason: "import needs a file on this Mac") }
        let data: Data?
        do {
            // The user picked this file, so a link to it is fine; what it opens must still be a plain file.
            data = try PrivateFiles.readBounded(url.path, maxBytes: RuleValidationLimits.maximumImportBytes, followLinks: true)
        } catch PrivateFiles.Failure.tooLarge {
            throw SquaredAwayError.invalidRuleSet(reason: "the file is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        } catch PrivateFiles.Failure.notRegular {
            throw SquaredAwayError.invalidRuleSet(reason: "it is not a plain file")
        } catch {
            throw SquaredAwayError.invalidRuleSet(reason: "it could not be read (\(PrivateFiles.describe(error)))")
        }
        guard let data else { throw SquaredAwayError.notFound(path: url.path) }
        var imported = try Self.decode(data)
        // Never replace what the user already has: an import is always a new rule set with new rule ids.
        imported.id = UUID()
        imported.rules = imported.rules.map { var rule = $0; rule.id = UUID(); return rule }
        try await save(imported)
        return imported
    }

    /// Atomic writes leave a hidden `.<name>.tmp-<uuid>` file only if the process died mid-save. This store's own
    /// leftovers, once they are an hour old (so a save in progress in another process is never touched), are removed.
    /// Only names of exactly that shape, only regular files, only inside this folder.
    private static func sweepStaleTemporaries(in folder: String, names: [String]) {
        let cutoff = Date().addingTimeInterval(-3_600)
        for name in names where name.hasPrefix(".") && name.contains(".json.tmp-") {
            let stem = name.dropFirst().components(separatedBy: ".json.tmp-")
            guard stem.count == 2, UUID(uuidString: stem[0]) != nil, UUID(uuidString: stem[1]) != nil else { continue }
            let path = Paths.join(folder, name)
            var st = stat()
            guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG,
                  Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)) < cutoff else { continue }
            unlink(path)   // squaredaway:allow-delete (this store's own stale temp file)
        }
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
        catch { throw SquaredAwayError.invalidRuleSet(reason: "it could not be encoded") }
    }

    /// Bounded, versioned, validated. Throws `SquaredAwayError` only.
    static func decode(_ data: Data) throws -> RuleSet {
        let ruleSet = try parse(data)
        try RuleValidator.validate(ruleSet)
        return ruleSet
    }

    /// Bounded and versioned, NOT yet validated: lets the loader name a set that no longer validates.
    static func parse(_ data: Data) throws -> RuleSet {
        guard data.count <= RuleValidationLimits.maximumImportBytes else {
            throw SquaredAwayError.invalidRuleSet(reason: "the file is larger than \(RuleValidationLimits.maximumImportBytes / 1024) KB")
        }
        guard jsonDepth(data) <= RuleValidationLimits.maximumJSONDepth else {
            throw SquaredAwayError.invalidRuleSet(reason: "the JSON is nested more than \(RuleValidationLimits.maximumJSONDepth) levels deep")
        }
        let decoder = JSONDecoder()
        let header: Header
        do { header = try decoder.decode(Header.self, from: data) }
        catch { throw SquaredAwayError.invalidRuleSet(reason: "it is not a rule set file") }
        guard let version = header.formatVersion else {
            throw SquaredAwayError.invalidRuleSet(reason: "the file has no format version, so it cannot be trusted as a rule set; export it again from a current version of the app")
        }
        guard version == formatVersion else { throw SquaredAwayError.unsupportedFormatVersion(version) }
        do { return try decoder.decode(Envelope.self, from: data).ruleSet }
        catch { throw SquaredAwayError.invalidRuleSet(reason: "the rule set inside the file is malformed") }
    }

    /// A sentence for the user from an engine error.
    private static func sentence(_ error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        return text.hasSuffix(".") ? text : text + "."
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
