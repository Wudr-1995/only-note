import Foundation
import SwiftUI

/// 本地化入口。
///
/// - **SwiftUI** 的 `Text("…")` / `Button("…")` 用的是 `LocalizedStringKey`，
///   但它们查的是 `Bundle.main` —— 运行时切不了语言。
///   要跟着 App 内切换走，用 `Text(.localized("…"))`（见下面那个扩展）。
/// - **AppKit** 的 `NSMenuItem(title:)`、`alert.messageText` 这类是
///   普通 String，得显式 `L10n.string("…")`。
///
/// 键用英文原文。查不到就回落到英文原文（`value:` 参数），
/// 不会显示成空的。
enum L10n {
    private static let lock = NSLock()
    private static var currentBundle: Bundle = .main

    /// 当前用的语言包。切换语言时换掉。
    static var bundle: Bundle {
        lock.lock()
        defer { lock.unlock() }
        return currentBundle
    }

    /// 切到指定的语言包。`nil` = 跟随系统。
    static func useBundle(_ bundle: Bundle) {
        lock.lock()
        defer { lock.unlock() }
        currentBundle = bundle
    }

    static func string(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// 带占位符的字符串。占位符按 `String(format:)` 的规矩写（`%@` / `%d`）。
    ///
    /// **参数顺序必须跟占位符严格对上。** `%@` 拿到一个 Int 的话，
    /// CoreFoundation 会去对那个 Int 调 NSString 的方法 —— 实测直接
    /// SIGSEGV（`__CFSTRING_IS_CALLING_OUT_TO_AN_OBJECT_FORMAT_ARGUMENT`）。
    static func string(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: string(key), arguments: arguments)
    }
}

// 注意：SwiftUI 的 `Text("…")` / `Button("…")` 走的是 `Bundle.main`，
// **运行时切不了语言** —— LocalizedStringKey 在新版 SDK 里也没有 bundle 参数。
// 所以 SwiftUI 那边也一律用 `Text(verbatim: L10n.string("…"))`，
// 自己解析，自己控制。
