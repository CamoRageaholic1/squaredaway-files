import Foundation
import Testing

// Regression tripwires over the source tree and build scripts. They run without the engine and re-check
// every pass, so a network call, a shell-out or a delete that slips in later is caught by name and line.
// A line can opt out of one specific check with a marker comment that names it, for a human-reviewed case:
//   arbor:allow-delete           (deletion API inside the app's own support directory, e.g. a rule set file)
//   arbor:reviewed-no-replace    (move/copy whose destination provably cannot be raced)
//   arbor:sql-literal-ok         (interpolated SQL whose value is a compile-time constant, e.g. PRAGMA user_version)

private let repoRoot: URL = {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}()

private struct Hit: CustomStringConvertible {
    let file: String, line: Int, text: String, token: String
    var description: String { "\(file):\(line) [\(token)] \(text.trimmingCharacters(in: .whitespaces))" }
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

private func scan(_ files: [URL], tokens: [String], allowMarker: String? = nil,
                  regex: NSRegularExpression? = nil) -> [Hit] {
    var hits: [Hit] = []
    for url in files {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
        let rel = url.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            if let allowMarker, raw.contains(allowMarker) { continue }
            let code = codePart(raw)
            for t in tokens where code.contains(t) { hits.append(Hit(file: rel, line: i + 1, text: raw, token: t)) }
            if let regex, regex.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) != nil {
                hits.append(Hit(file: rel, line: i + 1, text: raw, token: regex.pattern))
            }
        }
    }
    return hits
}

@Suite("Source and build surface")
struct SourceSurfaceTests {
    static let allSources = { swiftFiles("Sources") }()
    static let coreSources = { swiftFiles("Sources/ArborCore") }()

    @Test func sourcesExist() { #expect(!Self.allSources.isEmpty, "no sources found under \(repoRoot.path)") }

    // Invariant 9 (SEC-030 guard): no network code at all, in the engine or the app.
    @Test func noNetworkAPIs() {
        let hits = scan(Self.allSources, tokens: [
            "URLSession", "NSURLConnection", "URLRequest", "NWConnection", "NWListener", "NWPathMonitor", "NWBrowser",
            "import Network", "CFNetwork", "CFStream", "CFSocket", "SCNetworkReachability", "import WebKit", "WKWebView",
            "socket(", "getaddrinfo", "gethostbyname", "\"http://", "\"https://", "Sparkle", "MetricKit", "MXMetricManager",
        ])
        #expect(hits.isEmpty, "network surface:\n\(hits.map(\.description).joined(separator: "\n"))")
    }

    // App surface (SEC-031 guard): no shell-outs, no script bridges, no dynamic loading, no opening hostile files.
    @Test func noProcessScriptOrDynamicLoading() {
        let hits = scan(Self.allSources, tokens: [
            "Process(", "NSTask", "posix_spawn", "execv", "execl", "system(", "popen(", "NSAppleScript", "OSAScript",
            "NSUserAppleScriptTask", "dlopen", "dlsym", "NSWorkspace.shared.open(", "openApplication", "LSOpen",
            "NSWorkspace.shared.openFile", "CFBundleURLTypes", "NSAppleEventManager",
        ])
        #expect(hits.isEmpty, "process / script / open surface:\n\(hits.map(\.description).joined(separator: "\n"))")
    }

    // Invariant 2 (SEC-032 guard): the engine has no code path that deletes or truncates.
    @Test func engineHasNoDeletionOrTruncation() {
        let hits = scan(Self.coreSources, tokens: [
            "removeItem", "unlink(", "unlinkat(", "rmdir(", "removefile(", "truncate(", "replaceItemAt", "replaceItem(",
            "RENAME_SWAP", "exchangedata(",
        ], allowMarker: "arbor:allow-delete")
        #expect(hits.isEmpty, "deletion surface in ArborCore:\n\(hits.map(\.description).joined(separator: "\n"))")
    }

    // Invariant 3 (SEC-001): move and copy primitives that check-then-act can replace a racing file.
    @Test func engineUsesNoReplacePrimitives() {
        let hits = scan(Self.coreSources, tokens: ["moveItem(", "copyItem(", " rename(", "(rename(", "renameat("],
                        allowMarker: "arbor:reviewed-no-replace")
        let listing = hits.map(\.description).joined(separator: "\n")
        #expect(hits.isEmpty, "replace-capable move/copy calls (use renamex_np RENAME_EXCL / copyfile COPYFILE_EXCL):\n\(listing)")
    }

    // SQL (SEC-033 guard): no string-built SQL, no extension loading, no SQLITE_STATIC on temporary strings.
    @Test func sqlIsParameterized() throws {
        let interpolated = try NSRegularExpression(
            pattern: "\"[^\"]*\\b(SELECT|INSERT|UPDATE|DELETE|REPLACE|CREATE|DROP|ALTER|PRAGMA|ATTACH)\\b[^\"]*\\\\\\(",
            options: [.caseInsensitive])
        let built = scan(Self.coreSources, tokens: [], allowMarker: "arbor:sql-literal-ok", regex: interpolated)
        let unsafe = scan(Self.coreSources, tokens: ["load_extension", "enable_load_extension", "SQLITE_STATIC",
                                                     "sqlite3_mprintf", "sqlite3_exec(db, sql"])
        #expect(built.isEmpty, "string-built SQL:\n\(built.map(\.description).joined(separator: "\n"))")
        #expect(unsafe.isEmpty, "unsafe SQLite use:\n\(unsafe.map(\.description).joined(separator: "\n"))")
    }

    // Memory safety (SEC-034 guard): no try! or unsafeBitCast in the engine, where inputs are attacker-shaped.
    @Test func engineHasNoTrapShortcuts() {
        let hits = scan(Self.coreSources, tokens: ["try!", "unsafeBitCast", "unowned(unsafe)", "Unmanaged.passUnretained"])
        #expect(hits.isEmpty, "trap or unchecked-memory shortcuts in ArborCore:\n\(hits.map(\.description).joined(separator: "\n"))")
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
