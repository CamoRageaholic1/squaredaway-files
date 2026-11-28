// DEBUG builds only (C-001): a shipped file-moving app must not be drivable by an environment variable.
#if DEBUG
import AppKit
import ArborCore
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
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ARBOR_SNAPSHOT_DIR"] ?? FileManager.default.currentDirectoryPath)
        let steps = script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        Task {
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
                case "quit": NSApp.terminate(nil)
                default: print("demo: unknown step \(step)")
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
        }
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
#endif
