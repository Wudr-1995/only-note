import SwiftUI
import AppKit

/// 设置窗口的 tab。
enum SettingsTab: String, Hashable, CaseIterable {
    case general
    case appearance
}

/// 设置窗口。
///
/// 两个 tab 用**同一套骨架**（VStack + 24pt 左边距 + headline 小标题），
/// 不用 `Form` —— SwiftUI 的 `Form` 在 macOS 上会把短内容整体居中，
/// Appearance tab 顶部会凭空空出 100 多 pt（见
/// `docs/design/motion-review/tools/settings-layout-probe.swift`）。
struct SettingsView: View {
    /// 存储位置变了之后重新装载 App。
    /// AppDelegate 注入；测试里默认什么都不做。
    var onStorageChanged: () -> Void = {}

    @EnvironmentObject private var language: LanguageModel

    @AppStorage("defaultColor") private var defaultColorRaw: String = NoteColor.yellow.rawValue
    /// 新便签的初始字号。字号本身是 per-note 的，见 `Note.fontSize`。
    @AppStorage("defaultFontSize") private var newStickyFontSize: Double = NoteFontSize.defaultValue

    @State private var selectedTab: SettingsTab
    @State private var storageURL: URL
    @State private var usesDefaultStorage: Bool
    @State private var storageError: String?
    @State private var stats = StorageStats(noteCount: 0, byteCount: 0)
    @State private var cliStatus = CLIInstaller.Status(
        installedPath: nil, isOnPath: false, hasBundledBinary: false)

