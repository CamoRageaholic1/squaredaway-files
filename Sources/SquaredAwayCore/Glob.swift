import Foundation

/// fnmatch-style glob (`*`, `?`, `[a-z]`, `[!x]`, `\` escape), case- and normalization-insensitive.
/// Works on Characters, so `?` is one visible character even for emoji. Matching is O(name × pattern)
/// with a single backtrack point, so no pattern can make it explode.
struct Glob: Sendable {
    private enum Token: Sendable { case char(Character), any, star, set(negated: Bool, items: [SetItem]) }
    private enum SetItem: Sendable { case char(Character), range(UInt32, UInt32) }
    private let tokens: [Token]

    init(_ pattern: String) {
        let chars = Array(Glob.fold(pattern))
        var tokens: [Token] = []
        var i = 0
        while i < chars.count {
            switch chars[i] {
            case "*":
                if case .star? = tokens.last {} else { tokens.append(.star) }
                i += 1
            case "?":
                tokens.append(.any); i += 1
            case "\\" where i + 1 < chars.count:
                tokens.append(.char(chars[i + 1])); i += 2
            case "[":
                if let (set, next) = Glob.parseSet(chars, from: i) { tokens.append(set); i = next }
                else { tokens.append(.char("[")); i += 1 }   // unterminated: a literal bracket, as fnmatch does
            default:
                tokens.append(.char(chars[i])); i += 1
            }
        }
        self.tokens = tokens
    }

    static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    func matches(_ name: String) -> Bool {
        let s = Array(Glob.fold(name))
        var p = 0, n = 0, starP = -1, starN = 0
        while n < s.count {
            if p < tokens.count {
                if case .star = tokens[p] { starP = p; starN = n; p += 1; continue }
                if Glob.matchOne(tokens[p], s[n]) { p += 1; n += 1; continue }
            }
            guard starP >= 0 else { return false }
            p = starP + 1; starN += 1; n = starN
        }
        while p < tokens.count, case .star = tokens[p] { p += 1 }
        return p == tokens.count
    }

    private static func matchOne(_ token: Token, _ c: Character) -> Bool {
        switch token {
        case .char(let x): return x == c
        case .any: return true
        case .star: return true
        case .set(let negated, let items):
            let v = c.unicodeScalars.first?.value ?? 0
            let hit = items.contains { item in
                switch item {
                case .char(let x): return x == c
                case .range(let lo, let hi): return c.unicodeScalars.count == 1 && v >= lo && v <= hi
                }
            }
            return hit != negated
        }
    }

    private static func parseSet(_ chars: [Character], from start: Int) -> (Token, Int)? {
        var i = start + 1
        var negated = false
        if i < chars.count, chars[i] == "!" || chars[i] == "^" { negated = true; i += 1 }
        var items: [SetItem] = []
        var first = true
        while i < chars.count {
            let c = chars[i]
            if c == "]" && !first { return (.set(negated: negated, items: items), i + 1) }
            first = false
            if i + 2 < chars.count, chars[i + 1] == "-", chars[i + 2] != "]",
               let lo = c.unicodeScalars.first?.value, let hi = chars[i + 2].unicodeScalars.first?.value {
                items.append(.range(min(lo, hi), max(lo, hi))); i += 3
            } else {
                items.append(.char(c)); i += 1
            }
        }
        return nil
    }
}
