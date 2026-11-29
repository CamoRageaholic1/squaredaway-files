import SquaredAwayCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } content: {
            TreePane(model: model)
                .navigationSplitViewColumnWidth(min: 440, ideal: 640)
        } detail: {
            InspectorView(model: model)
                .navigationSplitViewColumnWidth(min: 240, ideal: 300)
        }
        .navigationTitle(model.selectedRoot?.lastPathComponent ?? AppInfo.name)
        .toolbar { toolbar }
        .sheet(item: $model.planSession) { _ in PlanSheet(model: model) }
        .sheet(item: $model.undoSession) { _ in UndoSheet(model: model) }
        .sheet(item: $model.recoverySession) { _ in RecoverySheet(model: model) }
        .sheet(item: $model.editingRuleSet) { set in RuleEditorView(model: model, original: set) }
        .alert(item: $model.alert) { a in Alert(title: Text(a.title), message: Text(a.message)) }
        .task { await model.start() }
        .overlay {
            if model.isShuttingDown {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Finishing the current change before quitting\u{2026}")
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { model.addFolders() } label: { Label("Add Folder\u{2026}", systemImage: "folder.badge.plus") }
                .labelStyle(.titleAndIcon)
                .help("Add a folder to organize")
                .disabled(model.isBusy)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                if !model.ruleSets.isEmpty {
                    Picker("Rule Set", selection: Binding(get: { model.activeRuleSetID }, set: { model.activeRuleSetID = $0 })) {
                        ForEach(model.ruleSets) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.inline)
                    Divider()
                }
                Button("New Rule Set\u{2026}") { model.newRuleSet() }
                Button("Import Rule Set\u{2026}") { model.importRuleSet() }
            } label: {
                Text(model.ruleSetMenuTitle)
            }
            .frame(minWidth: 150)
            .help(model.ruleSetMenuHelp)
            .accessibilityLabel("Rule Set")
            .accessibilityValue(model.ruleSetMenuTitle)
            Button { model.editActiveRuleSet() } label: { Label("Edit Rules\u{2026}", systemImage: "slider.horizontal.3") }
                .labelStyle(.titleAndIcon)
                .help("Edit the rules in this rule set")
                .disabled(model.isBusy)
            Button { model.previewActiveRuleSet() } label: { Label("Preview", systemImage: "eye") }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
                .help(model.previewDisabledReason ?? "Show every change before anything moves. Nothing changes until you click Apply.")
                .disabled(model.previewDisabledReason != nil)
            Button { model.requestUndoLastRun() } label: { Label("Undo Last Run\u{2026}", systemImage: "arrow.uturn.backward") }
                .labelStyle(.titleAndIcon)
                .help("Reverse the last applied run")
                .disabled(model.isBusy)
        }
    }
}