    init(initialTab: SettingsTab = .general, onStorageChanged: @escaping () -> Void = {}) {
        self.onStorageChanged = onStorageChanged
        // 初始值直接从 store 取 —— 留 true 会让第一帧闪一下「Default Location」。
        let store = SettingsStore.shared
        _selectedTab = State(initialValue: initialTab)
        _storageURL = State(initialValue: store.currentStorageURL)
        _usesDefaultStorage = State(initialValue: store.usesDefaultStorageURL)
        // currentStorageURL 刚跑过 resolveStorageBookmark()，错误信息在那儿。
        _storageError = State(initialValue: store.lastStorageError)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            generalTab.tabItem { Label(L10n.string("General"), systemImage: "gear") }
                .tag(SettingsTab.general)
            appearanceTab.tabItem { Label(L10n.string("Appearance"), systemImage: "paintbrush") }
                .tag(SettingsTab.appearance)
        }
        .frame(width: 560, height: 560)
        .environment(\.locale, language.locale ?? .current)
        .onAppear { refreshStorageState(); refreshCLIStatus() }
    }

    // MARK: - General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            storageSection
                .padding(.bottom, 18)
            Divider().padding(.bottom, 16)
            shortcutsSection
                .padding(.bottom, 18)
            Divider().padding(.bottom, 16)
            languageSection
                .padding(.bottom, 18)
            Divider().padding(.bottom, 16)
            cliSection
                .padding(.bottom, 18)
            Divider().padding(.bottom, 14)
            aboutSection
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 20)
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: L10n.string("Storage")).font(.headline)
                Spacer()
                // 规模归到标题行 —— 它是这块的附属信息，不该跟路径挤在一起。
                Text(stats.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            storageLocation
            storageButtons
            resetStorageLink
        }
    }

    /// 当前位置：人话名字 + 完整路径 + 规模。
    ///
    /// 光给路径没用 —— `com~apple~CloudDocs` 是 iCloud Drive 的内部
    /// 实现名，用户不认识。名字给一行，路径给另一行。
    private var storageLocation: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: StorageLocation.symbolName(for: storageURL))
                    .foregroundStyle(.secondary)
                Text(StorageLocation.displayName(for: storageURL, isDefault: usesDefaultStorage))
                    .font(.body.weight(.medium))
            }
            // 路径是次要信息 —— 等宽字体顶满一整行会把视觉重心抢走。
            // 只留尾部（文件夹名），完整路径仍然可以选中复制（tooltip 里也有）。
            Text(storageURL.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.head)
                .textSelection(.enabled)
                .help(storageURL.path)
            if let storageError {
                // 打不开存储位置要说出来 —— 静默换库的话，用户看到的是
                // "便签全没了"，却不知道是被换到了另一个目录。
                Label(storageError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 按钮分层：一个主操作 + 两个次级文字链接。
    ///
    /// 以前三个按钮权重一样，再加一个孤零零挂右边的「用默认位置」——
    /// 一行四个动作，谁是主的一眼看不出来。
    private var storageButtons: some View {
        HStack(spacing: 12) {
            Button(L10n.string("Change…")) { pickStorageFolder() }
                .buttonStyle(.borderedProminent)
            Button(L10n.string("Reveal in Finder")) { revealStorageFolder() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            Button(L10n.string("Export Backup…")) { exportBackup() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    /// 「用默认位置」单独一行、弱化。
    ///
    /// 它是个重置动作，很少用，而且放主操作旁边容易被误点。
    @ViewBuilder
    private var resetStorageLink: some View {
        if !usesDefaultStorage {
            Button(L10n.string("Use Default")) { useDefaultStorageFolder() }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: L10n.string("Shortcuts")).font(.headline)
            shortcutRow("New sticky", keys: ["⌘⇧N"])
            shortcutRow("Next / previous sticky", keys: ["⌘`", "⌘⇧`"])
            shortcutRow("Source mode", keys: ["⌘E"])
            shortcutRow("Increase / decrease font size", keys: ["⌘+", "⌘−"])
        }
    }

    /// 语言：独立一节，标签 + 当前语言。
    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: L10n.string("Language")).font(.headline)
            HStack {
                Text(verbatim: L10n.string("Interface Language"))
                    .foregroundStyle(.secondary)
                Spacer()
                languageMenu
            }
        }
    }

    /// 语言选择。标签显示**当前**语言，跟 macOS 的写法一致。
    private var languageMenu: some View {
        Menu {
            ForEach(LanguageModel.Option.allCases) { option in
                Button {
                    language.set(option)
                } label: {
                    if language.option == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(verbatim: option.title)
                    }
                }
            }
        } label: {
            Text(verbatim: language.option.title)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// 命令行工具：装 `onlystick`。
    ///
    /// 这是给 Agent 用的入口 —— 有了它，脚本和 agent 能直接读、改便签，
    /// 不用模拟点击。没装之前状态行直说「未安装」，别让人猜。
    private var cliSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: L10n.string("Command Line Tool")).font(.headline)
                Spacer()
                Text(verbatim: cliStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: L10n.string("onlystick lets an agent read, edit and control your stickies."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            cliButtons
            if cliStatus.installedPath != nil && !cliStatus.isOnPath {
                Label(
                    L10n.string("That folder is not on your PATH. Add it to your shell profile to use onlystick directly."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(Color.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cliButtons: some View {
        HStack(spacing: 12) {
            if cliStatus.installedPath == nil {
                Button(L10n.string("Install to PATH")) { installCLI() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!cliStatus.hasBundledBinary)
            } else {
                Button(L10n.string("Reinstall")) { installCLI() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!cliStatus.hasBundledBinary)
                Button(L10n.string("Remove")) { uninstallCLI() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// 状态行。一句话说完现在是什么情况。
    private var cliStatusText: String {
        guard let path = cliStatus.installedPath else {
            return L10n.string("Not installed")
        }
        return L10n.string("Installed at %@", path)
    }

    /// 一行快捷键。
    ///
    /// 描述是说明、键位才是重点 —— 以前描述是黑色大字、键位是灰色小字，
    /// 权重反了。现在描述淡下去，键位做成键帽。
    private func shortcutRow(_ title: String, keys: [String]) -> some View {
        HStack {
            Text(verbatim: L10n.string(title))
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    KeyCap(key: key)
                }
            }
        }
    }

    /// 页脚：版本号 + 日志入口。
    ///
    /// 语言选择已经升格成独立一节 —— 之前它挤在这一行里，
    /// 一个设置项和一个工具入口并排，性质不同却看着一样重。
    private var aboutSection: some View {
        HStack {
            Text(verbatim: "only-stickies \(appVersion)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(L10n.string("Open Logs")) { Diagnostics.revealLogs() }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(L10n.string("Show the log file, useful when reporting a problem"))
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    // MARK: - Appearance

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            newStickyPreview
                .padding(.bottom, 22)
            colorSection
                .padding(.bottom, 20)
            Divider().padding(.bottom, 18)
            fontSizeSection
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 20)
    }

    /// 新便签长什么样：纸色取当前选的颜色，字号取当前的字号。
    private var newStickyPreview: some View {
        let color = NoteColor(rawValue: defaultColorRaw) ?? .yellow
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 2) {
                Text(verbatim: L10n.string("Aa"))
                    .font(.system(size: newStickyFontSize))
                    .foregroundStyle(Color(nsColor: SettingsView.paperInk))
                Text(verbatim: L10n.string("Aa"))
                    .font(.system(size: max(newStickyFontSize * 0.62, 9)))
                    .foregroundStyle(Color(nsColor: SettingsView.paperInk).opacity(0.55))
            }
            .frame(width: 132, height: 68)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: NoteColorBridge.nsColor(for: color)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: SettingsView.paperInk).opacity(0.12), lineWidth: 1)
            )

            Text(verbatim: L10n.string("New stickies look like this."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel(L10n.string("New sticky preview"))
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: L10n.string("Default Sticky Color")).font(.headline)
            HStack(spacing: 10) {
                ForEach(NoteColor.allCases, id: \.rawValue) { color in
                    ColorSwatch(
                        color: color,
                        isSelected: color.rawValue == defaultColorRaw
                    ) {
                        defaultColorRaw = color.rawValue
                    }
                }
            }
            Text(verbatim: L10n.string("New stickies start in this colour. Existing stickies keep theirs."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var fontSizeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: L10n.string("Default Font Size")).font(.headline)
            HStack(spacing: 12) {
                // 连续滑块（不给 step）—— macOS 上带 step 的滑块会在轨道下面
                // 画一排刻度点，10...20 就是 11 个点，太脏。取整在绑定里做。
                Slider(
                    value: Binding(
                        get: { newStickyFontSize },
                        set: { newStickyFontSize = $0.rounded() }
                    ),
                    in: NoteFontSize.range
                )
                Text(verbatim: "\(Int(newStickyFontSize)) px")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }
            Text(verbatim: L10n.string("New stickies start at this size. Each sticky keeps its own size once you change it with ⌘+ or ⌘-."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Storage actions

    private func refreshCLIStatus() {
        cliStatus = CLIInstaller.status()
    }

    /// 把 `onlystick` 装到 PATH 上。
    private func installCLI() {
        do {
            _ = try CLIInstaller.install()
            refreshCLIStatus()
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = L10n.string("The command line tool could not be installed")
            alert.informativeText = L10n.string(
                "Pick a folder you can write to, or install onlystick by hand from the app bundle."
            )
            alert.runModal()
            refreshCLIStatus()
        }
    }

    private func uninstallCLI() {
        do {
            try CLIInstaller.uninstall()
        } catch {
            Diagnostics.log("CLI uninstall failed: \(error)")
        }
        refreshCLIStatus()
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
                try SettingsActions.moveStorage(to: url, sourceURL: WindowManager.shared?.savedStorageURL())
                refreshStorageState()
                onStorageChanged()
                showStorageMoveNotice()
            } catch {
                showStorageMoveError(error)
            }
        case .useOnly:
            guard canSwitchStorage() else { return }
            SettingsActions.changeStorage(to: url)
            refreshStorageState()
            onStorageChanged()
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
        guard canSwitchStorage() else { return }
        SettingsActions.useDefaultStorage()
        refreshStorageState()
        onStorageChanged()
    }

    private func canSwitchStorage() -> Bool {
        do {
            _ = try WindowManager.shared?.savedStorageURL()
            return true
        } catch {
            NSAlert(error: error).runModal()
            return false
        }
    }

    private func exportBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.string("Export")
        panel.message = L10n.string("Choose a folder. A single .zip with all your stickies will be saved there.")

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let backupURL = try SettingsActions.exportBackup(
                to: url, sourceURL: WindowManager.shared?.savedStorageURL())
            showBackupNotice(backupURL: backupURL)
        } catch {
            showBackupError(error)
        }
    }

    private func refreshStorageState() {
        let store = SettingsStore.shared
        storageURL = store.currentStorageURL
        usesDefaultStorage = store.usesDefaultStorageURL
        storageError = store.lastStorageError
        let url = storageURL
        // 量目录大小要遍历文件，别卡在主线程上。
        DispatchQueue.global(qos: .userInitiated).async {
            let measured = StorageStats.measure(rootURL: url)
            DispatchQueue.main.async {
                stats = measured
            }
        }
    }

    private func showStorageChangeNotice() {
        let alert = NSAlert()
        alert.messageText = L10n.string("Storage location changed")
        alert.informativeText = SettingsActions.storageChangeNotice
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.string("OK"))
        alert.runModal()
    }

    private func askStorageChangeMode(for url: URL) -> StorageChangeMode {
        let alert = NSAlert()
        alert.messageText = L10n.string("Change storage location?")
        alert.informativeText = L10n.string(
            "Move existing stickies to %@, or switch to this folder without moving current data.",
            url.path
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.string("Move Existing Stickies"))
        alert.addButton(withTitle: L10n.string("Use This Folder Only"))
        alert.addButton(withTitle: L10n.string("Cancel"))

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
        alert.messageText = L10n.string("Storage moved")
        alert.informativeText = L10n.string(
            "Your stickies were copied to the new location and are now open from there. The old folder was left in place."
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.string("OK"))
        alert.runModal()
    }

    private func showStorageMoveError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = L10n.string("Unable to move storage")
        alert.informativeText = L10n.string(
            "Your current storage location was not changed. Choose an empty folder or use this folder without moving existing stickies."
        )
        alert.runModal()
    }

    private func showBackupNotice(backupURL: URL) {
        let alert = NSAlert()
        alert.messageText = L10n.string("Backup exported")
        alert.informativeText = "\(backupURL.lastPathComponent)\n\n\(backupURL.path)"
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.string("OK"))
        alert.runModal()
    }

    private func showBackupError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = L10n.string("Unable to export backup")
        alert.runModal()
    }

    /// 纸上的墨色。
    ///
    /// 固定值，不跟系统外观走：便签纸永远是浅色的，暗色外观下用系统
    /// label 色会变成白字压浅纸，看不清。
    static let paperInk = NSColor(srgbRed: 24 / 255, green: 22 / 255, blue: 18 / 255, alpha: 1)
}

/// 一个键帽。
///
/// 快捷键那一栏的重点是键位，不是描述 —— 键帽化之后一眼能扫到。
private struct KeyCap: View {
    let key: String

    var body: some View {
        Text(verbatim: key)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

/// 颜色色块。
///
/// 七色 pastel 是这个 app 的品牌资产，设置里只给一个写着 "Blue" 的
/// popup 认不出来 —— 一排色块一眼就认得。
private struct ColorSwatch: View {
    let color: NoteColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: NoteColorBridge.nsColor(for: color)))
                .frame(width: 32, height: 32)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.14),
                            lineWidth: isSelected ? 2.5 : 1
                        )
                )
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(nsColor: SettingsView.paperInk))
                        .opacity(isSelected ? 0.85 : 0)
                )
        }
        .buttonStyle(.plain)
        .help(color.displayName())
        .accessibilityLabel(color.displayName())
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

