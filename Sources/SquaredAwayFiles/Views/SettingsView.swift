import AppKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            AboutView().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520)
    }
}

struct GeneralSettings: View {
    @AppStorage(SettingsKeys.defaultSort) private var defaultSort = TreeSort.name.rawValue
    @AppStorage(SettingsKeys.autoSummarize) private var autoSummarize = true
    @AppStorage(SettingsKeys.autoPreview) private var autoPreview = false

    var body: some View {
        Form {
            Picker("Sort the tree by", selection: $defaultSort) {
                ForEach(TreeSort.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: defaultSort) { AppDelegate.shared?.model.sort = TreeSort(rawValue: defaultSort) ?? .name }
            Toggle("Compute folder sizes as folders appear", isOn: $autoSummarize)
                .onChange(of: autoSummarize) { AppDelegate.shared?.model.applySettings() }
            Toggle("Show files with Quick Look in the inspector as I select them", isOn: $autoPreview)
            Text("Off by default: files you did not make are only rendered when you click Quick Look or press Space.")
                .font(.caption).foregroundStyle(.secondary)
            Section("Folder access") {
                Text("\(AppInfo.name) only opens folders you choose. macOS may ask your permission the first time for Desktop, Documents or Downloads: allow it.")
                Text("You do not need Full Disk Access. The one place it helps is looking inside the Trash to show where files are after a run was interrupted; without it, that report says it could not look.")
                HStack {
                    Button("Files and Folders\u{2026}") { PrivacySettings.openFilesAndFolders() }
                    Button("Full Disk Access\u{2026}") { PrivacySettings.openFullDiskAccess() }
                }
                .accessibilityElement(children: .contain)
            }
            .font(.callout).foregroundStyle(.secondary)
            Section("Safety") {
                Label("Every change is shown in a preview before anything moves.", systemImage: "eye")
                Label("Nothing is ever deleted. Removed items go to the Trash.", systemImage: "trash")
                Label("To undo the last run, choose Organize > Undo Last Run. It lists anything it cannot put back.", systemImage: "arrow.uturn.backward")
                Label("Fully offline. No network access, no telemetry.", systemImage: "wifi.slash")
            }
            .foregroundStyle(.secondary)
            if AppDelegate.shared?.model.isDemoData == true {
                Section("Engine") {
                    Label("Demo data: running on in-memory sample data. Real files are only read, never changed.",
                          systemImage: "testtube.2")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minHeight: 340)
    }
}

struct AboutView: View {
    private let showAttribution = State(initialValue: false)   // explicit: `@State` is a macro on this SDK

    var body: some View {
        VStack(spacing: 10) {
            Text(AppInfo.name).font(.largeTitle.weight(.semibold))
            Text("Version \(AppInfo.version) (\(AppInfo.build))").foregroundStyle(.secondary)
            Text(AppInfo.tagline).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text("Local only. No third-party code.").font(.callout).foregroundStyle(.secondary)
            Button("Attribution\u{2026}") { showAttribution.wrappedValue = true }
                .buttonStyle(.link)
                .accessibilityHint("Shows the attribution text")
            Spacer(minLength: 16)
            MakersMark()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: showAttribution.projectedValue) { AttributionSheet() }
    }
}

/// The CamoZeroDay maker's mark, as shipped: light artwork on transparent, so it always sits
/// on a dark plate (#151814) in light and dark mode. Never redrawn or recolored.
struct MakersMark: View {
    private static let image: NSImage? = AppResources.url(AppInfo.makersMarkResource, ext: "svg").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(red: 0x15 / 255, green: 0x18 / 255, blue: 0x14 / 255))
            if let img = Self.image {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().padding(18)
            } else {
                Text(AppInfo.makersMarkLabel).foregroundStyle(.white).padding()
            }
        }
        .frame(width: 320, height: 200)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppInfo.makersMarkLabel)
        .accessibilityAddTraits(.isImage)
    }
}

struct AttributionSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// ATTRIBUTION.md is copied into the bundle by scripts/bundle.sh. HTML lines (the README image) are dropped.
    private var text: AttributedString {
        guard let url = AppResources.url("ATTRIBUTION", ext: "md"), let raw = try? String(contentsOf: url, encoding: .utf8) else {
            return AttributedString("\(AppInfo.makersMarkLabel)\n\nFonts in the mark: Noto Sans Mono and Inter, SIL Open Font License 1.1.")
        }
        let md = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("<") }
            .joined(separator: "\n")
        return (try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(md)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(20)
        .frame(width: 460, height: 300)
    }
}
