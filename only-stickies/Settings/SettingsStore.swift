import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults: UserDefaults
    private let kHasOnboarded = "hasOnboarded"
    private let kStoragePathBookmark = "storagePathBookmark"
    /// 存储位置的**纯路径**。
    ///
    /// 书签是 security-scoped 的，绑在"创建它的那个 App"上。App 换了签名
    /// （每次重新构建都是新的 ad-hoc 签名）之后，旧书签就解析不出来。
    ///
    /// 以前解析失败就直接把书签删掉 —— 用户的存储设置当场"丢失"，
    /// App 悄悄退回默认位置，看起来就像"便签全没了"。存一份纯路径就是
    /// 为了这个：书签解析不了的时候用路径兜底，重新生成一份属于当前
    /// 签名的书签，App 自己就修好了。
    private let kStoragePath = "storagePath"
    private let kDefaultColor = "defaultColor"
    private let kDefaultFontSize = "defaultFontSize"

    /// 上一次解析存储位置失败的原因。给设置页显示用。
    private(set) var lastStorageError: String?

    /// 解析书签的注入点。
    ///
    /// 单测里造不出"签名变了导致书签失效"，所以把这一步抽成可替换的。
    /// 为 nil 时走标准解析。
    var bookmarkResolver: ((Data) throws -> URL)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasOnboarded: Bool {
        get { defaults.bool(forKey: kHasOnboarded) }
        set { defaults.set(newValue, forKey: kHasOnboarded) }
    }

    var defaultColor: NoteColor {
        get {
            if let raw = defaults.string(forKey: kDefaultColor),
               let color = NoteColor(rawValue: raw) {
                return color
            }
            return .yellow
        }
        set { defaults.set(newValue.rawValue, forKey: kDefaultColor) }
    }

    /// **新建**便签时的初始字号。
    ///
    /// 字号本身是每张便签自己的（存在 `Note.fontSize` 里）。这一份只是
    /// "新建便签拿什么字号开局"，在便签上按 ⌘+ / ⌘- 改的是那张便签，
    /// 不会动到这里。
    var newStickyFontSize: Double {
        get {
            let value = defaults.double(forKey: kDefaultFontSize)
            return value > 0 ? NoteFontSize.clamp(value) : NoteFontSize.defaultValue
        }
        set { defaults.set(NoteFontSize.clamp(newValue), forKey: kDefaultFontSize) }
    }

    var notesRootURL: URL {
        // Default: ~/Documents/only-stickies
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("only-stickies")
    }

    var currentStorageURL: URL {
        resolveStorageBookmark() ?? notesRootURL
    }

    var usesDefaultStorageURL: Bool {
        currentStorageURL.standardizedFileURL.path == notesRootURL.standardizedFileURL.path
    }

    func normalizedStorageURL(for url: URL) -> URL {
        let selected = url.standardizedFileURL
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!.standardizedFileURL

        if selected.path == documents.path {
            return notesRootURL.standardizedFileURL
        }

        return selected
    }

    func saveStorageBookmark(_ url: URL) {
        do {
            let storageURL = normalizedStorageURL(for: url)
            try FileManager.default.createDirectory(
                at: storageURL, withIntermediateDirectories: true)
            let bookmark = try storageURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmark, forKey: kStoragePathBookmark)
            // 纯路径一起存 —— 书签失效时靠它兜底。
            defaults.set(storageURL.path, forKey: kStoragePath)
            lastStorageError = nil
        } catch {
            NSLog("Failed to create bookmark: \(error)")
        }
    }

    func clearStorageBookmark() {
        defaults.removeObject(forKey: kStoragePathBookmark)
        defaults.removeObject(forKey: kStoragePath)
        lastStorageError = nil
    }

    /// 用户是不是指定过存储位置（不管现在还能不能打开）。
    var hasConfiguredStorageLocation: Bool {
        defaults.data(forKey: kStoragePathBookmark) != nil
            || defaults.string(forKey: kStoragePath) != nil
    }

    /// Returns the user-chosen URL if set, otherwise nil.
    func resolveStorageBookmark() -> URL? {
        lastStorageError = nil
        guard let data = defaults.data(forKey: kStoragePathBookmark) else { return nil }
        do {
            let url: URL
            if let bookmarkResolver {
                url = try bookmarkResolver(data)
            } else {
                var stale = false
                url = try URL(
                    resolvingBookmarkData: data,
                    options: [.withSecurityScope],
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                if stale {
                    saveStorageBookmark(url)
                }
            }
            return normalizedStorageURL(for: url)
        } catch {
            // **不要把书签删掉。** 删了就等于把用户的存储设置删了 ——
            // App 会悄悄退回默认位置，用户看到的是"便签全没了"。
            //
            // 先用存下来的纯路径兜底：路径还在就重新生成一份属于当前
            // 签名的书签，App 自己就修好了。
            if let recovered = recoverStorageLocation() {
                return recovered
            }
            lastStorageError = L10n.string("Cannot open the storage location you chose: %@", error.localizedDescription)
            NSLog("Failed to resolve storage bookmark: \(error)")
            Diagnostics.log("storage bookmark unresolved: \(error)")
            return nil
        }
    }

    /// 用存下来的纯路径兜底，重新生成一份属于当前签名的书签。
    private func recoverStorageLocation() -> URL? {
        guard let path = defaults.string(forKey: kStoragePath) else { return nil }
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        NSLog("Recovered storage location from saved path: \(url.path)")
        saveStorageBookmark(url)
        return normalizedStorageURL(for: url)
    }

    /// 存储位置的人话描述。
    ///
    /// 光把 `/Users/xxx/Library/Mobile Documents/com~apple~CloudDocs/…`
    /// 甩给用户没有意义 —— `com~apple~CloudDocs` 是 iCloud Drive 的
    /// 内部实现名。这里给出人能认出来的名字，路径另起一行给。
    var storageDisplayName: String {
        StorageLocation.displayName(for: currentStorageURL, isDefault: usesDefaultStorageURL)
    }

    /// 存储位置图标。
    var storageSymbolName: String {
        StorageLocation.symbolName(for: currentStorageURL)
    }
}