enum StorageChangeMode {
    case moveExisting
    case useOnly
    case cancel
}

enum SettingsActions {
    static let storageChangeNotice = L10n.string(
        "Your stickies are not moved or deleted. only-stickies is now reading from the new folder."
    )

    static func changeStorage(to url: URL, settings: SettingsStore = .shared) {
        settings.saveStorageBookmark(url)
    }

    static func moveStorage(
        to url: URL, sourceURL: URL? = nil, settings: SettingsStore = .shared
    ) throws {
        let targetURL = settings.normalizedStorageURL(for: url)
        try StorageMigrator.migrate(from: sourceURL ?? settings.currentStorageURL, to: targetURL)
        settings.saveStorageBookmark(targetURL)
    }

    static func useDefaultStorage(settings: SettingsStore = .shared) {
        settings.clearStorageBookmark()
    }

    /// 导出备份：一个 .zip 文件。
    ///
    /// 以前导出的是一个散落的文件夹（`only-stickies-backup-时间戳/`），
    /// 用户拿到手是一堆散文件。"导出"应该给一个文件。
    static func exportBackup(
        to destinationDirectory: URL,
        sourceURL: URL? = nil,
        settings: SettingsStore = .shared,
        date: Date = Date()
    ) throws -> URL {
        let sourceURL = sourceURL ?? settings.currentStorageURL
        // 目标目录没有就建一个 —— 命令行给的是路径，用户很可能写了个
        // 还不存在的目录（设置页那边是选现成的文件夹，看不出来）。
        try FileManager.default.createDirectory(
            at: destinationDirectory, withIntermediateDirectories: true)
        let backupURL = uniqueBackupURL(in: destinationDirectory, date: date)

        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        try copyIfExists(from: sourceURL.appendingPathComponent("db.json"),
                         to: staging.appendingPathComponent("db.json"))
        try copyIfExists(from: sourceURL.appendingPathComponent("notes"),
                         to: staging.appendingPathComponent("notes"))
        try copyIfExists(from: sourceURL.appendingPathComponent("assets"),
                         to: staging.appendingPathComponent("assets"))

        try zip(staging, to: backupURL)
        return backupURL
    }

    private static func copyIfExists(from source: URL, to destination: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    /// 把目录打成一个 zip。
    ///
    /// 用 `NSFileCoordinator` 的 `.forUploading` —— 系统自带的打包方式，
    /// 不用外部命令。失败时交给调用者报错，避免把文件夹当作 zip。
    private static func zip(_ directory: URL, to destination: URL) throws {
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(
            readingItemAt: directory,
            options: [.forUploading],
            error: &coordinatorError
        ) { archiveURL in
            do {
                try FileManager.default.copyItem(at: archiveURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
    }

    private static func uniqueBackupURL(in directory: URL, date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let baseName = "only-stickies-backup-\(formatter.string(from: date))"
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension("zip")
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(baseName)-\(index)")
                .appendingPathExtension("zip")
            index += 1
        }
        return candidate
    }
}
