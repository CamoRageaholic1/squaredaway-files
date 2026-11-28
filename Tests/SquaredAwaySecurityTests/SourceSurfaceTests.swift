import Foundation
import Testing

// Regression tripwires over the source tree and build scripts. They run without the engine and re-check
// every pass, so a network call, a shell-out or a delete that slips in later is caught by name and line.
//
// Patterns are regexes anchored at call sites (`(?<![\w.])unlink\(` does not match `Failure.unlink(`).
// Exemptions are explicit and reviewed by Mythos, listed below with the reason; nothing is exempt by default.
//   - Support-store files: they only ever touch paths under the support directory (their own bookmark,
//     rule set and journal files), so deleting or atomically replacing THEIR files is allowed there. Every
//     change to these files is re-reviewed (docs/SECURITY_REVIEW.md, M5).
//   - Reviewed sites: a (file, exact text) pair a human checked, e.g. a try! on a compile-time constant.
//   - A line marker `squaredaway:allow-delete`, `squaredaway:reviewed-no-replace` or `squaredaway:sql-literal-ok` exempts that
//     one line from that one check.

private let repoRoot: URL = {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}()

/// Files that manage only the app's own support directory (reviewed; see header).
private let supportStoreFiles: Set<String> = ["RootAccess.swift", "RuleSetStore.swift", "SQLiteDatabase.swift",
                                               "OperationLog.swift", "MutationLease.swift"]

/// (file name, text on the line) pairs that were reviewed and are safe.
private let reviewedSites: [(String, String)] = [
    ("IgnoreList.swift", "timeMachineSnapshot = try! NSRegularExpression("),            // constant pattern
    ("SQLiteDatabase.swift", "unsafeBitCast(-1, to: sqlite3_destructor_type.self)"),    // SQLITE_TRANSIENT idiom
    // execute(_ sql:) wrapper: every caller passes constant SQL (BEGIN/COMMIT/pragmas/schema), reviewed 2026-11-28.
    // sqlIsParameterized still flags interpolated SQL at the call sites.
    ("SQLiteDatabase.swift", "sqlite3_exec(handle, sql, nil, nil, &error)"),
    // Journal retention (9cb5950), reviewed 2026-11-28: `doomed` is a constant subquery written in the source, and
    // the cutoff and the run count are bound as arguments. No data is spliced into the SQL text.
    ("OperationLog.swift", "WHERE run_id IN (\\(doomed))\", args)"),
    ("OperationLog.swift", "WHERE id IN (\\(doomed))\", args)"),
    ("OperationLog.swift", "PRAGMA journal_size_limit=\\(walSizeLimitBytes);"),   // a compile-time constant
    // The ONE place the app asks the system to open something: the "Open Privacy Settings" button. This exact line is
    // exempt only because `privacySettingsLinksAreFixedSystemAddresses` (below) proves what `pane` can be: one of
    // the fixed x-apple.systempreferences: literals declared in the same private enum, and nothing else.
    ("ContentView.swift", "if let pane { NSWorkspace.shared.open(pane) }"),
    // The ONE place the app renders Markdown from a file: the attribution sheet, from ATTRIBUTION.md inside the app's
    // own signed bundle. Exempt only because `appTextNeverTurnsDataIntoMarkdownOrLinks` also requires that file to
    // carry no link.
    ("SettingsView.swift", "return (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))"),
]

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
/// A call site: not a member access (`x.unlink(`), not part of a longer name, not an enum case declaration and
/// not a function declaration (`func rename(` declares a function of the engine's own; it calls nothing).
private func call(_ name: String) -> String { "(?<![\\w.])(?<!case )(?<!func )" + literal(name) + "\\(" }

