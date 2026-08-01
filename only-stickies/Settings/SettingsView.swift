import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("defaultColor") private var defaultColorRaw: String = NoteColor.yellow.rawValue
    @AppStorage("defaultFontSize") private var defaultFontSize: Double = 13.0
    @State private var notesPath: String = ""
    @State private var usesDefaultStorage = true

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
            appearanceTab.tabItem { Label("Appearance", systemImage: "paintbrush") }
        }
        .frame(width: 560, height: 320)
        .onAppear {
            refreshSettingsState()
            defaultFontSize = SettingsStore.shared.defaultFontSize
        }
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Storage")
                    .font(.headline)
                Text(usesDefaultStorage ? "Default Location" : "Custom Location")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(notesPath)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button("Change…") { pickStorageFolder() }
                    Button("Reveal in Finder") { revealStorageFolder() }
                    Button("Use Default") { useDefaultStorageFolder() }
                        .disabled(usesDefaultStorage)
                }

                Text("Stickies are saved in db.json and notes/*.md under this folder.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 20)
    }

    private var appearanceTab: some View {
        Form {
            Section("Default Sticky Color") {
                Picker("Color", selection: $defaultColorRaw) {
                    ForEach(NoteColor.allCases, id: \.rawValue) { color in
                        Text(color.rawValue.capitalized).tag(color.rawValue)
                    }
                }
                .labelsHidden()
            }
            Section("Default Font Size") {
                HStack {
                    Slider(value: $defaultFontSize, in: 10...20, step: 1)
                    Text("\(Int(defaultFontSize)) pt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
            Text("New stickies use these defaults. Existing stickies keep their own state.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
    }

    private func pickStorageFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            SettingsStore.shared.saveStorageBookmark(url)
            refreshSettingsState()
        }
    }

    private func revealStorageFolder() {
        let url = SettingsStore.shared.currentStorageURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func useDefaultStorageFolder() {
        SettingsStore.shared.clearStorageBookmark()
        refreshSettingsState()
    }

    private func refreshSettingsState() {
        let store = SettingsStore.shared
        notesPath = store.currentStorageURL.path
        usesDefaultStorage = store.usesDefaultStorageURL
    }
}
