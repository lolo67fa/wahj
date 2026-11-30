//
//  AppTheme.swift
//  Shared
//
//  The one color palette for every screen in Wahj, in light and dark, for the
//  chosen color theme: Purple (Color Sets "Theme…") or Navy ("Navy…").
//  Each color is a Color Set in Wahj/Assets.xcassets with an Any
//  (light) and a Dark value, so SwiftUI picks the right one for the
//  appearance chosen in onboarding or Settings.
//    Dark  = the unified palette (#33203F background, #4B2F5C cards, #F2B3E6 pink…)
//    Light = the team's Figma light colors (Lamis's light mode)
//  Use these names (or Theme's, which point to the same Color Sets) instead of
//  writing Color(red:green:blue:) in a view.
//

import SwiftUI

// Every color follows the chosen color theme (Purple or Navy, see ColorTheme);
// the root view is rebuilt when the theme changes.
enum AppTheme {
    // MARK: Surfaces

    /// Behind every screen.
    static var background: Color { ColorTheme.color("Bg") }
    /// Cards, rows, the tab bar.
    static var surface: Color { ColorTheme.color("Card") }
    /// Text fields and softer cards.
    static var field: Color { ColorTheme.color("Field") }
    /// The deep "sky": constellation cards, the selected tab.
    static var elevated: Color { ColorTheme.color("Sky") }
    /// Thin borders around cards, rows and fields.
    static var border: Color { ColorTheme.color("Border") }
    /// The orbit lines and dots of the space background.
    static var orbit: Color { ColorTheme.color("Orbit") }

    // MARK: Accent

    /// The accent (pink in Purple, starlight blue in Navy) for buttons, selection, toggles and active icons.
    static var accent: Color { ColorTheme.color("Pink") }
    /// Text and icons on top of an accent button.
    static var onAccent: Color { ColorTheme.color("OnAccent") }
    /// The solid shadow under accent buttons.
    static var accentShadow: Color { ColorTheme.color("AccentShadow") }
    /// Points and the selected day.
    static var points: Color { ColorTheme.color("Points") }

    // MARK: Text

    /// Main text.
    static var text: Color { ColorTheme.color("Text") }
    /// Secondary text and captions.
    static var textSecondary: Color { ColorTheme.color("TextSecondary") }
    /// Disabled controls keep their color at this opacity.
    static let disabledOpacity = 0.5

    // MARK: On the night-sky cards (constellation cards stay deep in both modes)

    static var onSky: Color { themed(purple: (255, 244, 253), navy: (243, 247, 255)) }
    static var onSkySecondary: Color { themed(purple: (227, 200, 234), navy: (195, 209, 236)) }
    static var onSkyAccent: Color { themed(purple: (242, 179, 230), navy: (169, 196, 245)) }
    /// Text on an onSkyAccent badge (e.g. "مختارة").
    static var onSkyAccentText: Color { themed(purple: (51, 32, 63), navy: (13, 21, 38)) }

    // MARK: Light and states

    /// Gold light for stars and achievements.
    static var gold: Color { ColorTheme.color("Gold") }
    /// Soft cream used for completed icons and the selected day.
    static var cream: Color { ColorTheme.color("Cream") }
    /// Errors stay clearly red-pink in both modes.
    static var error: Color { ColorTheme.color("Error") }
    /// Success uses the gold light.
    static var success: Color { gold }

    private static func themed(purple: (Double, Double, Double), navy: (Double, Double, Double)) -> Color {
        func ui(_ c: (Double, Double, Double)) -> UIColor {
            UIColor(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1)
        }
        return ColorTheme.dynamicColor(purple: ui(purple), navy: ui(navy))
    }
}

// The reading direction of the app's language: right-to-left in Arabic,
// left-to-right in English. Used where a screen sets the direction itself.
var appLayoutDirection: LayoutDirection {
    appUsesArabic ? .rightToLeft : .leftToRight
}
