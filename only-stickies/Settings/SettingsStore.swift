import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults: UserDefaults
    private let kHasOnboarded = "hasOnboarded"
    private let kStoragePathBookmark = "storagePathBookmark"
    private let kDefaultColor = "defaultColor"
    private let kDefaultFontSize = "defaultFontSize"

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

    var defaultFontSize: Double {
        get {
            let value = defaults.double(forKey: kDefaultFontSize)
            return value > 0 ? value : 13.0
        }
        set { defaults.set(newValue, forKey: kDefaultFontSize) }
    }

    var notesRootURL: URL {
        // Default: ~/Documents/only-stickies
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("only-stickies")
    }

    func saveStorageBookmark(_ url: URL) {
        do {
            let bookmark = try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmark, forKey: kStoragePathBookmark)
        } catch {
            NSLog("Failed to create bookmark: \(error)")
        }
    }

    /// Returns the user-chosen URL if set, otherwise nil.
    func resolveStorageBookmark() -> URL? {
        guard let data = defaults.data(forKey: kStoragePathBookmark) else { return nil }
        var stale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            if stale {
                saveStorageBookmark(url)
            }
            return url
        } catch {
            return nil
        }
    }
}
