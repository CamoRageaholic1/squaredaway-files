import Foundation
import Testing

// Regression tripwires over the source tree and build scripts. They run without the engine and re-check
// every pass, so a network call, a shell-out or a delete that slips in later is caught by name and line.
//
// Patterns are regexes anchored at call sites (`unlink(` matches, `Failure.unlink(` does not, `Darwin.unlink(` does).
// How a line is excused, since the peer review of 2026-11-28 13:37 (two holes found by the second reader, W1 and W2):
//   - NO file is exempt as a whole, and NO comment in the source can excuse its own line. The `squaredaway:allow-...`
//     and `squaredaway:sql-literal-ok` notes in Sources are comments for the reader and nothing more.
//   - A line is excused only by being listed here as reviewed: the file, the text, and HOW MANY lines of that file
//     carry it. A reviewed line that moved or changed fails the test (count too low); a copy of a reviewed line
//     pasted somewhere else in the same file fails it too (count too high).
//   - A call is seen with or without a module name in front, and three ways around a name-based scan are refused
//     outright: a module-qualified call, a call through a backtick-quoted name, and a system function used as a
//     value (`let f = unlink`). See `noCallIsDisguised`.

private let repoRoot: URL = {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}()

/// (file name, text on the line, how many lines of that file carry it) for sites that were reviewed and are safe.
/// `reviewedSitesAreWhereTheyWereReviewed` holds the counts.
private let reviewedSites: [(String, String, Int)] = [
    ("IgnoreList.swift", "timeMachineSnapshot = try! NSRegularExpression(", 1),            // constant pattern
    ("SQLiteDatabase.swift", "unsafeBitCast(-1, to: sqlite3_destructor_type.self)", 1),    // SQLITE_TRANSIENT idiom
    // execute(_ sql:) wrapper: every caller passes constant SQL (BEGIN/COMMIT/pragmas/schema), reviewed 2026-11-28.
    // sqlIsParameterized still flags interpolated SQL at the call sites.
    ("SQLiteDatabase.swift", "sqlite3_exec(handle, sql, nil, nil, &error)", 1),
    // Journal retention (9cb5950), reviewed 2026-11-28: `doomed` is a constant subquery written in the source, and
    // the cutoff and the run count are bound as arguments. No data is spliced into the SQL text. Journal rows only.
    ("OperationLog.swift", "WHERE run_id IN (\\(doomed))\", args)", 2),
    ("OperationLog.swift", "WHERE id IN (\\(doomed))\", args)", 1),
    ("OperationLog.swift", "PRAGMA journal_size_limit=\\(walSizeLimitBytes);", 1),   // a compile-time constant
    // The ONE place the app asks the system to open something: the "Open Privacy Settings" button. This exact line is
    // exempt only because `privacySettingsLinksAreFixedSystemAddresses` (below) proves what `pane` can be: one of
    // the fixed x-apple.systempreferences: literals declared in the same private enum, and nothing else.
    ("ContentView.swift", "if let pane { NSWorkspace.shared.open(pane) }", 1),
    // The ONE place the app renders Markdown from a file: the attribution sheet, from ATTRIBUTION.md inside the app's
    // own signed bundle. Exempt only because `appTextNeverTurnsDataIntoMarkdownOrLinks` also requires that file to
    // carry no link.
    ("SettingsView.swift", "return (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))", 1),
]

/// A line reviewed for one rail: `text` is the whole line of code (indentation and any comment aside), and exactly
/// `count` lines of `file` must read so.
private struct Reviewed {
    let file: String, text: String, count: Int
    init(_ file: String, _ text: String, _ count: Int = 1) { self.file = file; self.text = text; self.count = count }
    var key: String { "\(file): \(text)" }
}

private struct Hit: CustomStringConvertible {
    let file: String, line: Int, text: String, pattern: String
    var description: String { "\(file):\(line) [\(pattern)] \(text.trimmingCharacters(in: .whitespaces))" }
}

private func swiftFiles(_ relative: String) -> [URL] {
    let dir = repoRoot.appendingPathComponent(relative)
    guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return [] }
    return e.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
}

/// Strips // comments so prose does not trip the scan, but keeps string literals.
private func codePart(_ line: String) -> String {
    var inString = false, previous: Character = " "
    var out = ""
    for ch in line {
        if ch == "\"" && previous != "\\" { inString.toggle() }
        if !inString && ch == "/" && previous == "/" { out.removeLast(); break }
        out.append(ch); previous = ch
    }
    return out
}

private func literal(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }
/// The modules a system call can be written through (`Darwin.unlink(path)` is the same call as `unlink(path)`).
private let systemModules = "Darwin|Glibc|Foundation|CoreFoundation|Dispatch|ObjectiveC|System|Swift"
/// A call site: the bare name or the name behind a system module, but not a member of something else (`x.unlink(`),
/// not part of a longer name, not an enum case declaration and not a function declaration (`func rename(` declares
/// a function of the engine's own; it calls nothing).
private func call(_ name: String) -> String {
    "(?:(?<![\\w.])|(?<=\\b(?:\(systemModules))\\.))(?<!case )(?<!func )" + literal(name) + "\\("
}

private func scan(_ files: [URL], _ patterns: [String], caseInsensitive: Bool = false) -> [Hit] {
    let regexes = patterns.compactMap { try? NSRegularExpression(pattern: $0, options: caseInsensitive ? [.caseInsensitive] : []) }
    // A pattern that does not compile would silently fence nothing.
    if regexes.count != patterns.count { Issue.record("a scan pattern does not compile: \(patterns.filter { (try? NSRegularExpression(pattern: $0)) == nil })") }
    var hits: [Hit] = []
    for url in files {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
        let rel = url.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            if reviewedSites.contains(where: { url.lastPathComponent == $0.0 && raw.contains($0.1) }) { continue }
            let code = codePart(raw)
            for re in regexes where re.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil {
                hits.append(Hit(file: rel, line: i + 1, text: raw, pattern: re.pattern))
            }
        }
    }
    return hits
}

private func listing(_ hits: [Hit]) -> String { hits.map(\.description).joined(separator: "\n") }

@Suite("Source and build surface")
struct SourceSurfaceTests {
    static let allSources = { swiftFiles("Sources") }()
    static let coreSources = { swiftFiles("Sources/SquaredAwayCore") }()

