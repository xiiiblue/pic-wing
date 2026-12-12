import Foundation

/// 命令行和测试使用SwiftPM资源。发行版直接从.app中加载，不依赖构建目录。
package enum PicWingLocalization {
    static let resources: Bundle = {
        if Bundle.main.bundleIdentifier == "com.picwing.app" { return .main }
        return .module
    }()

    static func language(for preferences: [String]) -> String {
        Bundle.preferredLocalizations(from: ["en", "zh-Hans"], forPreferences: preferences).first ?? "en"
    }

    package static let isEnglish: Bool = {
        #if DEBUG
        if let language = ProcessInfo.processInfo.environment["PICWING_TEST_LANGUAGE"],
           ["en", "zh-Hans"].contains(language) {
            return language == "en"
        }
        #endif
        return language(for: Locale.preferredLanguages) == "en"
    }()
    package static let locale = Locale(identifier: isEnglish ? "en" : "zh-Hans")

    static func translations(for language: String) -> Bundle? {
        guard let url = resources.url(forResource: language, withExtension: "lproj")
                ?? resources.url(forResource: language.lowercased(), withExtension: "lproj") else { return nil }
        return Bundle(url: url)
    }

    static let current = translations(for: isEnglish ? "en" : "zh-Hans")
}

/// 键是中文原文，缺少翻译时仍能显示。%@只接受文本，英文可用%2$@调整词序。
package func L(_ key: String, _ arguments: Any...) -> String {
    let text = PicWingLocalization.current?.localizedString(forKey: key, value: key, table: nil) ?? key
    guard !arguments.isEmpty else { return text }
    return String(format: text, arguments: arguments.map { String(describing: $0) })
}
