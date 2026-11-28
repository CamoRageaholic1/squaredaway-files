import SquaredAwayCore
import Quartz
import SwiftUI

struct InspectorView: View {
    let model: AppModel
    @AppStorage(SettingsKeys.autoPreview) private var autoPreview = false

    var body: some View {
        if let node = model.selectedNode {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PreviewBox(node: node, showNow: autoPreview || model.previewRequestedFor == node.id) {
                        model.previewRequestedFor = node.id
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    Text(node.name).font(.title3.weight(.semibold)).textSelection(.enabled)
                    if let planned = plannedChange(for: node) { plannedView(planned) }
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                        row("Kind", Fmt.kind(node.kind))
                        row("Size", Fmt.bytes(node.size))
                        if node.kind == .folder { row("Contains", Fmt.count(node.itemCount)) }
                        row("Modified", Fmt.date(node.modified))
                        row("Where", node.url.deletingLastPathComponent().path.abbreviatedPath)
                        if node.isICloudPlaceholder { row("iCloud", "Not downloaded; never read by \(AppInfo.name)") }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tags").font(.headline)
                        if node.tags.isEmpty {
                            Text("No tags").foregroundStyle(.secondary)
                        } else {
                            FlowTags(tags: node.tags)
                        }
                    }
                }
                .padding()
            }
        } else {
            ContentUnavailableView("No Selection", systemImage: "sidebar.right",
                                   description: Text("Select an item in the tree to see its details."))
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled).lineLimit(3)
        }
    }

    private func plannedChange(for node: FileNode) -> PlanItem? {
        model.planSession?.plan.items.first { $0.op.source == node.url }
    }

    private func plannedView(_ item: PlanItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(item.op.verb + " (\(item.ruleName))", systemImage: item.op.symbol).font(.headline)
            if let d = item.op.destination { Text(d.path.abbreviatedPath).font(.callout).textSelection(.enabled) }
            ForEach(item.issues, id: \.self) { i in
                Label(i.text, systemImage: i.symbol).foregroundStyle(i.color).font(.callout)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.1)))
        .accessibilityElement(children: .combine)
    }
}

struct FlowTags: View {
    let tags: [String]
    var body: some View {
        HStack {
            ForEach(tags, id: \.self) { t in
                Text(t).font(.callout)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tags: \(tags.joined(separator: ", "))")
    }
}

/// The file-type icon, and a Quick Look preview of real files once asked for (or always, by setting): a
/// downloaded tree is hostile input, and arrow-keying through it must not hand every file to a generator.
/// Placeholders and links are never previewed.
struct PreviewBox: View {
    let node: FileNode
    let showNow: Bool
    let onRequest: () -> Void

    private var canPreview: Bool {
        !node.isICloudPlaceholder && node.kind != .symlink && FileManager.default.fileExists(atPath: node.url.path)
    }

    var body: some View {
        if canPreview, showNow {
            QuickLookView(url: node.url)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Preview of \(node.name)")
        } else if canPreview {
            VStack(spacing: 10) {
                Image(nsImage: Icons.icon(for: node)).resizable().scaledToFit().frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Button("Show Preview", action: onRequest)
                    .accessibilityLabel("Show preview of \(node.name)")
                    .help("Render this file with Quick Look. Space opens the Quick Look panel from the tree.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Image(nsImage: Icons.icon(for: node))
                .resizable().scaledToFit()
                .frame(width: 128, height: 128)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("\(Fmt.kind(node.kind)) icon")
        }
    }
}

struct QuickLookView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .compact)!
        v.shouldCloseWithWindow = false
        v.previewItem = url as NSURL
        return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}
