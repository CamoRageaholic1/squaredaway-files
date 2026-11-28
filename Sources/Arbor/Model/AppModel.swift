import AppKit
import ArborCore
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

    var applicableCount: Int { plan.items.filter { !$0.isBlocked && !$0.issues.contains(.noChange) }.count }
    var blockedCount: Int { plan.items.filter(\.isBlocked).count }
    var warningCount: Int { plan.items.filter { !$0.isBlocked && !$0.issues.isEmpty }.count }
    var isPreview: Bool { if case .preview = phase { return true } else { return false } }
}

struct UndoSession: Identifiable {
    enum Phase { case confirm, working, finished(UndoReport), failed(String) }
    let id = UUID()
    var run: OperationRun
    var phase: Phase = .confirm
    var restorable: [OperationEntry] { run.entries.filter { $0.outcome == .done } }
}

struct AlertInfo: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

@MainActor
@Observable
final class AppModel {
    @ObservationIgnored let engine: ArborEngine
    @ObservationIgnored let tree: TreeController
    let isMockEngine: Bool

    var roots: [URL] = []
    var selectedRoot: URL?
    var sidebarSelection: SidebarItem?
    var ruleSets: [RuleSet] = []
    var activeRuleSetID: UUID?
    var selectedNode: FileNode?

    var isPlanning = false
    var isLoadingTree = false
    var planSession: PlanSession?
    var previewOnScreen = false
    var undoSession: UndoSession?
    var editingRuleSet: RuleSet?
    var pendingRuleSetDeletion: RuleSet?
    var alert: AlertInfo?
    var sort: TreeSort = .name { didSet { tree.setSort(sort, ascending: sortAscending) } }
    var sortAscending = true { didSet { tree.setSort(sort, ascending: sortAscending) } }

    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var started = false

    init() {
        let made = EngineFactory.make()
        engine = made.engine
        isMockEngine = made.isMock
        tree = TreeController(scanner: made.engine.scanner)
        let defaults = UserDefaults.standard
        if let s = defaults.string(forKey: SettingsKeys.defaultSort).flatMap(TreeSort.init(rawValue:)) { sort = s }
        tree.autoSummarize = defaults.object(forKey: SettingsKeys.autoSummarize) as? Bool ?? true
        tree.setSort(sort, ascending: sortAscending)
        tree.onSelect = { [weak self] node in self?.selectedNode = node }
        tree.onRename = { [weak self] node, name in self?.requestRename(node, to: name) }
        tree.onDropMove = { [weak self] node, folder in self?.requestMove(node, into: folder) }
        tree.onTrash = { [weak self] node in self?.requestTrash(node) }
        tree.onError = { [weak self] msg in self?.alert = AlertInfo(title: "Could not read folder", message: msg) }
        tree.onSortChange = { [weak self] s, ascending in self?.sort = s; self?.sortAscending = ascending }
        tree.onLoadingChange = { [weak self] loading in self?.isLoadingTree = loading }
    }

    var activeRuleSet: RuleSet? { ruleSets.first { $0.id == activeRuleSetID } }
    var isBusy: Bool { planSession != nil || undoSession != nil || editingRuleSet != nil }

    // MARK: Launch and quit

    func start() async {
        guard !started else { return }
        started = true
        do {
            roots = try await engine.roots.restoreRoots()
            ruleSets = try await engine.ruleSets.loadAll()
        } catch {
            alert = AlertInfo(title: "Could not restore folders", message: error.localizedDescription)
        }
        activeRuleSetID = ruleSets.first?.id
        if let first = roots.first { select(.root(first)) }
    }

    func shutdown() async {
        applyTask?.cancel()
        await engine.roots.stopAccessingAll()
    }

    // MARK: Sidebar

    func select(_ item: SidebarItem?) {
        sidebarSelection = item
        switch item {
        case .root(let url):
            guard url != selectedRoot else { return }
            selectedRoot = url
            selectedNode = nil
            tree.setRoot(url)
        case .ruleSet(let id):
            activeRuleSetID = id
        case nil:
            break
        }
    }

