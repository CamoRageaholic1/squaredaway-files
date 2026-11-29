import Foundation
import SquaredAwayCore

/// Editable mirror of `Condition`. Enum cases with associated values do not bind well to
/// form controls, so the editor works on drafts and converts back on save.
struct ConditionDraft: Identifiable, Hashable {
    enum Kind: String, CaseIterable, Identifiable {
        case extensionIn, nameContains, nameGlob, nameRegex, sizeAtLeast, sizeAtMost, olderThan, newerThan, hasTag, isKind
        var id: String { rawValue }
        var label: String {
            switch self {
            case .extensionIn: return "Extension is one of"
            case .nameContains: return "Name contains"
            case .nameGlob: return "Name matches pattern"
            case .nameRegex: return "Name matches a regular expression (advanced)"
            case .sizeAtLeast: return "Size is at least"
            case .sizeAtMost: return "Size is at most"
            case .olderThan: return "Modified more than"
            case .newerThan: return "Modified within"
            case .hasTag: return "Has Finder tag"
            case .isKind: return "Kind is"
            }
        }
        var placeholder: String {
            switch self {
            case .extensionIn: return "pdf, jpg, png"
            case .nameContains: return "invoice"
            case .nameGlob: return "Screenshot *"
            case .nameRegex: return "^IMG_\\d+"
            case .hasTag: return "Red"
            default: return ""
            }
        }
    }
    enum SizeUnit: Int64, CaseIterable, Identifiable {
        case bytes = 1, kb = 1_000, mb = 1_000_000, gb = 1_000_000_000
        var id: Int64 { rawValue }
        var label: String { switch self { case .bytes: return "bytes"; case .kb: return "KB (1,000 bytes)"; case .mb: return "MB (1,000,000 bytes)"; case .gb: return "GB (1,000,000,000 bytes)" } }
    }

    var id = UUID()
    var kind: Kind
    var text = ""
    var number: Double = 0
    var unit: SizeUnit = .mb
    var fileKind: FileNode.Kind = .file
    /// The text this draft was opened with (nil for a new condition). An untouched stored condition must survive the
    /// editor EXACTLY, spaces included (AS-022): the engine matches spaces as written.
    var originalText: String?

    static let maxDays = 100_000                 // the engine's RuleValidationLimits.maximumDays
    static let maxSizeBytes = 1e15               // far beyond any file; keeps the conversion to Int64 safe

    init(kind: Kind = .extensionIn) { self.kind = kind }

    init(_ c: Condition) {
        switch c {
        case .extensionIn(let l): kind = .extensionIn; text = l.joined(separator: ", ")
        case .nameContains(let s): kind = .nameContains; text = s; originalText = s
        case .nameGlob(let s): kind = .nameGlob; text = s; originalText = s
        case .nameRegex(let s): kind = .nameRegex; text = s
        case .sizeAtLeast(let b): kind = .sizeAtLeast; (number, unit) = Self.split(b)
        case .sizeAtMost(let b): kind = .sizeAtMost; (number, unit) = Self.split(b)
        case .olderThan(let d): kind = .olderThan; number = Double(d)
        case .newerThan(let d): kind = .newerThan; number = Double(d)
        case .hasTag(let t): kind = .hasTag; text = t; originalText = t
        case .isKind(let k): kind = .isKind; fileKind = k
        }
    }

    private static func split(_ b: Int64) -> (Double, SizeUnit) {
        for u in SizeUnit.allCases.reversed() where b >= u.rawValue && b % u.rawValue == 0 { return (Double(b / u.rawValue), u) }
        return (Double(b), .bytes)
    }

    var extensions: [String] {
        text.split(whereSeparator: { $0 == "," || $0 == " " })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
            .filter { !$0.isEmpty }
    }

