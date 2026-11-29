import AppKit
import SquaredAwayCore
import Quartz
import UniformTypeIdentifiers

enum TreeSort: String, CaseIterable, Identifiable {
    case name, size, date
    var id: String { rawValue }
    var label: String { switch self { case .name: return "Name"; case .size: return "Size"; case .date: return "Modified" } }
}

/// One row. A class because NSOutlineView keys rows by object identity.
@MainActor
final class TreeItem: NSObject {
    var node: FileNode
    var children: [TreeItem]?          // nil = not loaded yet
    var isLoading = false
    var summaryIsFinal = false
    weak var parent: TreeItem?
    init(node: FileNode, parent: TreeItem?) { self.node = node; self.parent = parent }
}

struct TreeHighlight {
    var blocked: Bool
    var detail: String
}

extension NSPasteboard.PasteboardType {
    static let squaredAwayNode = NSPasteboard.PasteboardType("dev.camozeroday.squaredawayfiles.node")
}

/// Data source and delegate for the tree. Loads one level at a time through
/// `scanner.children(of:)` and streams folder summaries, at most a few at once.
@MainActor
final class TreeController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
    let scanner: any TreeScanning
    weak var outlineView: SquaredAwayOutlineView?

    private(set) var rootURL: URL?
    private var top: [TreeItem] = []
    private var rootLoaded = false
    private var byURL: [URL: TreeItem] = [:]
    private var generation = 0
    private var highlights: [URL: TreeHighlight] = [:]
    private var sort: TreeSort = .name
    private var ascending = true
    var autoSummarize = true

    private var pendingSummaries: [URL] = []
    private var runningSummaries: [URL: Task<Void, Never>] = [:]
    private let maxConcurrentSummaries = 3

    var onSelect: ((FileNode?) -> Void)?
    var onRename: ((FileNode, String) -> Void)?
    var onTrash: ((FileNode) -> Void)?
    var onDropMove: ((FileNode, URL) -> Void)?
    var onError: ((String) -> Void)?
    /// Called when the loading state of the root changes (for a spinner).
    var onLoadingChange: ((Bool) -> Void)?
    /// U13(a): called with true when the root has been read and holds nothing, so the window can say so.
    var onRootEmptyChange: ((Bool) -> Void)?
    /// The user clicked a column header.
    var onSortChange: ((TreeSort, Bool) -> Void)?

    init(scanner: any TreeScanning) { self.scanner = scanner }

    // MARK: Root

    func setRoot(_ url: URL?) {
        cancelAllSummaries()
        generation += 1
        rootURL = url
        top = []; byURL = [:]; rootLoaded = false
        onRootEmptyChange?(false)
        outlineView?.reloadData()
        onSelect?(nil)
        guard let url else { return }
        let gen = generation
        onLoadingChange?(true)
        Task {
            defer { if gen == generation { onLoadingChange?(false) } }
            do {
                let nodes = try await scanner.children(of: url)
                guard gen == generation else { return }
                let items = await orderedItems(nodes, parent: nil)
                guard gen == generation else { return }
                top = items
                onRootEmptyChange?(items.isEmpty)
                top.forEach { byURL[$0.node.id] = $0 }
                rootLoaded = true
                outlineView?.reloadData()
                queueSummaries(for: top)
            } catch {
                guard gen == generation else { return }
                onError?(error.localizedDescription)
            }
        }
    }

    /// Re-reads every loaded level after an apply or undo, keeping expansion and selection.
    func refresh() {
        guard let root = rootURL, let ov = outlineView else { setRoot(rootURL); return }
        let expanded = byURL.values.filter { ov.isItemExpanded($0) }.map(\.node.id)
            .sorted { $0.pathComponents.count < $1.pathComponents.count }
        let selected = (ov.item(atRow: ov.selectedRow) as? TreeItem)?.node.id
        cancelAllSummaries()
        generation += 1
        let gen = generation
        Task {
            do {
                let nodes = try await scanner.children(of: root)
                guard gen == generation else { return }
                let items = await orderedItems(nodes, parent: nil)
                guard gen == generation else { return }
                byURL = [:]
                top = items
                onRootEmptyChange?(items.isEmpty)
                top.forEach { byURL[$0.node.id] = $0 }
                ov.reloadData()
                for url in expanded {
                    guard gen == generation, let item = byURL[url] else { continue }
                    await load(item, gen: gen)
                    ov.expandItem(item)
                }
                queueSummaries(for: top)
                if let selected, let item = byURL[selected] {
                    let row = ov.row(forItem: item)
                    if row >= 0 { ov.selectRowIndexes([row], byExtendingSelection: false); ov.scrollRowToVisible(row) }
                } else {
                    onSelect?(nil)
                }
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    private func load(_ item: TreeItem, gen: Int) async {
        guard item.children == nil, !item.isLoading else { return }
        item.isLoading = true
        defer { item.isLoading = false }
        do {
            let nodes = try await scanner.children(of: item.node.url)
            guard gen == generation else { return }
            let kids = await orderedItems(nodes, parent: item)
            guard gen == generation else { return }
            kids.forEach { byURL[$0.node.id] = $0 }
            item.children = kids
            outlineView?.reloadItem(item, reloadChildren: true)
        } catch {
            guard gen == generation else { return }
            item.children = []
            onError?(error.localizedDescription)
        }
    }

    // MARK: Sort and highlights

    func setSort(_ s: TreeSort, ascending a: Bool) {
        guard s != sort || a != ascending else { return }
        sort = s; ascending = a
        top = sorted(top)
        for item in byURL.values where item.children != nil { item.children = sorted(item.children!) }
        outlineView?.reloadData()
        syncSortIndicator()
    }

    func syncSortIndicator() {
        guard let ov = outlineView else { return }
        let key: String = sort == .name ? "name" : sort == .size ? "size" : "date"
        let desc = NSSortDescriptor(key: key, ascending: ascending)
        if ov.sortDescriptors.first != desc { ov.sortDescriptors = [desc] }
    }

    private func sorted(_ items: [TreeItem]) -> [TreeItem] {
        let sort = self.sort, ascending = self.ascending
        return items.sorted { Self.isOrdered($0.node, $1.node, sort, ascending) }
    }

    nonisolated static func isOrdered(_ a: FileNode, _ b: FileNode, _ sort: TreeSort, _ ascending: Bool) -> Bool {
        let r: Bool
        switch sort {
        case .name:
            r = a.name.localizedStandardCompare(b.name) == .orderedAscending
        case .size:
            let sa = a.size ?? -1, sb = b.size ?? -1
            r = sa == sb ? a.name.localizedStandardCompare(b.name) == .orderedAscending : sa < sb
        case .date:
            let da = a.modified ?? .distantPast, db = b.modified ?? .distantPast
            r = da == db ? a.name.localizedStandardCompare(b.name) == .orderedAscending : da < db
        }
        return ascending ? r : !r
    }

    /// Sorts a freshly loaded level OFF the main thread (a locale-aware sort of 100,000 names takes about a second),
    /// then wraps the result in rows on the main thread.
    private func orderedItems(_ nodes: [FileNode], parent: TreeItem?) async -> [TreeItem] {
        let sort = self.sort, ascending = self.ascending
        let ordered = nodes.count < 2_000 ? nodes.sorted { Self.isOrdered($0, $1, sort, ascending) }
            : await Task.detached(priority: .userInitiated) { nodes.sorted { Self.isOrdered($0, $1, sort, ascending) } }.value
        return ordered.map { TreeItem(node: $0, parent: parent) }
    }

    func setHighlights(_ plan: Plan?) {
        highlights = [:]
        for item in plan?.items ?? [] {
            let dest = item.op.destination.map { " \u{2192} " + $0.path.abbreviatedPath } ?? ""
            let issue = item.issues.first.map { " (\($0.text))" } ?? ""
            highlights[item.op.source] = TreeHighlight(blocked: item.isBlocked, detail: item.op.verb + dest + issue)
        }
        guard let ov = outlineView else { return }
        let visible = ov.rows(in: ov.visibleRect)
        ov.reloadData(forRowIndexes: IndexSet(integersIn: visible.location..<(visible.location + visible.length)),
                      columnIndexes: IndexSet(integersIn: 0..<ov.numberOfColumns))
    }

    // MARK: Summaries (live, cancellable)

    private func queueSummaries(for items: [TreeItem]) {
        guard autoSummarize else { return }
        for item in items where item.node.kind == .folder && !item.summaryIsFinal {
            let url = item.node.id
            if runningSummaries[url] == nil, !pendingSummaries.contains(url) { pendingSummaries.append(url) }
        }
        pumpSummaries()
    }

    private func pumpSummaries() {
        while runningSummaries.count < maxConcurrentSummaries, !pendingSummaries.isEmpty {
            let url = pendingSummaries.removeFirst()
            let gen = generation
            runningSummaries[url] = Task { [weak self] in
                guard let self else { return }
                do {
                    for try await s in self.scanner.summarize(url) {
                        guard gen == self.generation, let item = self.byURL[url] else { break }
                        item.node.size = s.totalSize
                        item.node.itemCount = s.itemCount
                        item.summaryIsFinal = s.isFinal
                        self.reloadRow(item)
                        if self.sort == .size { self.scheduleResort(parentOf: item) }
                    }
                } catch {}
                if gen == self.generation {
                    self.runningSummaries[url] = nil
                    self.pumpSummaries()
                }
            }
        }
    }

    /// Cancels summaries for everything below `url` (a folder collapsed).
    private func cancelSummaries(under url: URL) {
        let prefix = url.standardizedFileURL.path + "/"
        pendingSummaries.removeAll { $0.standardizedFileURL.path.hasPrefix(prefix) }
        for (u, t) in runningSummaries where u.standardizedFileURL.path.hasPrefix(prefix) {
            t.cancel(); runningSummaries[u] = nil
        }
        pumpSummaries()
    }

    private func cancelAllSummaries() {
        resortTask?.cancel(); resortTask = nil
        pendingParents = []; pendingTop = false
        pendingSummaries = []
        runningSummaries.values.forEach { $0.cancel() }
        runningSummaries = [:]
    }

    private func reloadRow(_ item: TreeItem) {
        guard let ov = outlineView else { return }
        let row = ov.row(forItem: item)
        guard row >= 0 else { return }
        ov.reloadData(forRowIndexes: [row], columnIndexes: IndexSet(integersIn: 0..<ov.numberOfColumns))
    }

    // Live re-sort by size. Sizes stream in row by row; re-sorting on every update would make rows jump
    // under the pointer, so changes are coalesced: one pass at most every 0.4 s per tree, and the selection
    // stays on the same item.
    private var pendingParents: [TreeItem] = []
    private var pendingTop = false
    private var resortTask: Task<Void, Never>?

    private func scheduleResort(parentOf item: TreeItem) {
        if let p = item.parent {
            if !pendingParents.contains(where: { $0 === p }) { pendingParents.append(p) }
        } else {
            pendingTop = true
        }
        guard resortTask == nil else { return }
        let gen = generation
        resortTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self else { return }
            self.resortTask = nil
            if gen == self.generation { self.flushResorts() }
        }
    }

    private func flushResorts() {
        guard let ov = outlineView, sort == .size else { pendingParents = []; pendingTop = false; return }
        let selected = (ov.item(atRow: ov.selectedRow) as? TreeItem)?.node.id
        if pendingTop {
            top = sorted(top)
            ov.reloadItem(nil, reloadChildren: true)
        }
        for p in pendingParents where ov.isItemExpanded(p) || p.children != nil {
            p.children = p.children.map(sorted)
            ov.reloadItem(p, reloadChildren: true)
        }
        pendingParents = []; pendingTop = false
        if let selected, let item = byURL[selected] {
            let row = ov.row(forItem: item)
            if row >= 0, ov.selectedRow != row { ov.selectRowIndexes([row], byExtendingSelection: false) }
        }
    }

    // MARK: NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item = item as? TreeItem else { return top.count }
        if let kids = item.children { return kids.count }
        Task { await load(item, gen: generation) }
        return 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item = item as? TreeItem else { return top[index] }
        return item.children![index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? TreeItem)?.node.isExpandable ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let d = outlineView.sortDescriptors.first, let key = d.key else { return }
        let s: TreeSort = key == "size" ? .size : key == "date" ? .date : .name
        if s != sort || d.ascending != ascending { onSortChange?(s, d.ascending) }
    }

    // MARK: Drag and drop (inside the tree only; every drop becomes a previewed plan)

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let item = item as? TreeItem else { return nil }
        let pb = NSPasteboardItem()
        pb.setString(item.node.id.absoluteString, forType: .squaredAwayNode)
        return pb
    }

    private func draggedItem(_ info: NSDraggingInfo) -> TreeItem? {
        guard let s = info.draggingPasteboard.string(forType: .squaredAwayNode), let url = URL(string: s) else { return nil }
        return byURL[url]
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?,
                     proposedChildIndex index: Int) -> NSDragOperation {
        guard info.draggingSource as? NSOutlineView === outlineView, let dragged = draggedItem(info) else { return [] }
        var target = item as? TreeItem
        // Dropping between rows means "into that row's folder".
        if index != NSOutlineViewDropOnItemIndex || (target != nil && target!.node.kind != .folder) {
            if let t = target, t.node.kind != .folder { target = t.parent }
            outlineView.setDropItem(target, dropChildIndex: NSOutlineViewDropOnItemIndex)
        }
        let destURL = target?.node.url ?? rootURL
        guard let destURL else { return [] }
        let name = dragged.node.name
        if dragged.node.url.deletingLastPathComponent().standardizedFileURL.path == destURL.standardizedFileURL.path {
            return refuse("\u{201C}\(name)\u{201D} is already in \u{201C}\(destURL.lastPathComponent)\u{201D}.")
        }
        if dragged.node.url == destURL { return refuse("\u{201C}\(name)\u{201D} cannot be moved into itself.") }
        if destURL.standardizedFileURL.path.hasPrefix(dragged.node.url.standardizedFileURL.path + "/") {
            return refuse("A folder cannot be moved into one of its own subfolders.")
        }
        lastRefusal = nil
        return .move
    }

    // A refused drop used to be silent. The reason is remembered while the pointer is over a refused target and
    // reported (once) only if the drag then ENDS without a move, so a drag that merely passes over a row is quiet.
    private var lastRefusal: (message: String, at: Date)?

    private func refuse(_ message: String) -> NSDragOperation {
        lastRefusal = (message, Date())
        return []
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint,
                     operation: NSDragOperation) {
        defer { lastRefusal = nil }
        guard operation.isEmpty, let r = lastRefusal, Date().timeIntervalSince(r.at) < 0.6 else { return }
        NotificationCenter.default.post(name: .squaredAwayDropRefused, object: nil, userInfo: ["message": r.message])
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let dragged = draggedItem(info), let dest = (item as? TreeItem)?.node.url ?? rootURL else { return false }
        onDropMove?(dragged.node, dest)
        return true
    }

    // MARK: NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? TreeItem, let column = tableColumn else { return nil }
        let id = column.identifier
        if id == TreeColumns.name {
            let cell = (outlineView.makeView(withIdentifier: id, owner: self) as? NameCellView) ?? NameCellView(identifier: id)
            cell.configure(item.node, highlight: highlights[item.node.id], delegate: self)
            return cell
        }
        let cell = (outlineView.makeView(withIdentifier: id, owner: self) as? TextCellView) ?? TextCellView(identifier: id)
        let n = item.node
        switch id {
        case TreeColumns.size:
            if n.kind == .symlink { cell.set("--", alignRight: true); break }
            cell.set(n.kind == .folder && !item.summaryIsFinal && n.size != nil ? Fmt.bytes(n.size) + "\u{2026}" : Fmt.bytes(n.size), alignRight: true)
        case TreeColumns.items:
            cell.set(n.kind == .folder ? (n.itemCount.map { $0.formatted() } ?? "--") : "", alignRight: true)
        default:
            cell.set(Fmt.date(n.modified), alignRight: false)
        }
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard let ov = outlineView else { return }
        onSelect?((ov.item(atRow: ov.selectedRow) as? TreeItem)?.node)
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let item = notification.userInfo?["NSObject"] as? TreeItem else { return }
        if let kids = item.children { queueSummaries(for: kids) }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let item = notification.userInfo?["NSObject"] as? TreeItem else { return }
        cancelSummaries(under: item.node.url)
    }

    func node(atRow row: Int) -> FileNode? { (outlineView?.item(atRow: row) as? TreeItem)?.node }

    // MARK: Inline rename (return key). The name only changes after preview and apply.

    private var editingNode: FileNode?

    func beginRename() {
        guard let ov = outlineView, ov.selectedRow >= 0, let item = ov.item(atRow: ov.selectedRow) as? TreeItem,
              let cell = ov.view(atColumn: 0, row: ov.selectedRow, makeIfNecessary: true) as? NameCellView,
              let field = cell.textField else { return }
        editingNode = item.node
        field.isEditable = true
        ov.window?.makeFirstResponder(field)
        if let editor = field.currentEditor() {
            let base = (item.node.name as NSString).deletingPathExtension
            editor.selectedRange = NSRange(location: 0, length: item.node.kind == .folder ? (item.node.name as NSString).length : (base as NSString).length)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            endRename(commit: false, field: control as? NSTextField)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        endRename(commit: true, field: obj.object as? NSTextField)
    }

    private func endRename(commit: Bool, field: NSTextField?) {
        guard let node = editingNode, let field else { return }
        editingNode = nil
        let newName = field.stringValue
        field.stringValue = node.name
        field.isEditable = false
        outlineView?.window?.makeFirstResponder(outlineView)
        if commit, newName != node.name { onRename?(node, newName) }
    }
}

