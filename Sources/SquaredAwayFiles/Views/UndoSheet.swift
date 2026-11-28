import SquaredAwayCore
import SwiftUI

/// Confirmation before undo (lists exactly what will be restored), then the UndoReport.
struct UndoSheet: View {
    let model: AppModel

    var body: some View {
        Group {
            if let s = model.undoSession {
                switch s.phase {
                case .checking:
                    VStack(spacing: 12) {
                        ProgressView().accessibilityLabel("Checking")
                        Text("Checking what can be put back\u{2026}")
                        Button("Cancel", role: .cancel) { model.closeUndo() }.keyboardShortcut(.cancelAction)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .confirm: confirm(s)
                case .working:
                    VStack(spacing: 12) {
                        ProgressView().accessibilityLabel("Undoing")
                        Text("Restoring\u{2026}")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .finished(let report): finished(report)
                case .failed(let msg):
                    VStack(spacing: 12) {
                        Label("Undo failed", systemImage: "xmark.octagon.fill").font(.title2).foregroundStyle(.red)
                        Text(msg).foregroundStyle(.secondary)
                        Button("Close") { model.closeUndo() }.keyboardShortcut(.defaultAction)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .frame(minWidth: 620, idealWidth: 700, minHeight: 400, idealHeight: 480)
    }

    private static func changes(_ n: Int) -> String { n == 1 ? "1 change" : "\(n) changes" }

    private func confirm(_ s: UndoSession) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Undo \u{201C}\(s.run.ruleSetName)\u{201D}?").font(.title2.weight(.semibold))
                if s.blockedEntries.isEmpty {
                    Text("Applied \(Fmt.date(s.run.date)). \(Self.changes(s.restorable.count)) can be put back, last change first. Nothing is overwritten: if an original spot is taken, that item is skipped.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Applied \(Fmt.date(s.run.date)). \(s.restorable.count) of \(s.entries.count) changes can be put back; \(s.blockedEntries.count) cannot right now. Nothing is overwritten: if an original spot is taken, that item is skipped.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    let groups = s.blockedGroups
                    Label(groups.count == 1
                          ? "Cannot be put back: \(Fmt.homeAbbreviated(groups[0].sentence))" + (groups[0].count > 1 ? " (and \(groups[0].count - 1) more like it)" : "")
                          : "Cannot be put back, for \(groups.count) reasons. Each is shown under its change.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // The preview is a check at one moment, not a promise: undo looks at each item again as it goes.
                Text("Checked just now. Undo checks each one again as it goes.")
                    .font(.caption).foregroundStyle(.tertiary)
                if s.run.completion != .completed {
                    Label(s.run.completion == .cancelled
                          ? "This run was cancelled part way. Only the finished part is listed."
                          : "This run needs recovery. Only changes \(AppInfo.name) can prove are listed; others are left alone.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            Divider()
            List(s.entries) { e in
                let why = s.blocked[e.id]
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: why == nil ? "arrow.uturn.backward" : "exclamationmark.triangle.fill")
                        .foregroundStyle(why == nil ? Color.accentColor : Color.orange)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.undoSummary).lineLimit(2)
                        if let why { Text(Fmt.homeAbbreviated(why)).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(why.map { "\(e.undoSummary). Cannot be put back: \(Fmt.homeAbbreviated($0))" } ?? e.undoSummary)
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.closeUndo() }.keyboardShortcut(.cancelAction)
                Button("Undo \(Self.changes(s.restorable.count))") { model.confirmUndo() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(s.restorable.isEmpty)
            }
            .padding()
        }
    }

    private func finished(_ r: UndoReport) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Undo finished").font(.title2.weight(.semibold))
                HStack(spacing: 14) {
                    Label("\(r.restored) restored", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Label("\(r.skipped.count) could not be restored", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(r.skipped.isEmpty ? Color.secondary : Color.orange)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
                if !r.removedFolders.isEmpty {
                    // Nothing disappears without a word: empty folders the run had created go back to the Trash.
                    VStack(alignment: .leading, spacing: 2) {
                        Label(r.removedFolders.count == 1 ? "Also moved one empty folder to the Trash:" : "Also moved \(r.removedFolders.count) empty folders to the Trash:",
                              systemImage: "trash")
                        ForEach(r.removedFolders, id: \.self) { Text($0.abbreviatedPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            Divider()
            if r.skipped.isEmpty, r.restored == 0 {
                ContentUnavailableView("Nothing Was Changed", systemImage: "equal.circle",
                                       description: Text("This run had nothing left to undo. It may already have been undone."))
            } else if r.skipped.isEmpty {
                ContentUnavailableView("Everything Was Restored", systemImage: "checkmark.seal")
            } else {
                List(r.skipped) { e in
                    VStack(alignment: .leading) {
                        Text(e.undoSummary)
                        if let m = e.message { Text(m).font(.caption).foregroundStyle(.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { model.closeUndo() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }
}
