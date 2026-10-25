import Foundation
import SwiftUI

extension Notification.Name {
    /// App 内语言变了。
    ///
    /// AppKit 那部分（菜单栏、tooltip、右键菜单）不是 SwiftUI，
    /// 收不到 `@Published` 的通知 —— 它们听这个。
    static let appLanguageDidChange = Notification.Name(
        "com.example.onlystickies.languageDidChange")
}

/// App 内的语言。
///
/// - 跟随系统：macOS 按用户的「应用语言」设置挑 .lproj。
/// - 指定语言：加载对应的 .lproj，SwiftUI 用 locale 环境变量，
///   AppKit 的字符串查对应的 bundle，主菜单重建。
final class LanguageModel: ObservableObject {
    /// 用户能选的语言。
    enum Option: String, CaseIterable, Identifiable {
        case system
        case zhHans
        case english

        var id: String { rawValue }

        /// 存进 UserDefaults 的值。
        var code: String? {
            switch self {
            case .system: return nil
            case .zhHans: return "zh-Hans"
            case .english: return "en"
            }
        }

        var title: String {
            switch self {
            case .system: return L10n.string("System Language")
            case .zhHans: return "简体中文"
            case .english: return "English"
            }
        }

        static func option(for code: String?) -> Option {
            switch code {
            case "zh-Hans": return .zhHans
            case "en": return .english
            default: return .system
            }
        }
    }

    static let shared = LanguageModel()

    private static let storageKey = "appLanguage"

    /// 当前语言。`nil` = 跟随系统。
    @Published private(set) var code: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Self.storageKey)
        self.code = stored == "system" ? nil : stored
        apply()
        Diagnostics.log("language: stored=\(stored ?? "system") -> \(L10n.bundle.bundlePath)")
    }

    var option: Option {
        Option.option(for: code)
    }

    /// SwiftUI 用的 locale。跟随系统时返回 nil（= 系统的）。
    var locale: Locale? {
        code.map { Locale(identifier: $0) }
    }

    /// 切语言。
    func set(_ option: Option) {
        let next = option.code
        guard next != code else { return }
        code = next
        defaults.set(next ?? "system", forKey: Self.storageKey)
        apply()
        NotificationCenter.default.post(name: .appLanguageDidChange, object: nil)
    }

    /// 把语言包切过去。
    private func apply() {
        guard let code else {
            L10n.useBundle(.main)
            return
        }
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            L10n.useBundle(bundle)
        } else {
            L10n.useBundle(.main)
        }
    }
}
