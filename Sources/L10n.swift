import Foundation

/// 界面只有中文和英文：首选语言是中文就用中文，其他语言一律用英文。
/// 在“系统设置 → 语言与地区 → 应用程序”里给 MiniDock 单独指定语言也有效。
enum L10n {
    static func isChinese(_ languages: [String]) -> Bool { languages.first?.hasPrefix("zh") ?? false }
    static let chinese = isChinese(Locale.preferredLanguages)
}

func L(_ en: String, _ zh: String) -> String { L10n.chinese ? zh : en }
