import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("defaultColor") private var defaultColorRaw: String = NoteColor.yellow.rawValue
    @AppStorage("defaultFontSize") private var defaultFontSize: Double = 13.0
    @State private var notesPath: String = ""

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
            appearanceTab.tabItem { Label("Appearance", systemImage: "paintbrush") }
        }
        .frame(width: 480, height: 320)
        .onAppear {
            notesPath = SettingsStore.shared.resolveStorageBookmark()?.path
                ?? SettingsStore.shared.notesRootURL.path
        }
    }

    private var generalTab: some View {
        Form {
            Section("Storage") {
                HStack {
                    Text(notesPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Change…") { pickStorageFolder() }
                }
                Text("Stickies are saved in db.json and notes/*.md under this folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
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
            notesPath = SettingsStore.shared.normalizedStorageURL(for: url).path
        }
    }
}
