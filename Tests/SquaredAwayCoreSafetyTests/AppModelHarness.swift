#if SQUAREDAWAY_APP_SAFETY
import AppKit
import SquaredAwayCore
import Foundation
import Testing

// Compiles the REAL AppModel.swift against a controllable engine and inert view collaborators.
// It deliberately does not test AppKit rendering, responder routing, or the live filesystem engine.
enum AppInfo { static let name = "SquaredAway model safety probe" }
enum TreeSort: String { case name, size, date }
@MainActor final class TreeController {
    var autoSummarize = false
    var onSelect: ((FileNode?) -> Void)?
    var onRename: ((FileNode, String) -> Void)?
    var onDropMove: ((FileNode, URL) -> Void)?
    var onTrash: ((FileNode) -> Void)?
    var onError: ((String) -> Void)?
    var onSortChange: ((TreeSort, Bool) -> Void)?
    var onLoadingChange: ((Bool) -> Void)?
    var onRootEmptyChange: ((Bool) -> Void)?
    init(scanner: any TreeScanning) {}
    func setSort(_ sort: TreeSort, ascending: Bool) {}
    func setRoot(_ root: URL?) {}
    func setHighlights(_ plan: Plan?) {}
    func refresh() {}
}
// The real Sources/SquaredAwayFiles/Model/RuleDrafts.swift is compiled in (run_app_model.sh), so the rule
// editor's draft-to-rule conversion is tested as shipped.
@MainActor enum EngineFactory {
    static var service = ModelProbeEngine()
    struct Made {
        let engine: SquaredAwayEngine
        let exists: @Sendable (URL) async -> Bool
        let isMock = true
    }
    static func make() -> Made {
        Made(engine: SquaredAwayEngine(scanner: service, planner: service, applier: service,
            undoer: service, roots: service, ruleSets: service), exists: { _ in true })
    }
}

