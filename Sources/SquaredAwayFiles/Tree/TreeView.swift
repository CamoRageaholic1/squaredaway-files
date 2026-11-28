import AppKit
import SquaredAwayCore
import Quartz
import SwiftUI

/// The tree is an NSOutlineView: it stays smooth on a 50,000-row folder, and arrow-key
/// expand/collapse, type-select and drag and drop come with it.
struct TreeView: NSViewRepresentable {
    let controller: TreeController

    func makeNSView(context: Context) -> NSScrollView {
        let ov = SquaredAwayOutlineView()
        ov.controller = controller
        ov.headerView = NSTableHeaderView()
        ov.usesAlternatingRowBackgroundColors = true
        ov.allowsMultipleSelection = false
        ov.allowsColumnReordering = false
        ov.autosaveExpandedItems = false
        ov.style = .inset
        ov.rowSizeStyle = .default
        // Fixed row height: automatic row heights make AppKit measure rows, which froze the main thread for seconds on a
        // folder with 100,000 files (S16). Every row here is one line of the same font.
        ov.usesAutomaticRowHeights = false
        ov.rowHeight = 24
        ov.setAccessibilityLabel("File tree")
        ov.setAccessibilityHelp("Arrow keys expand and collapse. Space opens Quick Look. Return renames. Command-Delete moves to the Trash after a preview.")

        func column(_ id: NSUserInterfaceItemIdentifier, _ title: String, _ width: CGFloat, sortKey: String?) -> NSTableColumn {
            let c = NSTableColumn(identifier: id)
            c.title = title
            c.width = width
            c.minWidth = 60
            if let sortKey { c.sortDescriptorPrototype = NSSortDescriptor(key: sortKey, ascending: true) }
            return c
        }
        let name = column(TreeColumns.name, "Name", 320, sortKey: "name")
        name.minWidth = 160
        ov.addTableColumn(name)
        ov.addTableColumn(column(TreeColumns.size, "Size", 90, sortKey: "size"))
        ov.addTableColumn(column(TreeColumns.items, "Items", 70, sortKey: nil))
        ov.addTableColumn(column(TreeColumns.date, "Modified", 170, sortKey: "date"))
        ov.outlineTableColumn = name
        ov.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        ov.dataSource = controller
        ov.delegate = controller
        ov.registerForDraggedTypes([.squaredAwayNode])
        ov.setDraggingSourceOperationMask(.move, forLocal: true)
        ov.setDraggingSourceOperationMask([], forLocal: false)   // never drag out to other apps
        ov.target = ov
        ov.doubleAction = #selector(SquaredAwayOutlineView.toggleSelected(_:))
        ov.menu = ov.makeContextMenu()
        controller.outlineView = ov
        controller.syncSortIndicator()

        let scroll = NSScrollView()
        scroll.documentView = ov
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        DispatchQueue.main.async { ov.window?.makeFirstResponder(ov) }
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}

final class SquaredAwayOutlineView: NSOutlineView, QLPreviewPanelDataSource, QLPreviewPanelDelegate, NSMenuDelegate {
    weak var controller: TreeController?

    private var selectedNode: FileNode? { selectedRow >= 0 ? controller?.node(atRow: selectedRow) : nil }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 49 where mods.isEmpty:            // space
            toggleQuickLook()
        case 36 where mods.isEmpty, 76 where mods.isEmpty:   // return, enter
            controller?.beginRename()
        default:
            super.keyDown(with: event)
        }
    }

    @objc func toggleSelected(_ sender: Any?) {
        guard clickedRow >= 0, let item = item(atRow: clickedRow) else { return }
        if isExpandable(item) {
            let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            if isItemExpanded(item) { (animate ? animator() : self).collapseItem(item) } else { (animate ? animator() : self).expandItem(item) }
        } else {
            toggleQuickLook()
        }
    }

    // MARK: Context menu

    func makeContextMenu() -> NSMenu {
        let m = NSMenu()
        m.delegate = self
        return m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard clickedRow >= 0 else { return }
        if clickedRow != selectedRow { selectRowIndexes([clickedRow], byExtendingSelection: false) }
        menu.addItem(withTitle: "Open Quick Look Panel", action: #selector(quickLookAction(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Rename", action: #selector(renameAction(_:)), keyEquivalent: "").target = self
        if let node = selectedNode, FileManager.default.fileExists(atPath: node.url.path) {
            menu.addItem(withTitle: "Show in Finder", action: #selector(revealAction(_:)), keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Move to Trash\u{2026}", action: #selector(trashAction(_:)), keyEquivalent: "").target = self
    }

    @objc private func quickLookAction(_ sender: Any?) { toggleQuickLook() }
    @objc private func renameAction(_ sender: Any?) { controller?.beginRename() }
    @objc private func trashAction(_ sender: Any?) { if let n = selectedNode { controller?.onTrash?(n) } }
    @objc private func revealAction(_ sender: Any?) {
        if let n = selectedNode { NSWorkspace.shared.activateFileViewerSelecting([n.url]) }
    }

    // MARK: Quick Look

    /// iCloud placeholders are never previewed: reading one starts a download.
    private var previewableURL: URL? {
        guard let n = selectedNode, !n.isICloudPlaceholder, n.kind != .symlink else { return nil }
        return n.url
    }

    func toggleQuickLook() {
        let panel = QLPreviewPanel.shared()!
        if QLPreviewPanel.sharedPreviewPanelExists(), panel.isVisible {
            panel.orderOut(nil)
        } else if previewableURL != nil {
            panel.makeKeyAndOrderFront(nil)
        } else {
            NSSound.beep()
        }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self; panel.delegate = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil; panel.delegate = nil }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewableURL == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { previewableURL as NSURL? }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        // Arrow keys keep moving through the tree while the panel is up.
        if event.type == .keyDown, [125, 126].contains(event.keyCode) { keyDown(with: event); return true }
        return false
    }
}
