import Foundation

extension SquaredAwayEngine {
    /// The engine over the local file system. Everything it keeps (operation journal, folder bookmarks,
    /// rule sets) lives under `supportDirectory`, which the app chooses; the engine never names the
    /// product itself. Nothing is opened until first use, so an unusable directory surfaces as an error
    /// from the first call that needs it, and apply refuses before changing anything.
    ///
    /// One instance owns its previews: apply accepts only plans its own planner issued.
    public static func live(supportDirectory: URL) -> SquaredAwayEngine {
        _ = ProcessPolicy.placeholdersStayInTheCloud   // apply and undo refuse to run if this failed
        let roots = RootAccess(supportDirectory: supportDirectory)
        let log = OperationLog(supportDirectory: supportDirectory)
        let registry = PlanRegistry()
        let grants: @Sendable () async -> [URL] = { await roots.currentRoots() }
        return SquaredAwayEngine(
            scanner: FileSystemScanner(),
            planner: RulePlanner(grantedRoots: grants, registry: registry),
            applier: PlanApplier(log: log, registry: registry, grantedRoots: grants),
            undoer: OperationUndoer(log: log, grantedRoots: grants),
            roots: roots,
            ruleSets: RuleSetStore(supportDirectory: supportDirectory))
    }
}
