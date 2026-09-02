import SwiftUI

struct OnboardingView: View {
    @State private var selectedFolder: URL?
    @State private var done = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to only-stickies").font(.title)
            Text("Choose where your notes will live. They'll be plain .md files you can open anywhere.")
                .foregroundStyle(.secondary)

            HStack {
                if let url = selectedFolder {
                    Text(url.path).lineLimit(1).truncationMode(.middle)
                } else {
                    Text("No folder selected").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose…") { pickFolder() }
            }

            Spacer()

            HStack {
                Spacer()
                Button("Use Default Location") {
                    OnboardingActions.useDefaultLocation()
                    done = true
                }
                Button("Get Started") {
                    SettingsStore.shared.hasOnboarded = true
                    done = true
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedFolder == nil)
            }
        }
        .padding(24)
        .frame(width: 480, height: 260)
        .onChange(of: done) { _, newValue in
            if newValue { NSApp.keyWindow?.close() }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            selectedFolder = url
            SettingsStore.shared.saveStorageBookmark(url)
        }
    }
}

enum OnboardingActions {
    static func useDefaultLocation(settings: SettingsStore = .shared) {
        settings.clearStorageBookmark()
        settings.hasOnboarded = true
    }
}
