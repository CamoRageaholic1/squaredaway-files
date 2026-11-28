import Foundation

/// The one bounded policy for every way a rule reaches the engine: import, save and plan (approved
/// 2026-11-27 as starting limits). Generous for real rules, small enough that a hostile rule set
/// cannot exhaust memory or time.
public enum RuleValidationLimits {
    /// Largest rule set file read for import (bytes).
    public static let maximumImportBytes = 1_048_576
    /// Deepest JSON nesting accepted before decoding.
    public static let maximumJSONDepth = 32
    /// Most rules in one rule set.
    public static let maximumRules = 1_000
    /// Most conditions in one rule.
    public static let maximumConditionsPerRule = 64
    /// Longest text, glob or regex condition (UTF-8 bytes).
    public static let maximumPatternUTF8Bytes = 4_096
    /// Longest move or rename template (UTF-8 bytes).
    public static let maximumTemplateUTF8Bytes = 4_096
    /// Most extensions in one extensionIn condition.
    public static let maximumExtensionsPerCondition = 100
    /// Largest day count for olderThan and newerThan.
    public static let maximumDays = 100_000
    /// Inline rename, drag and drop, Move to Trash: items in one manual preview.
    public static let maximumManualOperations = 10_000
    /// CPU-time budget for one regex match against one name (SR-G1; CPU, not wall clock: SEC-041).
    public static let regexMatchBudget: TimeInterval = 0.01
    /// CPU-time budget for all regex matching in one plan (SR-G1).
    public static let regexPlanBudget: TimeInterval = 2
}

/// Validation shared by the rule editor, the rule set store (save and import) and the planner. A rule
/// that fails here never runs.
public enum RuleValidator {
    static let maxRules = RuleValidationLimits.maximumRules
    static let maxConditions = RuleValidationLimits.maximumConditionsPerRule
    static let maxTextLength = RuleValidationLimits.maximumPatternUTF8Bytes
    static let maxExtensions = RuleValidationLimits.maximumExtensionsPerCondition
    static let maxDays = RuleValidationLimits.maximumDays

    /// Throws `invalidRuleSet` or `invalidRule` naming the first problem. Runs no rule and touches no file.
    public static func validate(_ ruleSet: RuleSet) throws {
        guard ruleSet.name.utf8.count <= 255 else { throw SquaredAwayError.invalidRuleSet(reason: "the name is too long") }
        guard ruleSet.rules.count <= maxRules else {
            throw SquaredAwayError.invalidRuleSet(reason: "more than \(maxRules) rules")
        }
        guard Set(ruleSet.rules.map(\.id)).count == ruleSet.rules.count else {
            throw SquaredAwayError.invalidRuleSet(reason: "two rules share one id")
        }
        for rule in ruleSet.rules { try validate(rule) }
    }

    /// Throws `invalidRule` with the rule's name and a plain reason: no conditions, a bad or catastrophic
    /// regex, an unknown template token, a name that would hide the file or look like "..", a limit exceeded.
    public static func validate(_ rule: Rule) throws {
        _ = try CompiledRule(rule)
    }

    static func fail(_ rule: Rule, _ reason: String) -> SquaredAwayError {
        .invalidRule(rule: rule.name.isEmpty ? "(unnamed)" : rule.name, reason: reason)
    }

    static func checkText(_ text: String, _ what: String, rule: Rule) throws {
        guard !text.isEmpty else { throw fail(rule, "\(what) is empty") }
        guard text.utf8.count <= maxTextLength else { throw fail(rule, "\(what) is longer than \(maxTextLength) bytes") }
    }

    /// Tags end up in an extended attribute as "Name\nColor": a control character would forge a color.
    static func checkTag(_ tag: String, rule: Rule) throws {
        guard !tag.isEmpty, tag.utf8.count <= 255 else { throw fail(rule, "a tag must be 1 to 255 bytes") }
        guard !tag.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw fail(rule, "a tag cannot contain control characters")
        }
    }
}

