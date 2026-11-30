//
//  AppLanguage.swift
//  Shared
//
//  Wahj's own language setting, independent of the iPhone's language.
//  Arabic by default. Saved on the device, and switching updates the whole
//  app right away (WahjApp rebuilds the screens and flips RTL / LTR).
//  The texts themselves come from Localizable.xcstrings.
//

import SwiftUI
import ObjectiveC

enum AppLanguage: String, CaseIterable, Identifiable {
    case arabic = "ar"
    case english = "en"

    var id: String { rawValue }

    // The key in UserDefaults.standard (device level, like the appearance).
    static let storageKey = "appLanguage"

    // The saved choice; Arabic until the user picks another.
    static var current: AppLanguage {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppLanguage.init) ?? .arabic
    }

    // Each language's name written in itself, so it reads right in both languages.
    var nativeName: String {
        switch self {
        case .arabic: "العربية"
        case .english: "English"
        }
    }

    // Arabic asks for Arabic digits (١٢٣) explicitly: plain "ar" now uses 123 on iOS.
    var locale: Locale {
        Locale(identifier: self == .arabic ? "ar@numbers=arab" : "en")
    }

    var layoutDirection: LayoutDirection {
        self == .arabic ? .rightToLeft : .leftToRight
    }

    // Use this to switch: the translations change first, then saving the choice
    // rebuilds the screens (WahjApp watches the same key), so they draw in the new language.
    static func select(_ language: AppLanguage) {
        language.activate()
        UserDefaults.standard.set(language.rawValue, forKey: storageKey)
    }

    // Points every text lookup in the app at this language's translations,
    // and makes system parts (navigation bars, alerts) use its direction.
    func activate() {
        LanguageBundle.use(self)
        UIView.appearance().semanticContentAttribute =
            self == .arabic ? .forceRightToLeft : .forceLeftToRight
        // System screens and formats follow it too from the next launch.
        UserDefaults.standard.set([rawValue], forKey: "AppleLanguages")
    }
}

extension String {
    // Every String(localized: "…") in the app uses Wahj's chosen language
    // (Foundation's version would use the iPhone's language).
    init(localized key: String.LocalizationValue) {
        if let translations = LanguageBundle.translations {
            self.init(localized: key, bundle: translations, locale: AppLanguage.current.locale)
        } else {
            // Arabic is the source: a table that doesn't exist gives back the Arabic text.
            self.init(localized: key, table: "ArabicSource", locale: AppLanguage.current.locale)
        }
    }
}

// Bundle.main becomes this class, so String(localized:) and Text("…") read the
// chosen language's translations instead of the iPhone's language.
private final class LanguageBundle: Bundle, @unchecked Sendable {
    // The chosen language's .lproj folder (nil for Arabic, the source language).
    nonisolated(unsafe) fileprivate static var translations: Bundle?
    nonisolated(unsafe) private static var isArabic = true

    static func use(_ language: AppLanguage) {
        if !(Bundle.main is LanguageBundle) {
            object_setClass(Bundle.main, LanguageBundle.self)
        }
        isArabic = language == .arabic
        translations = isArabic ? nil : Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
            .flatMap(Bundle.init(path:))
    }

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let translations = Self.translations {
            return translations.localizedString(forKey: key, value: value, table: tableName)
        }
        // Arabic is the source language: the key is the Arabic text itself.
        if Self.isArabic, tableName == nil || tableName == "Localizable" {
            return (value?.isEmpty == false ? value : nil) ?? key
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}
