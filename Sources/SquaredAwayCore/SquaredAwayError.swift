import Foundation

/// Errors the engine throws. Problems with a single item never throw: the planner turns them into
/// `PlanItem.Issue`s and the applier and undoer record them per entry, so one bad file never stops a run.
public enum SquaredAwayError: Error, Equatable, Sendable, LocalizedError {
    case notFound(path: String)
    case notAFolder(path: String)
    /// A rule that cannot run as written (bad regex, unknown template token, path traversal, ...).
    case invalidRule(rule: String, reason: String)
    /// A rule set file that is malformed, too large, too deep, or otherwise refused on import.
    case invalidRuleSet(reason: String)
    case unsupportedFormatVersion(Int)
    case operationLog(reason: String)
    case bookmark(reason: String)
    case runNotFound(UUID)
    /// Apply accepts only a preview this engine issued, unchanged, once.
    case invalidPlan(reason: String)
    /// Another apply or undo is running on the same support directory (any engine instance or process).
    case busy
    /// A process-wide safety setting could not be applied, so the engine refuses to change anything.
    case unsafeEnvironment(reason: String)

    /// A sentence the app can show as is. It never names the product.
    public var errorDescription: String? {
        switch self {
        case .notFound(let path): return "Nothing exists at \(path)."
        case .notAFolder(let path): return "\(path) is not a folder."
        case .invalidRule(let rule, let reason): return "Rule \"\(rule)\": \(reason)"
        case .invalidRuleSet(let reason): return "The rule set was refused: \(reason)"
        case .unsupportedFormatVersion(let v): return "This rule set uses format version \(v), which this version of the app cannot read."
        case .operationLog(let reason): return "The operation log could not be updated: \(reason)"
        case .bookmark(let reason): return "Folder access could not be saved or restored: \(reason)"
        case .runNotFound(let id): return "No run with id \(id) is in the operation log."
        case .invalidPlan(let reason): return "This preview cannot be applied: \(reason) Make a new preview."
        case .busy: return "Another apply or undo is still running. Wait for it to finish."
        case .unsafeEnvironment(let reason): return reason
        }
    }
}
