//
//  ColorThemeTrait.swift
//  Wahj
//
//  Wahj's color theme (Purple / Navy) as a UIKit trait bridged to the SwiftUI
//  environment. Every theme color is a dynamic color that picks its Color Set from this
//  trait, exactly like iOS picks light or dark values. Changing the theme therefore
//  re-resolves the colors in place, as smoothly as switching Light/Dark, without
//  rebuilding the app (the open tab, navigation, scroll position and screen state stay).
//

import SwiftUI
import UIKit

nonisolated struct ColorThemeTrait: UITraitDefinition {
    static let defaultValue = ColorTheme.purple
    static let affectsColorAppearance = true
    static let name = "WahjColorTheme"
}

extension UITraitCollection {
    nonisolated var wahjColorTheme: ColorTheme { self[ColorThemeTrait.self] }
}

extension UIMutableTraits {
    var wahjColorTheme: ColorTheme {
        get { self[ColorThemeTrait.self] }
        set { self[ColorThemeTrait.self] = newValue }
    }
}

struct ColorThemeEnvironmentKey: UITraitBridgedEnvironmentKey {
    static let defaultValue = ColorTheme.purple

    static func read(from traitCollection: UITraitCollection) -> ColorTheme {
        traitCollection.wahjColorTheme
    }

    static func write(to mutableTraits: inout UIMutableTraits, value: ColorTheme) {
        mutableTraits.wahjColorTheme = value
    }
}

extension EnvironmentValues {
    // Set once at the root of the app (WahjApp); read through the dynamic colors.
    var wahjColorTheme: ColorTheme {
        get { self[ColorThemeEnvironmentKey.self] }
        set { self[ColorThemeEnvironmentKey.self] = newValue }
    }
}

extension ColorTheme {
    // A theme color for a role, resolved when it's drawn: the saved theme picks the Color
    // Set and the traits pick light or dark. It reads the saved theme rather than the
    // trait, because drawing surfaces like Canvas don't receive custom traits (they'd fall
    // back to Purple); the trait in the environment is what makes the screens redraw.
    nonisolated static func dynamicColor(_ role: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(named: ColorTheme.current.assetPrefix + role, in: .main, compatibleWith: traits) ?? .clear
        })
    }

    // A fixed pair of colors (Purple, Navy) that follows the theme.
    nonisolated static func dynamicColor(purple: UIColor, navy: UIColor) -> Color {
        Color(uiColor: UIColor { _ in ColorTheme.current == .navy ? navy : purple })
    }
}
