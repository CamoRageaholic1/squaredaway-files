// DEBUG builds only (C-001): a shipped file-moving app must not be drivable by an environment variable.
#if DEBUG
import AppKit
import SquaredAwayCore
import Quartz
import SwiftUI

/// Development only. Inert unless SQUAREDAWAY_DEMO is set. Scripts the UI and renders the app's own
/// windows to PNG (no screen-recording permission needed), so the UI can be checked headless.
///
///   SQUAREDAWAY_DEMO="wait 2; snap tree; expand Photos; select Report.pdf; snap inspector; preview; snap preview;
///               apply; wait 4; snap result; close; undo; snap undo-confirm; confirm; wait 2; snap undone;
///               close; rules; snap rules; quit"
///   SQUAREDAWAY_SNAPSHOT_DIR=/some/dir   (default: the current directory)
@MainActor
enum DemoDriver {
    static func runIfRequested(model: AppModel) {
        guard let script = ProcessInfo.processInfo.environment["SQUAREDAWAY_DEMO"] else { return }
        setvbuf(stdout, nil, _IOLBF, 0)   // lines appear at once even when piped
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SQUAREDAWAY_SNAPSHOT_DIR"] ?? FileManager.default.currentDirectoryPath)
        let steps = script.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        Task {
            var smokeRoot: URL?
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            for step in steps {
                let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
                let arg = parts.count > 1 ? parts[1] : ""
                switch parts[0] {
                case "wait": try? await Task.sleep(nanoseconds: UInt64((Double(arg) ?? 1) * 1e9))
                case "snap":
                    let bits = arg.split(separator: " ").map(String.init)
                    snap(dir.appendingPathComponent(bits.first ?? "snap"), target: bits.count > 1 ? bits[1] : "", model: model)
                case "bigtree":     // N small files in a temp root and a rule that renames them all (no folder is created)
                    let n = Int(arg) ?? 3000
                    let root = URL(fileURLWithPath: "/private/tmp/SquaredAwayDemo/Big", isDirectory: true)
                    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                    for i in 0..<n { try? Data(count: 8).write(to: root.appendingPathComponent(String(format: "f%05d.txt", i))) }
                    try? await model.engine.roots.addRoot(root)
                    model.roots.append(root.resolvingSymlinksInPath()); model.select(.root(root.resolvingSymlinksInPath()))
                    model.saveRuleSet(RuleSet(name: "Rename all", rules: [Rule(name: "Rename", conditions: [.extensionIn(["txt"])], action: .rename(template: "{name}-x.{ext}"))]))
                    try? await Task.sleep(nanoseconds: 500_000_000)
                case "recoveryundo": model.undoFromRecovery()
                case "undorows": print("demo: undo confirmation phase=\(String(describing: model.undoSession?.phase).prefix(10)) can be put back \(model.undoSession?.restorable.count ?? -1) of \(model.undoSession?.entries.count ?? -1), blocked \(model.undoSession?.blockedEntries.count ?? -1), reasons \(model.undoSession?.blockedReasons ?? [])")
                case "reviewlast": if let r = model.interruptedRun { model.reviewRecovery(r) }
                case "interrupted": print("demo: interrupted run=\(model.interruptedRun.map { "\($0.ruleSetName) completion=\($0.completion.rawValue) done=\($0.entries.filter { $0.outcome == .done }.count) total=\($0.entries.count)" } ?? "none")")
                // ---- load measurements (S16) ----
                case "loadtree":    // N small files in ONE folder, added as a root but not selected yet
                    let n = Int(arg) ?? 100_000
                    let root = URL(fileURLWithPath: "/private/tmp/SquaredAwayDemo/Load", isDirectory: true)
                    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                    let started = loadClock()
                    let payload = Data(count: 8)
                    for i in 0..<n { FileManager.default.createFile(atPath: root.appendingPathComponent(String(format: "f%06d.txt", i)).path, contents: payload) }
                    try? await model.engine.roots.addRoot(root)
                    model.roots.append(root.resolvingSymlinksInPath())
                    // Half of them match: names whose first digit is 0-4.
                    model.saveRuleSet(RuleSet(name: "Half", rules: [Rule(name: "Rename half", conditions: [.nameRegex("^f[0-4]")], action: .rename(template: "{name}-x.{ext}"))]))
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    print("demo: load: created \(n) files in \(loadMs(since: started)) ms")
                case "selectload":
                    loadMark = loadClock(); startStallMonitor()
                    if let r = model.roots.last { model.select(.root(r)) }
                case "waitrows":    // until the tree shows rows and is no longer loading
                    let limit = loadClock() + 120_000_000_000
                    while loadClock() < limit, !(model.tree.debugRows().count > 0 && !model.isLoadingTree) { try? await Task.sleep(nanoseconds: 5_000_000) }
                    print("demo: load: first rows visible after \(loadMs(since: loadMark)) ms (rows=\(model.tree.debugRows().count))")
                case "mark": loadMark = loadClock(); resetStalls()
                case "since": print("demo: load: \(arg) \(loadMs(since: loadMark)) ms")
                case "stalls": reportStalls(arg)
                case "rss": print("demo: load: rss \(residentMB()) MB")
                case "scrollend":
                    let t = loadClock()
                    if let ov = model.tree.outlineView { ov.scrollRowToVisible(ov.numberOfRows - 1) }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    print("demo: load: scroll to the last row took \(loadMs(since: t) - 50) ms")
                case "waitplan":    // until the preview sheet exists
                    let limit = loadClock() + 180_000_000_000
                    while loadClock() < limit, model.planSession == nil { try? await Task.sleep(nanoseconds: 5_000_000) }
                    print("demo: load: preview sheet up after \(loadMs(since: loadMark)) ms with \(model.planSession?.plan.items.count ?? -1) items")
                case "plantime":    // the engine's planning time alone, no UI
                    if let set = model.activeRuleSet, let root = model.selectedRoot {
                        let t = loadClock()
                        let plan = try? await model.engine.planner.plan(ruleSet: set, roots: [root])
                        print("demo: load: engine planning alone took \(loadMs(since: t)) ms for \(plan?.items.count ?? -1) items")
                    }
                case "cancelapply":
                    let t = loadClock()
                    model.cancelApply()
                    let limit = loadClock() + 120_000_000_000
                    while loadClock() < limit, model.isApplying { try? await Task.sleep(nanoseconds: 5_000_000) }
                    var done = -1, completion = "?"
                    switch model.planSession?.phase { case .finished(let r): done = r.entries.filter { $0.outcome == .done }.count; completion = r.completion.rawValue
                    case .cancelled(let r): done = r?.entries.filter { $0.outcome == .done }.count ?? -1; completion = "cancelled"
                    default: break }
                    print("demo: load: cancel took \(loadMs(since: t)) ms to take effect; run is \(completion) with \(done) changes done")
                case "lock": chmod("/private/tmp/SquaredAwayDemo/\(arg)", 0)
                case "unlock": chmod("/private/tmp/SquaredAwayDemo/\(arg)", 0o755)
                case "retry": model.retrySelectedRoot()
                case "reqremove": if let r = model.selectedRoot { model.requestRemoveRoot(r) }
                case "confirmremove": model.confirmRootRemoval()
                case "pendingremove": print("demo: pending removal runs=\(model.pendingRootRemoval?.runCount ?? 0) roots=\(model.roots.count)")
                case "crash": kill(getpid(), SIGKILL)      // a hard kill: no Quit, no cleanup, like a crash or power loss
                case "demotree": await makeDemoTree(model: model, name: arg.isEmpty ? "Downloads" : arg)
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
                    snapView(view, size: size, to: dir.appendingPathComponent(arg == "about" ? "about.png" : "view-\(arg).png"))
                case "maketree": smokeRoot = await makeSmokeTree(model: model)
                case "smokerules": await saveSmokeRules(model: model)
                case "trashrules":   // one rule: a file whose name contains the argument goes to the Trash (sandbox Trash undo check)
                    model.saveRuleSet(RuleSet(name: "Trash probe", rules: [Rule(name: "Trash it", conditions: [.nameContains(arg)], action: .moveToTrash)]))
                    try? await Task.sleep(nanoseconds: 500_000_000)
                case "mutate":      // change the temp tree behind an open preview (never outside it)
                    if let r = smokeRoot {
                        try? FileManager.default.moveItem(at: r.appendingPathComponent("a.pdf"), to: r.appendingPathComponent("a-moved.pdf"))
                        try? Data("new".utf8).write(to: r.appendingPathComponent("fresh.pdf"))
                    }
                case "revalidate": model.revalidatePreview()
                case "refresh": model.refreshPreview()
                case "state": print("demo: state stale=\(model.planSession?.stale ?? "no") pending=\(String(describing: model.pending)) items=\(model.planSession?.plan.items.count ?? -1)")
                case "smokenochange":
                    model.saveRuleSet(RuleSet(name: "NoChange", rules: [
                        Rule(name: "Keep notes name", conditions: [.nameContains("notes")], action: .rename(template: "{name}.{ext}")),
                        Rule(name: "Rename keep", conditions: [.nameContains("Keep")], action: .rename(template: "Kept {name}.{ext}"))]))
                case "postrefusal":
                    NotificationCenter.default.post(name: .squaredAwayDropRefused, object: nil, userInfo: ["message": "\u{201C}a.pdf\u{201D} is already in \u{201C}Docs\u{201D}."])
                case "roots": print("demo: roots n=\(model.roots.count) \(model.roots.map { $0.path }) selected=\(model.selectedRoot?.path ?? "-") rows=\(model.tree.debugRows().count)")
                case "lsselected": print("demo: files " + (model.selectedRoot.map { listing($0) } ?? "<no root>"))
                case "addroot":
                    do { try await model.engine.roots.addRoot(URL(fileURLWithPath: arg)); print("demo: addroot \(arg) ok") }
                    catch { print("demo: addroot \(arg) refused: \(error)") }
                case "scan":
                    do { let n = try await model.engine.scanner.children(of: URL(fileURLWithPath: arg)); print("demo: scan \(arg) ok \(n.count) items") }
                    catch { print("demo: scan \(arg) refused: \(error)") }
                case "where":
                    print("demo: where sandboxed=\(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil) support=\(AppInfo.supportDirectory.path) home=\(NSHomeDirectory())")
                case "lsroot": if let r = smokeRoot { print("demo: files " + listing(r)) }
                case "key": sendKey(arg)
                case "ui": print("demo: ui run=\(model.undoSession?.run.ruleSetName ?? "-") alert=\(model.alert?.title ?? "-") plan=\(model.planSession != nil) undo=\(model.undoSession != nil) editor=\(model.editingRuleSet != nil) phase=\(model.planSession.map { "\($0.phase)" }.map { String($0.prefix(14)) } ?? "-")")
                case "axaudit": await axAudit(tag: arg)
                case "dump": print("demo: rows " + model.tree.debugRows().joined(separator: " | "))
                case "quicklook": model.tree.debugQuickLook()
                case "drop":
                    let p = arg.components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) }
                    if p.count == 2 { print("demo: drop \(model.tree.debugDrop(named: p[0], onto: p[1]))") }
                case "quit":
                    // Only the temp tree this run made, checked by name and location.
                    if let r = smokeRoot, r.lastPathComponent.hasPrefix("SquaredAwaySmoke-"),
                       r.path.hasPrefix(URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path) {
                        try? FileManager.default.removeItem(at: r)
                    }
                    // Runs the app's own shutdown (waits for apply/undo, then releases folder access), then exits. Not
                    // NSApp.terminate: that runs a nested run loop, which deadlocks with the main-actor shutdown task
                    // when called from inside this driver. A real quit (system event) was checked separately.
                    await model.shutdown()
                    exit(0)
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

    /// Walks the live accessibility tree of every visible window and reports interactive elements that have no
    /// label, title or description, plus counts. Same data VoiceOver reads.
    /// Sends a real key event to the key window, so menu shortcuts and default/cancel buttons resolve as for a user.
    /// Spec: "cmd+shift+e", "return", "esc", "space", "tab".
    private static func sendKey(_ spec: String) {
        let parts = spec.lowercased().split(separator: "+").map(String.init)
        let codes: [String: (UInt16, String)] = ["return": (36, "\r"), "esc": (53, "\u{1b}"), "space": (49, " "), "tab": (48, "\t"),
            "e": (14, "e"), "r": (15, "r"), "z": (6, "z"), "n": (45, "n"), "o": (31, "o"), "delete": (51, "\u{7f}")]
        guard let key = parts.last, let (code, chars) = codes[key] else { print("demo: unknown key \(spec)"); return }
        var flags: NSEvent.ModifierFlags = []
        for m in parts.dropLast() {
            switch m { case "cmd": flags.insert(.command); case "shift": flags.insert(.shift); case "opt": flags.insert(.option); case "ctrl": flags.insert(.control); default: break }
        }
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, characters: chars,
                                           charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { return }
        NSApp.sendEvent(event)
        if let up = NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: window?.windowNumber ?? 0, context: nil, characters: chars,
                                     charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) { NSApp.sendEvent(up) }
    }

    // MARK: Load measurement helpers (S16)

    private static var loadMark: UInt64 = 0
    private static var stallTimer: Timer?
    private static var lastTick: UInt64 = 0
    private static var maxStall: UInt64 = 0
    private static var stallsOver100 = 0
    private static var tickCount = 0

    private static func loadClock() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    private static func loadMs(since t: UInt64) -> Int { Int((loadClock() - t) / 1_000_000) }

    /// A 10 ms timer on the main run loop: how late each tick fires is how long the main thread was busy.
    private static func startStallMonitor() {
        guard stallTimer == nil else { resetStalls(); return }
        lastTick = loadClock()
        stallTimer = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
            let now = DispatchTime.now().uptimeNanoseconds
            let gap = now - lastTick
            lastTick = now
            tickCount += 1
            if gap > maxStall { maxStall = gap }
            if gap > 100_000_000 { stallsOver100 += 1 }
        }
    }

