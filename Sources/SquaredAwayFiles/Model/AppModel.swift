import AppKit
import SquaredAwayCore
import Observation
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case root(URL)
    case ruleSet(UUID)
}

/// A plan on its way to the disk. The sheet that shows it IS the preview: apply is only
/// possible from inside it, while it is on screen.
struct PlanSession: Identifiable {
    enum Phase {
        case preview
        case applying(ApplyProgress)
        case finished(OperationRun)
        case cancelled(OperationRun?)
        case failed(String)
    }
    let id = UUID()
    var title: String
    var scope: String
    var plan: Plan
    var ruleOrder: [UUID] = []
    var phase: Phase = .preview
    /// How this preview was made, so it can be rebuilt (Refresh Preview) or re-checked in the background.
    var source: Source = .none
    /// Set when something the preview depends on is known or found to have changed. A stale preview cannot
    /// be applied; the user makes a fresh one. (The engine also re-checks every item at apply time.)
    var stale: String?

    enum Source {
        case none
        case rules(RuleSet, root: URL)
        case manual(PlanItem.Op, roots: [URL])
    }

    var isFromRules: Bool { if case .rules = source { return true }; return false }
    var applicableCount: Int { plan.items.filter { !$0.isBlocked && !$0.issues.contains(.noChange) }.count }
    var blockedCount: Int { plan.items.filter(\.isBlocked).count }
    var warningCount: Int { plan.items.filter { !$0.isBlocked && !$0.issues.isEmpty && !$0.issues.contains(.noChange) }.count }
    /// Rows the engine will skip because nothing needs to change. Shown separately from warnings.
    var unchangedCount: Int { plan.items.filter { !$0.isBlocked && $0.issues.contains(.noChange) }.count }
    var isPreview: Bool { if case .preview = phase { return true } else { return false } }
    var isStale: Bool { stale != nil }
    var isRuleBased: Bool { if case .rules = source { return true } else { return false } }

    /// What the preview promises, independent of ids: the operation, its issues, and the identity of the file it
    /// was planned against (so a different file at the same path counts as a change). Used to compare two
    /// plans of the same request.
    static func signature(_ plan: Plan) -> Set<String> {
        Set(plan.items.map {
            "\($0.op)|\($0.issues.map { "\($0)" }.sorted())|\($0.expectedSource.map { "\($0)" } ?? "none")"
        })
    }
}

struct UndoSession: Identifiable {
    enum Phase { case checking, confirm, working, finished(UndoReport), failed(String) }
    let id = UUID()
    var run: OperationRun
    var phase: Phase = .checking
    /// What the engine says undo would do right now (S17.1a). The confirmation shows this and never the app's own
    /// copy of the run, so what is listed is what undo acts on.
    var preview: UndoPreview?
    /// Every entry undo would act on, last change first.
    var entries: [OperationEntry] { preview?.entries ?? [] }
    var blocked: [UUID: String] { preview?.blocked ?? [:] }
    /// Entries the engine expects to put back.
    var restorable: [OperationEntry] { entries.filter { blocked[$0.id] == nil } }
    var blockedEntries: [OperationEntry] { entries.filter { blocked[$0.id] != nil } }
    /// Entries that cannot be put back, grouped by their reason. The engine names the item's own path in many sentences, so
    /// the path is replaced ONLY to decide which entries share a reason (otherwise every item would be a reason of its own).
    /// What is shown is always one engine sentence verbatim, the first one met, never the replaced text (which would say
    /// "It is no longer at This item.").
    struct BlockedGroup { var sentence: String; var count: Int }
    var blockedGroups: [BlockedGroup] {
        var order: [String] = []
        var groups: [String: BlockedGroup] = [:]
        for e in blockedEntries {
            guard let sentence = blocked[e.id] else { continue }
            var key = sentence
            for path in [e.fromPath, e.toPath].compactMap({ $0 }) where !path.isEmpty { key = key.replacingOccurrences(of: path, with: "\u{0}") }
            if groups[key] == nil { order.append(key); groups[key] = BlockedGroup(sentence: sentence, count: 0) }
            groups[key]?.count += 1
        }
        return order.compactMap { groups[$0] }.sorted { $0.count > $1.count }
    }
    /// One verbatim sentence per distinct reason, most common first.
    var blockedReasons: [String] { blockedGroups.map(\.sentence) }
}

/// Where the engine says the items of a run that ended uncertain are, for the "Where are my files?" sheet.
struct RecoverySession: Identifiable {
    enum Phase { case loading, loaded(RecoveryReport), failed(String) }
    let id = UUID()
    var run: OperationRun
    var phase: Phase = .loading
}