enum TreeColumns {
    static let name = NSUserInterfaceItemIdentifier("name")
    static let size = NSUserInterfaceItemIdentifier("size")
    static let items = NSUserInterfaceItemIdentifier("items")
    static let date = NSUserInterfaceItemIdentifier("date")
}

// MARK: - Cells

@MainActor
enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func icon(for node: FileNode) -> NSImage {
        let ext = (node.name as NSString).pathExtension.lowercased()
        let key = "\(node.kind.rawValue).\(ext)"
        if let i = cache[key] { return i }
        let type: UTType
        switch node.kind {
        case .folder: type = .folder
        case .symlink: type = .aliasFile
        case .package: type = UTType(filenameExtension: ext) ?? .package
        case .file: type = UTType(filenameExtension: ext) ?? .data
        }
        let img = NSWorkspace.shared.icon(for: type)
        cache[key] = img
        return img
    }
}

final class NameCellView: NSTableCellView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let cloud = NSImageView()
    private let status = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        imageView = icon
        textField = label
        label.lineBreakMode = .byTruncatingMiddle
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.isEditable = false
        label.focusRingType = .none
        cloud.image = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "iCloud, not downloaded")
        cloud.contentTintColor = .secondaryLabelColor
        let stack = NSStackView(views: [icon, label, cloud, status])
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16), icon.heightAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    @MainActor
    func configure(_ node: FileNode, highlight: TreeHighlight?, delegate: NSTextFieldDelegate) {
        icon.image = Icons.icon(for: node)
        label.stringValue = node.name
        label.delegate = delegate
        label.isEditable = false
        cloud.isHidden = !node.isICloudPlaceholder
        if let h = highlight {
            status.isHidden = false
            status.image = NSImage(systemSymbolName: h.blocked ? "xmark.octagon.fill" : "arrow.right.circle.fill",
                                   accessibilityDescription: h.blocked ? "Blocked" : "Planned change")
            status.contentTintColor = h.blocked ? .systemRed : .controlAccentColor
            label.textColor = h.blocked ? .systemRed : .controlAccentColor
            toolTip = h.detail
        } else {
            status.isHidden = true
            label.textColor = .labelColor
            toolTip = nil
        }
        var a11y = "\(node.name), \(Fmt.kind(node.kind))"
        if node.kind != .folder { a11y += ", \(Fmt.bytes(node.size))" }
        if node.isICloudPlaceholder { a11y += ", in iCloud, not downloaded" }
        if let h = highlight { a11y += ", \(h.blocked ? "blocked: " : "planned: ")\(h.detail)" }
        setAccessibilityLabel(a11y)
    }
}

final class TextCellView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        textField = label
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ s: String, alignRight: Bool) {
        label.stringValue = s
        label.alignment = alignRight ? .right : .left
    }
}
