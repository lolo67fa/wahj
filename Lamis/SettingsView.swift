import SwiftUI

// Settings: color theme (Purple / Navy), appearance (same 3 options as Ghala's first-time page)
// and a few general rows. Both are saved with @AppStorage in .standard; WahjApp applies them.
struct SettingsView: View {
    // Device-level (not per account), the same key the app and onboarding use.
    @AppStorage("appearance", store: .standard) private var appearance = Appearance.system
    @Environment(\.openURL) private var openURL
    // Device-level like the appearance: which language Wahj uses.
    @AppStorage(AppLanguage.storageKey, store: .standard) private var language = AppLanguage.arabic
    // Device-level, synced in the iCloud profile: Wahj's colors (Purple is the original).
    @AppStorage(ColorTheme.storageKey, store: .standard) private var colorTheme = ColorTheme.purple

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                // Color theme: Purple (original) or Navy (night sky)
                section(title: String(localized: "اللون")) {
                    HStack(spacing: 10) {
                        ForEach(ColorTheme.allCases, id: \.self) { option in
                            ColorThemeCard(option: option, isSelected: colorTheme == option) {
                                colorTheme = option
                            }
                        }
                    }
                }

                // Appearance
                section(title: String(localized: "المظهر")) {
                    VStack(spacing: 12) {
                        HStack(spacing: 10) {
                            ForEach(Appearance.allCases, id: \.self) { option in
                                AppearanceCard(option: option, isSelected: appearance == option) {
                                    appearance = option
                                }
                            }
                        }
                        Text("«حسب الجهاز» يتبدل تلقائياً مع إعدادات جوالك")
                            .font(.caption)
                            .foregroundStyle(Theme.text.opacity(0.6))
                    }
                }

                // Account (Ghala): who is signed in, and sign out
                section(title: String(localized: "الحساب")) {
                    AccountSection()
                }

                // General
                section(title: String(localized: "عام")) {
                    VStack(spacing: 0) {
                        Button {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        } label: {
                            row(icon: "bell", title: String(localized: "الإشعارات")) {
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.bold())
                                    .foregroundStyle(Theme.text.opacity(0.4))
                            }
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(Theme.border)

                        // اللغة: يفتح صفحة اللغة حقت وهج (مو إعدادات الآيفون)
                        NavigationLink {
                            LanguageSelectionView()
                        } label: {
                            row(icon: "globe", title: String(localized: "اللغة")) {
                                HStack(spacing: 6) {
                                    Text(language.nativeName)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.text.opacity(0.6))
                                    Image(systemName: "chevron.forward")
                                        .font(.footnote.bold())
                                        .foregroundStyle(Theme.text.opacity(0.4))
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(Theme.border)

                        row(icon: "info.circle", title: String(localized: "عن وهج")) {
                            Text("الإصدار \(appVersion)")
                                .font(.subheadline)
                                .foregroundStyle(Theme.text.opacity(0.6))
                        }
                    }
                }
            }
            .padding()
        }
        .scrollIndicators(.hidden)
        .background { StarryBackground() }
        .environment(\.layoutDirection, appLayoutDirection)
        .animation(.snappy, value: appearance)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("الإعدادات")
                .font(.largeTitle).bold()
                .foregroundStyle(Theme.text)
            Spacer()
            Image("app icon?")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
        }
    }

    // A titled group inside a rounded card.
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.text)
            content()
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.border, lineWidth: 1))
        }
    }

    private func row<Trailing: View>(icon: String, title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Theme.pink)
                .frame(width: 32, height: 32)
                .background(Theme.pink.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            Text(title)
                .font(.body)
                .foregroundStyle(Theme.text)
            Spacer()
            trailing()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

// One appearance choice: a small phone with a mini habit card, a title and a subtitle.
// Wahj's language page (opened from Settings): the same cards, colors and
// starry background as Settings. Choosing a language updates the app right away.
struct LanguageSelectionView: View {
    @AppStorage(AppLanguage.storageKey, store: .standard) private var language = AppLanguage.arabic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("اللغة")
                    .font(.largeTitle).bold()
                    .foregroundStyle(Theme.text)

                VStack(spacing: 0) {
                    ForEach(AppLanguage.allCases) { option in
                        Button {
                            guard option != language else { return }
                            AppLanguage.select(option)
                        } label: {
                            HStack(spacing: 12) {
                                Text(option.nativeName)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                Image(systemName: language == option ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(language == option ? Theme.pink : Theme.border)
                            }
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(language == option ? .isSelected : [])

                        if option != AppLanguage.allCases.last {
                            Divider().overlay(Theme.border)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.border, lineWidth: 1))
            }
            .padding()
        }
        .scrollIndicators(.hidden)
        .background { StarryBackground() }
        .environment(\.layoutDirection, appLayoutDirection)
    }
}

private struct AppearanceCard: View {
    let option: Appearance
    let isSelected: Bool
    let action: () -> Void

    private var subtitle: String {
        switch option {
        case .system: String(localized: "يتبع جوالك")
        case .light:  String(localized: "نهاري")
        case .dark:   String(localized: "ليلي")
        }
    }

    // The drawing always shows the mode it stands for (not the current mode), in the current color theme.
    private var darkPalette: PreviewPalette { PreviewPalette.dark(ColorTheme.current) }
    private var lightPalette: PreviewPalette { PreviewPalette.light(ColorTheme.current) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                phoneDrawing
                    .frame(height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isSelected ? Theme.pink : Theme.border, lineWidth: isSelected ? 2.5 : 1)
                    )
                    .overlay(alignment: .topLeading) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.onAccent, Theme.pink)
                                .padding(6)
                        }
                    }
                    .scaleEffect(isSelected ? 1 : 0.96)

                Text(option.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.text)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var phoneDrawing: some View {
        switch option {
        case .dark:
            miniScreen(darkPalette, icon: "moon.fill")
        case .light:
            miniScreen(lightPalette, icon: "sun.max.fill")
        case .system:
            // Half light, half dark.
            HStack(spacing: 0) {
                miniScreen(lightPalette, icon: "sun.max.fill")
                miniScreen(darkPalette, icon: "moon.fill")
            }
        }
    }

    private func miniScreen(_ p: PreviewPalette, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(p.accent)
            // Two tiny habit cards
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 4) {
                    Circle().stroke(p.accent, lineWidth: 1.5).frame(width: 10, height: 10)
                    Capsule().fill(p.line).frame(height: 5)
                }
                .padding(5)
                .background(p.card, in: RoundedRectangle(cornerRadius: 6))
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.screen)
    }
}

