// DEBUG builds only (C-001): a shipped file-moving app must not be drivable by an environment variable.
#if DEBUG
import AppKit
import ArborCore
import Quartz
import SwiftUI

/// Development only. Inert unless ARBOR_DEMO is set. Scripts the UI and renders the app's own
/// windows to PNG (no screen-recording permission needed), so the UI can be checked headless.
///
///   ARBOR_DEMO="wait 2; snap tree; expand Photos; select Report.pdf; snap inspector; preview; snap preview;
///               apply; wait 4; snap result; close; undo; snap undo-confirm; confirm; wait 2; snap undone;
///               close; rules; snap rules; quit"
///   ARBOR_SNAPSHOT_DIR=/some/dir   (default: the current directory)
@MainActor
enum DemoDriver {
    static func runIfRequested(model: AppModel) {
        guard let script = ProcessInfo.processInfo.environment["ARBOR_DEMO"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)   // lines appear at once even when piped
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ARBOR_SNAPSHOT_DIR"] ?? FileManager.default.currentDirectoryPath)
        let steps = script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        Task {
            var smokeRoot: URL?
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            for step in steps {
                let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
                let arg = parts.count > 1 ? parts[1] : ""
                switch parts[0] {
                case "wait": try? await Task.sleep(nanoseconds: UInt64((Double(arg) ?? 1) * 1e9))
                case "snap": snap(dir.appendingPathComponent(arg.isEmpty ? "snap" : arg))
                case "expand": model.tree.debugExpand(named: arg)
                case "select": model.tree.debugSelect(named: arg)
                case "root": if let r = model.roots.first(where: { $0.lastPathComponent == arg }) { model.select(.root(r)) }
                case "sort": model.sort = TreeSort(rawValue: arg) ?? .name
                case "preview": model.previewActiveRuleSet()
                case "trash": model.trashSelection()
                case "rename": if let n = model.selectedNode { model.requestRename(n, to: arg) }
                case "apply": model.apply()
                case "close": model.closePlanSession(); model.closeUndo(); model.editingRuleSet = nil
                case "undo": model.requestUndoLastRun()
                case "confirm": model.confirmUndo()
                case "rules": model.editActiveRuleSet()
                case "settings": NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                case "snapview":
                    let size = arg == "sidebar" ? CGSize(width: 240, height: 560) : CGSize(width: 520, height: 520)
                    let view: AnyView = arg == "sidebar" ? AnyView(SidebarView(model: model)) : AnyView(AboutView())
                    snapView(view, size: size, to: dir.appendingPathComponent("view-\(arg).png"))
                case "maketree": smokeRoot = await makeSmokeTree(model: model)
                case "smokerules": await saveSmokeRules(model: model)
                case "mutate":      // change the temp tree behind an open preview (never outside it)
                    if let r = smokeRoot {
                        try? FileManager.default.moveItem(at: r.appendingPathComponent("a.pdf"), to: r.appendingPathComponent("a-moved.pdf"))
                        try? Data("new".utf8).write(to: r.appendingPathComponent("fresh.pdf"))
                    }
                case "revalidate": model.revalidatePreview()
                case "refresh": model.refreshPreview()
                case "state": print("demo: state stale=\(model.planSession?.stale ?? "no") pending=\(String(describing: model.pending)) items=\(model.planSession?.plan.items.count ?? -1)")
                case "lsroot": if let r = smokeRoot { print("demo: files " + listing(r)) }
                case "dump": print("demo: rows " + model.tree.debugRows().joined(separator: " | "))
                case "quicklook": model.tree.debugQuickLook()
                case "drop":
                    let p = arg.components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) }
                    if p.count == 2 { print("demo: drop \(model.tree.debugDrop(named: p[0], onto: p[1]))") }
                case "quit": NSApp.terminate(nil)
                default: print("demo: unknown step \(step)")
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
        }
    }

    /// A disposable tree in the system temp folder, added as a root. The only real files the driver touches.
    private static func makeSmokeTree(model: AppModel) async -> URL? {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("SquaredAwaySmoke-\(UUID().uuidString)", isDirectory: true)
        let files = ["a.pdf": "A", "b.PDF": "B", "notes.txt": "N", "IMG_1.jpg": "J", "sub/c.pdf": "C", "Keep Me.md": "K"]
        do {
            for (rel, text) in files {
                let u = root.appendingPathComponent(rel)
                try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(text.utf8).write(to: u)
            }
            try await model.engine.roots.addRoot(root)
            let canonical = root.resolvingSymlinksInPath()
            model.roots.append(canonical)
            model.select(.root(canonical))
            print("demo: smoke root \(canonical.path)")
            return canonical
        } catch {
            print("demo: maketree failed: \(error)")
            return nil
        }
    }

