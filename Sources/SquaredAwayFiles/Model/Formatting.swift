import Foundation
import SquaredAwayCore
import SwiftUI

enum Fmt {
    /// Display only: the user's home folder written as "~" inside an engine sentence, so long paths wrap less.
    /// Only whole path prefixes are replaced (the home path followed by "/"), never part of a longer name.
    static func homeAbbreviated(_ text: String) -> String {
        var homes: [String] = [NSHomeDirectory()]
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { homes.append(String(cString: dir)) }
        var out = text
        for home in Set(homes) where home.count > 1 { out = out.replacingOccurrences(of: home + "/", with: "~/") }
        return out
    }

    static func bytes(_ b: Int64?) -> String {
        guard let b else { return "--" }
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false      // "0 bytes", not "Zero KB"
        return f.string(fromByteCount: b)
    }

    static func count(_ n: Int?) -> String {
        guard let n else { return "--" }
        return n == 1 ? "1 item" : "\(n.formatted()) items"
    }

    static func date(_ d: Date?) -> String {
        guard let d else { return "--" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    static func kind(_ k: FileNode.Kind) -> String {
        switch k {
        case .file: return "File"
        case .folder: return "Folder"
        case .package: return "Package"
        case .symlink: return "Alias (not followed)"
        }
    }

    /// Path shown relative to the closest root, e.g. "Downloads/Photos/a.jpg".
    static func path(_ url: URL, roots: [URL]) -> String {
        let p = url.standardizedFileURL.path
        let best = roots.map { $0.standardizedFileURL.path }
            .filter { p == $0 || p.hasPrefix($0 + "/") }
            .max { $0.count < $1.count }
        guard let root = best else { return (p as NSString).abbreviatingWithTildeInPath }
        let rootName = (root as NSString).lastPathComponent
        return rootName + p.dropFirst(root.count)
    }
}

extension PlanItem.Op {
    var source: URL {
        switch self {
        case .move(let f, _), .rename(let f, _): return f
        case .addTag(let u, _), .trash(let u): return u
        }
    }
    var destination: URL? {
        switch self {
        case .move(_, let t), .rename(_, let t): return t
        case .addTag, .trash: return nil
        }
    }
    var verb: String {
        switch self {
        case .move: return "Move"
        case .rename: return "Rename"
        case .addTag(_, let tag): return "Tag \u{201C}\(tag)\u{201D}"
        case .trash: return "Move to Trash"
        }
    }
    var symbol: String {
        switch self {
        case .move: return "arrow.right.circle"
        case .rename: return "pencil.circle"
        case .addTag: return "tag.circle"
        case .trash: return "trash.circle"
        }
    }
}

extension PlanItem.Issue {
    var text: String {
        switch self {
        case .destinationExists(let u): return "\u{201C}\(u.lastPathComponent)\u{201D} already exists there"
        case .destinationInsideSource: return "Would move a folder into itself"
        case .outsideGrantedRoot: return "Outside the folders \(AppInfo.name) can access. Add that folder with Add Folder, then preview again."
        case .protectedPath: return "Protected system or home location. Organize a folder inside it instead."
        case .iCloudNotDownloaded: return "iCloud item not downloaded"
        case .sourceMissing: return "Item no longer exists"
        case .sourceChanged: return "Item changed since the preview; run the preview again"
        case .invalidPlan: return "This preview is no longer valid; run the preview again"
        case .cannotApply(let reason): return reason
        case .caseOnlyRename: return "Case-only rename, done in two steps because the disk may treat the two names as the same file"
        case .crossVolume: return "Another disk: the file is copied, the copy is checked, then the original goes to the Trash"
        case .noChange: return "Already in place; this will not change"
        }
    }
    /// Blocking issues are red; warnings (the item still runs) are amber; "already in place" is neither, it just
    /// will not change.
    var color: Color { isBlocking ? .red : (self == .noChange ? .secondary : .orange) }
    var symbol: String { isBlocking ? "xmark.octagon.fill" : (self == .noChange ? "equal.circle" : "exclamationmark.triangle.fill") }
}

extension OperationEntry.Outcome {
    var label: String {
        switch self {
        case .done: return "Done"
        case .skipped: return "Skipped"
        case .failed: return "Failed"
        case .undone: return "Undone"
        case .pending: return "Unfinished"
        case .needsRecovery: return "Needs recovery"
        }
    }
    var color: Color {
        switch self {
        case .done: return .green
        case .skipped: return .orange
        case .failed: return .red
        case .undone: return .secondary
        case .pending: return .orange
        case .needsRecovery: return .red
        }
    }
}

extension OperationEntry {
    var summary: String {
        let name = (fromPath as NSString).lastPathComponent
        switch kind {
        case "move": return "Moved \(name) to \(((toPath ?? "") as NSString).deletingLastPathComponent.abbreviatedPath)"
        case "rename": return "Renamed \(name) to \(((toPath ?? "") as NSString).lastPathComponent)"
        case "addTag": return "Tagged \(name) \u{201C}\(tag ?? "")\u{201D}"
        case "trash": return "Moved \(name) to the Trash"
        default: return "\(kind) \(name)"
        }
    }
    /// What undo will do for this entry.
    var undoSummary: String {
        let name = (fromPath as NSString).lastPathComponent
        let back = (fromPath as NSString).deletingLastPathComponent.abbreviatedPath
        switch kind {
        case "move": return "Put \(name) back in \(back)"
        case "rename": return "Rename \(((toPath ?? "") as NSString).lastPathComponent) back to \(name)"
        case "addTag": return "Remove tag \u{201C}\(tag ?? "")\u{201D} from \(name)"
        case "trash": return "Restore \(name) from the Trash to \(back)"
        default: return "Reverse \(kind) of \(name)"
        }
    }
}

extension String {
    var abbreviatedPath: String { (self as NSString).abbreviatingWithTildeInPath }
}
