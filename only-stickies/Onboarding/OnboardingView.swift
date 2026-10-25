import SwiftUI

/// 首次启动的欢迎页。
///
/// 这一页以前只做一件事：让人挑一个存便签的目录。挑完只把书签存起来，
/// `hasOnboarded` 要等点按钮才置位 —— 于是关掉窗口重开，欢迎页又来一遍；
/// 而且挑的目录在下次启动之前根本没生效，中途写的东西全落在旧目录里。
///
/// 现在：
/// - 挑完目录立刻生效（存书签 + 重载存储）。
/// - 顺便教怎么建便签 —— 看完这一页，用户至少知道 ⌘⇧N 是干什么的。
/// - 窗口一关就算 onboarding 完，不会反复弹。
struct OnboardingView: View {
    @EnvironmentObject private var language: LanguageModel
    @State private var selectedFolder: URL?

    /// 存储位置定了。`nil` = 用默认位置。
    var onStorageLocationChosen: (URL?) -> Void = { _ in }
    /// 引导结束。`createsSticky` = 用户要不要顺手建第一张便签。
    var onFinish: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: L10n.string("Welcome to only-stickies"))
                .font(.title)
            Text(verbatim: L10n.string("Your notes are plain .md files — open them anywhere."))
                .foregroundStyle(.secondary)

            storagePicker

            Divider()

            shortcutList

            Spacer()

            HStack {
                Button(L10n.string("Use Default Location")) {
                    onStorageLocationChosen(nil)
                    onFinish(false)
                }
                Spacer()
                Button(L10n.string("Create My First Sticky")) {
                    onFinish(true)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: Self.windowWidth, height: Self.windowHeight)
    }

    /// 窗口尺寸 —— AppDelegate 建窗口时要用同一组数字，矮一点底部被裁。
    static let windowWidth: CGFloat = 480
    static let windowHeight: CGFloat = 340

    private var storagePicker: some View {
        HStack {
            if let url = selectedFolder {
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                        .fontWeight(.medium)
                    Text(url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else {
                Text(verbatim: L10n.string("No folder selected"))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L10n.string("Choose…")) { pickFolder() }
        }
    }

    private var shortcutList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: L10n.string("Shortcuts"))
                .font(.headline)
            ForEach(Self.shortcutHints) { hint in
                ShortcutRow(keys: hint.keys, action: hint.action)
            }
        }
    }

    /// 欢迎页上教给用户的快捷键。
    ///
    /// 这一页以前只教选目录 —— 看完用户还是不知道怎么建便签。
    static let shortcutHints: [ShortcutHint] = [
        ShortcutHint(keys: "⌘⇧N", action: "New sticky"),
        ShortcutHint(keys: "⌘` / ⌘⇧`", action: "Switch between stickies"),
        ShortcutHint(keys: "⌘E", action: "Toggle source mode"),
        ShortcutHint(keys: "⌘,", action: "Settings")
    ]

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        selectedFolder = url
        // 立刻生效 —— 存书签 + 重载存储。存了书签不重载的话，用户挑的
        // 目录得等到下次启动才真的用上。
        onStorageLocationChosen(url)
    }
}

/// 一行快捷键说明。
private struct ShortcutRow: View {
    let keys: String
    let action: String

    var body: some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(.system(.body, design: .monospaced))
                .frame(width: 118, alignment: .leading)
            Text(action)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}

/// 欢迎页上教的一条快捷键。
struct ShortcutHint: Identifiable {
    let keys: String
    let action: String
    var id: String { keys }
}

enum OnboardingActions {
    /// 用默认位置：清掉书签，标记 onboarding 结束。
    static func useDefaultLocation(settings: SettingsStore = .shared) {
        settings.clearStorageBookmark()
        settings.hasOnboarded = true
    }

    /// 引导结束（不管用户选没选目录）。
    static func finish(settings: SettingsStore = .shared) {
        settings.hasOnboarded = true
    }

    /// 记住用户挑的存储位置。
    ///
    /// 挑完**立刻**存书签 —— 以前存了书签但不重载，用户挑的目录要等到
    /// 下次启动才真的用上，中途写进去的便签还落在旧目录里。
    /// `nil` = 回到默认位置。
    static func applyStorageLocation(_ url: URL?, settings: SettingsStore = .shared) {
        if let url {
            settings.saveStorageBookmark(url)
        } else {
            settings.clearStorageBookmark()
        }
    }
}
