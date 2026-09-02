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
                    Button("Export Backup…") { exportBackup() }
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
            handleStorageFolderSelection(url)
        }
    }

    private func handleStorageFolderSelection(_ url: URL) {
        switch askStorageChangeMode(for: url) {
        case .moveExisting:
            do {
                try SettingsActions.moveStorage(to: url)
                refreshSettingsState()
                showStorageMoveNotice()
            } catch {
                showStorageMoveError(error)
            }
        case .useOnly:
            SettingsActions.changeStorage(to: url)
            refreshSettingsState()
            showStorageChangeNotice()
        case .cancel:
            break
        }
    }

    private func revealStorageFolder() {
        let url = SettingsStore.shared.currentStorageURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func useDefaultStorageFolder() {
        SettingsActions.useDefaultStorage()
        refreshSettingsState()
    }

    private func exportBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export"
        panel.message = "Choose a folder for the backup."

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let backupURL = try SettingsActions.exportBackup(to: url)
            showBackupNotice(backupURL: backupURL)
        } catch {
            showBackupError(error)
        }
    }

    private func refreshSettingsState() {
        let store = SettingsStore.shared
        notesPath = store.currentStorageURL.path
        usesDefaultStorage = store.usesDefaultStorageURL
    }

    private func showStorageChangeNotice() {
        let alert = NSAlert()
        alert.messageText = "Storage location changed"
        alert.informativeText = SettingsActions.storageChangeNotice
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func askStorageChangeMode(for url: URL) -> StorageChangeMode {
        let alert = NSAlert()
        alert.messageText = "Change storage location?"
        alert.informativeText =
            "Move existing stickies to \(url.path), or switch to this folder without moving current data."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Move Existing Stickies")
        alert.addButton(withTitle: "Use This Folder Only")
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .moveExisting
        case .alertSecondButtonReturn:
            return .useOnly
        default:
            return .cancel
        }
    }

    private func showStorageMoveNotice() {
        let alert = NSAlert()
        alert.messageText = "Storage moved"
        alert.informativeText =
            "Existing stickies were copied to the new location. The old storage folder was left in place. Restart only-stickies to load stickies from the new folder."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showStorageMoveError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = "Unable to move storage"
        alert.informativeText =
            "Your current storage location was not changed. Choose an empty folder or use this folder without moving existing stickies."
        alert.runModal()
    }

    private func showBackupNotice(backupURL: URL) {
        let alert = NSAlert()
        alert.messageText = "Backup exported"
        alert.informativeText = backupURL.path
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showBackupError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = "Unable to export backup"
        alert.runModal()
    }
}

enum StorageChangeMode {
    case moveExisting
    case useOnly
    case cancel
}

enum SettingsActions {
    static let storageChangeNotice =
        "Existing stickies are not moved or deleted. Restart only-stickies to load stickies from the new folder."

    static func changeStorage(to url: URL, settings: SettingsStore = .shared) {
        settings.saveStorageBookmark(url)
    }

    static func moveStorage(to url: URL, settings: SettingsStore = .shared) throws {
        let sourceURL = settings.currentStorageURL
        let targetURL = settings.normalizedStorageURL(for: url)
        try StorageMigrator.migrate(from: sourceURL, to: targetURL)
        settings.saveStorageBookmark(targetURL)
    }

    static func useDefaultStorage(settings: SettingsStore = .shared) {
        settings.clearStorageBookmark()
    }

    static func exportBackup(
        to destinationDirectory: URL,
        settings: SettingsStore = .shared,
        date: Date = Date()
    ) throws -> URL {
        let sourceURL = settings.currentStorageURL
        let backupURL = uniqueBackupURL(in: destinationDirectory, date: date)

        try FileManager.default.createDirectory(at: backupURL, withIntermediateDirectories: true)

        let dbSource = sourceURL.appendingPathComponent("db.json")
        let dbDestination = backupURL.appendingPathComponent("db.json")
        if FileManager.default.fileExists(atPath: dbSource.path) {
            try FileManager.default.copyItem(at: dbSource, to: dbDestination)
        } else {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(Database())
            try data.write(to: dbDestination, options: .atomic)
        }

        let notesSource = sourceURL.appendingPathComponent("notes")
        let notesDestination = backupURL.appendingPathComponent("notes")
        if FileManager.default.fileExists(atPath: notesSource.path) {
            try FileManager.default.copyItem(at: notesSource, to: notesDestination)
        } else {
            try FileManager.default.createDirectory(
                at: notesDestination,
                withIntermediateDirectories: true
            )
        }

        return backupURL
    }

    private static func uniqueBackupURL(in directory: URL, date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let baseName = "only-stickies-backup-\(formatter.string(from: date))"
        var candidate = directory.appendingPathComponent(baseName)
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName)-\(index)")
            index += 1
        }
        return candidate
    }
}