// The colors drawn in the small phone previews (light and dark of each color theme).
private struct PreviewPalette {
    let screen, card, line, accent: Color

    static func dark(_ theme: ColorTheme) -> PreviewPalette {
        switch theme {
        case .purple: PreviewPalette(screen: Color(hex: "33203F"), card: Color(hex: "4B2F5C"),
                                     line: Color(hex: "6A4A7C"), accent: Color(hex: "F2B3E6"))
        case .navy: PreviewPalette(screen: Color(hex: "0D1526"), card: Color(hex: "172340"),
                                   line: Color(hex: "2E4068"), accent: Color(hex: "A9C4F5"))
        }
    }

    static func light(_ theme: ColorTheme) -> PreviewPalette {
        switch theme {
        case .purple: PreviewPalette(screen: Color(hex: "FAF0FB"), card: Color(hex: "F4E3F6"),
                                     line: Color(hex: "DDBFE2"), accent: Color(hex: "A0448F"))
        case .navy: PreviewPalette(screen: Color(hex: "F1F4FA"), card: Color(hex: "E3E9F5"),
                                   line: Color(hex: "C3CEE3"), accent: Color(hex: "2F5597"))
        }
    }
}

// One color theme choice: its light and dark side by side, a title and a subtitle.
struct ColorThemeCard: View {
    let option: ColorTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    swatch(PreviewPalette.light(option))
                    swatch(PreviewPalette.dark(option))
                }
                .frame(height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(isSelected ? Theme.pink : Theme.border, lineWidth: isSelected ? 2.5 : 1)
                )
                .overlay(alignment: .topLeading) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.onAccent, Theme.pink)
                            .padding(6)
                    }
                }
                .scaleEffect(isSelected ? 1 : 0.96)

                Text(option.title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.text)
                Text(option.subtitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityHint(option.subtitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // A tiny night sky in the theme's colors: a star and a card.
    private func swatch(_ p: PreviewPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "star.fill")
                .font(.caption)
                .foregroundStyle(p.accent)
            Capsule().fill(p.card).frame(height: 10)
            Capsule().fill(p.line).frame(width: 30, height: 5)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.screen)
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
}