private func scan(_ files: [URL], _ patterns: [String], caseInsensitive: Bool = false, marker: String? = nil,
                  exemptFiles: Set<String> = []) -> [Hit] {
    let regexes = patterns.compactMap { try? NSRegularExpression(pattern: $0, options: caseInsensitive ? [.caseInsensitive] : []) }
    var hits: [Hit] = []
    for url in files where !exemptFiles.contains(url.lastPathComponent) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
        let rel = url.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            if let marker, raw.contains(marker) { continue }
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
        ]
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
                        "\\blinkat\\(", "\\bsymlinkat\\(", "\\bcreateFile\\("].compactMap { try? NSRegularExpression(pattern: $0) }
        let primitiveCalls = ["FileOps\\.trash\\(", "FileOps\\.renameExclusive\\(", call("trash"), call("renameExclusive"),
                              "FileOps\\.copyVerified\\(", "FileOps\\.copyFileVerified\\(", call("copyVerified"), call("copyFileVerified"),
                              "FileOps\\.copyFolderVerified\\(", call("copyFolderVerified")]   // the folder copy made for SEC-054
            .compactMap { try? NSRegularExpression(pattern: $0) }
        try #require(rawCalls.count == 25 && primitiveCalls.count == 10, "a pattern in this test does not compile")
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
        var unused = (primitiveLines + tagLines + ownFiles).map { "\($0.0): \($0.1)" }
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
                       "guard clonefile(a, b, 0) == 0 else { return }", "guard link(a, b) == 0 else { return }"] {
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
                    unused.removeAll { $0 == "\(known.0): \(known.1)" }
                    continue
                }
                outside.append("\(name):\(i + 1) \(raw.trimmingCharacters(in: .whitespaces))")
            }
        }
        print("choke point: \(chokePoint); calls outside it: \(outside.count)")
        #expect(outside.isEmpty, "a user file can be trashed, renamed, copied or created outside the choke point:\n\(outside.joined(separator: "\n"))")
        #expect(unused.isEmpty, "these reviewed lines no longer match any line; remove or update them here:\n\(unused.joined(separator: "\n"))")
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
        var unused = Set(reviewedOpens.map { "\($0.file): \($0.begins)" } + reviewedWrites.map { "\($0.0): \($0.1)" })
        for line in Self.coreLines(excluding: ["UserFiles.swift"]) {
            let trimmed = line.raw.trimmingCharacters(in: .whitespaces)
            var excused = true
            let flags = writeFlags(line.code)
            if !flags.isEmpty {
                if let known = reviewedOpens.first(where: { $0.file == line.file && trimmed.hasPrefix($0.begins) && flags.isSubset(of: $0.flags) }) {
                    unused.remove("\(known.file): \(known.begins)")
                } else { excused = false }
            }
            if Self.hit(rawWrites, line.code) {
                if let known = reviewedWrites.first(where: { $0.0 == line.file && line.raw.contains($0.1) }) {
                    unused.remove("\(known.0): \(known.1)")
                } else { excused = false }
            }
            if Self.hit(otherWays, line.code) { excused = false }
            if !excused { outside.append("\(line.file):\(line.number) \(trimmed)") }
        }
        print("opened or written outside the choke point and not reviewed: \(outside.count)")
        #expect(outside.isEmpty, "a file can be opened for writing, or written, on a line nobody reviewed:\n\(outside.joined(separator: "\n"))")
        #expect(unused.isEmpty, "these reviewed lines no longer match any line; remove or update them here:\n\(unused.sorted().joined(separator: "\n"))")
    }

    // The support stores keep their own files with helpers that replace or delete at whatever path they are handed
    // (`PrivateFiles.writeAtomic`, `writeNew`, `removeFile`, `ensureDirectory`; the journal's `ensurePrivateFolder`).
    // They are safe only because of who calls them: the stores, with the app's own paths (and `writeNew` with the one
    // export the user names in a save panel, never replacing). So nobody else may call them. Permissions and file
    // flags are changed only on the reviewed lines, all on the app's own files: nothing unlocks or re-modes a user's.
    @Test func ownFileHelpersAndPermissionChangesStayInTheSupportStores() throws {
        let storeHelpers = try Self.regexes(["PrivateFiles\\.(?:writeAtomic|writeNew|removeFile|ensureDirectory)\\(", call("writeAtomic"),
                                             call("writeNew"), call("writeTemp"), call("removeFile"), call("ensureDirectory")])
        let journalHelpers = try Self.regexes(["\\bensurePrivateFolder\\(", "\\bensurePrivateFile\\("])
        let permissionCalls = try Self.regexes([call("chmod"), call("fchmod"), "\\bfchmodat\\(", "\\bl?chflags\\(", "\\bfchflags\\(", call("chown"),
                                                "\\b[fl]chown\\(", "\\bsetAttributes\\(", "\\bsetResourceValues?\\(", call("utimes"),
                                                "\\b[fl]utimes\\(", "\\butimensat\\(", "\\bfutimens\\(", "\\bf?setattrlist\\("])
        let reviewedPermissions: [(String, String)] = [
            ("OperationLog.swift", "if mkdir(path, 0o700) == 0 { chmod(path, 0o700); return }"),                              // the journal's folder
            ("OperationLog.swift", "fchmod(fd, 0o600)"),                                                                     // the journal file
            ("RootAccess.swift", "if st.st_mode & 0o077 != 0, chmod(path, 0o700) != 0 { throw Failure.system(errno) }"),     // the support folder
            ("RootAccess.swift", "guard fchmod(fd, mode) == 0, fullSync(fd) else { throw Failure.system(errno) }"),          // the store's own temporary
        ]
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

        var outside: [String] = []
        var unused = Set(reviewedPermissions.map { "\($0.0): \($0.1)" })
        for line in Self.coreLines() {
            let shown = "\(line.file):\(line.number) \(line.raw.trimmingCharacters(in: .whitespaces))"
            if Self.hit(storeHelpers, line.code), !["RootAccess.swift", "RuleSetStore.swift"].contains(line.file) { outside.append(shown) }
            if Self.hit(journalHelpers, line.code), !["OperationLog.swift", "MutationLease.swift"].contains(line.file) { outside.append(shown) }
            if Self.hit(permissionCalls, line.code) {
                if let known = reviewedPermissions.first(where: { $0.0 == line.file && line.raw.contains($0.1) }) {
                    unused.remove("\(known.0): \(known.1)")
                } else { outside.append(shown) }
            }
        }
        print("own-file helpers called, or permissions changed, outside the support stores: \(outside.count)")
        #expect(outside.isEmpty, "an own-file helper is called, or a permission changed, where nobody reviewed it:\n\(outside.joined(separator: "\n"))")
        #expect(unused.isEmpty, "these reviewed lines no longer match any line; remove or update them here:\n\(unused.sorted().joined(separator: "\n"))")
    }

    // A test seam inside the choke point (`UserFiles.betweenCaseSteps`, a hook called between the two renames of a
    // case-only rename so a test can force the stranded case) is a mutable hook in the most sensitive code there is,
    // and it is compiled into the release build too. The fence: in everything that ships it is declared once and
    // called once, and nothing ever assigns it, so in the app it is always nil. If the seam is removed, nothing to check.
    @Test func theTestSeamInTheChokePointIsNeverSetByShippedCode() throws {
        var uses: [String] = []
        for url in Self.allSources {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            for (i, raw) in text.components(separatedBy: "\n").enumerated() where codePart(raw).contains("betweenCaseSteps") {
                uses.append("\(url.lastPathComponent):\(i + 1) \(raw.trimmingCharacters(in: .whitespaces))")
            }
        }
        guard !uses.isEmpty else { return }
        let allowed = ["nonisolated(unsafe) static var betweenCaseSteps: (() -> Void)?", "betweenCaseSteps?()"]
        let unexpected = uses.filter { use in !(use.hasPrefix("UserFiles.swift:") && allowed.contains { use.hasSuffix($0) }) }
        print("test seam betweenCaseSteps: \(uses.count) lines in shipped code, \(unexpected.count) unexpected")
        #expect(uses.count == 2, "the seam should be declared once and called once in shipped code:\n\(uses.joined(separator: "\n"))")
        #expect(unexpected.isEmpty, "shipped code sets or uses the choke point's test seam:\n\(unexpected.joined(separator: "\n"))")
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

    // Invariant 2 (SEC-032 guard): code that touches user files has no path that deletes or truncates.
    @Test func engineHasNoDeletionOrTruncation() {
        let hits = scan(Self.coreSources, [
            "removeItem\\(", call("unlink"), call("unlinkat"), call("rmdir"), call("removefile"), call("truncate"),
            call("ftruncate"), "replaceItemAt", "replaceItem\\(", "RENAME_SWAP", call("exchangedata"),
            // A copy that removes its source, and an open that empties the file it opens, are deletions by another name.
            "COPYFILE_MOVE", "COPYFILE_UNLINK", "\\bO_TRUNC\\b",
        ], marker: "squaredaway:allow-delete", exemptFiles: supportStoreFiles)
        #expect(hits.isEmpty, "deletion surface in SquaredAwayCore:\n\(listing(hits))")
    }

    // Invariant 3 (SEC-001): user-file moves must be atomic no-replace (renamex_np RENAME_EXCL).
    // copyItem is not flagged: on this Mac it never replaced a racing file (PlatformHazardTests), but SR-C5
    // still requires copying to a partial name with COPYFILE_EXCL; that is checked by review.
    @Test func engineUsesNoReplacePrimitives() {
        let hits = scan(Self.coreSources, ["moveItem\\(", call("rename"), call("renameat"), call("renamex_np") + "(?![^\\n]*RENAME_EXCL)"],
                        marker: "squaredaway:reviewed-no-replace", exemptFiles: supportStoreFiles)
        #expect(hits.isEmpty, "replace-capable move calls (use renamex_np with RENAME_EXCL):\n\(listing(hits))")
    }

    // SEC-040: "inside" must be decided on bytes. String.hasPrefix / hasSuffix compare grapheme clusters, so a name
    // that starts with a combining mark fuses with the "/" before it and the prefix test is false.
    // A line that only inspects a single NAME (not a path) can opt out with `squaredaway:name-check-ok`.
    @Test func pathContainmentIsByteWise() {
        let pathFiles: Set<String> = ["Paths.swift", "ProtectedPaths.swift", "SafetyGate.swift", "FileOps.swift"]
        let hits = scan(Self.coreSources.filter { pathFiles.contains($0.lastPathComponent) },
                        ["\\.hasPrefix\\(", "\\.hasSuffix\\("], marker: "squaredaway:name-check-ok")
        #expect(hits.isEmpty, "grapheme-based prefix/suffix tests on paths (use the utf8 view):\n\(listing(hits))")
    }

    // SQL (SEC-033 guard): no string-built SQL, no extension loading, no SQLITE_STATIC on temporary strings.
    @Test func sqlIsParameterized() {
        let sqlShape = "\"[^\"]*\\b(SELECT\\s|INSERT\\s|UPDATE\\s|DELETE\\s|REPLACE\\s|CREATE\\s+(TABLE|INDEX)|DROP\\s|ALTER\\s|PRAGMA\\s|ATTACH\\s)[^\"]*\\\\\\("
        let built = scan(Self.coreSources, [sqlShape], marker: "squaredaway:sql-literal-ok")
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
