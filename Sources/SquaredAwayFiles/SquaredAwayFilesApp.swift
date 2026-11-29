import AppKit
import SquaredAwayCore
import SwiftUI

@main
struct SquaredAwayFilesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            ContentView(model: appDelegate.model)
                .frame(minWidth: 960, minHeight: 540)
        }
        .defaultSize(width: 1320, height: 780)
        .commands { SquaredAwayCommands(model: appDelegate.model) }

        Settings { SettingsView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) weak var shared: AppDelegate?
    let model = AppModel()

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The bare .build/local/SquaredAwayFiles binary has no bundle; make it a normal foreground app anyway.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        #if DEBUG
        DemoDriver.runIfRequested(model: model)
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// A folder dropped on the Dock icon or opened with "Open With" becomes a root, like the Add Folder panel.
    func application(_ application: NSApplication, open urls: [URL]) {
        model.openFolders(urls)
    }

    /// Release security-scoped access before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Quit used to cancel a running apply without a word. Ask first (AS-021).
        if model.isApplying || model.isUndoing {
            let alert = NSAlert()
            alert.alertStyle = .warning
            if model.isApplying {
                alert.messageText = "A run is still in progress"
                alert.informativeText = "If you quit now, \(AppInfo.name) stops after the item it is on. Changes already made stay made and can be undone; the rest will not happen. Next time you open it, it will tell you what finished."
                alert.addButton(withTitle: "Keep Running")
                alert.addButton(withTitle: "Stop and Quit")
            } else {
                alert.messageText = "An undo is still in progress"
                alert.informativeText = "An undo cannot be stopped half way. Quitting now waits for it to finish first."
                alert.addButton(withTitle: "Keep Running")
                alert.addButton(withTitle: "Wait and Quit")
            }
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        Task {
            await model.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct SquaredAwayCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            // One key, two jobs, named for what it does: undo typing while a text field is active, otherwise
            // undo the last organize run (always behind a confirmation).
            Button("Undo Last Run\u{2026}") { model.undoCommand() }
                .keyboardShortcut("z")
            Button("Redo Typing") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .newItem) {
            Button("Add Folder\u{2026}") { model.addFolders() }
                .keyboardShortcut("o")
                .disabled(model.isBusy)
            Button("New Rule Set") { model.newRuleSet() }
                .disabled(model.isBusy)
            Button("Import Rule Set\u{2026}") { model.importRuleSet() }
                .disabled(model.isBusy)
        }
        CommandMenu("Organize") {
            // U10: off for the same reasons as the toolbar's Preview button (AppModel.previewDisabledReason).
            Button("Preview Rules") { model.previewActiveRuleSet() }
                .keyboardShortcut("r")
                .disabled(model.previewDisabledReason != nil)
            Button("Edit Rules\u{2026}") { model.editActiveRuleSet() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model.isBusy)
            Divider()
            Button("Rename Selected Item") { model.tree.beginRename() }
                .disabled(model.isBusy)
            Button("Move to Trash\u{2026}") { model.trashCommand() }
                .keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Button("Undo Last Run\u{2026}") { model.requestUndoLastRun() }
                .disabled(model.isBusy)
        }
        CommandGroup(after: .toolbar) {
            Picker("Sort By", selection: Binding(get: { model.sort }, set: { model.sort = $0 })) {
                ForEach(TreeSort.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Ascending", isOn: Binding(get: { model.sortAscending }, set: { model.sortAscending = $0 }))
            Divider()
        }
    }
}