/// Folders that were saved but could not be brought back at launch. Dismissible; nothing else changes.
struct RestoreIssuesBanner: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.restoreIssues.count == 1 ? "A saved folder could not be restored"
                                                    : "\(model.restoreIssues.count) saved folders could not be restored")
                    .font(.headline)
                ForEach(model.restoreIssues, id: \.self) { issue in
                    Text("\(issue.path.abbreviatedPath): \(issue.reason)").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Dismiss") { model.dismissRestoreIssues() }
                .accessibilityHint("Hides this message")
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// The last run did not finish (Quit, a crash, power loss) and the user was never told. Says how much was done and
/// offers the two next steps: see where the items are, or undo the part that finished.
struct InterruptedRunBanner: View {
    let model: AppModel
    let run: OperationRun

    var body: some View {
        let made = run.entries.filter { $0.outcome == .done }.count
        let notDone = run.entries.count - made
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("The last run did not finish").font(.headline)
                Text("\u{201C}\(run.ruleSetName)\u{201D}: \(made) \(made == 1 ? "change was" : "changes were") made and \(notDone) \(notDone == 1 ? "was" : "were") not. "
                     + "Nothing was deleted.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Where Are My Files?") { model.reviewRecovery(run) }
                    if made > 0 { Button("Undo the Finished Part\u{2026}") { model.dismissInterruptedRun(); model.presentUndoFromBanner(run) } }
                }
                .padding(.top, 2)
            }
            Spacer()
            Button("Dismiss") { model.dismissInterruptedRun() }
                .accessibilityHint("Hides this message")
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// Saved rule sets that could not be used. Each is named, with why; the file is left on disk as it was.
struct RuleSetIssuesBanner: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.ruleSetIssues.count == 1 ? "A saved rule set needs fixing" : "\(model.ruleSetIssues.count) saved rule sets need fixing")
                    .font(.headline)
                ForEach(model.ruleSetIssues, id: \.self) { issue in
                    Text("\(issue.ruleSetName.map { "\u{201C}\($0)\u{201D}" } ?? issue.fileName): \(issue.reason)")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text("The files are still on disk and have not been changed.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Dismiss") { model.dismissRuleSetIssues() }
                .accessibilityHint("Hides this message")
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// What a brand-new user sees: one clear action, and what will and will not happen.
struct FirstRunView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder.badge.gearshape").font(.system(size: 44)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Choose a folder to tidy").font(.title2.weight(.semibold))
            VStack(spacing: 6) {
                Text("You will see the folder as a tree. Then you write rules, such as \u{201C}PDFs go into a folder called PDFs\u{201D}, and look at a preview of every change before anything moves.")
                Text("Nothing is ever deleted: removed items go to the Trash, and every run can be undone.")
            }
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            Button("Choose Folder\u{2026}") { model.addFolders() }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            Button("Start with Downloads\u{2026}") { model.addDownloadsFolder() }
                .buttonStyle(.link)
                .help("Opens the folder chooser on your Downloads folder")
            Text("macOS may ask permission the first time for Desktop, Documents or Downloads. Say Allow: \(AppInfo.name) only opens folders you choose.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440).padding(.top, 6)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// The selected folder cannot be shown. Says why in plain words and what the user can do.
struct FolderProblemView: View {
    let model: AppModel
    let folder: URL
    let message: String

    private var looksLikePermission: Bool {
        let m = message.lowercased()
        return m.contains("permission") || m.contains("not permitted") || m.contains("operation not")
    }

    var body: some View {
        ContentUnavailableView {
            Label("Can\u{2019}t open \u{201C}\(folder.lastPathComponent)\u{201D}", systemImage: "lock.trianglebadge.exclamationmark")
        } description: {
            VStack(spacing: 6) {
                Text(looksLikePermission
                     ? "macOS is not letting \(AppInfo.name) open this folder. This usually means permission was declined, or the folder is protected."
                     : "The folder could not be read. It may have been moved, deleted, or its disk disconnected.")
                Text(message).font(.caption).foregroundStyle(.secondary)
                if looksLikePermission {
                    Text("Allow it in System Settings, then try again. Or choose the folder again with Choose Folder, which gives access to exactly that folder.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } actions: {
            if looksLikePermission {
                Button("Open Privacy Settings") { PrivacySettings.openFilesAndFolders() }
            }
            Button("Try Again") { model.retrySelectedRoot() }
            Button("Remove from Sidebar") { model.requestRemoveRoot(folder) }
        }
    }
}

/// Opens the macOS privacy pages. Each address is a fixed literal written here: nothing is interpolated or taken from
/// outside data, and nothing is sent anywhere (a local system link that only opens System Settings).
enum PrivacySettings {
    private static let filesAndFoldersPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
    private static let fullDiskAccessPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")

    static func openFilesAndFolders() { open(filesAndFoldersPane) }
    static func openFullDiskAccess() { open(fullDiskAccessPane) }

    private static func open(_ pane: URL?) {
        if let pane { NSWorkspace.shared.open(pane) }
    }
}

/// Shown above the tree until the first rule set exists: what to do next.
struct NoRulesHint: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "list.bullet.rectangle").foregroundStyle(.secondary).accessibilityHidden(true)
            Text("No rule set yet. \(Words.ruleSet) Make one to see what it would do to this folder.").font(.callout)
            Spacer()
            Button("New Rule Set\u{2026}") { model.newRuleSet() }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.10))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

/// U2: shown after rules are saved, in the place of the "No rules yet" bar: the next step, with its button.
struct RulesSavedBar: View {
    let model: AppModel
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(message).font(.callout)
            Spacer()
            Button("Preview") { model.previewActiveRuleSet() }
                .buttonStyle(.borderedProminent)
                .disabled(model.previewDisabledReason != nil)
                .help(model.previewDisabledReason ?? "Show every change before anything moves. Nothing changes until you click Apply.")
            Button { model.savedRuleSetPrompt = nil } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Hide this message")
                .accessibilityLabel("Hide this message")
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.10))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

struct TreePane: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            // In this column, not as a window-level inset: the split view's columns are AppKit views and ignore a
            // SwiftUI safe-area inset, so a window-level banner would overlay the tree header instead of pushing it down.
            if !model.restoreIssues.isEmpty { RestoreIssuesBanner(model: model) }
            if !model.ruleSetIssues.isEmpty { RuleSetIssuesBanner(model: model) }
            if let run = model.interruptedRun { InterruptedRunBanner(model: model, run: run) }
            if model.selectedRoot == nil {
                FirstRunView(model: model)
            } else if let problem = model.treeProblem, let root = model.selectedRoot {
                header
                Divider()
                FolderProblemView(model: model, folder: root, message: problem)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                header
                Divider()
                if model.ruleSets.isEmpty { NoRulesHint(model: model) }
                else if let prompt = model.savedRuleSetPrompt { RulesSavedBar(model: model, message: prompt) }
                TreeView(controller: model.tree)
                    .overlay {
                        if model.rootIsEmpty {
                            ContentUnavailableView("This Folder Is Empty", systemImage: "folder",
                                                   description: Text("There is nothing here to organize yet."))
                        }
                    }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(model.selectedRoot?.path.abbreviatedPath ?? "")
                .lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.secondary)
            if model.isLoadingTree || model.isPlanning {
                ProgressView().controlSize(.small)
                    .accessibilityLabel(model.isPlanning ? "Building preview" : "Loading")
            }
            Spacer()
            if model.isDemoData {
                Label("Demo data", systemImage: "testtube.2")
                    .font(.caption).foregroundStyle(.orange)
                    .help("Running on the in-memory mock engine. Nothing on disk changes.")
            }
            Picker("Sort", selection: $model.sort) {
                ForEach(TreeSort.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu).fixedSize()
            Button {
                model.sortAscending.toggle()
            } label: {
                Image(systemName: model.sortAscending ? "arrow.up" : "arrow.down")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(model.sortAscending ? "Ascending" : "Descending")
            .help("Toggle sort direction")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }
}
