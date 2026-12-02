import SwiftUI
import AuthenticationServices
import CloudKit

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    // لغة وهج: تنختار من أول شاشة (عربي افتراضيًا)
    @AppStorage(AppLanguage.storageKey, store: .standard) private var language = AppLanguage.arabic

    @State private var appleError: String?

    @State private var signedIn = false
    @State private var checkingSession = true

    // Whose data is open: the Apple ID signed in with Sign in with Apple ("apple-…"),
    // or "local" when using Wahj without an account. See Lamis/Persistence/AppIdentity.swift.
    @State private var accountID: String?
    // The Wahj session on this device (set by signing in, cleared by signing out in Settings).
    @AppStorage(AppIdentity.appleUserKey, store: .standard) private var appleUserID = ""
    @AppStorage(AppIdentity.withoutAccountKey, store: .standard) private var withoutAccount = false
    // Set right after the account was deleted (Lamis/AccountDeletion.swift): confirm it once.
    @AppStorage(AccountDeletion.justDeletedKey, store: .standard) private var accountJustDeleted = false
    @Environment(HabitStore.self) private var habitStore
    @Environment(JourneyService.self) private var journeyService

    private let secondaryText = AppTheme.textSecondary

    var body: some View {
        ZStack {
            if checkingSession {
                SpaceBackground()
                ProgressView()
                    .tint(AppTheme.text)
            } else if signedIn, let accountID {
                // كل الصفحات بعد الدخول تقرأ إعداداتها (الاسم، النجمة المختارة...)
                // من بيانات هذا الحساب فقط.
                SignedInRootView(accountID: accountID)
                    .defaultAppStorage(HabitStore.accountDefaults(for: accountID))
                    .id(accountID)
            } else {
                welcomeScreen
            }
        }
        .task { await openIdentity() }
        // Signing in or out (here or in Settings) opens the right account's data.
        .onChange(of: appleUserID) { Task { await openIdentity() } }
        .onChange(of: withoutAccount) { Task { await openIdentity() } }
        // Another iCloud account on the device: Friends follow it (the Wahj account doesn't change).
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
            Task { await openIdentity() }
        }
        // The user stopped using Sign in with Apple for Wahj (iPhone Settings): end the session.
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            AppIdentity.signOut()
        }
    }

    private func openIdentity() async {
        let owner = await AppIdentity.signedInOwner()
        guard let owner else {
            // Signed out: nothing of the account stays in memory; its data stays saved.
            if accountID != nil {
                journeyService.activate(account: nil, store: habitStore)
                habitStore.activate(account: nil)
                accountID = nil
            }
            signedIn = false
            checkingSession = false
            return
        }
        if owner != accountID {
            let legacy = await AppIdentity.legacyOwner(for: owner)
            habitStore.activate(owner: owner, adoptingFrom: legacy)
            if owner.hasPrefix("apple-") { AppIdentity.markLegacyAdopted() }
            accountID = owner
        }
        // Friends use the device's iCloud account (nil without iCloud: Friends asks to sign in to iCloud).
        journeyService.activate(account: await AppIdentity.iCloudRecordName(), store: habitStore)
        signedIn = true
        checkingSession = false
    }

    private var welcomeScreen: some View {
        ZStack {
            SpaceBackground()

            VStack(spacing: 0) {
                Spacer()

                // نُجيمة جوّا المدار: الحلقة تمر وراها وقدامها
                StarOrbit {
                    AnimatedStar(
                        imageName: "starCharacter",
                        size: 183
                    )
                }
                // نفس المكان بالعربي والإنجليزي (ما تنعكس مع اتجاه اللغة)
                .environment(\.layoutDirection, .leftToRight)

                Spacer()
                    .frame(height: 50)

                // Fixed heights: Arabic and English text have different heights,
                // so the star above stays in the same place in both languages.
                Text("وهج")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(
                        AppTheme.text
                    )
                    .frame(height: 52)

                Text("عاداتك اليومية تضوي نجمتك، نجمة بعد نجمة")
                    .font(.system(size: 14))
                    .foregroundStyle(secondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 40, alignment: .top)
                    .padding(.top, 12)

                VStack(spacing: 14) {
                    // زر Apple الأصلي بدون تعديل على شكله، حسب إرشادات Apple:
                    // أسود على الخلفية الفاتحة، وأبيض على الداكنة.
                    AppleSignInButton { result in
                        signInWithApple(result)
                    }

                    // بدون حساب: العادات تنحفظ على هذا الجهاز فقط
                    Button {
                        AppIdentity.continueWithoutAccount()
                    } label: {
                        Text("المتابعة بدون حساب")
                    }
                    .buttonStyle(GlassCapsuleButtonStyle())
                }
                .padding(.top, 48)

                Spacer()

                Text("بالمتابعة توافق على الشروط والخصوصية")
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryText)
                    .frame(height: 16)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 24)

            // اختيار اللغة من البداية: العربي مختار افتراضيًا
            VStack {
                languagePicker
                    .padding(.top, 8)
                Spacer()
            }
        }
        .alert("انحذف حسابك", isPresented: $accountJustDeleted) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text("انحذفت بياناتك من هذا الجهاز ومن iCloud. لإيقاف تسجيل الدخول بـ Apple لوهج: الإعدادات ← اسمك ← تسجيل الدخول بـ Apple ← وهج ← إيقاف الاستخدام.")
        }
        .alert("ما قدرنا ندخّلك", isPresented: Binding(
            get: { appleError != nil },
            set: { if !$0 { appleError = nil } }
        )) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(appleError ?? "")
        }
    }

    // كبسولة صغيرة بألوان وهج: العربية | English
    private var languagePicker: some View {
        HStack(spacing: 4) {
            // Same order in both languages (English left, العربية right); switching only
            // moves the selection, never the options.
            ForEach([AppLanguage.english, AppLanguage.arabic]) { option in
                Button {
                    guard option != language else { return }
                    AppLanguage.select(option)
                } label: {
                    Text(option.nativeName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(language == option ? AppTheme.background : AppTheme.text)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .background(language == option ? AppTheme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(language == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(AppTheme.surface.opacity(0.8), in: Capsule())
        .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeInOut(duration: 0.2), value: language)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("اللغة")
    }

    // Sign in with Apple: Apple's stable user identifier for this Apple ID becomes the
    // Wahj account. Apple shares the name only the first time; it fills an empty name.
    private func signInWithApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            // إذا المستخدم قفل النافذة بنفسه ما نعرض خطأ
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")

        case .success(let authorization):
            guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential else {
                appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")
                return
            }
            let owner = AppIdentity.owner(forAppleUser: apple.user)
            let defaults = HabitStore.accountDefaults(for: owner)
            if let name = apple.fullName?.givenName, !name.isEmpty,
               (defaults.string(forKey: "displayName") ?? "").isEmpty {
                defaults.set(name, forKey: "displayName")
            }
            AppIdentity.signIn(appleUserID: apple.user)
        }
    }
}
