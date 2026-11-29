import SquaredAwayCore
import SwiftUI

/// Edits a copy of a rule set. Nothing is saved until Save, and Save is disabled while any
/// rule is invalid. Editing rules never touches files.
struct RuleEditorView: View {
    let model: AppModel
    let original: RuleSet

    // Explicit State storage: on this SDK `@State` is a macro whose plugin ships only with Xcode.
    private let nameState: State<String>
    private let rulesState: State<[RuleDraft]>
    private let selectionState: State<UUID?>
    private let confirmDiscardState = State(initialValue: false)
    private var name: String { get { nameState.wrappedValue } nonmutating set { nameState.wrappedValue = newValue } }
    private var rules: [RuleDraft] { get { rulesState.wrappedValue } nonmutating set { rulesState.wrappedValue = newValue } }
    private var selection: UUID? { get { selectionState.wrappedValue } nonmutating set { selectionState.wrappedValue = newValue } }
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, original: RuleSet) {
        self.model = model
        self.original = original
        nameState = State(initialValue: original.name)
        let drafts = original.rules.map(RuleDraft.init)
        rulesState = State(initialValue: drafts)
        selectionState = State(initialValue: drafts.first?.id)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && rules.allSatisfy(\.isValid)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Rule set name", text: nameState.projectedValue)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                        .accessibilityLabel("Rule set name")
                    if name.trimmingCharacters(in: .whitespaces).isEmpty { ValidationText("Give the rule set a name.") }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("First matching rule wins for each item.")
                    Text("Rules act on items directly inside a folder; subfolders are not searched.")
                }
                .foregroundStyle(.secondary).font(.callout)
            }
            .padding()
            Divider()
            HSplitView {
                ruleList.frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
                detail.frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if !isValid {
                    Label("Fix the highlighted problems to save.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    if RuleSetEdits.hasChanges(original: original, name: name, drafts: rules) {
                        confirmDiscardState.wrappedValue = true
                    } else {
                        dismiss()
                    }
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.saveRuleSet(RuleSet(id: original.id, name: name.trimmingCharacters(in: .whitespaces),
                                              rules: rules.map(\.rule)))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
            .padding()
        }
        .frame(minWidth: 760, idealWidth: 860, minHeight: 520, idealHeight: 600)
        .interactiveDismissDisabled(RuleSetEdits.hasChanges(original: original, name: name, drafts: rules))
        .confirmationDialog("Discard your changes to this rule set?", isPresented: confirmDiscardState.projectedValue) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("The rules you changed here are not saved. No file is touched either way.")
        }
    }

    // MARK: Rule list

    private var ruleList: some View {
        VStack(spacing: 0) {
            List(selection: selectionState.projectedValue) {
                ForEach(rulesState.projectedValue) { $rule in
                    HStack {
                        Toggle("", isOn: $rule.isEnabled)
                            .labelsHidden()
                            .accessibilityLabel("Enable \(rule.name)")
                        VStack(alignment: .leading) {
                            Text(rule.name.isEmpty ? "Untitled" : rule.name)
                                .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                            Text(rule.action.kind.label).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !rule.isValid {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .accessibilityLabel("Has problems")
                        }
                    }
                    .tag(rule.id)
                }
                .onMove { rules.move(fromOffsets: $0, toOffset: $1) }
            }
            Divider()
            HStack(spacing: 4) {
                Button { addRule() } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add rule").help("Add rule (\u{2318}N)")
                    .keyboardShortcut("n", modifiers: .command)
                Button { deleteSelected() } label: { Image(systemName: "minus") }
                    .accessibilityLabel("Delete rule").help("Delete rule")
                    .disabled(selection == nil)
                Spacer()
                Button { moveSelected(-1) } label: { Image(systemName: "arrow.up") }
                    .accessibilityLabel("Move rule up").help("Move rule up (first match wins)")
                    .disabled(index(of: selection) == 0 || selection == nil)
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button { moveSelected(1) } label: { Image(systemName: "arrow.down") }
                    .accessibilityLabel("Move rule down").help("Move rule down")
                    .disabled(selection == nil || index(of: selection) == rules.count - 1)
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            }
            .buttonStyle(.borderless)
            .padding(6)
        }
    }

    private func index(of id: UUID?) -> Int? { rules.firstIndex { $0.id == id } }

    private func addRule() {
        let r = RuleDraft.blank()
        rules.append(r)
        selection = r.id
    }

    private func deleteSelected() {
        guard let i = index(of: selection) else { return }
        rules.remove(at: i)
        selection = rules.isEmpty ? nil : rules[min(i, rules.count - 1)].id
    }

    private func moveSelected(_ delta: Int) {
        guard let i = index(of: selection) else { return }
        let j = i + delta
        guard rules.indices.contains(j) else { return }
        rules.swapAt(i, j)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let i = index(of: selection) {
            RuleDetailView(model: model, rule: rulesState.projectedValue[i]).id(rules[i].id)
        } else {
            ContentUnavailableView("No Rule Selected", systemImage: "list.bullet",
                                   description: Text("Add a rule or select one on the left."))
        }
    }
}