    @Test func sourcesExist() { #expect(!Self.allSources.isEmpty, "no sources found under \(repoRoot.path)") }

    // The reviewed sites of the general scans are where they were when they were reviewed, and nowhere else: each
    // text occurs in its file exactly as many times as it was reviewed. A copy of a reviewed line pasted elsewhere
    // in the same file would otherwise be excused by the text alone.
    @Test func reviewedSitesAreWhereTheyWereReviewed() {
        for (file, text, count) in reviewedSites {
            let found = Self.allSources.filter { $0.lastPathComponent == file }
                .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
                .reduce(0) { $0 + $1.components(separatedBy: "\n").filter { $0.contains(text) }.count }
            #expect(found == count, "\(file): reviewed \(count) time(s), found \(found) time(s): \(text)")
        }
    }

    /// Every engine line that matches one of `patterns`, unless it is a reviewed line; and every reviewed line whose
    /// number of matches is not the number that was reviewed. No file is exempt and no comment excuses a line.
    private static func audit(_ patterns: [String], reviewed: [Reviewed], excluding skipped: Set<String> = [])
        throws -> (outside: [String], miscounted: [String]) {
        let compiled = try Self.regexes(patterns)
        var outside: [String] = [], seen: [String: Int] = [:]
        for line in coreLines(excluding: skipped) where hit(compiled, line.code) {
            let code = line.code.trimmingCharacters(in: .whitespaces)
            if let known = reviewed.first(where: { $0.file == line.file && $0.text == code }) { seen[known.key, default: 0] += 1 }
            else { outside.append("\(line.file):\(line.number) \(line.raw.trimmingCharacters(in: .whitespaces))") }
        }
        let miscounted = reviewed.filter { seen[$0.key, default: 0] != $0.count }
            .map { "\($0.key) (reviewed \($0.count) time(s), found \(seen[$0.key, default: 0]))" }
        return (outside, miscounted)
    }

    // W1 of the peer review (2026-11-28 13:37): a scan by name is blind to a name it cannot see. Three ways to write
    // a system call so that its bare name is not at a call site are refused outright, everywhere under Sources: a
    // module-qualified call (`Darwin.unlink(path)`; inside a type with a method of the same name that is the only
    // way to reach the system call, and those types are the sensitive ones), a call through a backtick-quoted name,
    // and a system function used as a value (`let remove = unlink`, `paths.forEach(rmdir)`). The call patterns of
    // every rail also accept the module-qualified form, so each rail would name the breach itself.
    @Test func noCallIsDisguised() throws {
        let names = "unlink|unlinkat|rmdir|removefile|ftruncate|renamex_np|renameatx_np|renameat|copyfile|fcopyfile|clonefile|fclonefileat|" +
                    "exchangedata|mkdirat|fchmod|fchflags|chflags|lchflags|fsetxattr|fremovexattr|setxattr|removexattr|symlinkat|linkat|" +
                    "trashItem|removeItem|moveItem|copyItem|posix_spawn|dlopen|dlsym"
        let patterns = ["\\b(?:\(systemModules))\\.[a-z_]\\w*\\(",          // Darwin.unlink(path)
                        "`\\w+`\\s*\\(",                                    // `unlink`(path)
                        "(?<![\\w.])(?:\(names))\\b(?!\\s*\\()"]            // let f = unlink
        let regexes = try Self.regexes(patterns)
        for breach in ["_ = Darwin.unlink(path)", "guard Darwin.rename(a, b) == 0 else { return }", "let n = Foundation.write(fd, p, count)",
                       "_ = `unlink`(path)", "let remove = unlink", "paths.forEach(rmdir)", "let move: (String, String) -> Int32 = renamex_np"] {
            #expect(Self.hit(regexes, breach), "the fence does not see this disguised call: \(breach)")
        }
        for fine in ["if unlink(path) != 0, errno != ENOENT { throw Failure.system(errno) }", "try await UserFiles.rename(place, expected: id, from: .added, into: folder, name: name, grants: grants)",
                     "let name = entry.kind == \"rename\" ? \"Rename\" : \"Move\"", "guard copyfile(source, destination, nil, flags) == 0 else {"] {
            #expect(!Self.hit(regexes, fine), "the fence flags a line that is not disguised: \(fine)")
        }
        // And the call patterns themselves see the module-qualified form.
        let qualified = try Self.regexes([call("unlink"), call("rename"), call("write"), call("mkdir"), call("copyfile"), call("chmod"), call("truncate")])
        for breach in ["_ = Darwin.unlink(path)", "guard Darwin.rename(a, b) == 0 else { return }", "let n = Darwin.write(fd, p, count)",
                       "_ = Darwin.mkdir(path, 0o700)", "_ = Darwin.copyfile(a, b, nil, flags)", "_ = Foundation.chmod(path, 0o644)", "_ = Darwin.truncate(path, 0)"] {
            #expect(Self.hit(qualified, breach), "a call pattern does not see the module-qualified form: \(breach)")
        }
        for fine in ["try await UserFiles.rename(place, expected: id, from: .added, into: folder, name: name, grants: grants)", "try FileOps.requireOneComponent(name)", "db.write(rows)"] {
            #expect(!Self.hit(qualified, fine), "a call pattern takes a member of the engine's own type for a system call: \(fine)")
        }
        var hits: [String] = []
        for url in Self.allSources {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for (i, raw) in text.components(separatedBy: "\n").enumerated() where Self.hit(regexes, codePart(raw)) {
                hits.append("\(url.lastPathComponent):\(i + 1) \(raw.trimmingCharacters(in: .whitespaces))")
            }
        }
        print("disguised calls under Sources: \(hits.count)")
        #expect(hits.isEmpty, "a system call is written so that a scan by name does not see it (write it plainly, or review it here):\n\(hits.joined(separator: "\n"))")
    }

    // Invariant 9 (SEC-030 guard): no network code at all, in the engine or the app.
    @Test func noNetworkAPIs() {
        let hits = scan(Self.allSources, [
            "URLSession", "NSURLConnection", "\\bURLRequest\\b", "NWConnection", "NWListener", "NWPathMonitor", "NWBrowser",
            "import\\s+Network\\b", "CFNetwork", "CFStream", "CFSocket", "SCNetworkReachability", "import\\s+WebKit", "WKWebView",
            call("socket"), call("connect"), call("getaddrinfo"), call("gethostbyname"), "\"https?://", "\\bSparkle\\b",
            "MetricKit", "MXMetricManager",
        ])
        #expect(hits.isEmpty, "network surface:\n\(listing(hits))")
    }

    // App surface (SEC-031 guard): no shell-outs, no script bridges, no dynamic loading, no opening hostile files.
    @Test func noProcessScriptOrDynamicLoading() {
        let hits = scan(Self.allSources, [
            call("Process"), "\\bNSTask\\b", call("posix_spawn"), call("posix_spawnp"), call("execv"), call("execvp"), call("execl"),
            call("system"), call("popen"), "NSAppleScript", "OSAScript", "NSUserAppleScriptTask", call("dlopen"), call("dlsym"),
            "NSWorkspace\\.shared\\.open\\(", "openApplication", "\\bLSOpen", "openFile\\(", "CFBundleURLTypes", "NSAppleEventManager",
        ])
        #expect(hits.isEmpty, "process / script / open surface:\n\(listing(hits))")
    }

    // Chief, 2026-11-28 09:55: the "acts on a path" class is closed by construction. Every change to a USER file (move
    // to the Trash, rename or publish, create a folder or a file, and since 5f75484 the cross-volume copy) goes through
    // ONE choke point, `UserFiles` (Sources/SquaredAwayCore/UserFiles.swift, e90f3e5), which reads the added folders
    // inside the action and re-proves identity and containment as its last step before the system call. This test is
    // the fence around it, two rails:
    //   1. The raw system calls for those actions appear only in UserFiles.swift, or on the six reviewed lines of the
    //      four primitives it calls (`FileOps.renameExclusive`, `FileOps.trash`, `FileOps.copyVerified`,
    //      `FileOps.copyFileVerified`). Calls that copy, clone or link in any other way appear nowhere at all.
    //   2. Those four primitives are CALLED only from UserFiles.swift.
    // Named exceptions (exact lines, reviewed), none of them a user's existing file: the journal creating its folder
    // and setting a damaged journal aside, and RootAccess creating its folder, replacing its own file in the support
    // folder, and creating (never replacing) the one rule-set export at the place the user names in a save panel.
    // An exception or primitive line that no longer matches any line fails the test too, so a moved line cannot
    // leave a hole.
    @Test func userFilesAreChangedOnlyInTheChokePoint() throws {
        let chokePoint = "UserFiles.swift"
        let primitiveLines: [(String, String)] = [
            ("FileOps.swift", "var rc = renameatx_np(from.fd, fromName, to.fd, toName, base | UInt32(RENAME_RESOLVE_BENEATH))"),
            ("FileOps.swift", "if rc != 0, errno == EINVAL { rc = renameatx_np(from.fd, fromName, to.fd, toName, base) }"),
            ("FileOps.swift", "guard renameatx_np(AT_FDCWD, Paths.canonicalItem(from), to.fd, toName,"),
            ("FileOps.swift", "try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)"),
            // The copy (chief 10:12 and 10:25; F1 moved it inside UserFiles.copy in 5f75484): a folder or a link whole,
            // by path; a regular file through two handles into the file UserFiles.makeFile made first.
            ("FileOps.swift", "guard copyfile(source, destination, nil, flags) == 0 else {"),
            ("FileOps.swift", "guard fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 else {"),
            // The two private helpers that hold those raw calls, at every place they are called from (peer review,
            // 13:37: being private keeps other FILES out, not a new function in the same file): once from the
            // whole-item copy, once per item of a folder copy, and the attribute copy of a file and of a folder.
            ("FileOps.swift", "try copyWhole(source, destination)"),
            ("FileOps.swift", "try copyWhole(Paths.join(place.canonical, item), Paths.join(copied, item))"),
            ("FileOps.swift", "try copyThrough(source, destination, place.canonical)"),
        ]
        /// How many lines of its file each reviewed line must match; every other one exactly once.
        let reviewedTwice: Set<String> = ["try copyThrough(source, destination, place.canonical)"]
        // Tags (chief 10:25, fable-review's note): TagStore changes a user file too, through its own two primitives.
        // It stays outside UserFiles because it gives the same proof itself (the file opened without following links,
        // volume and inode required on that handle, the change written through the handle). The fence here: the raw
        // attribute writes appear on these two reviewed lines and nowhere else in SquaredAwayCore.
        let tagLines: [(String, String)] = [
            ("TagStore.swift", "guard fremovexattr(fd, attribute, 0) == 0 || errno == ENOATTR else { throw TagError(String(cString: strerror(errno))) }"),
            ("TagStore.swift", "let result = data.withUnsafeBytes { fsetxattr(fd, attribute, $0.baseAddress, $0.count, 0, 0) }"),
        ]
        let ownFiles: [(String, String)] = [
            ("OperationLog.swift", "if mkdir(path, 0o700) == 0 { chmod(path, 0o700); return }"),
            ("OperationLog.swift", "let moved = renamex_np(path, aside, UInt32(RENAME_EXCL)) == 0"),
            ("OperationLog.swift", "_ = renamex_np(path + suffix, aside + suffix, UInt32(RENAME_EXCL))"),
            ("RootAccess.swift", "try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)"),
            ("RootAccess.swift", "if mkdir(path, 0o700) != 0, errno != EEXIST { throw Failure.system(errno) }"),
            ("RootAccess.swift", "if rename(temp, path) != 0 {"),
            ("RootAccess.swift", "if renamex_np(temp, path, renameExclusive) != 0 {"),
        ]
        // Calls, not declarations: `func trash(`, `case trash(` and `case rename(` are not calls, and `UserFiles.trash(`
        // is a call INTO the choke point (the pattern skips anything written after a dot except the two primitives).
        let rawCalls = ["\\btrashItem\\(", "\\brenameatx_np\\(", "\\brenamex_np\\(", "\\brenameat\\(", call("rename"),
                        "\\bmkdirat\\(", call("mkdir"), "\\bcreateDirectory\\(",
                        "\\bfsetxattr\\(", "\\bfremovexattr\\(", "\\bsetxattr\\(", "\\bremovexattr\\(",
                        call("copyfile"), call("fcopyfile"), "\\bclonefile\\(", "\\bclonefileat\\(", "\\bfclonefileat\\(",
                        "\\bcopyItem\\(", "\\blinkItem\\(", "\\bcreateSymbolicLink\\(", call("link"), call("symlink"),
                        "\\blinkat\\(", "\\bsymlinkat\\(", "\\bcreateFile\\(",
                        call("copyWhole"), call("copyThrough")].compactMap { try? NSRegularExpression(pattern: $0) }
        let primitiveCalls = ["FileOps\\.trash\\(", "FileOps\\.renameExclusive\\(", call("trash"), call("renameExclusive"),
                              "FileOps\\.copyVerified\\(", "FileOps\\.copyFileVerified\\(", call("copyVerified"), call("copyFileVerified"),
                              "FileOps\\.copyFolderVerified\\(", call("copyFolderVerified")]   // the folder copy made for SEC-054
            .compactMap { try? NSRegularExpression(pattern: $0) }
        try #require(rawCalls.count == 27 && primitiveCalls.count == 10, "a pattern in this test does not compile")
        try #require(Self.coreSources.contains { $0.lastPathComponent == chokePoint }, "\(chokePoint) is gone: the choke point moved, update this test")
        // SR-C5, until now "checked by review": what a copy may do is fixed where it is made. The whole-item copy
        // never replaces and never follows a link; the file a regular file is copied into is created new, by the
        // choke point, without following a link.
        func source(_ file: String) -> String {
            Self.coreSources.first { $0.lastPathComponent == file }.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }
        #expect(source("FileOps.swift").contains("var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)"),
                "the whole-item copy no longer says COPYFILE_EXCL and COPYFILE_NOFOLLOW where its flags are made")
        #expect(source(chokePoint).contains("let fd = openat(folder.fd, name, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)"),
                "the file a copy is written into is no longer created with O_EXCL and O_NOFOLLOW in \(chokePoint)")
        // The helpers that hold the two raw copy calls are reachable only through the primitives above: where they
        // exist they are private to FileOps, so the compiler itself keeps every other caller out.
        for helper in ["copyWhole", "copyThrough"] where source("FileOps.swift").contains("static func \(helper)(") {
            #expect(source("FileOps.swift").contains("private static func \(helper)("), "FileOps.\(helper) holds a raw copy call and is no longer private")
        }

