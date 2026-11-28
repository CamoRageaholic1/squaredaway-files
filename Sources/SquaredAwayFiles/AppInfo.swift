import Foundation
import SquaredAwayCore

/// The one place the app's name and identity live. Rename the app here.
enum AppInfo {
    static let name = "SquaredAway Files"
    static let bundleID = "dev.camozeroday.squaredawayfiles"
    /// Folder under ~/Library/Application Support (the operation journal, rule sets, saved folders).
    static let supportFolderName = "SquaredAway Files"
    static let fallbackVersion = "0.1.0"
    static let tagline = "A local-only file organizer built around a file tree."
    static let makersMarkResource = "CamoZeroDay_Makers_Mark_Transparent"
    static let makersMarkLabel = "Engineered by CamoZeroDay. Engineered with intent."

    /// Where the engine keeps its files. The folder is created by the engine, owner-only.
    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(supportFolderName, isDirectory: true)
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersion
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev"
    }
}

/// Resolves bundled resources. Order: the app bundle (scripts/bundle.sh), then SwiftPM's
/// `Bundle.module` (only when built by SwiftPM), then, in DEBUG builds only, the repo checkout when the bare
/// `.build/local/SquaredAwayFiles` binary is run during development. A release build never goes looking in the parent
/// folders of its own executable (SEC-031).
enum AppResources {
    static func url(_ name: String, ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: name, withExtension: ext) { return url }
        #endif
        #if DEBUG
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            for sub in ["Sources/SquaredAwayFiles/Resources", "."] {
                let candidate = dir.appendingPathComponent(sub).appendingPathComponent("\(name).\(ext)").standardizedFileURL
                if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            }
            dir = dir.deletingLastPathComponent()
        }
        #endif
        return nil
    }
}

/// Chooses the engine: the real one, always, in a release build. A DEBUG build can run the in-memory mock
/// (`SQUAREDAWAY_MOCK=1`) for UI work and point the support folder somewhere disposable (`SQUAREDAWAY_SUPPORT_DIR`);
/// neither switch exists in a release build.
enum EngineFactory {
    struct Made {
        var engine: SquaredAwayEngine
        var isMock: Bool
    }

    static func make() -> Made {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["SQUAREDAWAY_MOCK"] == "1" { return mock() }
        let dir = env["SQUAREDAWAY_SUPPORT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? AppInfo.supportDirectory
        return Made(engine: .live(supportDirectory: dir), isMock: false)
        #else
        return Made(engine: .live(supportDirectory: AppInfo.supportDirectory), isMock: false)
        #endif
    }

    #if DEBUG
    private static func mock() -> Made {
        Made(engine: MockEngine().engine, isMock: true)
    }
    #endif
}