    var condition: Condition {
        // Trimmed only when the user changed it; an unedited stored value is kept exactly as it was.
        let t = text == originalText ? text : text.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .extensionIn: return .extensionIn(extensions)
        case .nameContains: return .nameContains(t)
        case .nameGlob: return .nameGlob(t)
        case .nameRegex: return .nameRegex(text)
        case .sizeAtLeast: return .sizeAtLeast(Self.bytes(number, unit))
        case .sizeAtMost: return .sizeAtMost(Self.bytes(number, unit))
        case .olderThan: return .olderThan(days: Self.days(number))
        case .newerThan: return .newerThan(days: Self.days(number))
        case .hasTag: return .hasTag(t)
        case .isKind: return .isKind(fileKind)
        }
    }

    /// Checked conversions: `Int64(x)` and `Int(x)` trap for values outside the range, so clamp first. Validation
    /// refuses such values before they get here; this is the second line.
    private static func bytes(_ number: Double, _ unit: SizeUnit) -> Int64 {
        guard number.isFinite else { return 0 }
        return Int64(max(0, min(number * Double(unit.rawValue), maxSizeBytes)))
    }

    private static func days(_ number: Double) -> Int {
        guard number.isFinite else { return 0 }
        return Int(max(0, min(number, Double(maxDays))))
    }

    var validationError: String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .extensionIn: return extensions.isEmpty ? "Enter at least one extension." : nil
        case .nameContains, .nameGlob: return t.isEmpty ? "Enter some text to match." : nil
        case .hasTag: return t.isEmpty ? "Enter a tag name." : nil
        case .nameRegex:
            if text.isEmpty { return "Enter a regular expression." }
            do { _ = try NSRegularExpression(pattern: text); return nil } catch { return "Invalid regular expression." }
        case .sizeAtLeast, .sizeAtMost:
            if !number.isFinite { return "Enter a number." }
            if number < 0 { return "Size cannot be negative." }
            return number * Double(unit.rawValue) > Self.maxSizeBytes ? "That size is too large." : nil
        case .olderThan, .newerThan:
            if !number.isFinite { return "Enter a number." }
            if number < 0 { return "Days cannot be negative." }
            if number > Double(Self.maxDays) { return "Use at most \(Self.maxDays.formatted()) days." }
            return number != number.rounded() ? "Use whole days." : nil
        case .isKind: return nil
        }
    }
}

struct ActionDraft: Hashable {
    enum Kind: String, CaseIterable, Identifiable {
        case move, rename, addTag, moveToTrash
        var id: String { rawValue }
        var label: String {
            switch self {
            case .move: return "Move to folder"
            case .rename: return "Rename"
            case .addTag: return "Add Finder tag"
            case .moveToTrash: return "Move to Trash"
            }
        }
    }
    static let moveTokens = ["{year}", "{month}", "{day}", "{ext}", "{parent}"]
    static let renameTokens = ["{name}", "{ext}", "{year}", "{month}", "{day}", "{seq}", "{parent}"]

    var kind: Kind
    var text: String

    init(_ a: RuleAction) {
        switch a {
        case .move(let f): kind = .move; text = f
        case .rename(let t): kind = .rename; text = t
        case .addTag(let t): kind = .addTag; text = t
        case .moveToTrash: kind = .moveToTrash; text = ""
        }
    }

    var action: RuleAction {
        let t = text.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .move: return .move(toFolder: t)
        case .rename: return .rename(template: t)
        case .addTag: return .addTag(t)
        case .moveToTrash: return .moveToTrash
        }
    }

    var tokens: [String] { kind == .move ? Self.moveTokens : kind == .rename ? Self.renameTokens : [] }

    var validationError: String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .moveToTrash: return nil
        case .addTag: return t.isEmpty ? "Enter a tag name." : nil
        case .move, .rename:
            if t.isEmpty { return kind == .move ? "Enter a destination folder." : "Enter a name template." }
            if kind == .rename, t.contains("/") { return "A name cannot contain \u{201C}/\u{201D}." }
            let unknown = Self.tokensIn(t).filter { !tokens.contains($0) }
            if let u = unknown.first { return "Unknown token \(u)." }
            return nil
        }
    }

    static func tokensIn(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "\\{[^}]*\\}") else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }
}

struct RuleDraft: Identifiable, Hashable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var matchMode: MatchMode
    var conditions: [ConditionDraft]
    var action: ActionDraft

    init(_ r: Rule) {
        id = r.id; name = r.name; isEnabled = r.isEnabled; matchMode = r.matchMode
        conditions = r.conditions.map(ConditionDraft.init)
        action = ActionDraft(r.action)
    }

    static func blank() -> RuleDraft {
        RuleDraft(Rule(name: "New Rule", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "PDFs")))
    }

    var rule: Rule {
        Rule(id: id, name: name.trimmingCharacters(in: .whitespaces), isEnabled: isEnabled, matchMode: matchMode,
             conditions: conditions.map(\.condition), action: action.action)
    }

    var validationErrors: [String] {
        var e: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { e.append("Give the rule a name.") }
        if conditions.isEmpty { e.append("Add at least one condition.") }
        e += conditions.compactMap(\.validationError)
        if let a = action.validationError { e.append(a) }
        return e
    }
    var isValid: Bool { validationErrors.isEmpty }
}