/// A validated rule, ready to match. Building one is the validation.
struct CompiledRule: @unchecked Sendable {   // NSRegularExpression is immutable and thread-safe
    let rule: Rule
    private let conditions: [Matcher]
    let template: Template?

    private enum Matcher {
        case extensions([String])
        case contains(String)
        case glob(Glob)
        case regex(NSRegularExpression)
        case sizeAtLeast(Int64), sizeAtMost(Int64)
        case olderThan(TimeInterval), newerThan(TimeInterval)
        case tag(String)
        case kind(FileNode.Kind)
    }

    init(_ rule: Rule) throws {
        self.rule = rule
        // A rule must say what it applies to; an empty list must never mean "everything".
        guard !rule.conditions.isEmpty else { throw RuleValidator.fail(rule, "add at least one condition") }
        guard rule.conditions.count <= RuleValidator.maxConditions else {
            throw RuleValidator.fail(rule, "more than \(RuleValidator.maxConditions) conditions")
        }
        conditions = try rule.conditions.map { try CompiledRule.compile($0, rule) }
        switch rule.action {
        case .move(let folder):
            do { template = try Template(folder, purpose: .moveFolder) }
            catch let e as Template.Invalid { throw RuleValidator.fail(rule, "move destination: \(e.reason)") }
        case .rename(let text):
            do { template = try Template(text, purpose: .rename) }
            catch let e as Template.Invalid { throw RuleValidator.fail(rule, "new name: \(e.reason)") }
        case .addTag(let tag):
            try RuleValidator.checkTag(tag, rule: rule); template = nil
        case .moveToTrash:
            template = nil
        }
    }

    private static func compile(_ condition: Condition, _ rule: Rule) throws -> Matcher {
        switch condition {
        case .extensionIn(let list):
            let exts = list.map { Glob.fold($0.hasPrefix(".") ? String($0.dropFirst()) : $0) }
            guard !exts.isEmpty, exts.count <= RuleValidator.maxExtensions,
                  exts.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 255 && !$0.utf8.contains(0x2F) }) else {
                throw RuleValidator.fail(rule, "the extension list must hold 1 to \(RuleValidator.maxExtensions) extensions")
            }
            return .extensions(exts)
        case .nameContains(let text):
            try RuleValidator.checkText(text, "the text to look for", rule: rule); return .contains(text)
        case .nameGlob(let pattern):
            try RuleValidator.checkText(pattern, "the name pattern", rule: rule); return .glob(Glob(pattern))
        case .nameRegex(let pattern):
            try RuleValidator.checkText(pattern, "the regular expression", rule: rule)
            let regex: NSRegularExpression
            do { regex = try NSRegularExpression(pattern: pattern) }
            catch { throw RuleValidator.fail(rule, "the regular expression does not compile") }
            guard RegexGuard.survivesProbes(regex, pattern: pattern) else {
                throw RuleValidator.fail(rule, "the regular expression backtracks catastrophically; simplify nested repetition such as (a+)+")
            }
            return .regex(regex)
        case .sizeAtLeast(let n):
            guard n >= 0 else { throw RuleValidator.fail(rule, "a size cannot be negative") }; return .sizeAtLeast(n)
        case .sizeAtMost(let n):
            guard n >= 0 else { throw RuleValidator.fail(rule, "a size cannot be negative") }; return .sizeAtMost(n)
        case .olderThan(let days):
            guard (0...RuleValidator.maxDays).contains(days) else { throw RuleValidator.fail(rule, "days must be 0 to \(RuleValidator.maxDays)") }
            return .olderThan(TimeInterval(days) * 86_400)
        case .newerThan(let days):
            guard (0...RuleValidator.maxDays).contains(days) else { throw RuleValidator.fail(rule, "days must be 0 to \(RuleValidator.maxDays)") }
            return .newerThan(TimeInterval(days) * 86_400)
        case .hasTag(let tag):
            try RuleValidator.checkTag(tag, rule: rule); return .tag(tag)
        case .isKind(let kind):
            return .kind(kind)
        }
    }

    /// Belt and braces: validation already refuses a rule with no conditions; if one ever got here it matches nothing.
    func matches(_ item: ItemInfo, now: Date, budget: RegexBudget = RegexBudget()) throws -> Bool {
        guard !conditions.isEmpty else { return false }
        switch rule.matchMode {
        case .all: return try conditions.allSatisfy { try test($0, item, now, budget) }
        case .any: return try conditions.contains { try test($0, item, now, budget) }
        }
    }

    private func test(_ m: Matcher, _ item: ItemInfo, _ now: Date, _ budget: RegexBudget) throws -> Bool {
        switch m {
        case .extensions(let exts):
            guard item.kind != .folder else { return false }
            let name = Glob.fold(item.name)
            return exts.contains { name.count > $0.count + 1 && name.hasSuffix("." + $0) }
        case .contains(let text):
            return item.name.range(of: text, options: [.caseInsensitive]) != nil
        case .glob(let glob):
            return glob.matches(item.name)
        case .regex(let regex):
            var used: TimeInterval = 0
            let hit = RegexGuard.firstMatch(regex, in: item.name, spent: &used)
            budget.spent += used
            guard let hit else {
                throw RuleValidator.fail(rule, "the regular expression took too long on \"\(item.name)\"; simplify it")
            }
            guard budget.spent <= RuleValidationLimits.regexPlanBudget else {
                throw RuleValidator.fail(rule, "regular expressions took over \(Int(RuleValidationLimits.regexPlanBudget)) s for this preview; simplify them")
            }
            return hit
        case .sizeAtLeast(let n): return item.size.map { $0 >= n } ?? false
        case .sizeAtMost(let n): return item.size.map { $0 <= n } ?? false
        case .olderThan(let age): return item.modified.map { now.timeIntervalSince($0) > age } ?? false
        case .newerThan(let age): return item.modified.map { now.timeIntervalSince($0) < age } ?? false
        case .tag(let tag): return item.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
        case .kind(let kind): return item.kind == kind
        }
    }
}

