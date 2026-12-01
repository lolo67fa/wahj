import SwiftUI

// App colors. Each one is a Color Set in Assets.xcassets with a Light (Any)
// and a Dark version, so SwiftUI picks the right one automatically.
// Light = Figma "Light" colors. Dark = the original dark theme.
// The colors follow the chosen color theme (see ColorTheme).
enum Theme {
    static var bg: Color         { ColorTheme.color("Bg") }
    static var card: Color       { ColorTheme.color("Card") }
    static var border: Color     { ColorTheme.color("Border") }
    static var pink: Color       { ColorTheme.color("Pink") }
    static var cream: Color      { ColorTheme.color("Cream") }
    static var tabActive: Color  { ColorTheme.color("TabActive") }

    static var text: Color       { ColorTheme.color("Text") }        // text and icons (was .white)
    static var onAccent: Color   { ColorTheme.color("OnAccent") }    // text/icons on pink buttons
    static var decorLine: Color  { ColorTheme.color("DecorLine") }   // background circles
    static var decorDot: Color   { ColorTheme.color("DecorDot") }    // background dot and sparkle
    static var starLit: Color    { ColorTheme.color("StarLit") }     // filled star
}

// Wahj's color themes. Purple is the original design (Color Sets "Theme…", unchanged);
// Navy is a night-sky alternative (Color Sets "Navy…"). Each has light and dark values,
// so Appearance (light / dark / device) works with both. Saved with
// @AppStorage("colorTheme") on the device and synced in the iCloud profile.
enum ColorTheme: String, CaseIterable, Sendable {
    case purple, navy

    static let storageKey = "colorTheme"

    // The saved choice (UserDefaults is safe to read from any thread, e.g. while drawing).
    nonisolated static var current: ColorTheme {
        UserDefaults.standard.string(forKey: storageKey).flatMap(ColorTheme.init(rawValue:)) ?? .purple
    }

    // The Color Set for a role ("Bg", "Pink", …): a dynamic color that follows the theme
    // set at the root of the app (Lamis/ColorThemeTrait.swift), like light/dark.
    static func color(_ role: String) -> Color {
        dynamicColor(role)
    }

    nonisolated var assetPrefix: String {
        switch self {
        case .purple: "Theme"
        case .navy: "Navy"
        }
    }

    var title: String {
        switch self {
        case .purple: String(localized: "بنفسجي")
        case .navy: String(localized: "كحلي")
        }
    }

    var subtitle: String {
        switch self {
        case .purple: String(localized: "ألوان وهج الأصلية")
        case .navy: String(localized: "سماء الليل")
        }
    }
}

// The user's appearance choice, saved with @AppStorage("appearance").
// MyApp applies it to the whole app; any screen can change it.
enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: String(localized: "حسب الجهاز")
        case .light:  String(localized: "فاتح")
        case .dark:   String(localized: "داكن")
        }
    }

    var icon: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light:  "sun.max"
        case .dark:   "moon"
        }
    }

    // nil = follow the iPhone's setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light:  .light
        case .dark:   .dark
        }
    }
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}