/// Removing a folder that earlier runs changed files in: the user is told first, because undo only works on folders
/// that are still added (the engine will not touch anything outside the folders you added).
struct PendingRootRemoval: Identifiable {
    let id = UUID()
    var url: URL
    var runCount: Int
}

struct AlertInfo: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

/// U6: one plain sentence for each word the app uses that a newcomer will not know, said where it first appears.
enum Words {
    static let ruleSet = "A rule set is a list of rules for tidying a folder."
    static let run = "Applying a preview is one run. Undo Last Run puts back what that run changed, and lists anything it cannot."
    /// U8: a rule set's count in the sidebar, in words.
    static func rulesOn(_ n: Int) -> String { n == 1 ? "1 rule on" : "\(n) rules on" }
    static let usedByPreview = "used by Preview"
    static let nothingToUndo = "Nothing to undo. You have not applied any changes yet, or they are already undone."
}

@MainActor
@Observable
final class AppModel {
    @ObservationIgnored let engine: SquaredAwayEngine
    @ObservationIgnored let tree: TreeController
    let isDemoData: Bool

    var roots: [URL] = []
    /// Saved folders the last launch could not bring back, with the reason. Shown in a dismissible banner.
    var restoreIssues: [RootRestoreIssue] = []
    /// The newest run that did not finish (cut short by Quit, a crash or power loss) and that the user has not been
    /// told about yet. Shown in a banner at launch with Review and Undo (AS-021).
    var interruptedRun: OperationRun?
    var recoverySession: RecoverySession?
    var pendingRootRemoval: PendingRootRemoval?
    /// Saved rule sets that could not be loaded (for example one that no longer passes validation), with the reason.
    /// They are listed by name; the files stay on disk untouched.
    var ruleSetIssues: [RuleSetLoadIssue] = []
    var selectedRoot: URL?
    var sidebarSelection: SidebarItem?
    var ruleSets: [RuleSet] = []
    var activeRuleSetID: UUID?
    var selectedNode: FileNode? {
        didSet { if selectedNode?.id != previewRequestedFor { previewRequestedFor = nil } }
    }
    /// The inspector renders a file with Quick Look only when asked (SEC-032), unless the setting says always.
    var previewRequestedFor: URL?

    /// The one asynchronous request that may be in flight. Reserved synchronously (before any await) so
    /// two commands can never both start, and so a late answer can be recognized as outdated (AS-004).
    enum PendingRequest { case planning, undoLookup }
    private(set) var pending: PendingRequest?
    var isPlanning: Bool { pending == .planning }
    var isLoadingTree = false
    /// U13(a): the selected folder was read and holds nothing.
    var rootIsEmpty = false
    /// Why the selected folder cannot be shown (macOS blocked it, it is gone, ...). Shown in the tree pane with what
    /// to do about it, instead of only an alert that disappears.
    var treeProblem: String?
    @ObservationIgnored private var loadingRoot = false
    private(set) var isShuttingDown = false
    private(set) var isCancellingApply = false
    var planSession: PlanSession?
    var previewOnScreen = false
    var undoSession: UndoSession?
    var editingRuleSet: RuleSet?
    /// U2: set when rules were just saved, so the window can say what to do next. Cleared by a preview or a dismissal.
    var savedRuleSetPrompt: String?
    var pendingRuleSetDeletion: RuleSet?
    var alert: AlertInfo?
    var sort: TreeSort = .name { didSet { tree.setSort(sort, ascending: sortAscending) } }
    var sortAscending = true { didSet { tree.setSort(sort, ascending: sortAscending) } }

    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    @ObservationIgnored private var requestGeneration = 0
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var dropObserver: NSObjectProtocol?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var didRestore = false
    @ObservationIgnored private var pendingOpen: [URL] = []

