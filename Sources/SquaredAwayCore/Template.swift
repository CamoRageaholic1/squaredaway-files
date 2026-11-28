import Foundation

/// A move-destination or rename template. Tokens are `{name}` (name without extension), `{ext}` (always
/// lowercase),
/// `{year}` `{month}` `{day}` (the item's modification date, local calendar), `{seq}` (1, 2, 3, ... per
/// rule and root, in Finder order) and `{parent}` (the folder the item is in now). A rename template is
/// the whole new name, taken literally: "{name}.{ext}" keeps the extension, "{name}" drops it.
struct Template: Sendable {
    enum Purpose: Sendable { case moveFolder, rename }
    enum Token: String, CaseIterable, Sendable { case name, ext, year, month, day, seq, parent }
    enum Piece: Sendable, Equatable { case text(String), token(Token) }

    static let moveTokens: Set<Token> = [.year, .month, .day, .ext, .parent]
    static let maxLength = RuleValidationLimits.maximumTemplateUTF8Bytes

    let pieces: [Piece]
    let purpose: Purpose

    struct Invalid: Error { let reason: String }

    init(_ text: String, purpose: Purpose) throws {
        self.purpose = purpose
        guard !text.isEmpty else { throw Invalid(reason: "the template is empty") }
        guard !text.contains("\u{0}") else { throw Invalid(reason: "the template contains a NUL character") }
        guard text.utf8.count <= Template.maxLength else { throw Invalid(reason: "the template is longer than \(Template.maxLength) bytes") }
        pieces = try Template.parse(text, purpose: purpose)

        // Every "/" test is on bytes: a combining mark after a slash hides it from Character-based checks.
        for part in text.utf8.split(separator: 0x2F, omittingEmptySubsequences: true).map({ String(decoding: $0, as: UTF8.self) }) {
            let exact = part == "." || part == ".."
            if NameRules.looksLikeDots(part), !(exact && purpose == .moveFolder) {
                throw Invalid(reason: "\"\(part)\" looks like \".\" or \"..\"; use a real folder name")
            }
        }
        if purpose == .rename {
            guard !text.utf8.contains(0x2F) else { throw Invalid(reason: "a new name cannot contain \"/\"; use a move rule to change folders") }
            if case .text(let first)? = pieces.first, Paths.hasBytePrefix(first, ".") {
                throw Invalid(reason: "a new name starting with \".\" would hide the file")
            }
            if pieces.allSatisfy({ if case .text = $0 { return true } else { return false } }), text.utf8.count > 255 {
                throw Invalid(reason: "the new name is longer than 255 bytes")
            }
        }
    }

    private static func parse(_ text: String, purpose: Purpose) throws -> [Piece] {
        var pieces: [Piece] = []
        var literal = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            literal += rest[..<open]
            let afterOpen = rest.index(after: open)
            guard let close = rest[afterOpen...].firstIndex(of: "}") else { break }
            let inner = rest[afterOpen..<close]
            if inner.contains("{") {           // "{ {name}": the first brace is plain text
                literal += "{"
                rest = rest[afterOpen...]
                continue
            }
            if !inner.isEmpty, inner.allSatisfy({ $0.isASCII && $0.isLowercase }) {
                guard let token = Token(rawValue: String(inner)) else {
                    throw Invalid(reason: "unknown token {\(inner)}")
                }
                if purpose == .moveFolder, !moveTokens.contains(token) {
                    throw Invalid(reason: "{\(inner)} is not available in a move destination")
                }
                if !literal.isEmpty { pieces.append(.text(literal)); literal = "" }
                pieces.append(.token(token))
            } else {
                literal += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        literal += rest
        if !literal.isEmpty { pieces.append(.text(literal)) }
        return pieces
    }

    struct Values {
        var stem: String
        var ext: String
        var date: Date
        var seq: Int
        var parent: String

        init(item: ItemInfo, seq: Int) {
            let split = item.stemAndExtension
            // Always lowercase, so "PDF" and "pdf" files never land in two folders (Docs/PDF and Docs/pdf).
            stem = split.stem; ext = split.ext.lowercased()
            date = item.modified ?? item.created ?? Date()
            self.seq = seq
            parent = Paths.lastComponent(Paths.parent(item.path))
        }

        func value(_ token: Token) -> String {
            let c = Template.calendar.dateComponents([.year, .month, .day], from: date)
            switch token {
            case .name: return stem
            case .ext: return ext
            case .year: return String(format: "%04d", c.year ?? 0)
            case .month: return String(format: "%02d", c.month ?? 0)
            case .day: return String(format: "%02d", c.day ?? 0)
            case .seq: return String(seq)
            case .parent: return parent
            }
        }
    }

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    func expand(_ values: Values) -> String {
        var out = ""
        for (i, piece) in pieces.enumerated() {
            switch piece {
            case .text(var t):
                // "{name}.{ext}" for a file without an extension should not leave a trailing dot.
                if t.hasSuffix("."), values.ext.isEmpty, i + 1 < pieces.count, pieces[i + 1] == .token(.ext) {
                    t.removeLast()
                }
                out += t
            case .token(let token):
                out += values.value(token)
            }
        }
        return out
    }
}

/// Checks on what a template produced for one particular item.
enum NameRules {
    /// A usable single file name, or nil. A new leading dot is refused: it would hide the file.
    static func validNewName(_ name: String, original: String) -> String? {
        guard !name.isEmpty, !looksLikeDots(name), !name.utf8.contains(0x2F), !name.utf8.contains(0),
              name.utf8.count <= 255 else { return nil }
        if Paths.hasBytePrefix(name, "."), !Paths.hasBytePrefix(original, ".") { return nil }
        return name
    }

    /// The last component of a requested destination is a name that can exist (manual plans).
    static func isUsableName(_ name: String, original: String) -> Bool {
        validNewName(name, original: original) != nil || Paths.sameBytes(name, original)
    }

    /// Every component of a destination folder fits the 255-byte limit.
    static func validFolder(_ path: String) -> Bool {
        !path.utf8.contains(0) && Paths.components(path).allSatisfy { $0.utf8.count <= 255 && !looksLikeDots($0) }
    }

    /// True for "." and "..", and for any name that folds or renders like them: compatibility forms
    /// ("‥" two-dot leader, "．" full-width stop) and dots dressed with combining marks, joiners or
    /// variation selectors. The kernel only obeys the exact bytes, but a user reading the preview would
    /// not see the difference, so such names are refused everywhere a name is made.
    static func looksLikeDots(_ name: String) -> Bool {
        let folded = name.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .enclosingMark, .spacingMark, .format: return false
            default: return !scalar.properties.isWhitespace
            }
        }
        let visible = String(String.UnicodeScalarView(folded))
        return visible.utf8.elementsEqual(".".utf8) || visible.utf8.elementsEqual("..".utf8)
    }
}
