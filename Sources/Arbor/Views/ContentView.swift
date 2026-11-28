import ArborCore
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
                .help("Add a folder to organize")
                .disabled(model.isBusy)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Rule Set", selection: Binding(get: { model.activeRuleSetID }, set: { model.activeRuleSetID = $0 })) {
                ForEach(model.ruleSets) { Text($0.name).tag(Optional($0.id)) }
            }
            .frame(minWidth: 150)
            .help("Rule set to preview")
            Button { model.editActiveRuleSet() } label: { Label("Edit Rules\u{2026}", systemImage: "slider.horizontal.3") }
                .help("Edit the rules in this rule set")
                .disabled(model.isBusy)
            Button { model.previewActiveRuleSet() } label: { Label("Preview", systemImage: "eye") }
                .help("Show every change before anything moves. Nothing changes until you click Apply.")
                .disabled(model.selectedRoot == nil || model.activeRuleSet == nil || model.isBusy)
            Button { model.requestUndoLastRun() } label: { Label("Undo Last Run\u{2026}", systemImage: "arrow.uturn.backward") }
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
                ContentUnavailableView {
                    Label("No Folder", systemImage: "folder")
                } description: {
                    Text("Add a folder to see it as a tree. Downloads is a good first one.")
                } actions: {
                    Button("Add Folder\u{2026}") { model.addFolders() }
                }
            } else {
                header
                Divider()
                TreeView(controller: model.tree)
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
