import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @State private var notesPath: String = SettingsStore.shared.notesRootURL.path

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
        }
        .frame(width: 480, height: 280)
    }

    private var generalTab: some View {
        Form {
            Section("Storage") {
                HStack {
                    Text(notesPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Change…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            notesPath = url.path
                        }
                    }
                }
            }
        }
        .padding(20)
    }
}