/// U5: whether the editor holds anything Cancel or Escape would lose. Compares what Save would write with the
/// original, so opening a rule set and closing it unchanged asks nothing.
enum RuleSetEdits {
    static func hasChanges(original: RuleSet, name: String, drafts: [RuleDraft]) -> Bool {
        name.trimmingCharacters(in: .whitespaces) != original.name || drafts.map(\.rule) != original.rules
    }
}

/// U9: what each name and folder token means, a one-line legend, and a worked example, all in the app's words.
/// The example is an illustration with a sample file; the engine computes the real names, shown in Preview.
enum TokenHelp {
    static func help(_ token: String) -> String {
        switch token {
        case "{name}": return "The item's name without its extension"
        case "{ext}": return "The item's extension, in lowercase (pdf, jpg)"
        case "{year}": return "The year the item was last modified (2026)"
        case "{month}": return "The month the item was last modified, two digits (01 to 12)"
        case "{day}": return "The day the item was last modified, two digits (01 to 31)"
        case "{seq}": return "A number counting 1, 2, 3 for each item this rule renames in the folder"
        case "{parent}": return "The name of the folder the item is in now"
        default: return "Insert \(token)"
        }
    }
    static let legend = "Year, month and day come from the date the item was last modified."

    /// A sample: invoice.pdf in Downloads, last modified on `date`.
    static func example(_ template: String, kind: ActionDraft.Kind, date: Date = Date()) -> String? {
        guard !template.isEmpty, kind == .move || kind == .rename else { return nil }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let values: [String: String] = [
            "{name}": "invoice", "{ext}": "pdf", "{year}": String(format: "%04d", c.year ?? 0),
            "{month}": String(format: "%02d", c.month ?? 0), "{day}": String(format: "%02d", c.day ?? 0),
            "{seq}": "1", "{parent}": "Downloads",
        ]
        var out = template
        for (k, v) in values { out = out.replacingOccurrences(of: k, with: v) }
        return kind == .rename ? "Example: invoice.pdf becomes \(out)" : "Example: invoice.pdf goes into \(out)"
    }
}

/// U3: the line under a move rule's destination, and the Choose button's check.
/// The line is not a second copy of the engine's path rule (RulePlanner): it speaks only for a plain destination
/// (no token, no "~", no ".."), where the engine's answer is simply "inside this folder" or the full path typed.
/// For anything else it shows the pattern; the preview shows the real place for every item before Apply.
/// Choose only ever produces text for the field; nothing of the panel's answer is kept, and the folder is not added.
enum Destination {
    static func tilde(_ path: String, home: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func isPlain(_ t: String) -> Bool {
        !t.contains("{") && !t.hasPrefix("~") && !t.split(separator: "/").contains("..") && !t.split(separator: "/").contains(".")
    }

    static func goesTo(_ text: String, root: URL?, home: String = NSHomeDirectory()) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        guard isPlain(t) else {
            return "Goes to a folder made from the pattern \u{201C}\(t)\u{201D} for each item. The preview shows each place."
        }
        if t.hasPrefix("/") { return "Goes to " + tilde(t, home: home) }
        guard let root else { return "Goes to a folder called \u{201C}\(t)\u{201D} inside the folder being organized." }
        return "For this folder, goes to \(tilde(root.standardizedFileURL.path + "/" + t, home: home)). Used on another folder, it goes inside that folder."
    }

    enum Choice: Equatable { case store(String), refused(String) }
    static let notPlain = "That folder's name has a character the rules read as a pattern. Rename it or type another path."
    static let notInside = "Choose a folder inside the folder being organized. To use another folder, type its full path."

    /// Path components for comparison: links resolved, Unicode composed, case folded (as this disk compares names).
    private static func parts(_ url: URL) -> [String] {
        url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
            .map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }

    /// Only a folder strictly inside the selected folder is taken, stored relative to it (never with "..").
    static func choose(_ picked: URL, selectedRoot: URL?) -> Choice {
        guard let root = selectedRoot else { return .refused(notInside) }
        let r = parts(root), p = parts(picked)
        guard p.count > r.count, Array(p.prefix(r.count)) == r else {
            return .refused(p == r ? "That is the folder being organized itself. Choose a folder inside it." : notInside)
        }
        // Keep the user's own spelling of the remaining components.
        let shown = picked.standardizedFileURL.resolvingSymlinksInPath().pathComponents.suffix(p.count - r.count)
        let stored = shown.joined(separator: "/")
        // AS-058: the stored text must be exactly what the engine will read and exactly what the editor keeps
        // (it trims the field), or the rule would point at another folder than the one picked.
        guard isPlain(stored), stored == stored.trimmingCharacters(in: .whitespaces) else { return .refused(notPlain) }
        return .store(stored)
    }
}
