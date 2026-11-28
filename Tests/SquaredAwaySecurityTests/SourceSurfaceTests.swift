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
    // to the Trash, rename or publish, create a folder) goes through ONE choke point, `UserFiles`
    // (Sources/SquaredAwayCore/UserFiles.swift, e90f3e5), which reads the added folders inside the action and re-proves
    // identity and containment as its last step before the system call. This test is the fence around it, two rails:
    //   1. The raw system calls for those actions appear only in UserFiles.swift, or on the four reviewed lines of the
    //      two primitives it calls (`FileOps.renameExclusive`, `FileOps.trash`).
    //   2. Those two primitives are CALLED only from UserFiles.swift.
    // Named exceptions, each the app's own file in its support folder and never a user's (exact lines, reviewed): the
    // journal creating its folder and setting a damaged journal aside, and RootAccess creating its folder and
    // replacing its own file. An exception or primitive line that no longer matches any line fails the test too, so
    // a moved line cannot leave a hole.
    @Test func userFilesAreChangedOnlyInTheChokePoint() throws {
        let chokePoint = "UserFiles.swift"
        let primitiveLines: [(String, String)] = [
            ("FileOps.swift", "var rc = renameatx_np(from.fd, fromName, to.fd, toName, base | UInt32(RENAME_RESOLVE_BENEATH))"),
            ("FileOps.swift", "if rc != 0, errno == EINVAL { rc = renameatx_np(from.fd, fromName, to.fd, toName, base) }"),
            ("FileOps.swift", "guard renameatx_np(AT_FDCWD, Paths.canonicalItem(from), to.fd, toName,"),
            ("FileOps.swift", "try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)"),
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
                        "\\bfsetxattr\\(", "\\bfremovexattr\\(", "\\bsetxattr\\(", "\\bremovexattr\\("].compactMap { try? NSRegularExpression(pattern: $0) }
        let primitiveCalls = ["FileOps\\.trash\\(", "FileOps\\.renameExclusive\\(", call("trash"), call("renameExclusive")]
            .compactMap { try? NSRegularExpression(pattern: $0) }
        try #require(rawCalls.count == 12 && primitiveCalls.count == 4, "a pattern in this test does not compile")
        try #require(Self.coreSources.contains { $0.lastPathComponent == chokePoint }, "\(chokePoint) is gone: the choke point moved, update this test")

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
                       "try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)"] {
            #expect(matches(rawCalls, breach) || matches(primitiveCalls, breach), "the fence does not see this breach: \(breach)")
        }
        for fine in ["try await UserFiles.trash(place, expected: id, grants: grants)", "case trash(url: URL)", "case .trash:",
                     "static func trash(_ path: String) throws -> String? {", "case rename(from: URL, to: URL)",
                     "try await UserFiles.rename(place, expected: id, from: .added, into: folder, name: name, grants: grants)",
                     "static func renameExclusive(_ from: Folder, _ fromName: String, _ to: Folder, _ toName: String) throws {"] {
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
        #expect(outside.isEmpty, "a user file can be trashed, renamed or a folder created outside the choke point:\n\(outside.joined(separator: "\n"))")
        #expect(unused.isEmpty, "these reviewed lines no longer match any line; remove or update them here:\n\(unused.joined(separator: "\n"))")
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
