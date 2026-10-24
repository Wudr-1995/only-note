import Foundation

/// 本地化入口。
///
/// - **SwiftUI** 的 `Text("…")` / `Button("…")` 用的是 `LocalizedStringKey`，
///   **自动**查 `Localizable.strings` —— 那些地方不用改代码，
///   只要表里有就行。
/// - **AppKit** 的 `NSMenuItem(title:)`、`alert.messageText` 这类是
///   普通 String，得显式 `L10n.string("…")`。
///
/// 键用英文原文。查不到就回落到英文原文（`value:` 参数），
/// 不会显示成空的。
enum L10n {
    static func string(_ key: String) -> String {
        key // TEMP-BISECT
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
