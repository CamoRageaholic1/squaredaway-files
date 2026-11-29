import SquaredAwayCore
import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: Binding(get: { model.sidebarSelection }, set: { model.select($0) })) {
            Section("Folders") {
                ForEach(model.roots, id: \.self) { url in
                    Label(url.lastPathComponent, systemImage: url == model.selectedRoot ? "folder.fill" : "folder")
                        .help(url.path.abbreviatedPath)
                        .tag(SidebarItem.root(url))
                        .contextMenu {
                            Button("Remove from Sidebar (Keeps Files)") { model.requestRemoveRoot(url) }
                        }
                        .accessibilityLabel("Folder \(url.lastPathComponent)")
                }
                if model.roots.isEmpty {
                    Button("Add Folder\u{2026}") { model.addFolders() }.buttonStyle(.link)
                }
            }
            Section("Rule Sets") {
                if model.ruleSets.isEmpty {
                    Text(Words.ruleSet).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("New Rule Set\u{2026}") { model.newRuleSet() }.buttonStyle(.link)
                }
                ForEach(model.ruleSets) { set in
                    let active = set.id == model.activeRuleSetID
                    Label {
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(set.name)
                                if active { Text(Words.usedByPreview).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Text(Words.rulesOn(set.rules.filter(\.isEnabled).count)).foregroundStyle(.secondary).monospacedDigit()
                                .font(.caption)
                        }
                    } icon: {
                        Image(systemName: active ? "checkmark.circle.fill" : "list.bullet.rectangle")
                    }
                    .tag(SidebarItem.ruleSet(set.id))
                    .help("Click to use it for Preview. Double-click to edit its rules.")
                    .simultaneousGesture(TapGesture(count: 2).onEnded { if !model.isBusy { model.editingRuleSet = set } })
                    .accessibilityLabel("Rule set \(set.name)\(active ? ", active" : "")")
                    .contextMenu {
                        Button("Edit Rules\u{2026}") { model.editingRuleSet = set }
                        Button("Export\u{2026}") { model.exportRuleSet(set) }
                        Divider()
                        Button("Delete Rule Set\u{2026}", role: .destructive) { model.pendingRuleSetDeletion = set }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("Add Folder\u{2026}") { model.addFolders() }
                    Button("New Rule Set") { model.newRuleSet() }
                    Button("Import Rule Set\u{2026}") { model.importRuleSet() }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Add folder or rule set")
                Menu {
                    if let set = model.activeRuleSet {
                        Button("Edit Rules of \u{201C}\(set.name)\u{201D}\u{2026}") { model.editingRuleSet = set }
                        Button("Export \u{201C}\(set.name)\u{201D}\u{2026}") { model.exportRuleSet(set) }
                        Button("Delete Rule Set \u{201C}\(set.name)\u{201D}\u{2026}", role: .destructive) { model.pendingRuleSetDeletion = set }
                    }
                    if let root = model.selectedRoot {
                        if model.activeRuleSet != nil { Divider() }
                        Button("Remove \u{201C}\(root.lastPathComponent)\u{201D} from Sidebar (Keeps Files)\u{2026}") { model.requestRemoveRoot(root) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.isBusy || (model.activeRuleSet == nil && model.selectedRoot == nil))
                .help("Edit, export or delete the rule set Preview uses, or remove the selected folder")
                .accessibilityLabel("More actions")
                Spacer()
            }
            .padding(8)
        }
        .confirmationDialog("Remove \u{201C}\(model.pendingRootRemoval?.url.lastPathComponent ?? "")\u{201D} from the sidebar?",
                            isPresented: Binding(get: { model.pendingRootRemoval != nil },
                                                 set: { if !$0 { model.cancelRootRemoval() } }),
                            titleVisibility: .visible) {
            Button("Remove from Sidebar", role: .destructive) { model.confirmRootRemoval() }
        } message: {
            let n = model.pendingRootRemoval?.runCount ?? 0
            Text("Your files stay where they are. But \(n) earlier \(n == 1 ? "run" : "runs") changed files in this folder, and Undo cannot reverse \(n == 1 ? "it" : "them") unless this folder is added again.")
        }
        .confirmationDialog("Delete \u{201C}\(model.pendingRuleSetDeletion?.name ?? "")\u{201D}?",
                            isPresented: Binding(get: { model.pendingRuleSetDeletion != nil },
                                                 set: { if !$0 { model.pendingRuleSetDeletion = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Rule Set", role: .destructive) {
                if let s = model.pendingRuleSetDeletion { model.deleteRuleSet(s) }
                model.pendingRuleSetDeletion = nil
            }
        } message: {
            Text("This deletes the rules only. No files are touched.")
        }
    }
}
