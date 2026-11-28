import Foundation

// TEMPORARY, owned by the chief. Keeps the tree compiling while `plan(manual:roots:)` (added to the contract
// 2026-11-27) is being implemented. Opus: implement it in the real planner, then delete this file in the same commit.
// It fails closed: a caller gets an error, never a plan.
public struct ManualPlanningNotImplemented: Error, Sendable { public init() {} }

public extension RulePlanning {
    func plan(manual ops: [PlanItem.Op], roots: [URL]) async throws -> Plan {
        throw ManualPlanningNotImplemented()
    }
}
