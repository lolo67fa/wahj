import SwiftUI
import UIKit

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Lets iCloud wake the app (silently) when friends' progress or encouragement changes.
        application.registerForRemoteNotifications()
        return true
    }

    // A silent iCloud push: fetch friends' changes (new encouragement shows a notification).
    nonisolated func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        await Self.refreshFriends()
    }

    private static func refreshFriends() async -> UIBackgroundFetchResult {
        guard let service = JourneyService.active else { return .noData }
        await service.refreshNow()
        return .newData
    }
}

@main
struct WahjApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self)
    var delegate

    // مصدر بيانات واحد للعادات تستخدمه كل الصفحات.
    @State private var habitStore = HabitStore()
    // الرحلات المشتركة مع الأصدقاء (iCloud) والدعوات اللي وصلت.
    @State private var journeyService = JourneyService()
    @State private var inviteInbox = InviteInbox()
    // فاتح / داكن / حسب الجهاز — من صفحة المظهر في البداية أو الإعدادات.
    @AppStorage("appearance") private var appearance = Appearance.dark
    // لغة وهج نفسها (عربي افتراضيًا، مستقلة عن لغة الجوال). من البداية أو الإعدادات.
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.arabic
    // لون وهج: بنفسجي (الأصلي) أو كحلي. من البداية أو الإعدادات.
    @AppStorage(ColorTheme.storageKey) private var colorTheme = ColorTheme.purple

    init() {
        AppLanguage.current.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(habitStore)
                .environment(journeyService)
                .environment(inviteInbox)
                .preferredColorScheme(appearance.colorScheme)
                // تغيير اللغة يحدّث التطبيق كله فورًا: النصوص والاتجاه (يمين/يسار)
                .environment(\.locale, language.locale)
                .environment(\.layoutDirection, language.layoutDirection)
                // Changing the language or the color theme redraws every screen with it.
                .id("\(language.rawValue)-\(colorTheme.rawValue)")
                .onChange(of: language) { _, newValue in
                    newValue.activate()
                }
                // Chosen on this device just now: the synced profile mustn't put the old value back.
                .onChange(of: colorTheme) {
                    UserDefaults.standard.set(Date.now, forKey: PersonalStore.deviceSettingsChangedKey)
                }
                .onChange(of: appearance) {
                    UserDefaults.standard.set(Date.now, forKey: PersonalStore.deviceSettingsChangedKey)
                }
                // wahj://invite/CODE (والروابط القديمة https://wahj-ad44b.web.app/i/CODE)
                // تنحفظ الدعوة وتفتح بعد تسجيل الدخول والتهيئة.
                .onOpenURL { url in
                    if let code = InviteCode.from(url: url) { inviteInbox.receive(code) }
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL, let code = InviteCode.from(url: url) {
                        inviteInbox.receive(code)
                    }
                }
        }
    }
}
