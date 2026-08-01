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
            return value > 0 ? clampedFontSize(value) : 13.0
        }
        set { defaults.set(clampedFontSize(newValue), forKey: kDefaultFontSize) }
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
        } catch {
            NSLog("Failed to create bookmark: \(error)")
        }
    }

    func clearStorageBookmark() {
        defaults.removeObject(forKey: kStoragePathBookmark)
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
            return normalizedStorageURL(for: url)
        } catch {
            defaults.removeObject(forKey: kStoragePathBookmark)
            return nil
        }
    }

    private func clampedFontSize(_ value: Double) -> Double {
        min(max(value, 10.0), 20.0)
    }
}
