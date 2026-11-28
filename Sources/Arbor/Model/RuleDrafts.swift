import Foundation
import ArborCore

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
            case .nameRegex: return "Name matches regex"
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
        var label: String { switch self { case .bytes: return "bytes"; case .kb: return "KB (1,000 bytes)"; case .mb: return "MB (1,000,000 bytes)"; case .gb: return "GB (10\u{2079} bytes)" } }
    }

    var id = UUID()
    var kind: Kind
    var text = ""
    var number: Double = 0
    var unit: SizeUnit = .mb
    var fileKind: FileNode.Kind = .file

    init(kind: Kind = .extensionIn) { self.kind = kind }

    init(_ c: Condition) {
        switch c {
        case .extensionIn(let l): kind = .extensionIn; text = l.joined(separator: ", ")
        case .nameContains(let s): kind = .nameContains; text = s
        case .nameGlob(let s): kind = .nameGlob; text = s
        case .nameRegex(let s): kind = .nameRegex; text = s
        case .sizeAtLeast(let b): kind = .sizeAtLeast; (number, unit) = Self.split(b)
        case .sizeAtMost(let b): kind = .sizeAtMost; (number, unit) = Self.split(b)
        case .olderThan(let d): kind = .olderThan; number = Double(d)
        case .newerThan(let d): kind = .newerThan; number = Double(d)
        case .hasTag(let t): kind = .hasTag; text = t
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
        let t = text.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .extensionIn: return .extensionIn(extensions)
        case .nameContains: return .nameContains(t)
        case .nameGlob: return .nameGlob(t)
        case .nameRegex: return .nameRegex(text)
        case .sizeAtLeast: return .sizeAtLeast(Int64(number * Double(unit.rawValue)))
        case .sizeAtMost: return .sizeAtMost(Int64(number * Double(unit.rawValue)))
        case .olderThan: return .olderThan(days: Int(number))
        case .newerThan: return .newerThan(days: Int(number))
        case .hasTag: return .hasTag(t)
        case .isKind: return .isKind(fileKind)
        }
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
        case .sizeAtLeast, .sizeAtMost: return number < 0 ? "Size cannot be negative." : nil
        case .olderThan, .newerThan:
            if number < 0 { return "Days cannot be negative." }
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
        RuleDraft(Rule(name: "New Rule", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "Documents")))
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