    func addFolders() {
        let panel = NSOpenPanel()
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
                    alert = AlertInfo(title: "Could not add \(url.lastPathComponent)", message: error.localizedDescription)
                }
            }
            if let last = urls.last, roots.contains(last) { select(.root(last)) }
        }
    }

    func removeRoot(_ url: URL) {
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
                alert = AlertInfo(title: "Could not remove folder", message: error.localizedDescription)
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
            } catch {
                alert = AlertInfo(title: "Could not save rules", message: error.localizedDescription)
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
                alert = AlertInfo(title: "Could not delete rule set", message: error.localizedDescription)
            }
        }
    }

    func importRuleSet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let set = try await engine.ruleSets.importRuleSet(from: url)
                ruleSets.append(set)
                activeRuleSetID = set.id
            } catch {
                alert = AlertInfo(title: "Could not import rule set", message: error.localizedDescription)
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
                alert = AlertInfo(title: "Could not export rule set", message: error.localizedDescription)
            }
        }
    }

    // MARK: Planning (dry run)

    func previewActiveRuleSet() {
        guard !isBusy, !isPlanning else { return }
        guard let set = activeRuleSet else { alert = AlertInfo(title: "No rule set", message: "Create a rule set first."); return }
        guard let root = selectedRoot else { alert = AlertInfo(title: "No folder", message: "Add or select a folder first."); return }
        isPlanning = true
        Task {
            defer { isPlanning = false }
            do {
                let plan = try await engine.planner.plan(ruleSet: set, roots: [root])
                present(PlanSession(title: set.name, scope: root.lastPathComponent, plan: plan, ruleOrder: set.rules.map(\.id)))
            } catch {
                alert = AlertInfo(title: "Could not build the preview", message: error.localizedDescription)
            }
        }
    }

    /// Inline rename, drag and drop and Move to Trash: the engine plans them with the same checks and
    /// the same authority as rules. The app keeps no safety policy of its own.
    private func presentManual(title: String, scope: String, op: PlanItem.Op) {
        Task {
            do {
                let plan = try await engine.planner.plan(manual: [op], roots: roots)
                present(PlanSession(title: title, scope: scope, plan: plan))
            } catch {
                alert = AlertInfo(title: "Could not build the preview", message: error.localizedDescription)
            }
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
        guard planSession == nil else { return }
        planSession = session
        tree.setHighlights(session.plan)
    }

    // MARK: Apply

    /// Only callable from the preview sheet while it is on screen.
    func apply() {
        guard previewOnScreen, let session = planSession, session.isPreview, session.applicableCount > 0 else { return }
        let plan = session.plan
        planSession?.phase = .applying(ApplyProgress(completed: 0, total: plan.items.count, current: nil))
        applyTask = Task {
            do {
                let run = try await engine.applier.apply(plan) { p in
                    Task { @MainActor in self.updateProgress(p) }
                }
                planSession?.phase = .finished(run)   // PlanSheet reads run.completion
            } catch is CancellationError {
                planSession?.phase = .cancelled(nil)
            } catch {
                planSession?.phase = .failed(error.localizedDescription)
            }
            applyTask = nil
            tree.refresh()
        }
    }

    private func updateProgress(_ p: ApplyProgress) {
        guard case .applying = planSession?.phase else { return }
        planSession?.phase = .applying(p)
    }

    func cancelApply() { applyTask?.cancel() }

    func closePlanSession() {
        guard applyTask == nil else { return }
        planSession = nil
        tree.setHighlights(nil)
    }

    // MARK: Undo

    func requestUndoLastRun() {
        guard !isBusy else { return }
        Task {
            do {
                guard let run = try await engine.undoer.lastRun(), !run.isUndone,
                      run.entries.contains(where: { $0.outcome == .done }) else {
                    alert = AlertInfo(title: "Nothing to undo", message: "There is no applied run to reverse.")
                    return
                }
                undoSession = UndoSession(run: run)
            } catch {
                alert = AlertInfo(title: "Could not read the operation log", message: error.localizedDescription)
            }
        }
    }

    /// From the result sheet: close it and offer to undo the run that just finished.
    func undoFromResult() {
        closePlanSession()
        requestUndoLastRun()
    }

    func confirmUndo() {
        guard let session = undoSession, case .confirm = session.phase else { return }
        undoSession?.phase = .working
        Task {
            do {
                let report = try await engine.undoer.undo(session.run)
                undoSession?.phase = .finished(report)
            } catch {
                undoSession?.phase = .failed(error.localizedDescription)
            }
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
    static let defaultSort = "defaultSort"
    static let autoSummarize = "autoSummarize"
}