actor ModelProbeEngine: TreeScanning, RulePlanning, PlanApplying, OperationUndoing, RootAccessing, RuleSetStoring {
    var planWaiters: [CheckedContinuation<Plan, Error>] = []
    var lookupWaiters: [CheckedContinuation<OperationRun?, Error>] = []
    var undoWaiters: [CheckedContinuation<UndoReport, Error>] = []
    var applyWaiters: [CheckedContinuation<OperationRun, Error>] = []
    var applyCalls = 0
    var undoCalls = 0
    var stopped = false
    static let root = URL(fileURLWithPath: "/SquaredAwayModelProbe") // never accessed on disk
    static func plan() -> Plan {
        Plan(roots: [root], items: [PlanItem(ruleID: UUID(), ruleName: "probe",
            op: .rename(from: root.appendingPathComponent("a"), to: root.appendingPathComponent("b")))])
    }
    static func run(_ name: String = "probe") -> OperationRun {
        OperationRun(ruleSetName: name, entries: [OperationEntry(kind: "rename", fromPath: root.path + "/a",
            toPath: root.path + "/b", outcome: .done)])
    }
    func children(of: URL) async throws -> [FileNode] { [] }
    nonisolated func summarize(_ folder: URL) -> AsyncThrowingStream<FolderSummary, Error> { AsyncThrowingStream { $0.finish() } }
    func plan(ruleSet: RuleSet, roots: [URL]) async throws -> Plan { try await withCheckedThrowingContinuation { planWaiters.append($0) } }
    func plan(manual: [PlanItem.Op], roots: [URL]) async throws -> Plan { try await withCheckedThrowingContinuation { planWaiters.append($0) } }
    func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun {
        applyCalls += 1
        return try await withCheckedThrowingContinuation { applyWaiters.append($0) }
    }
    /// How often the app asked the journal about past runs (lastRun or recentRuns).
    var journalReads = 0
    func lastRun() async throws -> OperationRun? {
        journalReads += 1
        return try await withCheckedThrowingContinuation { lookupWaiters.append($0) }
    }
    /// What the journal holds, newest first, for launch-time checks.
    var recent: [OperationRun] = []
    func setRecent(_ runs: [OperationRun]) { recent = runs }
    func recentRuns(limit: Int) async throws -> [OperationRun] { journalReads += 1; return Array(recent.prefix(limit)) }
    /// What "Check Again" settles: after it the journal holds `settled` for that run.
    var settledByCheckAgain: OperationRun?
    func setSettledByCheckAgain(_ run: OperationRun) { settledByCheckAgain = run }
    func checkAgain(_ run: OperationRun) async throws -> RecoveryReport {
        if let settled = settledByCheckAgain { recent = [settled] }
        return RecoveryReport(runID: run.id, items: [])
    }
    /// What undo would act on, as the engine reports it. A test can block entries by id to play a granted-folder loss.
    var blockedForPreview: [UUID: String] = [:]
    func setBlocked(_ b: [UUID: String]) { blockedForPreview = b }
    var previewRunOverride: UUID?
    func setPreviewRunOverride(_ id: UUID?) { previewRunOverride = id }
    func undoPreview(for run: OperationRun) async throws -> UndoPreview {
        UndoPreview(runID: previewRunOverride ?? run.id, entries: run.entries.filter { $0.outcome == .done }.reversed(), blocked: blockedForPreview)
    }
    func undo(_ run: OperationRun) async throws -> UndoReport {
        undoCalls += 1
        return try await withCheckedThrowingContinuation { undoWaiters.append($0) }
    }
    func releaseLookup(_ run: OperationRun) { if !lookupWaiters.isEmpty { lookupWaiters.removeFirst().resume(returning: run) } }
    func releasePlan(_ plan: Plan = ModelProbeEngine.plan()) { if !planWaiters.isEmpty { planWaiters.removeFirst().resume(returning: plan) } }
    func drain() {
        planWaiters.forEach { $0.resume(returning: Self.plan()) }; planWaiters = []
        lookupWaiters.forEach { $0.resume(returning: nil) }; lookupWaiters = []
        undoWaiters.forEach { $0.resume(returning: UndoReport(restored: 1, skipped: [])) }; undoWaiters = []
        applyWaiters.forEach { $0.resume(returning: Self.run()) }; applyWaiters = []
    }
    func addRoot(_ url: URL) async throws {}
    func removeRoot(_ url: URL) async throws {}
    func restoreRoots() async throws -> [URL] { [] }
    func stopAccessingAll() async { stopped = true }
    func loadAll() async throws -> [RuleSet] { [] }
    func save(_ ruleSet: RuleSet) async throws {}
    func delete(_ ruleSet: RuleSet) async throws {}
    func export(_ ruleSet: RuleSet, to: URL) async throws {}
    func importRuleSet(from: URL) async throws -> RuleSet { RuleSet(name: "probe", rules: []) }
}

@MainActor @Suite(.serialized) struct AppModelSafetyTests {
    private func fixture() -> (AppModel, ModelProbeEngine) {
        let service = ModelProbeEngine()
        EngineFactory.service = service
        let model = AppModel()
        model.roots = [ModelProbeEngine.root]
        model.selectedRoot = ModelProbeEngine.root
        return (model, service)
    }
    private func waitFor(_ predicate: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(2)
        while !(await predicate()) && Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        try #require(await predicate(), "model probe timed out waiting for a controlled suspension")
    }
    private func preview(_ model: AppModel) {
        model.planSession = PlanSession(title: "Probe", scope: "fixture", plan: ModelProbeEngine.plan())
    }

    /// P11: with no rule set the toolbar menu says so in words (never an empty pill), explains what a rule set is,
    /// and Preview says why it is unavailable.
    @Test func noRuleSetSaysSo() async throws {
        let (model, service) = fixture()
        model.ruleSets = []; model.activeRuleSetID = nil
        #expect(model.ruleSetMenuTitle == "No rule set loaded")
        #expect(model.ruleSetMenuHelp.contains("tells SquaredAway Files how to tidy a folder"))
        #expect(model.previewDisabledReason == "Make a rule set first, or import one")
        model.selectedRoot = nil
        #expect(model.previewDisabledReason == "Add a folder first")
        model.selectedRoot = ModelProbeEngine.root
        let set = RuleSet(name: "Downloads", rules: [])
        model.ruleSets = [set]; model.activeRuleSetID = set.id
        #expect(model.ruleSetMenuTitle == "Downloads")
        #expect(model.ruleSetMenuHelp == "Rule set to preview")
        #expect(model.previewDisabledReason == nil)
        await service.drain()
    }

