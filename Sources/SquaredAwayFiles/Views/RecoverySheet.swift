import SquaredAwayCore
import SwiftUI

/// "Where are my files?" for a run that ended uncertain: for every item the engine could not prove, where it found
/// the item (by the identity journaled before the step), in one plain sentence. Reading is free of side effects;
/// "Check Again" may settle entries that can now be proven (it writes only the journal, never a file).
struct RecoverySheet: View {
    let model: AppModel

    var body: some View {
        Group {
            if let session = model.recoverySession {
                VStack(spacing: 0) {
                    header(session)
                    Divider()
                    content(session)
                    Divider()
                    footer(session)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(minWidth: 640, idealWidth: 740, minHeight: 420, idealHeight: 520)
    }

    private func header(_ session: RecoverySession) -> some View {
        let done = session.run.entries.filter { $0.outcome == .done }.count
        return VStack(alignment: .leading, spacing: 4) {
            Text("Where are my files?").font(.title2.weight(.semibold))
            Text("A run of \u{201C}\(session.run.ruleSetName)\u{201D} did not finish cleanly. \(done) \(done == 1 ? "change was" : "changes were") made. "
                 + "Nothing is deleted, and nothing was changed by looking.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    @ViewBuilder
    private func content(_ session: RecoverySession) -> some View {
        switch session.phase {
        case .loading:
            VStack(spacing: 10) {
                ProgressView().accessibilityLabel("Looking for your files")
                Text("Looking\u{2026}").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView("Could not look", systemImage: "exclamationmark.triangle",
                                   description: Text("\(message)\n\nNothing was changed. Quit and open \(AppInfo.name) again to try once more."))
        case .loaded(let report):
            if report.items.isEmpty {
                ContentUnavailableView("Every Item Is Where It Should Be", systemImage: "checkmark.seal",
                                       description: Text("Every change in this run is accounted for."))
            } else {
                List(report.items) { RecoveryRow(item: $0) }.listStyle(.inset)
            }
        }
    }

    private func footer(_ session: RecoverySession) -> some View {
        HStack {
            Button("Check Again") { model.checkRecoveryAgain() }
                .help("Looks again. Nothing is moved by looking.")
                .disabled(!isLoaded(session))
            Spacer()
            if session.run.entries.contains(where: { $0.outcome == .done }) {
                Button("Undo the Finished Part\u{2026}") { model.undoFromRecovery() }
                    .help("Reverse the changes that did complete. Items that cannot be proven are left alone.")
            }
            Button("Done") { model.closeRecovery() }.keyboardShortcut(.defaultAction)
        }
        .padding()
    }

    private func isLoaded(_ session: RecoverySession) -> Bool {
        if case .loaded = session.phase { return true } else { return false }
    }
}

private struct RecoveryRow: View {
    let item: RecoveryReport.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.entry.summary).fontWeight(.medium).lineLimit(2)
            Text(Fmt.homeAbbreviated(item.explanation)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(item.places.enumerated()), id: \.offset) { _, place in
                Label(text(place), systemImage: symbol(place)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.middle)
            }
            // canUndoAfterCheck means "Check Again can settle this entry", not "Undo will put something back": for an item
            // still at its original place it settles as "nothing happened", so there is nothing to undo.
            // The engine's "add that folder again" sentences name an action this sheet has no button for. Say where it is.
            // Matched on the sentence because the report has no flag for it; a miss only leaves this one line out.
            if !item.canUndoAfterCheck, item.explanation.localizedCaseInsensitiveContains("add"),
               item.explanation.localizedCaseInsensitiveContains("folder") {
                Label("To add the folder back: close this window, choose Add Folder, then open Where Are My Files? again.",
                      systemImage: "folder.badge.plus").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if item.canUndoAfterCheck {
                if case .original = item.places.first, item.places.count == 1 {
                    Label("Nothing happened to it. Check Again clears this.", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
                } else {
                    Label("Click Check Again. If the item can be confirmed, Undo will put it back with the rest.", systemImage: "arrow.uturn.backward")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private func text(_ place: RecoveryReport.Item.Place) -> String {
        switch place {
        case .original(let p): return "Still where it was: \(p.abbreviatedPath)"
        case .destination(let p): return "At its destination: \(p.abbreviatedPath)"
        case .temporary(let p): return "Under a temporary name: \(p.abbreviatedPath)"
        case .trash(let p): return "In the Trash: \(p.abbreviatedPath)"
        case .notFound: return "Not found in any place it could be"
        }
    }

    private func symbol(_ place: RecoveryReport.Item.Place) -> String {
        switch place {
        case .original: return "folder"
        case .destination: return "arrow.right.circle"
        case .temporary: return "clock"
        case .trash: return "trash"
        case .notFound: return "questionmark.circle"
        }
    }
}