    private static func resetStalls() { maxStall = 0; stallsOver100 = 0; tickCount = 0; lastTick = loadClock() }

    private static func reportStalls(_ label: String) {
        print("demo: load: \(label) main thread: longest stall \(maxStall / 1_000_000) ms, \(stallsOver100) stalls over 100 ms, \(tickCount) ticks")
        resetStalls()
    }

    private static func residentMB() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.resident_size / 1_048_576) : -1
    }

    /// Runs on a background thread, like the real accessibility server: SwiftUI's bridge hops to the main thread
    /// to answer, so walking from the main thread itself would deadlock.
    private static func axAudit(tag: String) async {
        let roots: [(String, Any)] = NSApp.windows.filter { $0.isVisible }.compactMap { w in
            w.contentView.map { (w.title.isEmpty ? "(untitled \(type(of: w)))" : w.title, $0) }
        }
        let toolbar = NSApp.windows.compactMap { $0.toolbar }.flatMap { $0.items }
            .map { item -> String in
                let label = (item.view?.accessibilityLabel() ?? "").isEmpty ? item.label : item.view!.accessibilityLabel()!
                return label.isEmpty ? "(unlabeled \(item.itemIdentifier.rawValue))" : label
            }
        let line: String = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: axWalk(tag: tag, roots: roots))
            }
        }
        print(line + " toolbar=[" + toolbar.joined(separator: ", ") + "]")
    }

    private nonisolated static func axWalk(tag: String, roots: [(String, Any)]) -> String {
        let interactive: Set<String> = ["AXButton", "AXCheckBox", "AXPopUpButton", "AXTextField", "AXTextArea", "AXRadioButton",
                                        "AXMenuButton", "AXSlider", "AXComboBox", "AXLink", "AXDisclosureTriangle", "AXSegmentedControl"]
        var total = 0, unlabeled: [String] = [], seen = 0
        var visited = Set<ObjectIdentifier>()
        func text(_ s: String?) -> String { s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        func visit(_ element: Any, depth: Int, window: String) {
            guard depth < 40, seen < 2_500 else { return }
            guard let obj = element as? AnyObject, visited.insert(ObjectIdentifier(obj)).inserted else { return }
            seen += 1
            // Read through the ObjC runtime: SwiftUI may answer with an attributed string where Swift expects String.
            func read(_ name: String) -> String {
                let sel = NSSelectorFromString(name)
                guard let obj = element as? NSObject, obj.responds(to: sel),
                      let value = obj.perform(sel)?.takeUnretainedValue() else { return "" }
                if let a = value as? NSAttributedString { return text(a.string) }
                if let str = value as? String { return text(str) }
                return ""
            }
            let role = read("accessibilityRole").replacingOccurrences(of: "AX", with: "")
            if interactive.contains("AX" + role) {
                total += 1
                let label = read("accessibilityLabel"), title = read("accessibilityTitle")
                let help = read("accessibilityHelp"), value = read("accessibilityValue")
                if label.isEmpty && title.isEmpty && value.isEmpty {
                    var frame = ""
                if let o = element as? NSObject, o.responds(to: NSSelectorFromString("accessibilityFrame")) {
                    let f = (o.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
                    frame = " at \(Int(f.origin.x)),\(Int(f.origin.y)) \(Int(f.width))x\(Int(f.height))"
                }
                unlabeled.append("\(window): AX\(role) '\(read("accessibilityRoleDescription"))' id='\(read("accessibilityIdentifier"))' (help: \(help.isEmpty ? "none" : help))\(frame)")
                }
            }
            let kidsSel = NSSelectorFromString("accessibilityChildren")
            if let obj = element as? NSObject, obj.responds(to: kidsSel),
               let kids = obj.perform(kidsSel)?.takeUnretainedValue() as? [Any] {
                for k in kids { visit(k, depth: depth + 1, window: window) }
            }
        }
        for (name, root) in roots { visit(root, depth: 0, window: name) }
        return "demo: axaudit[\(tag)] nodes=\(seen) interactive=\(total) unlabeled=\(unlabeled.count)" + (unlabeled.isEmpty ? "" : " :: " + Set(unlabeled).sorted().joined(separator: " | "))
    }

    private static func findSplitView(in view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView, split.arrangedSubviews.count >= 2 { return split }
        for sub in view.subviews { if let found = findSplitView(in: sub) { return found } }
        return nil
    }

    /// A SwiftUI view rendered offscreen on the window background colour.
    private static func renderedView(_ view: AnyView, size: CGSize) -> NSImage? {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private static func snapView(_ view: AnyView, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static var hiddenForSnapshot: [NSView] = []

    /// Renders the app's own windows to PNG. `target`: "" = every visible window (main as base-N), "main" = the main
    /// window only, "sheet" = the topmost sheet only (written to `base.png`).
    private static func snap(_ base: URL, target: String = "", model: AppModel? = nil) {
        var windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil && $0.frame.width > 50 }
        switch target {
        case "main": windows = windows.filter { $0.sheetParent == nil && $0.canBecomeMain }.prefix(1).map { $0 }
        case "sheet": windows = windows.filter { $0.sheetParent != nil }.suffix(1).map { $0 }
        default: break
        }
        for (i, w) in windows.enumerated() {
            guard let view = w.contentView?.superview ?? w.contentView else { continue }
            solidifyMaterials(in: view)
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            // Parts the window server would normally paint behind translucent views (the sidebar) are left empty by an
            // offscreen render. Put the render over the window's own background colour, in the window's appearance.
            var background = NSColor.windowBackgroundColor
            w.effectiveAppearance.performAsCurrentDrawingAppearance { background = NSColor(cgColor: NSColor.windowBackgroundColor.cgColor) ?? background }
            let composed = NSImage(size: view.bounds.size)
            composed.lockFocus()
            background.setFill()
            NSRect(origin: .zero, size: view.bounds.size).fill()
            rep.draw(in: NSRect(origin: .zero, size: view.bounds.size))
            // The sidebar column renders blank offscreen (its blur is drawn by the window server). Draw the real
            // SidebarView into that column instead; the traffic lights and title bar there are not captured.
            if let model, w.sheetParent == nil, let split = findSplitView(in: view), let column = split.arrangedSubviews.first {
                let rect = split.convert(column.frame, to: view)
                if let image = renderedView(AnyView(SidebarView(model: model)), size: rect.size) { image.draw(in: rect) }
            }
            composed.unlockFocus()
            let png = composed.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
            let url = (windows.count == 1 || !target.isEmpty) ? base.appendingPathExtension("png") : URL(fileURLWithPath: base.path + "-\(i).png")
            try? png?.write(to: url)
            hiddenForSnapshot.forEach { $0.isHidden = false }; hiddenForSnapshot = []
            print("demo: wrote \(url.path) (\(w.title))")
        }
    }

    /// Translucent materials (the sidebar) are drawn by the window server, so an offscreen render of them comes out
    /// blank white. For snapshots only, draw them inside the window instead.
    private static func solidifyMaterials(in view: NSView) {
        for sub in view.subviews where String(describing: type(of: sub)).contains("Backdrop") && !sub.isHidden {
            sub.isHidden = true
            hiddenForSnapshot.append(sub)      // the blur backdrop is drawn by the window server; offscreen it is opaque white
        }
        if let effect = view as? NSVisualEffectView {
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.material = .windowBackground
        }
        for sub in view.subviews { solidifyMaterials(in: sub) }
    }

    /// A tidy demo tree in a fixed neutral place (/private/tmp/SquaredAwayDemo/<name>), added as a root. Folder names
    /// are generic. Destinations the demo rules use already exist, and no rule trashes anything, so applying and
    /// undoing creates no folders and leaves nothing in the real Trash.
    private static func makeDemoTree(model: AppModel, name: String) async {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/private/tmp/SquaredAwayDemo", isDirectory: true).appendingPathComponent(name, isDirectory: true)
        let now = Date()
        func put(_ rel: String, bytes: Int, daysOld: Double) {
            let u = root.appendingPathComponent(rel)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            if bytes <= 1_000_000 { try? Data(count: bytes).write(to: u) }
            else if fm.createFile(atPath: u.path, contents: nil), let h = try? FileHandle(forWritingTo: u) { try? h.truncate(atOffset: UInt64(bytes)); try? h.close() }
            try? fm.setAttributes([.modificationDate: now.addingTimeInterval(-daysOld * 86_400)], ofItemAtPath: u.path)
        }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        if name == "Downloads" {
            put("Report.pdf", bytes: 1_204_000, daysOld: 12)
            put("Invoice-2025-03.pdf", bytes: 245_000, daysOld: 400)
            put("invoice.pdf", bytes: 80_000, daysOld: 5)
            put("notes.txt", bytes: 2_300, daysOld: 2)
            put("Screenshot 2026-11-20 at 18.40.02.png", bytes: 910_000, daysOld: 7)
            put("Archive.zip", bytes: 22_000_000, daysOld: 60)
            put("setup-tool.dmg", bytes: 128_000_000, daysOld: 200)
            put("Documents/PDF/Report.pdf", bytes: 1_100_000, daysOld: 50)        // makes Report.pdf's move blocked
            let month = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now.addingTimeInterval(-90 * 86_400))
            let folder = String(format: "Pictures/%04d-%02d", month.year ?? 0, month.month ?? 0)
            try? fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)   // exists up front
            for (i, n) in ["IMG_0012.JPG", "IMG_0013.jpg", "IMG_0014.jpg"].enumerated() { put(n, bytes: 3_100_000 + i * 90_000, daysOld: 90) }
            for i in 1...14 { put(String(format: "Photos/DSC%04d.jpg", i), bytes: 2_000_000 + i * 41_000, daysOld: Double(20 + i)) }
            put("Projects/site/index.html", bytes: 4_200, daysOld: 20)
            put("Projects/site/style.css", bytes: 1_900, daysOld: 20)
            put("Projects/Site Backup.zip", bytes: 9_800_000, daysOld: 40)
        } else {
            put("scan-001.pdf", bytes: 300_000, daysOld: 30)
        }
        do {
            try await model.engine.roots.addRoot(root)
            let canonical = root.resolvingSymlinksInPath()
            model.roots.append(canonical)
            model.select(.root(canonical))
            if name == "Downloads" {
                model.saveRuleSet(RuleSet(name: "Tidy Downloads", rules: [
                    Rule(name: "Fix the capital I", conditions: [.nameGlob("invoice.pdf")], action: .rename(template: "Invoice.pdf")),
                    Rule(name: "PDFs by type", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "Documents/PDF")),
                    Rule(name: "Tidy screenshots", conditions: [.nameGlob("Screenshot *")], action: .rename(template: "Screenshot {year}-{month}-{day}.{ext}")),
                    Rule(name: "Photos by month", conditions: [.extensionIn(["jpg", "jpeg"])], action: .move(toFolder: "Pictures/{year}-{month}")),
                    Rule(name: "Flag big files", conditions: [.sizeAtLeast(100_000_000)], action: .addTag("Big")),
                ]))
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            print("demo: demo tree ready at \(canonical.path)")
        } catch { print("demo: demotree failed: \(error)") }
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
        pb.setString(dragged.node.id.absoluteString, forType: .squaredAwayNode)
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