    /// U2: after the first save the window says what to do next; previewing clears it.
    @Test func savingRulesSaysWhatComesNext() async throws {
        let (model, service) = fixture()
        let set = RuleSet(name: "Downloads", rules: [])
        model.saveRuleSet(set)
        try await waitFor { model.savedRuleSetPrompt != nil }
        #expect(model.savedRuleSetPrompt == "Rules saved. Preview what they would do to this folder.")
        #expect(model.activeRuleSetID == set.id)
        model.previewActiveRuleSet()
        #expect(model.savedRuleSetPrompt == nil)
        await service.drain()
    }

    /// U4: an empty preview of rules says why and leads to the rule editor, not a dead end.
    @Test func nothingToChangeLeadsToTheRules() async throws {
        let (model, service) = fixture()
        let set = RuleSet(name: "Downloads", rules: [])
        model.ruleSets = [set]; model.activeRuleSetID = set.id
        model.planSession = PlanSession(title: "Downloads", scope: "Downloads", plan: Plan(roots: [ModelProbeEngine.root], items: []),
                                        ruleOrder: [], source: .rules(set, root: ModelProbeEngine.root))
        #expect(model.planSession?.isFromRules == true)
        let text = AppModel.nothingToChangeMessage(scope: "Downloads", fromRules: true)
        #expect(text.contains("not inside its subfolders"))
        #expect(text.contains("Add Folder"))
        model.editRulesFromPreview()
        #expect(model.planSession == nil)
        #expect(model.editingRuleSet?.id == set.id)
        await service.drain()
    }

    /// U5: Cancel asks only when something would be lost; an unchanged rule set closes at once.
    @Test func cancelAsksOnlyWhenRulesChanged() throws {
        let set = RuleSet(name: "Downloads", rules: [RuleDraft.blank().rule])
        var drafts = set.rules.map(RuleDraft.init)
        #expect(!RuleSetEdits.hasChanges(original: set, name: "Downloads", drafts: drafts))
        #expect(RuleSetEdits.hasChanges(original: set, name: "Downloads 2", drafts: drafts))
        drafts.append(RuleDraft.blank())
        #expect(RuleSetEdits.hasChanges(original: set, name: "Downloads", drafts: drafts))
    }

    /// U6: the two words a newcomer meets first are each explained in one plain sentence.
    @Test func ruleSetAndRunAreExplained() {
        #expect(Words.ruleSet.hasPrefix("A rule set is"))
        #expect(Words.run.contains("one run") && Words.run.contains("Undo Last Run"))
        #expect(Words.nothingToUndo.hasPrefix("Nothing to undo."))
    }

    /// U10: the menu and the toolbar use one rule; a preview asked for anyway says the same reason.
    @Test func previewRefusalUsesTheToolbarReason() async throws {
        let (model, service) = fixture()
        model.ruleSets = []; model.activeRuleSetID = nil
        model.previewActiveRuleSet()
        #expect(model.alert?.message == model.previewDisabledReason)
        #expect(model.pending == nil)
        await service.drain()
    }

    /// U13(a): the window learns from the tree that the folder holds nothing, and forgets it on the next load.
    @Test func anEmptyFolderIsSaidToBeEmpty() async throws {
        let (model, service) = fixture()
        model.tree.onRootEmptyChange?(true)
        #expect(model.rootIsEmpty)
        model.tree.onRootEmptyChange?(false)
        #expect(!model.rootIsEmpty)
        await service.drain()
    }

    /// U8: the sidebar's count says what it counts.
    @Test func ruleCountSaysRules() {
        #expect(Words.rulesOn(1) == "1 rule on")
        #expect(Words.rulesOn(3) == "3 rules on")
    }

