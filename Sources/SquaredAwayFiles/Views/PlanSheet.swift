import SquaredAwayCore
import SwiftUI

/// The dry-run preview, and the only place Apply exists. While this sheet is up the tree
/// behind it highlights every affected item.
struct PlanSheet: View {
    let model: AppModel

    var body: some View {
        Group {
            if let session = model.planSession {
                switch session.phase {
                case .preview: PreviewContent(model: model, session: session)
                case .applying(let p): ApplyingContent(model: model, progress: p)
                case .finished(let run): finished(run)
                case .cancelled(let run):
                    ResultContent(model: model, title: "Cancelled", run: run,
                                  note: "The run stopped early. Completed changes stay in place; Undo Last Run reverses them.")
                case .failed(let msg):
                    ResultContent(model: model, title: "Apply failed", run: nil, note: msg)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(minWidth: 720, idealWidth: 820, minHeight: 460, idealHeight: 560)
        .onAppear { model.previewOnScreen = true }
        .onDisappear { model.previewOnScreen = false }
    }

    /// The engine says how the run ended; the sheet never guesses from task state.
    @ViewBuilder
    private func finished(_ run: OperationRun) -> some View {
        switch run.completion {
        case .completed:
            ResultContent(model: model, title: "Applied", run: run, note: nil)
        case .cancelled:
            ResultContent(model: model, title: "Cancelled", run: run,
                          note: "The run stopped early. Completed changes stay in place; Undo Last Run reverses them.")
        case .needsRecovery:
            ResultContent(model: model, title: "Needs recovery", run: run,
                          note: "\(AppInfo.name) could not prove the state of some items and stopped. Nothing further was changed. Check the items marked \u{201C}Needs recovery\u{201D} in Finder before doing anything else; the run stays in the log.")
        }
    }
}

private struct PreviewContent: View {
    let model: AppModel
    let session: PlanSession

    private var groups: [(name: String, items: [PlanItem])] {
        var order: [String] = []
        var map: [String: [PlanItem]] = [:]
        for i in session.plan.items {
            if map[i.ruleName] == nil { order.append(i.ruleName) }
            map[i.ruleName, default: []].append(i)
        }
        // Rule order (first match wins), not file order.
        let rank = Dictionary(session.ruleOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let firstRule = Dictionary(session.plan.items.map { ($0.ruleName, $0.ruleID) }, uniquingKeysWith: { a, _ in a })
        return order.sorted { (rank[firstRule[$0]!] ?? .max) < (rank[firstRule[$1]!] ?? .max) }.map { ($0, map[$0]!) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Preview: \(session.title)").font(.title2.weight(.semibold))
                HStack(spacing: 14) {
                    Text("in \(session.scope)").foregroundStyle(.secondary)
                        .help("Rules act on items directly inside this folder. Subfolders are not searched.")
                    Label("\(session.applicableCount) will change", systemImage: "checkmark.circle")
                    if session.unchangedCount > 0 {
                        Label("\(session.unchangedCount) already in place, will not change", systemImage: "equal.circle").foregroundStyle(.secondary)
                    }
                    if session.warningCount > 0 {
                        Label("\(session.warningCount) with warnings", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if session.blockedCount > 0 {
                        Label("\(session.blockedCount) blocked, will be skipped", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding([.horizontal, .top])
            .padding(.bottom, session.isRuleBased ? 2 : 12)
            if session.isRuleBased {
                Text("Rules act on items directly inside \(session.scope). Subfolders are not searched.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal).padding(.bottom, 10)
            }
            if let reason = session.stale {
                HStack(spacing: 10) {
                    Label("Out of date: \(reason)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Refresh Preview") { model.refreshPreview() }
                        .disabled(model.pending != nil)
                }
                .padding(.horizontal).padding(.bottom, 8)
                .accessibilityElement(children: .contain)
            }
            Divider()
            if session.plan.items.isEmpty {
                ContentUnavailableView("Nothing to Change", systemImage: "checkmark.seal",
                                       description: Text(AppModel.nothingToChangeMessage(scope: session.scope, fromRules: session.isFromRules)))
            } else {
                List {
                    ForEach(groups, id: \.name) { g in
                        Section("\(g.name) (\(g.items.count))") {
                            ForEach(g.items) { PlanRow(item: $0, roots: session.plan.roots) }
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                if !session.plan.items.isEmpty {
                    Text("Nothing changes until you click Apply. Every run can be undone.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if session.plan.items.isEmpty {
                    if session.isFromRules {
                        Button("Edit Rules\u{2026}") { model.editRulesFromPreview() }
                            .disabled(model.pending != nil)
                    }
                    Button("Close") { model.closePlanSession() }
                        .keyboardShortcut(.defaultAction)
                } else {
                Button("Cancel", role: .cancel) { model.closePlanSession() }.keyboardShortcut(.cancelAction)
                Button(session.applicableCount == 0 ? "Nothing to Apply" : session.applicableCount == 1 ? "Apply 1 Change" : "Apply \(session.applicableCount) Changes") {
                    model.apply()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.previewOnScreen || session.applicableCount == 0 || session.isStale || model.pending != nil)
                }
            }
            .padding()
        }
    }
}

struct PlanRow: View {
    let item: PlanItem
    let roots: [URL]

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.isBlocked ? "xmark.octagon.fill" : item.op.symbol)
                .foregroundStyle(item.isBlocked ? Color.red : Color.accentColor)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.op.verb).fontWeight(.medium)
                    Text(Fmt.path(item.op.source, roots: roots)).lineLimit(1).truncationMode(.middle)
                        .strikethrough(item.isBlocked, color: .red)
                }
                if let dest = item.op.destination {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(Fmt.path(dest, roots: roots)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    }
                }
                ForEach(item.issues, id: \.self) { issue in
                    Label(issue.text, systemImage: issue.symbol).font(.caption).foregroundStyle(issue.color)
                }
                if item.isBlocked { Text("Skipped").font(.caption.weight(.semibold)).foregroundStyle(.red) }
                else if item.issues.contains(.noChange) { Text("Skipped: will not change").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct ApplyingContent: View {
    let model: AppModel
    let progress: ApplyProgress

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("Applying\u{2026}").font(.title2.weight(.semibold))
            ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                .frame(maxWidth: 420)
                .accessibilityLabel("Applying changes")
                .accessibilityValue("\(progress.completed) of \(progress.total)")
            Text("\(progress.completed) of \(progress.total)").monospacedDigit().foregroundStyle(.secondary)
            if let c = progress.current {
                Text("\(c.op.verb) \(c.op.source.lastPathComponent)").lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
            }
            if model.isCancellingApply {
                Text("Stopping: finishing the current item and recording what was not done\u{2026}").foregroundStyle(.secondary)
            }
            Button("Cancel") { model.cancelApply() }.keyboardShortcut(.cancelAction)
                .disabled(model.isCancellingApply)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

private struct ResultContent: View {
    let model: AppModel
    let title: String
    let run: OperationRun?
    let note: String?

    private func count(_ o: OperationEntry.Outcome) -> Int { run?.entries.filter { $0.outcome == o }.count ?? 0 }
    private var pendingCount: Int { count(.pending) }
    private var recoveryCount: Int { count(.needsRecovery) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.weight(.semibold))
                HStack(spacing: 14) {
                    Label("\(count(.done)) done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Label("\(count(.skipped)) skipped", systemImage: "forward.fill").foregroundStyle(.orange)
                    Label("\(count(.failed)) failed", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                    if pendingCount > 0 {
                        Label("\(pendingCount) unfinished", systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red)
                    }
                    if recoveryCount > 0 {
                        Label("\(recoveryCount) need recovery: check them in Finder", systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red)
                    }
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
                if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            Divider()
            List(run?.entries ?? []) { e in
                HStack(alignment: .top) {
                    Text(e.outcome.label).font(.caption.weight(.semibold)).foregroundStyle(e.outcome.color)
                        .frame(width: 60, alignment: .leading)
                    VStack(alignment: .leading) {
                        Text(e.summary).lineLimit(2)
                        if let m = e.message { Text(m).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Spacer()
                if run?.completion == .needsRecovery || recoveryCount > 0 {
                    Button("Where Are My Files?") { model.reviewRecoveryFromResult() }
                }
                if count(.done) > 0 {
                    Button("Undo This Run\u{2026}") { model.undoFromResult() }
                }
                Button("Done") { model.closePlanSession() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }
}