    init() {
        let made = EngineFactory.make()
        engine = made.engine
        isDemoData = made.isMock
        tree = TreeController(scanner: made.engine.scanner)
        let defaults = UserDefaults.standard
        if let s = defaults.string(forKey: SettingsKeys.defaultSort).flatMap(TreeSort.init(rawValue:)) { sort = s }
        tree.autoSummarize = defaults.object(forKey: SettingsKeys.autoSummarize) as? Bool ?? true
        tree.setSort(sort, ascending: sortAscending)
        tree.onSelect = { [weak self] node in self?.selectedNode = node }
        tree.onRename = { [weak self] node, name in self?.requestRename(node, to: name) }
        tree.onDropMove = { [weak self] node, folder in self?.requestMove(node, into: folder) }
        tree.onTrash = { [weak self] node in self?.requestTrash(node) }
        tree.onError = { [weak self] msg in
            guard let self else { return }
            if self.loadingRoot {
                self.treeProblem = msg            // the folder itself cannot be shown: explain it in the pane
            } else {
                self.alert = AlertInfo(title: "Could not read folder",
                    message: "\(msg)\n\nCheck that the folder is still there and that \(AppInfo.name) may open it (System Settings > Privacy & Security > Files and Folders).")
            }
        }
        dropObserver = NotificationCenter.default.addObserver(forName: .squaredAwayDropRefused, object: nil, queue: .main) { [weak self] note in
            let message = note.userInfo?["message"] as? String ?? "That move is not possible."
            MainActor.assumeIsolated { if self?.isBusy == false { self?.alert = AlertInfo(title: "Cannot move there", message: message) } }
        }
        tree.onSortChange = { [weak self] s, ascending in self?.sort = s; self?.sortAscending = ascending }
        tree.onRootEmptyChange = { [weak self] empty in self?.rootIsEmpty = empty }
        tree.onLoadingChange = { [weak self] loading in
            self?.isLoadingTree = loading
            self?.loadingRoot = loading
            if loading { self?.treeProblem = nil }
        }
        // Coming back from another app: files may have changed while the preview sat open.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revalidatePreview() }
        }
    }

    /// An error sentence from the engine, plus one thing the user can do about it.
    private static func failure(_ title: String, _ error: Error, next: String) -> AlertInfo {
        AlertInfo(title: title, message: "\(error.localizedDescription)\n\n\(next)")
    }

    var activeRuleSet: RuleSet? { ruleSets.first { $0.id == activeRuleSetID } }

    /// What the toolbar's rule set menu says. Never empty: with no rule set it says so in plain words.
    var ruleSetMenuTitle: String { activeRuleSet?.name ?? "No rule set loaded" }
    /// Hover text for that menu.
    var ruleSetMenuHelp: String {
        ruleSets.isEmpty
            ? "A rule set tells SquaredAway Files how to tidy a folder. Import one or make your own."
            : "Rule set to preview"
    }
    /// Why Preview is unavailable right now, or nil when it is available. Used for the button's state and its hover text.
    var previewDisabledReason: String? {
        if isBusy { return "Wait for the current task to finish" }
        if selectedRoot == nil { return "Add a folder first" }
        if activeRuleSet == nil { return ruleSets.isEmpty ? "Make a rule set first, or import one" : "Choose a rule set first" }
        return nil
    }
    /// True while any sheet is up, any request is in flight, or the app is quitting. Every command that starts
    /// something checks this first, and the buttons and menu items are disabled by it.
    var isBusy: Bool {
        planSession != nil || undoSession != nil || editingRuleSet != nil || recoverySession != nil || pendingRootRemoval != nil || pending != nil || isShuttingDown
    }

    /// A run or an undo is going on right now. Quit asks before it interrupts one.
    var isApplying: Bool { applyTask != nil }
    var isUndoing: Bool { undoTask != nil }

    private func beginRequest(_ kind: PendingRequest) -> Int? {
        guard !isBusy else { return nil }
        requestGeneration += 1
        pending = kind
        return requestGeneration
    }

    /// False when the answer is outdated (the request was cancelled or superseded): discard it.
    private func endRequest(_ generation: Int) -> Bool {
        guard generation == requestGeneration, pending != nil else { return false }
        pending = nil
        return true
    }

    private func cancelPendingRequest() {
        requestGeneration += 1
        pending = nil
    }

    // MARK: Launch and quit

    func start() async {
        guard !started else { return }
        started = true
        do {
            roots = try await engine.roots.restoreRoots()
            restoreIssues = await engine.roots.lastRestoreIssues()
        } catch {
            alert = Self.failure("Could not restore folders", error, next: "Add the folders again with Add Folder.")
        }
        do {
            ruleSets = try await engine.ruleSets.loadAll()
            ruleSetIssues = await engine.ruleSets.lastLoadIssues()
        } catch {
            alert = Self.failure("Could not read your rules", error,
                                 next: "They are still on disk and have not been changed. Quit and open \(AppInfo.name) again; if this keeps happening, check the permissions of its folder in Application Support.")
        }
        activeRuleSetID = ruleSets.first?.id
        if let first = roots.first { select(.root(first)) }
        didRestore = true
        await checkLastRun()
        if !pendingOpen.isEmpty { let urls = pendingOpen; pendingOpen = []; openFolders(urls) }
    }

    // MARK: A run that did not finish (AS-021, O9-1)

    private static let acknowledgedKey = "acknowledgedRuns"

    private var acknowledgedRuns: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.acknowledgedKey) ?? [])
    }

    /// The user has been shown this run, so it is not announced again.
    private func acknowledge(_ id: UUID) {
        var ids = UserDefaults.standard.stringArray(forKey: Self.acknowledgedKey) ?? []
        guard !ids.contains(id.uuidString) else { return }
        ids.append(id.uuidString)
        UserDefaults.standard.set(Array(ids.suffix(200)), forKey: Self.acknowledgedKey)
    }

    /// Reading the journal at launch is also what makes the engine settle work an interrupted run left half-done. If
    /// the newest runs include one that did not complete and was never shown, say so: how much was done, and what
    /// the user can do about it.
    private func checkLastRun() async {
        guard let runs = try? await engine.undoer.recentRuns(limit: 5) else { return }
        let seen = acknowledgedRuns
        interruptedRun = runs.first { $0.completion != .completed && !$0.isUndone && !seen.contains($0.id.uuidString) }
    }

    func dismissInterruptedRun() {
        if let run = interruptedRun { acknowledge(run.id) }
        interruptedRun = nil
    }

    // MARK: Where are my files? (the recovery report)

    func reviewRecovery(_ run: OperationRun) {
        guard recoverySession == nil, planSession == nil, undoSession == nil, editingRuleSet == nil, !isShuttingDown else { return }
        acknowledge(run.id)
        interruptedRun = nil
        let session = RecoverySession(run: run)
        recoverySession = session
        Task {
            do {
                let report = try await engine.undoer.recoveryReport(for: run)
                if recoverySession?.id == session.id { recoverySession?.phase = .loaded(report) }
            } catch {
                if recoverySession?.id == session.id { recoverySession?.phase = .failed(error.localizedDescription) }
            }
        }
    }

    /// From the result sheet of a run that ended uncertain.
    func reviewRecoveryFromResult() {
        var shown: OperationRun?
        switch planSession?.phase {
        case .finished(let run): shown = run
        case .cancelled(let run): shown = run
        default: break
        }
        closePlanSession()
        if let shown { reviewRecovery(shown) }
    }

    /// Looks again (this writes only the journal, never a file): entries that can now be proven become undoable.
    func checkRecoveryAgain() {
        guard let session = recoverySession, case .loaded = session.phase, !isShuttingDown else { return }
        recoverySession?.phase = .loading
        Task {
            do {
                let report = try await engine.undoer.checkAgain(session.run)
                // The engine may have settled more steps in the journal: the sheet's copy of the run must follow it.
                let fresh = await currentRun(session.run)
                if recoverySession?.id == session.id {
                    recoverySession?.run = fresh
                    recoverySession?.phase = .loaded(report)
                }
            } catch {
                if recoverySession?.id == session.id { recoverySession?.phase = .failed(error.localizedDescription) }
            }
        }
    }

    /// "Undo the finished part": the normal undo confirmation for this run (the engine only acts on what it can prove).
    func undoFromRecovery() {
        guard let run = recoverySession?.run else { return }
        recoverySession = nil
        presentUndoFromJournal(run)
    }

    /// The journal's current copy of a run, by id. The engine reverses by the STORED run, so any confirmation must
    /// list what the journal holds now, not an older copy kept on screen (AS-024).
    private func currentRun(_ run: OperationRun) async -> OperationRun {
        guard let runs = try? await engine.undoer.recentRuns(limit: 25), let fresh = runs.first(where: { $0.id == run.id }) else { return run }
        return fresh
    }

    private func presentUndoFromJournal(_ run: OperationRun) {
        Task {
            let fresh = await currentRun(run)
            presentUndo(fresh)
        }
    }

    func closeRecovery() { recoverySession = nil }

    /// "Undo the finished part" from the launch banner.
    func presentUndoFromBanner(_ run: OperationRun) { presentUndoFromJournal(run) }

    /// Folders handed to the app by the system: dropped on the Dock icon, or opened with "Open With". This is the
    /// same grant path as the Add Folder panel (the system gives the app access to exactly these folders, and the
    /// engine turns that into a saved bookmark), so it works in the sandboxed build too.
    func openFolders(_ urls: [URL]) {
        guard didRestore else { pendingOpen += urls; return }      // wait until saved folders are back
        guard !isShuttingDown else { return }
        Task {
            var added: URL?
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                    alert = AlertInfo(title: "\(url.lastPathComponent) is not a folder",
                                      message: "\(AppInfo.name) organizes folders. Drop a folder, not a file.")
                    continue
                }
                do {
                    try await engine.roots.addRoot(url)
                    added = url
                } catch {
                    alert = Self.failure("Could not add \(url.lastPathComponent)", error, next: "Choose a different folder.")
                }
            }
            guard let added, let granted = try? await engine.roots.restoreRoots() else { return }
            roots = granted
            let canonical = added.resolvingSymlinksInPath().standardizedFileURL.path
            if let match = granted.first(where: { $0.resolvingSymlinksInPath().standardizedFileURL.path == canonical }) {
                select(.root(match))
            }
        }
    }

    /// Quit: stop new work, ask a running apply to stop, WAIT for apply and undo to reach a safe point, and only
    /// then give up folder access. Cancellation is cooperative, so this can take a moment; the app stays alive
    /// ("finishing") rather than pretending it has stopped.
    /// Reads the selected folder again (after the user allowed it in System Settings, or reconnected a disk).
    func retrySelectedRoot() {
        guard let root = selectedRoot else { return }
        treeProblem = nil
        tree.setRoot(root)
    }

    func dismissRestoreIssues() { restoreIssues = [] }
    func dismissRuleSetIssues() { ruleSetIssues = [] }

    func shutdown() async {
        isShuttingDown = true
        cancelPendingRequest()
        let apply = applyTask, undo = undoTask
        apply?.cancel()
        await apply?.value
        await undo?.value
        await engine.roots.stopAccessingAll()
    }

    // MARK: Sidebar

    func select(_ item: SidebarItem?) {
        sidebarSelection = item
        switch item {
        case .root(let url):
            guard url != selectedRoot else { return }
            cancelPendingRequest()                      // an answer for the old folder must not show up
            treeProblem = nil
            markStale("You selected another folder. This preview is unchanged; refresh it, or close it and preview the folder you selected.")
            selectedRoot = url
            selectedNode = nil
            tree.setRoot(url)
        case .ruleSet(let id):
            activeRuleSetID = id
        case nil:
            break
        }
    }

    /// The first-run shortcut: the same panel, opened on Downloads.
    func addDownloadsFolder() {
        addFolders(startingAt: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
    }

    func addFolders(startingAt start: URL? = nil) {
        let panel = NSOpenPanel()
        panel.directoryURL = start
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose folders for \(AppInfo.name) to organize. Nothing changes until you apply a preview."
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task {
            for url in urls where !roots.contains(url) {
                do {
                    try await engine.roots.addRoot(url)
                    roots.append(url)
                } catch {
                    alert = Self.failure("Could not add \(url.lastPathComponent)", error, next: "Choose a different folder.")
                }
            }
            if let last = urls.last, roots.contains(last) { select(.root(last)) }
        }
    }

    /// Asks before removing a folder that a recent run changed files in. Removing only drops it from the sidebar (files
    /// stay), but an undo of those runs then needs the folder added again.
    func requestRemoveRoot(_ url: URL) {
        guard !isBusy else { return }
        Task {
            let runs = (try? await engine.undoer.recentRuns(limit: 25)) ?? []
            let base = url.standardizedFileURL.path.lowercased()
            func inside(_ path: String?) -> Bool {
                guard let path else { return false }
                let p = path.lowercased()
                return p == base || p.hasPrefix(base + "/")
            }
            let touched = runs.filter { run in
                !run.isUndone && run.entries.contains { $0.outcome == .done && (inside($0.fromPath) || inside($0.toPath)) }
            }.count
            if touched == 0 { removeRoot(url) } else { pendingRootRemoval = PendingRootRemoval(url: url, runCount: touched) }
        }
    }

    func confirmRootRemoval() {
        guard let pending = pendingRootRemoval else { return }
        pendingRootRemoval = nil
        removeRoot(pending.url)
    }

    func cancelRootRemoval() { pendingRootRemoval = nil }

    func removeRoot(_ url: URL) {
        guard !isBusy else { return }
        markStale("A folder was removed from the sidebar. This preview is unchanged; refresh it, or close it and make a new one.")
        Task {
            do {
                try await engine.roots.removeRoot(url)
                roots.removeAll { $0 == url }
                if selectedRoot == url {
                    selectedRoot = nil
                    selectedNode = nil
                    tree.setRoot(nil)
                    if let first = roots.first { select(.root(first)) }
                }
            } catch {
                alert = Self.failure("Could not remove folder", error, next: "Try again. The folder stays in the sidebar until it is removed.")
            }
        }
    }

    // MARK: Rule sets

    func newRuleSet() {
        let set = RuleSet(name: "New Rule Set", rules: [RuleDraft.blank().rule])
        editingRuleSet = set
    }

    func editActiveRuleSet() {
        if let set = activeRuleSet { editingRuleSet = set } else { newRuleSet() }
    }

    func saveRuleSet(_ set: RuleSet) {
        Task {
            do {
                try await engine.ruleSets.save(set)
                if let i = ruleSets.firstIndex(where: { $0.id == set.id }) { ruleSets[i] = set } else { ruleSets.append(set) }
                activeRuleSetID = set.id
                editingRuleSet = nil
                savedRuleSetPrompt = "Rules saved. Preview what they would do to this folder."
            } catch {
                alert = Self.failure("Could not save rules", error, next: "Your edits are still in the editor. Fix the problem and press Save again.")
            }
        }
    }

    func deleteRuleSet(_ set: RuleSet) {
        Task {
            do {
                try await engine.ruleSets.delete(set)
                ruleSets.removeAll { $0.id == set.id }
                if activeRuleSetID == set.id { activeRuleSetID = ruleSets.first?.id }
            } catch {
                alert = Self.failure("Could not delete rule set", error, next: "Try again.")
            }
        }
    }

    func importRuleSet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        panel.message = "Choose a rule set file (.json) exported from \(AppInfo.name)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let set = try await engine.ruleSets.importRuleSet(from: url)
                ruleSets.append(set)
                activeRuleSetID = set.id
            } catch {
                alert = Self.failure("Could not import rule set", error, next: "Check that the file is a rule set exported from \(AppInfo.name).")
            }
        }
    }

    func exportRuleSet(_ set: RuleSet) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = set.name + ".json"
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do { try await engine.ruleSets.export(set, to: url) } catch {
                alert = Self.failure("Could not export rule set", error, next: "Choose a new name or another folder; an existing file is never replaced.")
            }
        }
    }

    // MARK: Planning (dry run)

    func previewActiveRuleSet() {
        guard !isBusy else { return }
        savedRuleSetPrompt = nil
        // The toolbar and the menu are both off while previewDisabledReason is set; this is the last guard, in the same words.
        guard let root = selectedRoot else { alert = AlertInfo(title: "No folder", message: previewDisabledReason ?? "Add a folder first"); return }
        guard let set = activeRuleSet else { alert = AlertInfo(title: "No rule set", message: previewDisabledReason ?? "Make a rule set first, or import one"); return }
        guard let generation = beginRequest(.planning) else { return }
        Task {
            do {
                let plan = try await engine.planner.plan(ruleSet: set, roots: [root])
                guard endRequest(generation) else { return }
                present(PlanSession(title: set.name, scope: root.lastPathComponent, plan: plan,
                                    ruleOrder: set.rules.map(\.id), source: .rules(set, root: root)))
            } catch {
                guard endRequest(generation) else { return }
                alert = Self.failure("Could not build the preview", error, next: "Select the folder again and press Preview.")
            }
        }
    }

    /// Inline rename, drag and drop and Move to Trash: the engine plans them with the same checks and
    /// the same authority as rules. The app keeps no safety policy of its own.
    private func presentManual(title: String, scope: String, op: PlanItem.Op) {
        guard let generation = beginRequest(.planning) else { return }
        let grants = roots
        Task {
            do {
                let plan = try await engine.planner.plan(manual: [op], roots: grants)
                guard endRequest(generation) else { return }
                present(PlanSession(title: title, scope: scope, plan: plan, source: .manual(op, roots: grants)))
            } catch {
                guard endRequest(generation) else { return }
                alert = Self.failure("Could not build the preview", error, next: "Select the folder again and press Preview.")
            }
        }
    }

    // MARK: Stale previews (AS-003)

    private func markStale(_ reason: String) {
        guard planSession?.isPreview == true, planSession?.stale == nil else { return }
        planSession?.stale = reason
    }

    /// Plans the same request again. Returns nil when the session cannot be rebuilt.
    private func replan(_ source: PlanSession.Source) async -> Plan? {
        switch source {
        case .none: return nil
        case .rules(let set, let root): return try? await engine.planner.plan(ruleSet: set, roots: [root])
        case .manual(let op, let roots): return try? await engine.planner.plan(manual: [op], roots: roots)
        }
    }

    /// Called when the app comes back to the front: plans the same request again in the background and marks the
    /// open preview stale if the result differs. Changes nothing the user is looking at otherwise.
    func revalidatePreview() {
        guard let session = planSession, session.isPreview, !session.isStale, pending == nil, !isShuttingDown else { return }
        requestGeneration += 1
        let generation = requestGeneration
        pending = .planning
        Task {
            let fresh = await replan(session.source)
            guard endRequest(generation), planSession?.id == session.id, planSession?.isPreview == true else { return }
            if let fresh {
                if PlanSession.signature(fresh) != PlanSession.signature(session.plan) {
                    markStale("Files changed since this preview was made. Refresh it before applying.")
                } else {
                    // Same promise: keep the FRESH plan. Its source snapshots are newer, and the engine can forget the
                    // old one (it only remembers a bounded number of previews).
                    planSession?.plan = fresh
                    tree.setHighlights(fresh)
                }
            } else if case .none = session.source {
                // No way to re-check (never happens for previews the app builds): leave it to the engine.
            } else {
                markStale("This preview could not be re-checked. Refresh it before applying.")
            }
        }
    }

    /// Replaces a stale preview with a fresh one for the same request. The user then reviews it again.
    func refreshPreview() {
        guard let session = planSession, session.isPreview, pending == nil, !isShuttingDown else { return }
        requestGeneration += 1
        let generation = requestGeneration
        pending = .planning
        Task {
            let fresh = await replan(session.source)
            guard endRequest(generation), planSession?.id == session.id, planSession?.isPreview == true else { return }
            guard let fresh else {
                alert = AlertInfo(title: "Could not refresh the preview", message: "Close this preview and make a new one.")
                return
            }
            planSession?.plan = fresh
            planSession?.stale = nil
            tree.setHighlights(fresh)
        }
    }

    func requestRename(_ node: FileNode, to newName: String) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !name.isEmpty, name != node.name else { return }
        guard !name.contains("/"), !name.contains(":") else {
            alert = AlertInfo(title: "Invalid name", message: "A name cannot contain \u{201C}/\u{201D} or \u{201C}:\u{201D}.")
            return
        }
        let dest = node.url.deletingLastPathComponent().appendingPathComponent(name)
        presentManual(title: "Rename", scope: node.name, op: .rename(from: node.url, to: dest))
    }

    func requestMove(_ node: FileNode, into folder: URL) {
        guard !isBusy else { return }
        presentManual(title: "Move", scope: node.name, op: .move(from: node.url, to: folder.appendingPathComponent(node.name)))
    }

    func requestTrash(_ node: FileNode) {
        guard !isBusy else { return }
        presentManual(title: "Move to Trash", scope: node.name, op: .trash(url: node.url))
    }

    func trashSelection() {
        if let node = selectedNode { requestTrash(node) } else { NSSound.beep() }
    }

    private func present(_ session: PlanSession) {
        guard planSession == nil, undoSession == nil, editingRuleSet == nil, !isShuttingDown else { return }
        planSession = session
        tree.setHighlights(session.plan)
    }

    // MARK: Apply

    /// Only callable from the preview sheet while it is on screen.
    func apply() {
        guard previewOnScreen, !isShuttingDown, let session = planSession, session.isPreview, !session.isStale,
              pending == nil, session.applicableCount > 0 else { return }
        let plan = session.plan
        planSession?.phase = .applying(ApplyProgress(completed: 0, total: plan.items.count, current: nil))
        applyTask = Task {
            do {
                let run = try await engine.applier.apply(plan) { p in
                    Task { @MainActor in self.updateProgress(p) }
                }
                planSession?.phase = .finished(run)   // PlanSheet reads run.completion
                if run.completion != .completed { acknowledge(run.id) }   // the result sheet is showing it
            } catch {
                if String(describing: error) == "busy" {
                    // SquaredAwayError.busy: another apply or undo holds the run lease. Nothing was changed and the preview is
                    // still valid: stay on it so Apply can be pressed again (O9-3). (Matched by its case name because the
                    // app-model probe runner compiles AppModel.swift against API.swift only.)
                    planSession?.phase = .preview
                    alert = AlertInfo(title: "Another run is in progress", message: "Another apply or undo is running. Try again when it finishes.")
                } else {
                    planSession?.phase = .failed(error.localizedDescription)
                }
            }
            applyTask = nil
            isCancellingApply = false
            tree.refresh()
        }
    }

    private func updateProgress(_ p: ApplyProgress) {
        guard case .applying(let current) = planSession?.phase, p.completed >= current.completed else { return }   // updates can arrive out of order
        planSession?.phase = .applying(p)
    }

    /// Cancel is cooperative: the engine finishes the item it is on and stops before the next one.
    func cancelApply() {
        guard applyTask != nil else { return }
        isCancellingApply = true
        applyTask?.cancel()
    }

    func closePlanSession() {
        guard applyTask == nil else { return }
        planSession = nil
        tree.setHighlights(nil)
    }

    // MARK: Undo

    func requestUndoLastRun() {
        guard let generation = beginRequest(.undoLookup) else { return }
        Task {
            do {
                func undoable(_ r: OperationRun) -> Bool { !r.isUndone && r.entries.contains { $0.outcome == .done } }
                var candidate = try await engine.undoer.lastRun()
                // The newest run may already be undone (or have changed nothing) while an older one can still be undone.
                if candidate.map(undoable) != true {
                    candidate = try await engine.undoer.recentRuns(limit: 25).first(where: undoable)
                }
                guard endRequest(generation) else { return }
                guard let run = candidate else {
                    alert = AlertInfo(title: "Nothing to undo", message: Words.nothingToUndo)
                    return
                }
                presentUndo(run)
            } catch {
                guard endRequest(generation) else { return }
                alert = Self.failure("Could not read the operation log", error, next: "Quit and open \(AppInfo.name) again. If it keeps happening, the \(AppInfo.name) folder in Application Support may be damaged.")
            }
        }
    }

    /// From the result sheet: undo the run THAT SHEET SHOWS, not whichever run is newest by now (AS-006). The
    /// engine resolves its own stored run by this run's id and never executes the entries passed in.
    /// U4: from an empty preview of rules, straight to editing those rules. Uses the saved copy, not the sealed one.
    func editRulesFromPreview() {
        guard case .rules(let sealed, _) = planSession?.source else { return }
        closePlanSession()
        guard planSession == nil, !isBusy else { return }
        editingRuleSet = ruleSets.first { $0.id == sealed.id } ?? sealed
    }

    /// U4: what an empty preview says. For rules it names the likely reason and the way out.
    static func nothingToChangeMessage(scope: String, fromRules: Bool) -> String {
        guard fromRules else { return "No item in \(scope) would change." }
        return "No item directly inside \(scope) matches an enabled rule. Rules look only at items directly inside \(scope), not inside its subfolders. Change the rules, or add the subfolder itself with Add Folder."
    }

    func undoFromResult() {
        var shown: OperationRun?
        switch planSession?.phase {
        case .finished(let run): shown = run
        case .cancelled(let run): shown = run
        default: break
        }
        closePlanSession()
        guard let shown, !isBusy else { return }
        presentUndo(shown)
    }

    func presentUndo(_ run: OperationRun) {
        guard undoSession == nil, planSession == nil, editingRuleSet == nil, !isShuttingDown else { return }
        let session = UndoSession(run: run)
        undoSession = session
        Task {
            @MainActor func stillShowing() -> Bool {
                guard undoSession?.id == session.id, case .checking = undoSession?.phase else { return false }
                return true
            }
            do {
                let preview = try await engine.undoer.undoPreview(for: run)
                guard stillShowing() else { return }
                guard preview.runID == run.id else {
                    undoSession?.phase = .failed("The check answered for a different run. Nothing was changed.")
                    return
                }
                undoSession?.preview = preview
                undoSession?.phase = .confirm
            } catch {
                guard stillShowing() else { return }
                undoSession?.phase = .failed("\(AppInfo.name) could not check what can be put back (\(error.localizedDescription)). Nothing was changed.")
            }
        }
    }

    /// Only the confirmation that is on screen can start the undo, and a session that is working is never replaced.
    func confirmUndo() {
        guard !isShuttingDown, let session = undoSession, case .confirm = session.phase, undoTask == nil else { return }
        undoSession?.phase = .working
        undoTask = Task {
            do {
                let report = try await engine.undoer.undo(session.run)
                if undoSession?.id == session.id { undoSession?.phase = .finished(report) }
            } catch {
                if undoSession?.id == session.id { undoSession?.phase = .failed(error.localizedDescription) }
            }
            undoTask = nil
            tree.refresh()
        }
    }

    func closeUndo() {
        if case .working = undoSession?.phase { return }
        undoSession = nil
    }

    // MARK: Menu commands that share keys with text editing

    /// cmd-z: text undo while typing, otherwise "Undo Last Run" (always behind a confirmation).
    func undoCommand() {
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else if !isBusy {
            requestUndoLastRun()
        } else {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        }
    }

    /// cmd-delete: delete-to-line-start while typing, otherwise Move to Trash (through a preview).
    func trashCommand() {
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(#selector(NSResponder.deleteToBeginningOfLine(_:)), to: nil, from: nil)
        } else if !isBusy {
            trashSelection()
        }
    }

    func applySettings() {
        let d = UserDefaults.standard
        tree.autoSummarize = d.object(forKey: SettingsKeys.autoSummarize) as? Bool ?? true
    }
}

enum SettingsKeys {
    static let autoPreview = "autoPreviewInInspector"
    static let defaultSort = "defaultSort"
    static let autoSummarize = "autoSummarize"
}

extension Notification.Name {
    /// Posted by the tree when a drag ends on a drop it refused; `userInfo["message"]` says why.
    static let squaredAwayDropRefused = Notification.Name("dev.camozeroday.squaredawayfiles.dropRefused")
}