        var outside: [String] = []
        var seen: [String: Int] = [:]
        func matches(_ regexes: [NSRegularExpression], _ code: String) -> Bool {
            regexes.contains { $0.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil }
        }
        // The fence has to be shown to catch a breach before its silence means anything.
        for breach in ["_ = try FileOps.trash(path)", "trashed = try trash(srcReal)", "try FileOps.renameExclusive(a, b, c, d)",
                       "try renameExclusive(path: p, folder, name)", "guard renameatx_np(a, b, c, d, 0) == 0 else { return }",
                       "guard mkdirat(folder.fd, name, 0o777) == 0 else {", "if rename(temp, path) != 0 {", "if mkdir(path, 0o700) != 0 {",
                       "try FileManager.default.trashItem(at: url, resultingItemURL: nil)",
                       "_ = fsetxattr(fd, name, bytes, count, 0, 0)", "guard removexattr(path, name, 0) == 0 else { return }",
                       "try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)",
                       "guard copyfile(from, to, nil, flags) == 0 else { return }", "guard fcopyfile(a, b, nil, flags) == 0 else {",
                       "try FileManager.default.copyItem(at: a, to: b)", "try FileOps.copyVerified(from: a, to: b)",
                       "try copyFileVerified(from: place, expected: id, into: folder, name, target: made)",
                       "_ = FileManager.default.createFile(atPath: path, contents: nil)", "guard symlink(a, b) == 0 else { return }",
                       "guard clonefile(a, b, 0) == 0 else { return }", "guard link(a, b) == 0 else { return }",
                       "guard Darwin.rename(a, b) == 0 else { return }", "_ = Darwin.mkdir(path, 0o700)", "_ = Darwin.copyfile(a, b, nil, flags)",
                       "try copyWhole(elsewhere, target)", "try copyThrough(a, b, label)"] {
            #expect(matches(rawCalls, breach) || matches(primitiveCalls, breach), "the fence does not see this breach: \(breach)")
        }
        for fine in ["try await UserFiles.trash(place, expected: id, grants: grants)", "case trash(url: URL)", "case .trash:",
                     "static func trash(_ path: String) throws -> String? {", "case rename(from: URL, to: URL)",
                     "try await UserFiles.rename(place, expected: id, from: .added, into: folder, name: name, grants: grants)",
                     "static func renameExclusive(_ from: Folder, _ fromName: String, _ to: Folder, _ toName: String) throws {",
                     "static func copyVerified(from source: String, to destination: String) throws {",
                     "var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)",
                     "copy = try await UserFiles.copy(sourcePlace, expected: current, from: containment, into: boxFolder,"] {
            #expect(!matches(rawCalls, fine) && !matches(primitiveCalls, fine), "the fence flags a line that is not a breach: \(fine)")
        }
        for url in Self.coreSources where url.lastPathComponent != chokePoint {
            let name = url.lastPathComponent
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for (i, raw) in text.components(separatedBy: "\n").enumerated() {
                let code = codePart(raw)
                let isRaw = matches(rawCalls, code), isPrimitiveCall = matches(primitiveCalls, code)
                guard isRaw || isPrimitiveCall else { continue }
                // A reviewed line may hold a raw call; nothing excuses a call to a primitive from outside the choke point.
                if isRaw, !isPrimitiveCall, let known = (primitiveLines + tagLines + ownFiles).first(where: { $0.0 == name && raw.contains($0.1) }) {
                    seen["\(known.0): \(known.1)", default: 0] += 1
                    continue
                }
                outside.append("\(name):\(i + 1) \(raw.trimmingCharacters(in: .whitespaces))")
            }
        }
        // Each reviewed line is where it was reviewed and nowhere else: too few means it moved or changed, too many
        // means a copy of it was written somewhere else in the same file.
        let miscounted = (primitiveLines + tagLines + ownFiles).compactMap { line -> String? in
            let key = "\(line.0): \(line.1)", wanted = reviewedTwice.contains(line.1) ? 2 : 1, found = seen[key, default: 0]
            return found == wanted ? nil : "\(key) (reviewed \(wanted) time(s), found \(found))"
        }
        print("choke point: \(chokePoint); calls outside it: \(outside.count)")
        #expect(outside.isEmpty, "a user file can be trashed, renamed, copied or created outside the choke point:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed line moved, changed, or was copied; look at it again and update it here:\n\(miscounted.joined(separator: "\n"))")
    }

    /// Every line of the engine: file name, line number, the line as written, and its code without comments.
    private static func coreLines(excluding skipped: Set<String> = []) -> [(file: String, number: Int, raw: String, code: String)] {
        var lines: [(file: String, number: Int, raw: String, code: String)] = []
        for url in coreSources where !skipped.contains(url.lastPathComponent) {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for (i, raw) in text.components(separatedBy: "\n").enumerated() { lines.append((url.lastPathComponent, i + 1, raw, codePart(raw))) }
        }
        return lines
    }
    private static func regexes(_ patterns: [String]) throws -> [NSRegularExpression] { try patterns.map { try NSRegularExpression(pattern: $0) } }
    private static func hit(_ regexes: [NSRegularExpression], _ code: String) -> Bool {
        regexes.contains { $0.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil }
    }

    // The other way to change a user's file is to open it for writing. Outside the choke point a file is opened for
    // writing only on the lines reviewed here, and only with the write flags listed for that line: a later O_TRUNC or
    // O_CREAT on a reviewed line fails, a harmless flag such as O_NONBLOCK does not. Every other way to get a writable
    // handle (FileHandle for writing, Data.write(to:), fopen, createFile, mkstemp) appears nowhere in the engine, and
    // the raw write call only where the support store writes its own temporary file.
    @Test func filesAreOpenedForWritingOnlyOnReviewedLines() throws {
        let reviewedOpens: [(file: String, begins: String, flags: Set<String>)] = [
            ("FileOps.swift", "let destination = openat(folder.fd, name, ", ["O_WRONLY"]),          // the copy's target, which UserFiles.makeFile made
            ("MutationLease.swift", "let fd = open(path, ", ["O_RDWR", "O_CREAT"]),                // the run lock, in the journal's folder
            ("OperationLog.swift", "var fd = open(path, ", ["O_RDWR", "O_CREAT"]),                 // the journal file, created 0600
            ("OperationLog.swift", "if fd < 0, errno == EEXIST { fd = open(path, ", ["O_RDWR"]),   // the same file when it is already there
            ("RootAccess.swift", "let fd = open(temp, ", ["O_WRONLY", "O_CREAT"]),                 // a support-store file's own temporary
        ]
        let reviewedWrites: [(String, String)] = [
            ("RootAccess.swift", "let n = data.withUnsafeBytes { write(fd, $0.baseAddress!.advanced(by: offset), data.count - offset) }"),
            // TagStore's own function of that name, not the system call; its one system call is the reviewed fsetxattr line.
            ("TagStore.swift", "try write(list, to: fd)"),
        ]
        let flag = try NSRegularExpression(pattern: "\\bO_(?:WRONLY|RDWR|CREAT|TRUNC|APPEND)\\b")
        func writeFlags(_ code: String) -> Set<String> {
            Set(flag.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { Range($0.range, in: code).map { String(code[$0]) } })
        }
        let otherWays = try Self.regexes(["forWritingAtPath", "forWritingTo", "forUpdating", "\\bOutputStream\\b", call("fopen"), call("freopen"),
                                          call("creat"), call("mkstemp"), call("mkstemps"), call("mkdtemp"), "\\.write\\(to", "\\bcreateFile\\("])
        let rawWrites = try Self.regexes([call("write"), call("pwrite"), call("writev"), call("pwritev"), call("fwrite")])

        #expect(writeFlags("let fd = open(path, O_WRONLY | O_TRUNC | O_CLOEXEC)") == ["O_WRONLY", "O_TRUNC"], "the flag scan misses a write flag")
        #expect(writeFlags("let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)").isEmpty, "the flag scan flags a read-only open")
        for breach in ["let handle = try FileHandle(forWritingTo: url)", "try data.write(to: url)", "let file = fopen(path, mode)",
                       "_ = FileManager.default.createFile(atPath: path, contents: data)", "let n = pwrite(fd, bytes, count, 0)",
                       "let n = write(fd, bytes, count)"] {
            #expect(Self.hit(otherWays, breach) || Self.hit(rawWrites, breach), "the fence does not see this breach: \(breach)")
        }
        for fine in ["private func write(_ body: (SQLiteDatabase) throws -> Void) throws {", "try write { db in try db.run(sql, args) }",
                     "let n = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }"] {
            #expect(!Self.hit(otherWays, fine) && !Self.hit(rawWrites, fine), "the fence flags a line that is not a breach: \(fine)")
        }

        var outside: [String] = []
        var seen: [String: Int] = [:]
        // Each reviewed line once, except TagStore's own `write(list, to: fd)`, which it calls from its two changes.
        var wanted: [String: Int] = [:]
        for open in reviewedOpens { wanted["\(open.file): \(open.begins)"] = 1 }
        for write in reviewedWrites { wanted["\(write.0): \(write.1)"] = write.0 == "TagStore.swift" ? 2 : 1 }
        for line in Self.coreLines(excluding: ["UserFiles.swift"]) {
            let trimmed = line.raw.trimmingCharacters(in: .whitespaces)
            var excused = true
            let flags = writeFlags(line.code)
            if !flags.isEmpty {
                if let known = reviewedOpens.first(where: { $0.file == line.file && trimmed.hasPrefix($0.begins) && flags.isSubset(of: $0.flags) }) {
                    seen["\(known.file): \(known.begins)", default: 0] += 1
                } else { excused = false }
            }
            if Self.hit(rawWrites, line.code) {
                if let known = reviewedWrites.first(where: { $0.0 == line.file && line.raw.contains($0.1) }) {
                    seen["\(known.0): \(known.1)", default: 0] += 1
                } else { excused = false }
            }
            if Self.hit(otherWays, line.code) { excused = false }
            if !excused { outside.append("\(line.file):\(line.number) \(trimmed)") }
        }
        let miscounted = wanted.filter { seen[$0.key, default: 0] != $0.value }
            .map { "\($0.key) (reviewed \($0.value) time(s), found \(seen[$0.key, default: 0]))" }.sorted()
        print("opened or written outside the choke point and not reviewed: \(outside.count)")
        #expect(outside.isEmpty, "a file can be opened for writing, or written, on a line nobody reviewed:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed line moved, changed, or was copied; look at it again and update it here:\n\(miscounted.joined(separator: "\n"))")
    }

    // The support stores keep their own files with helpers that replace or delete at whatever path they are handed
    // (`PrivateFiles.writeAtomic`, `writeNew`, `removeFile`, `ensureDirectory`; the journal's `ensurePrivateFolder`).
    // They are safe only because of who calls them: the stores, with the app's own paths (and `writeNew` with the one
    // export the user names in a save panel, never replacing). So nobody else may call them. Permissions and file
    // flags are changed only on the reviewed lines, all on the app's own files: nothing unlocks or re-modes a user's.
    // Since the peer review of 13:37 (W2) no file is trusted as a whole here either: every CALL to one of those helpers
    // is a reviewed line, with what it is handed. A new `PrivateFiles.removeFile(somePath)` inside a store would be
    // a new way to delete at a path, and fails this test until someone reads it.
    @Test func ownFileHelpersAndPermissionChangesStayInTheSupportStores() throws {
        let helperPatterns = ["PrivateFiles\\.(?:writeAtomic|writeNew|removeFile|ensureDirectory)\\(", call("writeAtomic"), call("writeNew"),
                              call("writeTemp"), call("removeFile"), call("ensureDirectory"),
                              "(?:Self|OperationLog)\\.ensurePrivate(?:Folder|File)\\(", call("ensurePrivateFolder"), call("ensurePrivateFile")]
        let reviewedHelperCalls = [
            Reviewed("MutationLease.swift", "try OperationLog.ensurePrivateFolder(folder.deletingLastPathComponent().path, mayAlreadyExist: true)"),  // the support folder
            Reviewed("MutationLease.swift", "try OperationLog.ensurePrivateFolder(folder.path, mayAlreadyExist: true)"),                              // the journal's folder
            Reviewed("OperationLog.swift", "try Self.ensurePrivateFolder(folder.deletingLastPathComponent().path, mayAlreadyExist: true)"),
            Reviewed("OperationLog.swift", "try Self.ensurePrivateFolder(folder.path, mayAlreadyExist: true)"),
            Reviewed("OperationLog.swift", "try Self.ensurePrivateFile(path)"),                                                                       // the journal file
            Reviewed("RootAccess.swift", "try PrivateFiles.ensureDirectory(supportDirectory)"),
            Reviewed("RootAccess.swift", "try PrivateFiles.removeFile(filePath)"),                                     // the list of added folders, when the last one is removed
            Reviewed("RootAccess.swift", "try PrivateFiles.writeAtomic(try encoder.encode(stored), to: filePath)"),    // the list of added folders
            Reviewed("RootAccess.swift", "let temp = try writeTemp(data, besides: path, mode: 0o600)"),               // inside writeAtomic
            Reviewed("RootAccess.swift", "let temp = try writeTemp(data, besides: path, mode: mode)"),                // inside writeNew
            Reviewed("RuleSetStore.swift", "try PrivateFiles.ensureDirectory(support)"),
            Reviewed("RuleSetStore.swift", "try PrivateFiles.ensureDirectory(folder)"),
            Reviewed("RuleSetStore.swift", "try PrivateFiles.writeAtomic(data, to: path(for: ruleSet.id))"),           // a rule set, named by its id
            Reviewed("RuleSetStore.swift", "do { try PrivateFiles.removeFile(target) }"),                              // a rule set the user deletes, by id
            Reviewed("RuleSetStore.swift", "try PrivateFiles.writeNew(data, to: Paths.standardized(url), mode: 0o644)"),   // the export: the save panel's place, never replacing
        ]
        let permissionPatterns = [call("chmod"), call("fchmod"), "\\bfchmodat\\(", "\\bl?chflags\\(", "\\bfchflags\\(", call("chown"),
                                  "\\b[fl]chown\\(", "\\bsetAttributes\\(", "\\bsetResourceValues?\\(", call("utimes"),
                                  "\\b[fl]utimes\\(", "\\butimensat\\(", "\\bfutimens\\(", "\\bf?setattrlist\\("]
        let reviewedPermissions = [
            Reviewed("OperationLog.swift", "if mkdir(path, 0o700) == 0 { chmod(path, 0o700); return }"),                              // the journal's folder
            Reviewed("OperationLog.swift", "fchmod(fd, 0o600)"),                                                                     // the journal file
            Reviewed("RootAccess.swift", "if st.st_mode & 0o077 != 0, chmod(path, 0o700) != 0 { throw Failure.system(errno) }", 2),  // the support folder, found or just made
            Reviewed("RootAccess.swift", "guard fchmod(fd, mode) == 0, fullSync(fd) else { throw Failure.system(errno) }"),          // the store's own temporary
        ]
        let storeHelpers = try Self.regexes(helperPatterns), journalHelpers: [NSRegularExpression] = [], permissionCalls = try Self.regexes(permissionPatterns)
        for breach in ["try PrivateFiles.removeFile(path)", "try PrivateFiles.writeAtomic(data, to: path)", "try writeNew(data, to: path, mode: 0o644)",
                       "try OperationLog.ensurePrivateFolder(path, mayAlreadyExist: true)", "_ = chmod(path, 0o644)", "_ = chflags(path, 0)",
                       "try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)", "_ = fchflags(fd, 0)"] {
            #expect(Self.hit(storeHelpers, breach) || Self.hit(journalHelpers, breach) || Self.hit(permissionCalls, breach),
                    "the fence does not see this breach: \(breach)")
        }
        for fine in ["static func writeAtomic(_ data: Data, to path: String) throws {", "guard let data = try PrivateFiles.readBounded(path, maxBytes: limit, followLinks: false) else {",
                     "guard st.st_mode & 0o022 == 0 else { throw Failure.tooPermissive }"] {
            #expect(!Self.hit(storeHelpers, fine) && !Self.hit(journalHelpers, fine) && !Self.hit(permissionCalls, fine),
                    "the fence flags a line that is not a breach: \(fine)")
        }

        let helpers = try Self.audit(helperPatterns, reviewed: reviewedHelperCalls)
        let permissions = try Self.audit(permissionPatterns, reviewed: reviewedPermissions)
        let outside = helpers.outside + permissions.outside
        let unused = helpers.miscounted + permissions.miscounted
        print("own-file helpers called, or permissions changed, outside the support stores: \(outside.count)")
        #expect(outside.isEmpty, "an own-file helper is called, or a permission changed, where nobody reviewed it:\n\(outside.joined(separator: "\n"))")
        #expect(unused.isEmpty, "these reviewed lines no longer match any line; remove or update them here:\n\(unused.sorted().joined(separator: "\n"))")
    }

    // A run that opens a pipe for reading waits for a writer that never comes, with the run lock held: found twice by
    // the independent readers (the file copy at 10:53, the link code of fa75120 at 15:05), never by a test of mine,
    // because it takes a name that is replaced at the right instant. So it is fenced where it is written (chief
    // 16:10, for the descriptor code of 53d615f): every `open` and `openat` in the engine either carries on its own
    // line a flag that cannot wait on a pipe (O_NONBLOCK; O_DIRECTORY, which refuses whatever is not a folder; O_CREAT
    // with O_EXCL, which makes a new file), or is a reviewed line. The reviewed ones pass a `flags` variable, and
    // every assignment of open flags to such a variable must itself carry O_NONBLOCK; two open the app's own files.
    @Test func noOpenInTheEngineCanWaitOnAPipe() throws {
        let opens = try Self.regexes([call("open"), call("openat")])
        func cannotWait(_ code: String) -> Bool {
            code.contains("O_NONBLOCK") || code.contains("O_DIRECTORY") || (code.contains("O_CREAT") && code.contains("O_EXCL"))
        }
        let reviewed = [
            Reviewed("FileOps.swift", "let copyFD = openat(folder.fd, name, flags)"),                 // a link's copy: O_SYMLINK | O_NONBLOCK
            Reviewed("FileOps.swift", "let originalFD = original.folder.map { openat($0.fd, original.name, flags) } ?? open(original.canonical, flags)"),
            Reviewed("FileOps.swift", "let fd = openat(dir, name, flags)"),                           // one node of a proved copy: flags by its type
            Reviewed("FileOps.swift", "let source = place.folder.map { openat($0.fd, place.name, flags) } ?? open(place.canonical, flags)"),
            Reviewed("FileOps.swift", "let destination = openat(folder.fd, name, flags)"),            // a folder copy: both ends O_DIRECTORY | O_NONBLOCK
            Reviewed("RootAccess.swift", "let fd = open(path, flags)"),                               // a support-store file, read bounded
            Reviewed("MutationLease.swift", "let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)"),            // the run lock: the app's own file, read-write
            Reviewed("OperationLog.swift", "if fd < 0, errno == EEXIST { fd = open(path, O_RDWR | O_NOFOLLOW | O_CLOEXEC) }"),   // the journal: own file, read-write, type checked next
        ]
        #expect(Self.hit(opens, "let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)") && !cannotWait("let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)"),
                "the fence does not see an open that can wait on a pipe")
        #expect(Self.hit(opens, "let fd = Darwin.open(path, O_RDONLY)"), "the fence does not see a module-qualified open")
        #expect(!Self.hit(opens, "let folder = try FileOps.openFolder(path)") && !Self.hit(opens, "guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {"),
                "the fence takes something else for an open")

        var outside: [String] = [], seen: [String: Int] = [:]
        let flagAssignment = try NSRegularExpression(pattern: "(?<![\\w.])flags\\s*(?:\\|=|=)\\s*O_")
        for line in Self.coreLines() {
            let code = line.code.trimmingCharacters(in: .whitespaces), shown = "\(line.file):\(line.number) \(code)"
            if Self.hit(opens, line.code), !cannotWait(line.code) {
                if let known = reviewed.first(where: { $0.file == line.file && $0.text == code }) { seen[known.key, default: 0] += 1 }
                else { outside.append(shown) }
            }
            // The flags a reviewed line passes: each assignment carries O_NONBLOCK, or only adds O_NOFOLLOW to one that does.
            if Self.hit([flagAssignment], line.code), !line.code.contains("O_NONBLOCK"), code != "if !followLinks { flags |= O_NOFOLLOW }" {
                outside.append(shown + "   <- open flags without O_NONBLOCK")
            }
        }
        let miscounted = reviewed.filter { seen[$0.key, default: 0] != $0.count }.map { "\($0.key) (reviewed \($0.count) time(s), found \(seen[$0.key, default: 0]))" }
        print("opens in the engine that could wait on a pipe and nobody reviewed: \(outside.count)")
        #expect(outside.isEmpty, "an open in the engine can wait on a pipe, or was not reviewed:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed open moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
    }

    // The choke point proves the place, the containment and the identity it is HANDED. What it cannot prove is that the
    // caller handed it the right identity: four findings of 2026-11-28 were exactly that (AC4, AC5, S1 to S3: a
    // replacement recorded as a result, a same-inode item on another volume, a recorded result nobody had compared).
    // So every call INTO the choke point is a reviewed line: where the `expected` identity comes from was read for
    // each, and a new caller fails this test until someone has read it. For a Trash action the same line shows which
    // contents rule goes with it (none means "whatever it holds": the user's own item, or the engine's proved copy).
    @Test func everyCallIntoTheChokePointIsReviewed() throws {
        let patterns = ["UserFiles\\.(?:trash|rename|renameThroughTemporary|copy|makeFile|makeFolder)\\("]
        let reviewed = [
            // The mover: `current` is the source re-proved by the gate; `box` and the copy come from the choke point itself.
            Reviewed("FileOps.swift", "try await UserFiles.renameThroughTemporary(sourcePlace, expected: current, from: containment, temp: temp,"),
            Reviewed("FileOps.swift", "try await UserFiles.rename(sourcePlace, expected: current, from: containment, into: dstFolder, name: dstName, grants: grants)"),
            Reviewed("FileOps.swift", "let (boxFolder, box) = try await UserFiles.makeFolder(temp, in: dstFolder, mode: 0o700, grants: grants)"),
            Reviewed("FileOps.swift", "do { try await UserFiles.trash(.init(in: dstFolder, temp), expected: box, contents: contents, grants: grants); return \"\" }"),
            Reviewed("FileOps.swift", "? try await UserFiles.makeFolder(dstName, in: boxFolder, mode: 0o700, grants: grants).1"),
            Reviewed("FileOps.swift", ": try await UserFiles.makeFile(dstName, in: boxFolder, grants: grants)"),
            Reviewed("FileOps.swift", "copy = try await UserFiles.copy(sourcePlace, expected: current, from: containment, into: boxFolder,"),
            Reviewed("FileOps.swift", "try await UserFiles.rename(.init(in: boxFolder, dstName), expected: copy, from: .added,"),
            Reviewed("FileOps.swift", "do { trashed = try await UserFiles.trash(sourcePlace, expected: current, from: containment, grants: grants) }"),
            Reviewed("FileOps.swift", "let (made, identity) = try await UserFiles.makeFolder(name, in: folder, grants: grants)"),
            // Undo: the journaled copy (volume and inode, S3), and a folder the run created, only if empty.
            // (85fd7ee: `now` is the item at the copy's place read afresh and required to be the journaled result by volume UUID and inode.)
            Reviewed("OperationUndoer.swift", "try await UserFiles.trash(.init(in: folder, Paths.lastComponent(real)), expected: now, grants: grantedRoots)"),
            Reviewed("OperationUndoer.swift", "if (try? await UserFiles.trash(place, expected: id, contents: .nothingBut([\".DS_Store\"]), grants: grantedRoots)) != nil {"),
            // Apply's Trash step: the gate-checked item of the preview.
            Reviewed("PlanApplier.swift", "let trashed = try await UserFiles.trash(.init(in: folder, source.diskName), expected: source.identity,"),
            // Recovery: the engine's own copy folder, by its journaled identity, with the contents rule from the journal.
            Reviewed("Recovery.swift", "try await UserFiles.trash(.init(in: folder, c.name), expected: c.identity, contents: c.contents, grants: grants)"),
        ]
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed, excluding: ["UserFiles.swift"])
        print("calls into the choke point that nobody reviewed: \(outside.count)")
        #expect(outside.isEmpty, "a call into the choke point that nobody has read (where does its `expected` come from?):\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed call into the choke point moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
    }

    // What a copy folder may hold when it goes to the Trash is a rule the CALLER names (`UserFiles.Contents`), and the
    // widest ones are the dangerous ones: `.atMost` (one child, by identity alone: right only for a file the engine
    // created through its own descriptor) and `.atMostCopyOf` (53d615f: a folder or link child, only if proved empty or
    // proved equal to the step's source inside the Trash action). They are built on four reviewed lines, in the mover
    // and in recovery, and nowhere else; `.anything` is never written out. The two proofs behind them
    // (`FileOps.provedCopy`, `FileOps.linkIdentity`) are called only from the choke point.
    @Test func cleanupRulesAreBuiltOnlyWhereReviewed() throws {
        let patterns = ["\\.atMostCopyOf\\(", "\\.atMost\\(", "contents:\\s*\\.anything", "FileOps\\.provedCopy\\(", "FileOps\\.linkIdentity\\(",
                        call("provedCopy"), call("linkIdentity")]
        let reviewed = [
            Reviewed("FileOps.swift", "? .atMostCopyOf(name: dstName, identity: child, source: srcReal, original: current, sourceIn: containment)"),   // a folder or link copy
            Reviewed("FileOps.swift", ": .atMost(name: dstName, identity: child)"),                                                                      // a file the engine created
            Reviewed("Recovery.swift", "contents = .atMostCopyOf(name: copyName, identity: child, source: e.fromPath, original: original,"),
            Reviewed("Recovery.swift", "contents = .atMost(name: copyName, identity: FileIdentity(device: copyDevice, inode: copyInode, isDirectory: false, isSymlink: false, volume: copyVolume))"),
            Reviewed("FileOps.swift", "guard provedCopy(c, of: s, depth: depth + 1) else { return false }"),                                             // the proof, one level down
        ]
        let compiled = try Self.regexes(patterns)
        for breach in ["try await UserFiles.trash(place, expected: id, contents: .anything, grants: grants)", "let rule: UserFiles.Contents = .atMost(name: n, identity: i)",
                       "contents = .atMostCopyOf(name: n, identity: i, source: s, original: o, sourceIn: .added)", "if FileOps.provedCopy(a, of: b) { return true }"] {
            #expect(Self.hit(compiled, breach), "the fence does not see this: \(breach)")
        }
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed, excluding: ["UserFiles.swift"])
        print("cleanup rules or proofs used where nobody reviewed them: \(outside.count)")
        #expect(outside.isEmpty, "a cleanup rule is built, or a proof called, where nobody has read it:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed line moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
    }

    /// The trimmed code lines of one engine file.
    private static func code(of file: String) -> [String] {
        coreLines().filter { $0.file == file }.map { $0.code.trimmingCharacters(in: .whitespaces) }
    }

    // X1 (the first reader, 16:06, on 53d615f): recovery could never pick the strict cleanup rule, because the journal
    // did not record what kind of item the original was; my fence above had pinned that line as reviewed and I had
    // not read what selects it. In 87e69ab the choice no longer rests on a caller: UserFiles.trash decides from what
    // the child IS on its own descriptor. This pins that, so that it cannot quietly go back: the choke point reads no
    // kind flag from an identity it was handed except on the two reviewed lines of the copy; the decision lines are
    // there; recovery takes the strict rule for everything but a journaled "file"; a kind read from the journal is
    // one of three words or nothing. X2: a link's target is read on one line, as bytes, and never made a String.
    @Test func theCleanupProofIsDecidedOnTheChildsOwnDescriptor() throws {
        let flag = try Self.regexes(["\\.isDirectory\\b", "\\.isSymlink\\b"])
        let chokePoint = Self.code(of: "UserFiles.swift")
        let flagged = chokePoint.filter { Self.hit(flag, $0) }
        #expect(flagged.sorted() == ["if let target, target.isDirectory {", "} else if expected.isSymlink {"].sorted(),
                "the choke point reads the kind of an item from an identity it was handed, outside the two reviewed lines of the copy:\n\(flagged.joined(separator: "\n"))")
        let pins: [(String, String)] = [
            ("UserFiles.swift", "guard fstat(child, &st) == 0, FileOps.identity(ofOpened: child)?.isSameItem(childIdentity) == true else { return false }"),
            ("UserFiles.swift", "case S_IFREG: return true"),
            ("UserFiles.swift", "case S_IFLNK: break"),
            ("UserFiles.swift", "guard let source, let original = openSource(source.path, expected: source.original, containment: source.in, gate: gate) else { return false }"),
            ("Recovery.swift", "if let original = e.original, e.originalKind != \"file\" {"),
            ("OperationLog.swift", "originalKind: r[20].text.flatMap { [\"file\", \"folder\", \"link\"].contains($0) ? $0 : nil },"),
            ("FileOps.swift", "let n = freadlink(fd, &buffer, buffer.count - 1)"),
        ]
        for (file, line) in pins {
            let found = Self.code(of: file).filter { $0 == line }.count
            #expect(found == 1, "\(file): a line this proof rests on moved or changed (found \(found) time(s)): \(line)")
        }
        let links = try Self.regexes([call("readlink"), call("readlinkat"), call("freadlink"), "linkText"])
        #expect(Self.hit(links, "let n = Darwin.readlink(path, &buffer, size)") && Self.hit(links, "guard let x = linkText(candidate) else { return false }"),
                "the fence does not see another way of reading a link")
        let read = Self.coreLines().filter { Self.hit(links, $0.code) }.map { "\($0.file):\($0.number) \($0.code.trimmingCharacters(in: .whitespaces))" }
        #expect(read.count == 1, "a link's target is read somewhere else than the one reviewed line, or as text:\n\(read.joined(separator: "\n"))")
    }

    // X4 (87e69ab): a volume that cannot keep an item's identity, or cannot rename without replacing, is refused for
    // every step on it, and the volume is ASKED (its capabilities), not guessed from its format's name. Two things
    // can quietly undo that, and both are fenced: a step that stops asking (every call is a reviewed line, with its
    // count), and an answer that stops failing closed (the lines that refuse when the volume cannot be asked, does
    // not answer, or does not say "yes" to both, are pinned; the sentence function cannot return "fine").
    // X5 (the first reader, 16:32): at 87e69ab three of those calls passed the ITEM's own path, so a preview opened
    // every source item, a placeholder and a special file included, which the contract says never happens. Fixed
    // in 2b5b775 at both ends, and both are held here: no call passes anything but the item's folder or a folder
    // the caller already resolved, and the helper itself opens only a folder (O_DIRECTORY) and otherwise asks by
    // path without following and without opening.
    @Test func theVolumeIsAskedWhereReviewedAndTheAnswerFailsClosed() throws {
        let patterns = ["(?<!func )uncheckableVolume\\("]
        let reviewed = [
            Reviewed("SafetyGate.swift", "if v.refusal == nil, v.source != nil, let refusal = Self.uncheckableVolume(of: url) { v.refusal = refusal }", 2),   // Trash step, tag step
            Reviewed("SafetyGate.swift", "FileOps.uncheckableVolume(atPath: Paths.parent(Paths.standardized(url)))"),
            Reviewed("SafetyGate.swift", "if v.refusal == nil, let refusal = Self.uncheckableVolume(of: from) ?? FileOps.uncheckableVolume(atPath: folderCanonical) {"),   // move, rename: preview and apply
            Reviewed("FileOps.swift", "if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(source.real)) ?? FileOps.uncheckableVolume(atPath: existingReal) {"),              // undo and its preview
            Reviewed("FileOps.swift", "if let refusal = srcFolder.map({ FileOps.uncheckableVolume(fd: $0.fd) }) ?? FileOps.uncheckableVolume(atPath: Paths.parent(srcReal)) {"),          // the mover, before anything is made
            Reviewed("FileOps.swift", "if let refusal = FileOps.uncheckableVolume(fd: nearest.fd) { throw FileOps.Failure(refusal) }"),
            Reviewed("FileOps.swift", "if let refusal = FileOps.uncheckableVolume(fd: dstFolder.fd) { throw FileOps.Failure(refusal) }"),
            // 85fd7ee (AS-054): asked at the change itself, inside the choke point and the tag store, and in undo's preview.
            Reviewed("UserFiles.swift", "if let refusal = (place.folder ?? place.witness).map({ FileOps.uncheckableVolume(fd: $0.fd) }) ?? FileOps.uncheckableVolume(atPath: Paths.parent(real)) {"),   // prove: the item taken
            Reviewed("UserFiles.swift", "if let refusal = FileOps.uncheckableVolume(fd: folder.fd) { throw Refused(refusal) }", 2),                       // proveTarget, and the copy's folder
            Reviewed("TagStore.swift", "if let refusal = FileOps.uncheckableVolume(fd: folder.fd) {"),                                                    // every tag write
            Reviewed("OperationUndoer.swift", "if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(real)) { throw Skip(refusal) }"),          // undo of a tag, in the preview
            Reviewed("OperationUndoer.swift", "if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(real)) {"),                                // undo's copy, in the preview
        ]
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed)
        print("volume checks asked where nobody reviewed them: \(outside.count)")
        #expect(outside.isEmpty, "the volume check is called on a line nobody has read:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed volume check moved, changed, or is gone (a step may have stopped asking):\n\(miscounted.joined(separator: "\n"))")

        let failsClosed = [
            "guard fstatfs(fd, &volume) == 0 else { return volumeRefusal(nil) }",
            "guard p != \"/\", !p.isEmpty else { return volumeRefusal(nil) }",
            "guard fstatfs(fd, &now) == 0 else { return volumeRefusal(nil) }",
            "guard answered == 0, buffer[0] >= 56, buffer[2] & UInt32(ATTR_VOL_CAPABILITIES) != 0 else { return volumeRefusal(type) }",
            "let persistent = UInt32(VOL_CAP_FMT_PERSISTENTOBJECTIDS), exclusive = UInt32(VOL_CAP_INT_RENAME_EXCL)",
            "guard formatValid & persistent != 0, format & persistent != 0,",
            "interfacesValid & exclusive != 0, interfaces & exclusive != 0 else { return volumeRefusal(type) }",
            "private static func volumeRefusal(_ type: String?) -> String {",
            "let fd = open(p, O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC)",                                                   // X5: only a folder is ever opened
            "capabilities({ _, list, buffer, size, _ in getattrlist(cPath, list, buffer, size, UInt32(FSOPT_NOFOLLOW)) }, -1, volume)",   // X5: anything else by path, not followed
        ]
        let primitives = Self.code(of: "FileOps.swift")
        for line in failsClosed {
            let found = primitives.filter { $0 == line }.count
            #expect(found == 1, "FileOps.swift: a line that makes the volume check fail closed moved or changed (found \(found) time(s)): \(line)")
        }
        let byName = Self.coreLines().filter { $0.code.contains("uncheckableFormat") }.map { "\($0.file):\($0.number)" }
        #expect(byName.isEmpty, "the check that went by the format's name is back: \(byName.joined(separator: ", "))")

        // X5: what is passed as the path must be a folder: the item's parent, or a folder the caller already resolved.
        let argument = try NSRegularExpression(pattern: "uncheckableVolume\\(atPath:\\s*([A-Za-z_.]+\\(?)")
        func notAFolder(_ code: String) -> [String] {
            let text = code as NSString
            return argument.matches(in: code, range: NSRange(location: 0, length: text.length)).map { text.substring(with: $0.range(at: 1)) }
                .filter { !["Paths.parent(", "folderCanonical", "existingReal"].contains($0) }
        }
        // The three lines of 87e69ab, as they were: the guard has to name each of them.
        for was in ["if v.refusal == nil, let refusal = FileOps.uncheckableVolume(atPath: sourceCanonical) ?? FileOps.uncheckableVolume(atPath: folderCanonical) {",
                    "if let refusal = FileOps.uncheckableVolume(atPath: source.real) ?? FileOps.uncheckableVolume(atPath: existingReal) {",
                    "if let refusal = srcFolder.map({ FileOps.uncheckableVolume(fd: $0.fd) }) ?? FileOps.uncheckableVolume(atPath: srcReal) {"] {
            #expect(notAFolder(was).count == 1, "the X5 guard does not see the line it was written for: \(was)")
        }
        var throughTheItem: [String] = []
        for line in Self.coreLines() where !line.code.contains("func uncheckableVolume") {
            for passed in notAFolder(line.code) { throughTheItem.append("\(line.file):\(line.number) passes \(passed)") }
        }
        print("volume checks asked through the item itself: \(throughTheItem.count)")
        #expect(throughTheItem.isEmpty, "the volume is asked through the item itself, which opens it (a placeholder, a special file):\n\(throughTheItem.joined(separator: "\n"))")
    }

    /// The code lines of each `static func` of one engine file, in order, the line of the declaration first.
    private static func bodies(of file: String) -> [(name: String, lines: [String])] {
        var result: [(name: String, lines: [String])] = []
        guard let start = try? NSRegularExpression(pattern: "^(?:private |fileprivate )?static func (\\w+)\\(") else { return [] }
        for line in code(of: file) {
            let text = line as NSString
            if let match = start.firstMatch(in: line, range: NSRange(location: 0, length: text.length)) {
                result.append((text.substring(with: match.range(at: 1)), [line]))
            } else if !result.isEmpty {
                result[result.count - 1].lines.append(line)
            }
        }
        return result
    }

    // AS-054 (the second vendor's X4 coverage gap, 18:56): the volume was asked at eight call sites and four kinds of
    // change never passed any of them. My fence of 17:25 listed where the question WAS asked, which cannot show where
    // it is missing. This one starts from the other end, the list of changes: every action of the choke point and
    // both tag writes must reach the question in their own body or through the proof they call, the two proofs must
    // ask it themselves, and a function this list does not know fails the test until someone has read it.
    @Test func everyChangeAsksTheVolumeAtTheChangeItself() throws {
        let asks = "uncheckableVolume("
        let chokePoint = Self.bodies(of: "UserFiles.swift")
        func bodies(_ name: String) -> [[String]] { chokePoint.filter { $0.name == name }.map(\.lines) }
        for proof in ["prove", "proveTarget"] {
            let found = bodies(proof)
            #expect(found.count == 1 && found[0].contains { $0.contains(asks) }, "UserFiles.\(proof) does not ask the volume (found \(found.count) definition(s))")
        }
        let actions: [(String, [String])] = [
            ("trash", ["try prove("]), ("rename", ["try prove(", "try proveTarget("]),
            ("renameThroughTemporary", ["try prove(", "try proveTarget("]), ("copy", ["try prove(", asks]),
            ("makeFile", ["try proveTarget("]), ("makeFolder", ["try proveTarget("]),
        ]
        for (action, needed) in actions {
            let found = bodies(action)
            #expect(found.count == 1, "UserFiles.\(action) has \(found.count) definitions; this fence reads exactly one")
            for call in needed {
                #expect(found.first?.contains { $0.contains(call) } == true, "UserFiles.\(action) changes a user item without `\(call)`: the volume is not asked for that place")
            }
        }
        let read = Set(actions.map(\.0) + ["prove", "proveTarget", "accounted", "openSource"])
        let unread = chokePoint.map(\.name).filter { !read.contains($0) }
        #expect(unread.isEmpty, "a function in the choke point this fence has not read (is it a change? what does it ask?): \(unread)")

        let tags = Self.bodies(of: "TagStore.swift")
        let opener = tags.filter { $0.name == "openItem" }
        #expect(opener.count == 1 && opener[0].lines.contains { $0.contains(asks) }, "TagStore.openItem does not ask the volume")
        for write in ["add", "remove"] {
            let proven = tags.filter { $0.name == write && $0.lines[0].contains("expected: FileIdentity") }
            #expect(proven.count == 1 && proven[0].lines.contains { $0.contains("try openItem(") }, "TagStore.\(write) writes a tag without going through openItem")
        }
        // The two tag functions that take the identity at that moment are for tests and tools; the engine never calls them.
        let loose = Self.coreLines().filter { ($0.code.contains("TagStore.add(") || $0.code.contains("TagStore.remove(")) && !$0.code.contains("expected:") }
            .map { "\($0.file):\($0.number)" }
        #expect(loose.isEmpty, "the engine writes a tag on an identity it takes at that moment instead of the one it proved: \(loose)")
    }

    // AS-051, AS-052 / SEC-057: a volume NUMBER is handed out per mount and reused, and inodes repeat on disks prepared
    // alike, so two numbers that are equal prove nothing about an item across an unplug. Since 85fd7ee an item is the
    // same item only by its volume's UUID and its inode, decided in ONE place (FileIdentity.isSameItem). What undid
    // the earlier fixes was a consumer comparing on its own. So every direct comparison of a volume number or an
    // inode in the engine is a listed line with the reason it may be one; a new one fails the test.
    @Test func volumeNumbersAndInodesAreComparedOnlyWhereReviewed() throws {
        let number = "(?:st_dev|st_ino|\\.device|\\.inode|\\.fileID)"
        // (A comparison with nil asks whether a number was recorded at all, not whether two items are the same.)
        let patterns = ["\(number)\\)?\\s*(?:==|!=)(?!\\s*nil\\b)", "(?:==|!=)\\s*(?:U?Int64\\()?[\\w.?]*\(number)\\b",
                        "(?<![\\w.])(?:device|inode|fileID)\\s*(?:==|!=)(?!\\s*nil\\b)"]
        let reviewed = [
            Reviewed("FileOps.swift", "return mine == theirs && inode == other.inode"),                                   // isSameItem itself: after both UUIDs
            // An item gets its folder's UUID only if it is on the folder's mount at that moment.
            Reviewed("FileOps.swift", "return (st, Int64(st.st_dev) == folder.device ? folder.volume : nil)"),
            Reviewed("FileOps.swift", "guard let witness, Int64(st.st_dev) == witness.device, let held = witness.volume, volumeUUID(fd: witness.fd) == held else { return (st, nil) }"),
            Reviewed("FileOps.swift", "volume: Int64(st.st_dev) == folder.device ? folder.volume : nil)"),
            Reviewed("ItemInfo.swift", "volume = Int64(st.st_dev) == folder.device ? folder.volume : nil"),
            // C1 (95e9f3d), FileOps.look: what is found at the copy's name through the held folder counts as "present",
            // with that folder's UUID, only on the folder's own mount; on another mount the answer is "unknown", never
            // "a different item" and never "gone". Same moment, same held descriptor.
            Reviewed("FileOps.swift", "guard Int64(st.st_dev) == held.device else { return .unknown(\"another disk is mounted at \\(spelled)\") }"),
            Reviewed("TagStore.swift", "guard let folder = try? FileOps.openFolder(Paths.parent(real)), FileOps.identity(ofOpened: fd)?.device == folder.device else {"),
            // The same descriptor, or the same open folder, looked at twice.
            Reviewed("FileOps.swift", "guard fstat(fd, &now) == 0, now.st_dev == st.st_dev, now.st_ino == st.st_ino else { close(fd); return nil }"),
            Reviewed("FileOps.swift", "guard fstat(folder.fd, &st) == 0, Int64(st.st_dev) == folder.device else { return nil }"),
            // Which way to move between two places open now: a rename on one mount, or a copy across two. Not "is it the recorded item".
            Reviewed("FileOps.swift", "let sameVolume = device == source.identity.device"),
            Reviewed("FileOps.swift", "if dstFolder.device == current.device {"),
            Reviewed("SafetyGate.swift", "if let destDevice = folder.device, destDevice != item.identity.device {"),
            Reviewed("ProtectedPaths.swift", "return st.st_dev != up.st_dev"),                                           // where a mount begins
        ]
        let compiled = try Self.regexes(patterns)
        // The lines of 2b5b775 that AS-051 and AS-052 went through: the fence has to see each kind.
        for was in ["guard let now = FileSnapshot.of(disk), now.device == copy.device, now.fileID == copy.fileID else { return }",
                    "return snap.device == original.device && snap.fileID == original.inode ? snap : nil",
                    "func isSameItem(_ other: FileIdentity) -> Bool { device == other.device && inode == other.inode }",
                    "guard device == now.device, fileID == now.fileID, kind == now.kind else { return false }"] {
            #expect(Self.hit(compiled, was), "the fence does not see a comparison of the kind that was the fault: \(was)")
        }
        #expect(!Self.hit(compiled, "if stat(p, &st) == 0 { return Int64(st.st_dev) }") && !Self.hit(compiled, "guard mine == theirs else { return false }"),
                "the fence takes something else for a comparison of numbers")
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed)
        print("comparisons of a volume number or an inode that nobody reviewed: \(outside.count)")
        #expect(outside.isEmpty, "a volume number or an inode is compared directly, outside the one place that also requires the volume's UUID:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed comparison moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
    }

    // Test seams inside the choke point are mutable hooks in the most sensitive code there is, and they are compiled
    // into the release build too: `UserFiles.betweenCaseSteps` (called between the two renames of a case-only rename,
    // so a test can force the stranded case) and, with the AC7 fix, `UserFiles.betweenFileCreateAndIdentity` (called
    // between the creation of a copy's target file and the reading of its identity). The fence: in everything that
    // ships, each reviewed seam is declared once and called once, in UserFiles.swift, and nothing ever assigns it, so
    // in the app it is always nil; and there is no other hook of that shape (a static, optional function variable)
    // anywhere under Sources, so a third seam fails this test until someone has read it and named it here.
    @Test func theTestSeamsInTheChokePointAreNeverSetByShippedCode() throws {
        // Read at fa75120: each is declared in UserFiles.swift, called once there, synchronously, at the one point its
        // name says, and does nothing unless a test sets it. The last two came with AC8 (a folder the engine makes) and
        // AC9 (the copy of a link).
        // C1 (95e9f3d) added a fifth, outside the choke point: `FileOps.lookSeam`, called once in `FileOps.look` after the
        // copy's folder is held and before the item is asked. Unlike the four it RETURNS something: a test can answer in
        // the kernel's place (an errno, or "this disk gives no UUID"), so if shipped code ever set it, undo and recovery
        // could be told that a copy is gone. Read at 95e9f3d: declared once, called once, never assigned under Sources,
        // so in the app it is always nil and `look` asks the kernel.
        let chokePointSeams = ["betweenCaseSteps", "betweenFileCreateAndIdentity", "betweenFolderCreateAndOpen", "betweenLinkCopyAndIdentity"]
        let seams: [(name: String, file: String, declared: String, called: String)] = chokePointSeams.map {
            ($0, "UserFiles.swift", "nonisolated(unsafe) static var \($0): (() -> Void)?", "\($0)?()")
        } + [("lookSeam", "FileOps.swift", "nonisolated(unsafe) static var lookSeam: ((String) -> LookFault?)?", "let fault = lookSeam?(spelled)")]
        let reviewedSeams = seams.map(\.name)
        let hookShape = try NSRegularExpression(pattern: "static var (\\w+): \\(\\(.*\\) (?:async )?(?:throws )?-> .*\\)\\?")
        #expect(Self.hit([hookShape], "nonisolated(unsafe) static var afterSomething: (() -> Void)?"), "the fence does not see a hook-shaped static")
        #expect(!Self.hit([hookShape], "nonisolated(unsafe) private static var activeRuns = Set<UUID>()"), "the fence takes an ordinary static for a hook")
        var uses: [String: [String]] = [:], unknownHooks: [String] = []
        for url in Self.allSources {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for (i, raw) in text.components(separatedBy: "\n").enumerated() {
                let code = codePart(raw), shown = "\(url.lastPathComponent):\(i + 1) \(code.trimmingCharacters(in: .whitespaces))"
                for seam in reviewedSeams where code.contains(seam) { uses[seam, default: []].append(shown) }
                if Self.hit([hookShape], code), !reviewedSeams.contains(where: { code.contains("static var \($0):") }) { unknownHooks.append(shown) }
            }
        }
        #expect(unknownHooks.isEmpty, "a hook that nobody reviewed is compiled into shipped code:\n\(unknownHooks.joined(separator: "\n"))")
        /// One of the seam's two reviewed lines (its declaration, its one call), in its own file.
        func isReviewedLine(_ use: String, _ seam: (name: String, file: String, declared: String, called: String)) -> Bool {
            use.hasPrefix(seam.file + ":") && [seam.declared, seam.called].contains { use.hasSuffix($0) }
        }
        for seam in seams {
            guard let lines = uses[seam.name] else { continue }     // not in this version of the engine
            let unexpected = lines.filter { !isReviewedLine($0, seam) }
            print("test seam \(seam.name): \(lines.count) lines in shipped code, \(unexpected.count) unexpected")
            #expect(lines.count == 2, "the seam \(seam.name) should be declared once and called once in shipped code:\n\(lines.joined(separator: "\n"))")
            #expect(unexpected.isEmpty, "shipped code sets or uses the test seam \(seam.name):\n\(unexpected.joined(separator: "\n"))")
        }
        // The fence has to take a line that SETS a seam, or uses it in another file, for an unexpected use.
        if let look = seams.last {
            #expect(isReviewedLine("FileOps.swift:106 nonisolated(unsafe) static var lookSeam: ((String) -> LookFault?)?", look)
                    && isReviewedLine("FileOps.swift:121 let fault = lookSeam?(spelled)", look), "the fence does not know the seam's own two lines")
            for bad in ["FileOps.swift:1 FileOps.lookSeam = { _ in .error(ENOENT) }", "FileOps.swift:1 lookSeam = nil",
                        "Recovery.swift:9 let fault = lookSeam?(spelled)", "OperationUndoer.swift:3 if FileOps.lookSeam != nil { return }"] {
                #expect(!isReviewedLine(bad, look), "the fence would take this for one of the seam's two reviewed lines: \(bad)")
            }
        }
    }

    // The app shows names it does not control (files, folders, imported rule sets, paths, reasons) inside its own
    // text, by interpolation into text literals in about twenty places. Probed on this Mac on 2026-11-28 (a scratch
    // program comparing laid-out widths): SwiftUI renders Markdown written in a text LITERAL, but not Markdown inside
    // a value interpolated into it. `Text("Doing \(name)")` showed a link-shaped name at its full length, exactly as
    // `Text(verbatim:)` does (351 points against 30 for the rendered link), so a file named like a Markdown link stays
    // plain text. What WOULD turn data into Markdown or a link is building the key or the attributed text from the
    // data itself. So none of that may appear: no `LocalizedStringKey(...)`, no `Text(.init(...))`, no attributed
    // text from Markdown or HTML except the one reviewed line for the bundled attribution file, no `Link`, no
    // `openURL`. And that bundled file carries no link, so the sheet that renders it has nothing to click.
    @Test func appTextNeverTurnsDataIntoMarkdownOrLinks() throws {
        let patterns = ["LocalizedStringKey\\(", "Text\\(\\.init\\(", "AttributedString\\(markdown", "\\(markdown:", "NSAttributedString\\(html",
                        "\\bLink\\(", "\\bShareLink\\(", "\\bopenURL\\b", "\\.link\\s*="]   // not `.buttonStyle(.link)`: that is a button
        let regexes = try Self.regexes(patterns)
        for breach in ["Text(LocalizedStringKey(node.name))", "Text(.init(entry.message))", "let text = try AttributedString(markdown: reason)",
                       "Link(node.name, destination: url)", "@Environment(\\.openURL) private var openURL", "text.link = url"] {
            #expect(Self.hit(regexes, breach), "the fence does not see this breach: \(breach)")
        }
        for fine in ["Text(\"\\(c.op.verb) \\(c.op.source.lastPathComponent)\").lineLimit(1)", "Text(node.name)", "Text(verbatim: node.name)",
                     "NavigationLink(value: set.id) { Text(set.name) }", "case .symlink: return \"Link\"",
                     "Button(\"Add Folder\") { model.addFolders() }.buttonStyle(.link)"] {
            #expect(!Self.hit(regexes, fine), "the fence flags a line that is not a breach: \(fine)")
        }
        let hits = scan(Self.allSources, patterns)
        #expect(hits.isEmpty, "the app builds Markdown, attributed text or a link from something other than its own literals:\n\(listing(hits))")

        let attribution = try String(contentsOf: repoRoot.appendingPathComponent("ATTRIBUTION.md"), encoding: .utf8)
        for forbidden in ["](", "http://", "https://", "mailto:", "file:", "<a "] {
            #expect(!attribution.contains(forbidden), "ATTRIBUTION.md is rendered as Markdown inside the app and now contains \(forbidden): the sheet would show something to click")
        }
    }

    // The narrow allowance behind the exemption above. `NSWorkspace.shared.open` may appear exactly once in all of
    // Sources, inside `enum PrivacySettings`, reachable only through a private function whose every caller passes a
    // constant declared in that enum, and every such constant must be a plain literal that opens a System Settings
    // page: no interpolation, no concatenation, no file or web address, no outside data.
    @Test func privacySettingsLinksAreFixedSystemAddresses() throws {
        var sites: [(file: String, line: String)] = []
        for url in Self.allSources {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for raw in text.components(separatedBy: "\n") where codePart(raw).contains("NSWorkspace.shared.open(") {
                sites.append((url.lastPathComponent, raw.trimmingCharacters(in: .whitespaces)))
            }
        }
        guard !sites.isEmpty else { return }     // the button was removed: nothing to allow
        #expect(sites.count == 1, "NSWorkspace.shared.open appears \(sites.count) times: \(sites)")
        #expect(sites.first?.file == "ContentView.swift")
        #expect(sites.first?.line == "if let pane { NSWorkspace.shared.open(pane) }", "the open call changed: \(sites.first?.line ?? "")")

        let file = try #require(Self.allSources.first { $0.lastPathComponent == "ContentView.swift" })
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("enum PrivacySettings {") }, "enum PrivacySettings not found")
        let end = try #require(lines[start...].firstIndex { $0 == "}" }, "end of enum PrivacySettings not found")
        let block = lines[start...end].map(codePart)
        #expect(block.contains { $0.contains("NSWorkspace.shared.open(pane)") }, "the open call is not inside enum PrivacySettings")
        #expect(block.contains { $0.contains("private static func open(_ pane: URL?)") }, "open(_:) is no longer private to the enum")
        #expect(!block.contains { $0.contains("\\(") }, "string interpolation inside enum PrivacySettings")

        let declaration = try NSRegularExpression(
            pattern: "^\\s*private static let (\\w+) = URL\\(string: \"x-apple\\.systempreferences:[A-Za-z0-9._?=&-]+\"\\)\\s*$")
        var constants: Set<String> = []
        for line in block where line.contains("URL(") {
            let range = NSRange(line.startIndex..., in: line)
            if let m = declaration.firstMatch(in: line, range: range), let r = Range(m.range(at: 1), in: line) {
                constants.insert(String(line[r]))
            } else {
                Issue.record("a URL in enum PrivacySettings is not a fixed x-apple.systempreferences: literal: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(!constants.isEmpty, "no fixed System Settings address found in enum PrivacySettings")

        let caller = try NSRegularExpression(pattern: "(?<![\\w.])open\\(([^)]*)\\)")
        for line in block where !line.contains("func open(") && !line.contains("NSWorkspace.shared.open(") {
            let range = NSRange(line.startIndex..., in: line)
            for m in caller.matches(in: line, range: range) {
                let argument = Range(m.range(at: 1), in: line).map { String(line[$0]) } ?? ""
                #expect(constants.contains(argument), "open(\(argument)) is called with something other than a fixed address")
            }
        }
        // And nobody outside the enum can reach it: the function is private, so a second caller would not compile.
    }

    // Invariant 2 (SEC-032 guard): the engine has no path that deletes or truncates. W2 of the peer review: until
    // 2026-11-28 13:40 this rail skipped five files whole (the support stores and the journal) and let a comment
    // excuse its own line. The journal file is no longer only a journal: since SEC-053 and AS-038 it starts the
    // removal of copy folders in the user's folders, so a deletion written there has to be seen. Now every engine
    // file is scanned and exactly five lines are excused, each read and each deleting only a file of the app's own:
    // its own temporary on a failed write (three lines), a support-store file (`removeFile`, whose callers
    // `ownFileHelpersAndPermissionChangesStayInTheSupportStores` fences), and a rule store's own stale temporary.
    @Test func engineHasNoDeletionOrTruncation() throws {
        let patterns = ["removeItem\\(", call("unlink"), call("unlinkat"), call("rmdir"), call("removefile"), call("truncate"),
                        call("ftruncate"), "replaceItemAt", "replaceItem\\(", "RENAME_SWAP", call("exchangedata"),
                        // A copy that removes its source, and an open that empties the file it opens, are deletions by another name.
                        "COPYFILE_MOVE", "COPYFILE_UNLINK", "\\bO_TRUNC\\b"]
        let reviewed = [
            Reviewed("RootAccess.swift", "unlink(temp)", 2),                                                          // writeAtomic, writeNew: the temporary of a write that failed
            Reviewed("RootAccess.swift", "defer { close(fd); if !ok { unlink(temp) } }"),                             // writeTemp: the same
            Reviewed("RootAccess.swift", "if unlink(path) != 0, errno != ENOENT { throw Failure.system(errno) }"),    // removeFile: a support-store file
            Reviewed("RuleSetStore.swift", "unlink(path)"),                                                           // an hour-old temporary of the store's own, by exact name shape
        ]
        let compiled = try Self.regexes(patterns)
        for breach in ["try FileManager.default.removeItem(at: url)", "_ = unlink(path)", "_ = Darwin.unlink(path)", "_ = rmdir(path)",
                       "let fd = open(path, O_WRONLY | O_TRUNC)", "_ = Darwin.truncate(path, 0)", "flags |= copyfile_flags_t(COPYFILE_MOVE)"] {
            #expect(Self.hit(compiled, breach), "the fence does not see this deletion: \(breach)")
        }
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed)
        print("deleting or truncating lines in the engine that nobody reviewed: \(outside.count)")
        #expect(outside.isEmpty, "deletion surface in SquaredAwayCore:\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed deleting line moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
    }

    // Invariant 3 (SEC-001): moves must be atomic no-replace (renamex_np RENAME_EXCL). No file is exempt (W2). Two
    // lines are excused, both in the support store's own writer: the atomic replacement of a support-store file by
    // its new version, and the never-replacing creation of a new file (the constant it passes is pinned below).
    // copyItem appears nowhere (`userFilesAreChangedOnlyInTheChokePoint`), and the copy's own no-replace flags are
    // pinned there.
    @Test func engineUsesNoReplacePrimitives() throws {
        let patterns = ["moveItem\\(", call("rename"), call("renameat"), call("renamex_np") + "(?![^\\n]*RENAME_EXCL)"]
        let reviewed = [
            Reviewed("RootAccess.swift", "if rename(temp, path) != 0 {"),                         // writeAtomic: a support-store file replaced by its new version
            Reviewed("RootAccess.swift", "if renamex_np(temp, path, renameExclusive) != 0 {"),    // writeNew: never replaces; the constant is RENAME_EXCL
        ]
        let compiled = try Self.regexes(patterns)
        for breach in ["try FileManager.default.moveItem(at: a, to: b)", "guard rename(a, b) == 0 else { return }", "guard Darwin.rename(a, b) == 0 else { return }",
                       "_ = renamex_np(a, b, 0)"] {
            #expect(Self.hit(compiled, breach), "the fence does not see this replace-capable move: \(breach)")
        }
        #expect(!Self.hit(compiled, "let moved = renamex_np(path, aside, UInt32(RENAME_EXCL)) == 0"), "the fence flags a never-replacing rename")
        let (outside, miscounted) = try Self.audit(patterns, reviewed: reviewed)
        #expect(outside.isEmpty, "replace-capable move calls (use renamex_np with RENAME_EXCL):\n\(outside.joined(separator: "\n"))")
        #expect(miscounted.isEmpty, "a reviewed line moved, changed, or was copied:\n\(miscounted.joined(separator: "\n"))")
        let store = Self.coreSources.first { $0.lastPathComponent == "RootAccess.swift" }.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        #expect(store.contains("let renameExclusive: UInt32 = 0x0000_0004"), "the constant the support store's never-replacing rename passes is no longer RENAME_EXCL (4)")
    }

    // SEC-040: "inside" must be decided on bytes. String.hasPrefix / hasSuffix compare grapheme clusters, so a name
    // that starts with a combining mark fuses with the "/" before it and the prefix test is false.
    // A line that only inspects a single NAME (not a path) can opt out with `squaredaway:name-check-ok`.
    @Test func pathContainmentIsByteWise() {
        let pathFiles: Set<String> = ["Paths.swift", "ProtectedPaths.swift", "SafetyGate.swift", "FileOps.swift"]
        let hits = scan(Self.coreSources.filter { pathFiles.contains($0.lastPathComponent) },
                        ["\\.hasPrefix\\(", "\\.hasSuffix\\("])
        #expect(hits.isEmpty, "grapheme-based prefix/suffix tests on paths (use the utf8 view):\n\(listing(hits))")
    }

    // SQL (SEC-033 guard): no string-built SQL, no extension loading, no SQLITE_STATIC on temporary strings.
    @Test func sqlIsParameterized() {
        let sqlShape = "\"[^\"]*\\b(SELECT\\s|INSERT\\s|UPDATE\\s|DELETE\\s|REPLACE\\s|CREATE\\s+(TABLE|INDEX)|DROP\\s|ALTER\\s|PRAGMA\\s|ATTACH\\s)[^\"]*\\\\\\("
        let built = scan(Self.coreSources, [sqlShape])   // no comment excuses a line; the reviewed sites are listed at the top
        let unsafe = scan(Self.coreSources, ["load_extension", "SQLITE_STATIC", call("sqlite3_mprintf"), "sqlite3_exec\\([^,]+,\\s*[a-z]"])
        #expect(built.isEmpty, "string-built SQL:\n\(listing(built))")
        #expect(unsafe.isEmpty, "unsafe SQLite use:\n\(listing(unsafe))")
    }

    // Memory safety (SEC-034 guard): no try! or unchecked casts in the engine, where inputs are attacker-shaped.
    @Test func engineHasNoTrapShortcuts() {
        let hits = scan(Self.coreSources, ["try!", "unsafeBitCast", "unowned\\(unsafe\\)", "Unmanaged\\.passUnretained", "\\bas!"])
        #expect(hits.isEmpty, "trap or unchecked-memory shortcuts in SquaredAwayCore:\n\(listing(hits))")
    }

    // Build (SEC-035): release builds should not be compiled with -enable-testing.
    @Test func releaseBuildIsNotTestable() throws {
        let script = try String(contentsOf: repoRoot.appendingPathComponent("scripts/build.sh"), encoding: .utf8)
        let releaseLines = script.components(separatedBy: "\n").filter { $0.contains("swiftc") && $0.contains(" -O") }
        let testable = releaseLines.filter { $0.contains("-enable-testing") }
        #expect(testable.isEmpty, "scripts/build.sh builds -O with -enable-testing:\n\(testable.joined(separator: "\n"))")
    }

    // Distribution (SEC-036): if an entitlements file exists it must hold the minimum set and nothing else.
    @Test func entitlementsAreMinimal() throws {
        let allowed: Set<String> = ["com.apple.security.app-sandbox", "com.apple.security.files.user-selected.read-write",
                                    "com.apple.security.files.bookmarks.app-scope"]
        let e = FileManager.default.enumerator(at: repoRoot, includingPropertiesForKeys: nil)
        let files = (e?.compactMap { $0 as? URL } ?? []).filter {
            $0.pathExtension == "entitlements" && !$0.path.contains("/.build/") && !$0.path.contains("/.git/")
        }
        for url in files {
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any] ?? [:]
            let extra = Set(plist.keys).subtracting(allowed)
            #expect(extra.isEmpty, "\(url.lastPathComponent) grants more than needed: \(extra.sorted())")
            #expect(plist["com.apple.security.app-sandbox"] as? Bool == true, "\(url.lastPathComponent) is not sandboxed")
        }
        if files.isEmpty { print("note: no .entitlements file in the repo yet (SEC-036 open)") }
    }

    // Distribution: the bundle script must not register URL schemes, ATS exceptions or network entitlements.
    @Test func bundleScriptDeclaresNoRemoteSurface() throws {
        let url = repoRoot.appendingPathComponent("scripts/bundle.sh")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            print("note: scripts/bundle.sh not present yet"); return
        }
        for forbidden in ["CFBundleURLTypes", "NSAppTransportSecurity", "NSAllowsArbitraryLoads", "com.apple.security.network",
                          "com.apple.security.cs.disable-library-validation", "com.apple.security.cs.allow-dyld-environment-variables",
                          "com.apple.security.get-task-allow", "curl ", "wget "] {
            #expect(!text.contains(forbidden), "bundle.sh contains \(forbidden)")
        }
    }
}