/// Regex time spent by one plan.
final class RegexBudget { var spent: TimeInterval = 0 }

/// ICU regexes backtrack without limit. Every match runs with a time budget (reportProgress lets the
/// match be stopped from inside), and validation probes a pattern with near-miss strings first.
enum RegexGuard {
    static let matchBudget = RuleValidationLimits.regexMatchBudget
    static let probeBudget: TimeInterval = 0.01

    /// CPU time this thread has used, in seconds. Budgets count the matcher's own work, not wall-clock
    /// time, so a busy machine never makes a harmless rule run out of time (SEC-041).
    static func threadCPUTime() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000_000
    }

    /// nil when the match used up its CPU budget. `spent` receives the CPU time the match used.
    static func firstMatch(_ regex: NSRegularExpression, in text: String, budget: TimeInterval = matchBudget,
                           spent: inout TimeInterval) -> Bool? {
        let start = threadCPUTime()
        var found = false
        var timedOut = false
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            if match != nil { found = true; stop.pointee = true; return }
            if threadCPUTime() - start > budget { timedOut = true; stop.pointee = true }
        }
        spent = threadCPUTime() - start
        return found ? true : (timedOut ? nil : false)
    }

    static func firstMatch(_ regex: NSRegularExpression, in text: String, budget: TimeInterval = matchBudget) -> Bool? {
        var ignored: TimeInterval = 0
        return firstMatch(regex, in: text, budget: budget, spent: &ignored)
    }

    /// Runs of each literal character in the pattern (plus a few common ones), ending in a character
    /// that spoils the match: the classic trigger for exponential backtracking.
    static func survivesProbes(_ regex: NSRegularExpression, pattern: String) -> Bool {
        var seeds: [Character] = []
        for c in pattern where (c.isLetter || c.isNumber) && !seeds.contains(c) {
            seeds.append(c)
            if seeds.count == 8 { break }
        }
        for c in "a0 ._-" where !seeds.contains(c) { seeds.append(c) }
        for seed in seeds {
            let probe = String(repeating: seed, count: 40) + "\u{1}"
            if firstMatch(regex, in: probe, budget: probeBudget) == nil { return false }
        }
        return true
    }
}