    private static func saveSmokeRules(model: AppModel) async {
        let set = RuleSet(name: "Smoke", rules: [
            Rule(name: "PDFs", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "Docs/{ext}")),
            Rule(name: "Tag photos", conditions: [.extensionIn(["jpg"])], action: .addTag("Review")),
            Rule(name: "Rename notes", conditions: [.nameContains("notes")], action: .rename(template: "{name}-old.{ext}")),
        ])
        model.saveRuleSet(set)
        try? await Task.sleep(nanoseconds: 500_000_000)
    }

    private static func listing(_ root: URL) -> String {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.tagNamesKey]) else { return "" }
        var out: [String] = []
        for case let u as URL in e {
            let rel = String(u.path.dropFirst(root.path.count + 1))
            let tags = (try? u.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
            out.append(rel + (tags.isEmpty ? "" : "{\(tags.joined(separator: ","))}"))
        }
        return out.sorted().joined(separator: " | ")
    }

    private static func snapView(_ view: AnyView, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func snap(_ base: URL) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil && $0.frame.width > 50 }
        for (i, w) in windows.enumerated() {
            guard let view = w.contentView?.superview ?? w.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = windows.count == 1 ? base.appendingPathExtension("png") : URL(fileURLWithPath: base.path + "-\(i).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("demo: wrote \(url.path) (\(w.title))")
        }
    }
}

extension TreeController {
    func debugExpand(named name: String) {
        guard let ov = outlineView else { return }
        for row in 0..<ov.numberOfRows {
            if let item = ov.item(atRow: row) as? TreeItem, item.node.name == name { ov.expandItem(item); return }
        }
    }

    func debugSelect(named name: String) {
        guard let ov = outlineView else { return }
        for row in 0..<ov.numberOfRows {
            if let item = ov.item(atRow: row) as? TreeItem, item.node.name == name {
                ov.selectRowIndexes([row], byExtendingSelection: false)
                ov.scrollRowToVisible(row)
                return
            }
        }
    }
}

extension TreeController {
    /// Visible row names, indented by depth, with the size column text.
    func debugRows() -> [String] {
        guard let ov = outlineView else { return [] }
        return (0..<ov.numberOfRows).compactMap { row in
            guard let item = ov.item(atRow: row) as? TreeItem else { return nil }
            return String(repeating: ".", count: ov.level(forRow: row)) + item.node.name + "[" + Fmt.bytes(item.node.size) + "]"
        }
    }

    func debugQuickLook() {
        guard let ov = outlineView else { return }
        ov.toggleQuickLook()
        let panel = QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared() : nil
        print("demo: quicklook visible=\(panel?.isVisible ?? false) items=\(panel.map { ov.numberOfPreviewItems(in: $0) } ?? -1)")
        if panel?.isVisible == true { panel?.orderOut(nil) }
    }

    /// Runs the real validateDrop/acceptDrop with a stand-in for the dragging session. Reports the
    /// operation validateDrop allowed ("move" or "none"); acceptDrop then raises the preview like a real drop.
    func debugDrop(named name: String, onto folder: String) -> String {
        guard let ov = outlineView else { return "no tree" }
        func find(_ n: String) -> TreeItem? {
            for row in 0..<ov.numberOfRows { if let i = ov.item(atRow: row) as? TreeItem, i.node.name == n { return i } }
            return nil
        }
        guard let dragged = find(name), let target = find(folder) else { return "not found" }
        let pb = NSPasteboard(name: NSPasteboard.Name("dev.camozeroday.squaredaway.debugdrag"))
        pb.clearContents()
        pb.setString(dragged.node.id.absoluteString, forType: .arborNode)
        let info = StubDraggingInfo(pasteboard: pb, source: ov)
        let op = outlineView(ov, validateDrop: info, proposedItem: target, proposedChildIndex: NSOutlineViewDropOnItemIndex)
        guard op == .move else { return "none" }
        _ = outlineView(ov, acceptDrop: info, item: target, childIndex: NSOutlineViewDropOnItemIndex)
        return "move"
    }
}

private final class StubDraggingInfo: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard
    let source: Any?
    init(pasteboard: NSPasteboard, source: Any?) { self.pasteboard = pasteboard; self.source = source }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation { get { .default } set {} }
    var animatesToDestination: Bool { get { false } set {} }
    var numberOfValidItemsForDrop: Int { get { 1 } set {} }
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
#endif