struct RuleDetailView: View {
    let model: AppModel
    @Binding var rule: RuleDraft

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $rule.name)
                Toggle("Enabled", isOn: $rule.isEnabled)
                    .accessibilityLabel("Rule enabled")
            }
            Section {
                Picker("Match", selection: $rule.matchMode) {
                    Text("All conditions").tag(MatchMode.all)
                    Text("Any condition").tag(MatchMode.any)
                }
                .pickerStyle(.segmented)
                ForEach($rule.conditions) { $c in
                    ConditionRow(condition: $c) { rule.conditions.removeAll { $0.id == c.id } }
                }
                Button {
                    rule.conditions.append(ConditionDraft(kind: .nameContains))
                } label: {
                    Label("Add Condition", systemImage: "plus.circle")
                }
                if rule.conditions.isEmpty {
                    ValidationText("Add at least one condition.")
                }
            } header: {
                Text("When")
            }
            Section("Then") {
                ActionEditor(model: model, action: $rule.action)
            }
            if rule.name.trimmingCharacters(in: .whitespaces).isEmpty {
                ValidationText("Give the rule a name.")
            }
        }
        .formStyle(.grouped)
    }
}

struct ConditionRow: View {
    @Binding var condition: ConditionDraft
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Picker("Condition", selection: $condition.kind) {
                    ForEach(ConditionDraft.Kind.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Condition type")
                field
                Button(action: onDelete) { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove condition")
                    .help("Remove condition")
            }
            if let e = condition.validationError { ValidationText(e) }
        }
    }

    @ViewBuilder
    private var field: some View {
        switch condition.kind {
        case .extensionIn, .nameContains, .nameGlob, .nameRegex, .hasTag:
            TextField(condition.kind.label, text: $condition.text, prompt: Text(condition.kind.placeholder))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(condition.kind == .nameRegex || condition.kind == .nameGlob ? .body.monospaced() : .body)
                .accessibilityLabel(condition.kind.label)
        case .sizeAtLeast, .sizeAtMost:
            TextField("Size", value: $condition.number, format: .number)
                .labelsHidden()
                .textFieldStyle(.roundedBorder).frame(width: 90)
                .accessibilityLabel("Size amount")
            Picker("Unit", selection: $condition.unit) {
                ForEach(ConditionDraft.SizeUnit.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden().fixedSize()
            .accessibilityLabel("Size unit")
        case .olderThan, .newerThan:
            TextField("Days", value: $condition.number, format: .number)
                .labelsHidden()
                .textFieldStyle(.roundedBorder).frame(width: 70)
                .accessibilityLabel("Number of days")
            Text(condition.kind == .olderThan ? "days ago" : "days")
        case .isKind:
            Picker("Kind", selection: $condition.fileKind) {
                Text("File").tag(FileNode.Kind.file)
                Text("Folder").tag(FileNode.Kind.folder)
                Text("App or package (shown as one file)").tag(FileNode.Kind.package)
                Text("Alias (the alias itself, not what it points to)").tag(FileNode.Kind.symlink)
            }
            .labelsHidden().fixedSize()
            .accessibilityLabel("Kind")
        }
    }
}

struct ActionEditor: View {
    let model: AppModel
    @Binding var action: ActionDraft

    /// U3: pick the destination instead of typing it. Only a folder inside an added folder is taken.
    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = model.selectedRoot
        panel.prompt = "Choose"
        panel.message = "Choose a folder inside the folder being organized."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Only the text is kept: no access is started, no bookmark is made, and the folder is not added.
        switch Destination.choose(url, selectedRoot: model.selectedRoot) {
        case .store(let path): action.text = path
        case .refused(let why): model.alert = AlertInfo(title: "Cannot use that folder", message: why)
        }
    }

    var body: some View {
        Picker("Action", selection: $action.kind) {
            ForEach(ActionDraft.Kind.allCases) { Text($0.label).tag($0) }
        }
        switch action.kind {
        case .move:
            HStack {
                TextField("Destination folder", text: $action.text, prompt: Text("PDFs/{year}"))
                    .font(.body.monospaced())
                Button("Choose\u{2026}") { chooseDestination() }
                    .disabled(model.selectedRoot == nil)
                    .help("Pick a folder inside the folder being organized")
            }
            if let goes = Destination.goesTo(action.text, root: model.selectedRoot) {
                Text(goes).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            } else {
                Text("A folder inside the folder being organized, or the full path of a folder you added.").font(.caption).foregroundStyle(.secondary)
            }
            tokenBar
        case .rename:
            TextField("Name template", text: $action.text, prompt: Text("{name} {year}-{month}-{day}.{ext}"))
                .font(.body.monospaced())
            tokenBar
        case .addTag:
            TextField("Tag", text: $action.text, prompt: Text("Review"))
        case .moveToTrash:
            Label("Items go to the Trash, and Undo can put them back. Nothing is ever deleted outright.",
                  systemImage: "trash")
                .font(.callout).foregroundStyle(.secondary)
        }
        if let e = action.validationError { ValidationText(e) }
    }

    private var tokenBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Text("Insert:").font(.caption).foregroundStyle(.secondary)
                    ForEach(action.tokens, id: \.self) { t in
                        Button(t) { action.text += t }
                            .buttonStyle(.bordered).controlSize(.small)
                            .font(.caption.monospaced())
                            .fixedSize()
                            .help(TokenHelp.help(t))
                            .accessibilityLabel("Insert token \(t)")
                            .accessibilityHint(TokenHelp.help(t))
                    }
                }
            }
            Text(TokenHelp.legend).font(.caption).foregroundStyle(.secondary)
            if action.validationError == nil, let example = TokenHelp.example(action.text, kind: action.kind) {
                Text(example).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.middle)
            }
        }
    }
}

struct ValidationText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(.orange)
    }
}