    /// U9: every token has hover text, and the example fills them from a sample file.
    @Test func tokensAreExplainedWithAnExample() throws {
        for t in ActionDraft.renameTokens + ActionDraft.moveTokens { #expect(!TokenHelp.help(t).hasPrefix("Insert")) }
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29)))
        #expect(TokenHelp.example("{name} {year}-{month}-{day}.{ext}", kind: .rename, date: date)
                == "Example: invoice.pdf becomes invoice 2026-11-29.pdf")
        #expect(TokenHelp.example("PDF/{year}", kind: .move, date: date) == "Example: invoice.pdf goes into PDF/2026")
        #expect(TokenHelp.example("", kind: .rename, date: date) == nil)
    }

    /// U3: the line speaks only for a plain destination and shows the pattern otherwise; Choose takes only a folder
    /// strictly inside the selected folder, compares whole components without case, and keeps nothing else.
    @Test func destinationSaysWhereAndChooseStaysInside() throws {
        let home = "/Users/probe"
        let root = URL(fileURLWithPath: "/Users/probe/Downloads")
        #expect(Destination.goesTo("PDFs", root: root, home: home)?.hasPrefix("For this folder, goes to ~/Downloads/PDFs.") == true)
        #expect(Destination.goesTo("/Volumes/Disk/PDFs", root: root, home: home) == "Goes to /Volumes/Disk/PDFs")
        for patterned in ["Bills/{year}", "~/Documents", "../x", "./x"] {
            let line = try #require(Destination.goesTo(patterned, root: root, home: home))
            #expect(line.hasPrefix("Goes to a folder made from the pattern"), "\(patterned) must not be resolved by the app")
        }
        #expect(Destination.goesTo("  ", root: root, home: home) == nil)
        #expect(Destination.choose(root.appendingPathComponent("PDFs/2026"), selectedRoot: root) == .store("PDFs/2026"))
        #expect(Destination.choose(URL(fileURLWithPath: "/Users/probe/downloads/Bills"), selectedRoot: root) == .store("Bills"))
        #expect(Destination.choose(URL(fileURLWithPath: "/Users/probe/Downloads2/x"), selectedRoot: root) == .refused(Destination.notInside))
        #expect(Destination.choose(URL(fileURLWithPath: "/Users/probe/Desktop/Inbox"), selectedRoot: root) == .refused(Destination.notInside))
        #expect(Destination.choose(root, selectedRoot: nil) == .refused(Destination.notInside))
        if case .refused = Destination.choose(root, selectedRoot: root) {} else { Issue.record("the folder itself must be refused") }
    }

    /// U3 (mythos S1): a refused choice changes neither the added folders nor the selection.
    @Test func aRefusedChoiceAddsNothing() async throws {
        let (model, service) = fixture()
        let before = (model.roots, model.selectedRoot)
        _ = Destination.choose(URL(fileURLWithPath: "/elsewhere"), selectedRoot: model.selectedRoot)
        #expect(model.roots == before.0 && model.selectedRoot == before.1)
        await service.drain()
    }

    /// AS-058 (Fable; the same flaw as mythos's U3-1): Choose must never store text that the engine, or the editor's
    /// own trim, turns into another place than the folder picked. The engine sends a destination that is "~" or
    /// starts with "~/" to the user's HOME folder and fills in {tokens} per item (RulePlanner.swift:133-136); the
    /// editor trims spaces from both ends of the destination before it becomes a rule. A picked folder under one
    /// literally named "~" (the usual leftover of a quoted "~/..." in a script), with a token in a name, or with a
    /// name that begins or ends with a space would be stored as exactly such text. Each must be refused.
    @Test(arguments: ["~/Desktop/Sorted", "~", "Bills/{year}", "{name}", "a{ext}b", " PDFs", "PDFs "])
    func aPickedFolderIsNeverStoredAsTextReadAsAnotherPlace(_ below: String) {
        let root = URL(fileURLWithPath: "/Users/probe/Downloads")
        let picked = root.appendingPathComponent(below)
        let choice = Destination.choose(picked, selectedRoot: root)
        print("AS-058-NOTE picked \"\(picked.path)\": \(choice)")
        if case .store(let text) = choice {
            Issue.record("picked \"\(below)\" inside the selected folder: stored \"\(text)\", which is not read as that folder")
        }
    }

    /// AS-058, the other side: an ordinary name is still taken, with a space inside it or at the start of an inner
    /// name (the editor's trim touches only the two ends of the whole destination).
    @Test(arguments: ["My PDFs", "Bills/ 2026", "PDFs/2026"])
    func anOrdinaryPickedFolderIsStillTaken(_ below: String) {
        let root = URL(fileURLWithPath: "/Users/probe/Downloads")
        #expect(Destination.choose(root.appendingPathComponent(below), selectedRoot: root) == .store(below))
    }

    /// AS-021: a run cut short by Quit, a crash or power loss can only be reported if launch asks the
    /// journal about the last run (which is also what makes the engine settle interrupted work).
    @Test func launchReadsTheLastRun() async throws {
        let (model, service) = fixture()
        let launch = Task { await model.start() }
        let deadline = Date().addingTimeInterval(1)
        while await service.journalReads == 0 && Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        #expect(await service.journalReads > 0, "launch never asked the journal about the last run")
        await service.drain()
        await launch.value
    }

    /// AS-021, second half: a run that did not complete is surfaced at launch; a completed one is not.
    @Test(arguments: [RunCompletion.cancelled, .needsRecovery, .completed])
    func launchReportsOnlyARunThatDidNotFinish(completion: RunCompletion) async throws {
        let (model, service) = fixture()
        let run = OperationRun(ruleSetName: "probe", entries: [OperationEntry(kind: "rename",
            fromPath: ModelProbeEngine.root.path + "/a", toPath: ModelProbeEngine.root.path + "/b", outcome: .done)],
            completion: completion)
        await service.setRecent([run])
        let launch = Task { await model.start() }
        let deadline = Date().addingTimeInterval(1)
        while await service.journalReads == 0 && Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        await service.drain()
        await launch.value
        if completion == .completed {
            #expect(model.interruptedRun == nil)
        } else {
            #expect(model.interruptedRun?.id == run.id, "a \(completion) run was not reported at launch")
        }
    }

    /// AS-024: the undo confirmation lists what will be reversed. After "Check Again" has settled
    /// more steps of an uncertain run, "Undo the Finished Part" must show the run as the journal now
    /// holds it, because the engine reverses by the stored run, not by the list on screen.
    @Test func undoAfterCheckAgainListsWhatTheJournalNowHolds() async throws {
        let (model, service) = fixture()
        let a = OperationEntry(kind: "rename", fromPath: ModelProbeEngine.root.path + "/a",
                               toPath: ModelProbeEngine.root.path + "/a2", outcome: .done)
        var b = OperationEntry(kind: "rename", fromPath: ModelProbeEngine.root.path + "/b",
                               toPath: ModelProbeEngine.root.path + "/b2", outcome: .needsRecovery)
        let uncertain = OperationRun(ruleSetName: "probe", entries: [a, b], completion: .needsRecovery)
        b.outcome = .done
        let settled = OperationRun(id: uncertain.id, ruleSetName: "probe", entries: [a, b], completion: .needsRecovery)
        await service.setRecent([uncertain])
        await service.setSettledByCheckAgain(settled)
        // The sheet as it stands after its report loaded (set directly: no preferences are written).
        var session = RecoverySession(run: uncertain)
        session.phase = .loaded(RecoveryReport(runID: uncertain.id, items: []))
        model.recoverySession = session

        model.checkRecoveryAgain()
        try await waitFor { if case .loaded = model.recoverySession?.phase { return await service.recent.first?.entries.last?.outcome == .done }; return false }
        model.undoFromRecovery()
        try await waitFor { if case .confirm = model.undoSession?.phase { return true }; return false }
        #expect(model.undoSession?.restorable.count == 2,
                "the confirmation lists \(model.undoSession?.restorable.count ?? -1) change(s); the journal holds 2 that undo will reverse")
        await service.drain()
    }

    /// AS-022: opening a rule in the editor and saving it unchanged must not change what it matches.
    @Test(arguments: [Condition.nameContains("invoice"), .nameContains(" copy"), .nameContains("copy "),
                      .nameGlob(" draft*"), .hasTag("Work")])
    func uneditedConditionSurvivesTheEditorExactly(condition: Condition) {
        #expect(ConditionDraft(condition).condition == condition)
    }

    /// AS-023: a number too large to be a size or a day count must be refused by validation, because
    /// converting it traps. This checks validation only and never performs the conversion.
    @Test(arguments: [ConditionDraft.Kind.sizeAtLeast, .sizeAtMost, .olderThan, .newerThan])
    func absurdNumbersAreRefusedBeforeConversion(kind: ConditionDraft.Kind) {
        var draft = ConditionDraft(kind: kind)
        draft.number = 1e30
        draft.unit = .gb
        #expect(draft.validationError != nil, "\(kind.rawValue) accepts 1e30; saving it would crash the app")
    }

    @Test func applyRequiresVisiblePreview() async throws {
        let (model, service) = fixture(); preview(model)
        model.apply()
        try await Task.sleep(nanoseconds: 10_000_000)
        #expect(await service.applyCalls == 0)
    }

    @Test func replacementAtSamePathMakesRevalidatedPreviewStale() async throws {
        let (model, service) = fixture()
        var original = ModelProbeEngine.plan()
        original.items[0].expectedSource = FileSnapshot(device: 1, fileID: 11, size: 7,
            modifiedNanoseconds: 1, changedNanoseconds: 1, kind: .file)
        let op = original.items[0].op
        model.planSession = PlanSession(title: "Probe", scope: "fixture", plan: original,
            source: .manual(op, roots: [ModelProbeEngine.root]))
        model.previewOnScreen = true
        model.revalidatePreview()
        try await waitFor { await service.planWaiters.count == 1 }
        var replacement = original
        replacement.items[0].expectedSource = FileSnapshot(device: 1, fileID: 22, size: 7,
            modifiedNanoseconds: 1, changedNanoseconds: 2, kind: .file)
        await service.releasePlan(replacement)
        try await waitFor { model.pending == nil }
        #expect(model.planSession?.isStale == true, "AS-003: different source identity at the same path is stale")
        model.apply()
        try await Task.sleep(nanoseconds: 10_000_000)
        #expect(await service.applyCalls == 0)
        await service.drain()
    }

    @Test func shutdownWaitsForUndoBeforeRevokingAccess() async throws {
        let (model, service) = fixture()
        var shown = UndoSession(run: ModelProbeEngine.run())
        shown.phase = .confirm
        model.undoSession = shown
        model.confirmUndo()
        try await waitFor { await service.undoCalls == 1 }
        let shutdown = Task { await model.shutdown() }
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(!(await service.stopped), "AS-005: access revoked while undo is suspended")
        await service.drain()
        await shutdown.value
        #expect(await service.stopped)
    }

    @Test(arguments: ["rename", "move", "trash"])
    func manualActionsAwaitEnginePreview(action: String) async throws {
        let (model, service) = fixture()
        let node = FileNode(id: ModelProbeEngine.root.appendingPathComponent("a"), name: "a", kind: .file)
        switch action {
        case "rename": model.requestRename(node, to: "b")
        case "move": model.requestMove(node, into: ModelProbeEngine.root.appendingPathComponent("folder"))
        default: model.requestTrash(node)
        }
        try await waitFor { await service.planWaiters.count == 1 }
        #expect(model.planSession == nil)
        #expect(await service.applyCalls == 0)
        await service.releasePlan()
        try await waitFor { model.planSession != nil }
        #expect(model.planSession?.isPreview == true)
        #expect(await service.applyCalls == 0)
        await service.drain()
    }

    @Test func repeatedApplyStartsOnlyOneMutation() async throws {
        let (model, service) = fixture(); preview(model); model.previewOnScreen = true
        model.apply(); model.apply()
        try await waitFor { await service.applyCalls > 0 }
        #expect(await service.applyCalls == 1)
        await service.drain()
    }

    @Test func delayedUndoLookupCannotResetWorkingSession() async throws {
        let (model, service) = fixture()
        model.requestUndoLastRun(); model.requestUndoLastRun()
        try await Task.sleep(nanoseconds: 20_000_000)
        let pending = await service.lookupWaiters.count
        #expect(pending <= 1, "AS-004: repeated commands started multiple lastRun lookups")
        await service.releaseLookup(ModelProbeEngine.run())
        try await waitFor { if case .confirm = model.undoSession?.phase { return true }; return false }
        model.confirmUndo()
        try await waitFor { await service.undoCalls == 1 }
        if pending > 1 {
            await service.releaseLookup(ModelProbeEngine.run())
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        if case .working = model.undoSession?.phase {} else { Issue.record("AS-004: late lookup replaced an in-flight undo confirmation") }
        await service.drain()
    }

    @Test func pendingRulePreviewCannotOverlapUndoConfirmation() async throws {
        let (model, service) = fixture()
        let set = RuleSet(name: "Rules", rules: [RuleDraft.blank().rule])
        model.ruleSets = [set]; model.activeRuleSetID = set.id
        model.previewActiveRuleSet()
        try await waitFor { await service.planWaiters.count == 1 }
        model.requestUndoLastRun()
        try await Task.sleep(nanoseconds: 20_000_000)
        await service.releaseLookup(ModelProbeEngine.run())
        await service.releasePlan()
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(!(model.planSession != nil && model.undoSession != nil), "AS-004: two conflicting sheets have active sessions")
        await service.drain()
    }

    @Test func shutdownWaitsForMutationBeforeRevokingAccess() async throws {
        let (model, service) = fixture(); preview(model); model.previewOnScreen = true
        model.apply(); try await waitFor { await service.applyCalls == 1 }
        let shutdown = Task { await model.shutdown() }
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(!(await service.stopped), "AS-005: access revoked while apply is still suspended")
        await service.drain()
        await shutdown.value
        #expect(await service.stopped)
    }

    @Test func resultUndoKeepsDisplayedRunIdentity() async throws {
        let (model, service) = fixture(); preview(model)
        let displayed = ModelProbeEngine.run("Displayed")
        model.planSession?.phase = .finished(displayed)
        model.undoFromResult()
        try await Task.sleep(nanoseconds: 20_000_000)
        await service.releaseLookup(ModelProbeEngine.run("Unrelated newer run"))
        try await waitFor { model.undoSession != nil }
        #expect(model.undoSession?.run.id == displayed.id, "AS-006: result action selected a different run")
        await service.drain()
    }

    /// S17.1(a): the confirmation counts what the engine's preview says, not the app's copy of the run.
    @Test func undoConfirmationShowsWhatTheEnginePreviewBlocks() async throws {
        let (model, service) = fixture()
        let r = ModelProbeEngine.root.path
        let run = OperationRun(ruleSetName: "probe", entries: [
            OperationEntry(kind: "rename", fromPath: r + "/a", toPath: r + "/a2", outcome: .done),
            OperationEntry(kind: "rename", fromPath: r + "/b", toPath: r + "/b2", outcome: .done)])
        let done = run.entries
        await service.setBlocked([done[0].id: "It is outside the folders you added."])
        model.undoSession = nil
        model.presentUndo(run)
        try await waitFor { if case .confirm = model.undoSession?.phase { return true }; return false }
        #expect(model.undoSession?.entries.count == done.count)
        #expect(model.undoSession?.blockedEntries.count == 1)
        #expect(model.undoSession?.restorable.count == done.count - 1)
        #expect(model.undoSession?.blockedReasons == ["It is outside the folders you added."])
    }

    /// A preview for another run is refused: nothing is offered.
    @Test func undoConfirmationRefusesAPreviewForAnotherRun() async throws {
        let (model, service) = fixture()
        await service.setPreviewRunOverride(UUID())
        model.presentUndo(ModelProbeEngine.run())
        try await waitFor { if case .failed = model.undoSession?.phase { return true }; return false }
        #expect(model.undoSession?.restorable.isEmpty == true)
    }

    /// The one-reason line shows an engine sentence verbatim (never one with a path replaced by a placeholder), and
    /// entries whose sentences differ only by their own path count as ONE reason.
    @Test func blockedReasonsAreGroupedButShownVerbatim() async throws {
        let r = ModelProbeEngine.root.path
        let a = OperationEntry(kind: "rename", fromPath: r + "/a", toPath: r + "/a2", outcome: .done)
        let b = OperationEntry(kind: "rename", fromPath: r + "/b", toPath: r + "/b2", outcome: .done)
        let c = OperationEntry(kind: "rename", fromPath: r + "/c", toPath: r + "/c2", outcome: .done)
        var s = UndoSession(run: OperationRun(ruleSetName: "probe", entries: [a, b, c]))
        s.preview = UndoPreview(runID: s.run.id, entries: [c, b, a], blocked: [
            a.id: "It is no longer at \(r)/a2.", b.id: "It is no longer at \(r)/b2.", c.id: "\(r)/c already exists, and nothing is ever overwritten."])
        #expect(s.blockedGroups.count == 2)
        #expect(s.blockedReasons.first == "It is no longer at \(r)/b2.", "the sentence shown is an engine sentence, first met in undo order")
        #expect(!s.blockedReasons.contains { $0.contains("This item") })
        #expect(s.blockedGroups.first?.count == 2)
    }
}
#endif
