import Foundation

/// 存储位置的各种说法。
///
/// 设置页要同时给人看两样东西：
///
/// - 一个**人能认出来**的名字（"iCloud Drive"、"Documents"、文件夹名）
/// - 一条**能复制、能自己找过去**的完整路径
///
/// 直接把 `/Users/xxx/Library/Mobile Documents/com~apple~CloudDocs/…`
/// 甩给用户没有意义 —— `com~apple~CloudDocs` 是 iCloud Drive 的内部
/// 实现名 nobody 认识。
enum StorageLocation {
    /// iCloud Drive 的容器目录名。系统把它放在
    /// `~/Library/Mobile Documents/com~apple~CloudDocs/` 下面。
    static let iCloudContainerComponent = "com~apple~CloudDocs"

    /// 这个路径在 iCloud Drive 里吗？
    static func isICloudDrive(_ url: URL) -> Bool {
        url.pathComponents.contains(iCloudContainerComponent)
    }

    /// 人话名字。
    ///
    /// - 默认位置（~/Documents/only-stickies）→ "Default Location"
    /// - iCloud → "iCloud Drive"
    /// - 别的 → 文件夹名
    static func displayName(for url: URL, isDefault: Bool) -> String {
        if isDefault {
            return L10n.string("Default Location")
        }
        if isICloudDrive(url) {
            return L10n.string("iCloud Drive")
        }
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }

    /// 图标名。
    static func symbolName(for url: URL) -> String {
        isICloudDrive(url) ? "icloud" : "folder"
    }
}
