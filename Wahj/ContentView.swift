import SwiftUI
import FirebaseAuth
import AuthenticationServices
import CryptoKit
import CloudKit

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    // لغة وهج: تنختار من أول شاشة (عربي افتراضيًا)
    @AppStorage(AppLanguage.storageKey, store: .standard) private var language = AppLanguage.arabic

    // nonce لكل محاولة دخول بـ Apple (Firebase يتأكد منه)
    @State private var appleNonce = ""
    @State private var appleSigningIn = false
    @State private var appleError: String?

    @State private var showLogin = false
    @State private var signedIn = false
    @State private var checkingSession = true

    // Who the data belongs to: the device's iCloud account (or "local" without iCloud).
    // There's no password sign-in anymore; see Shared/Persistence/AppIdentity.swift.
    @State private var accountID: String?
    // Set once the user taps the welcome button (device level).
    @AppStorage("hasStartedWahj", store: .standard) private var hasStarted = false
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
        // Signing into another iCloud account on the device switches to that person's data.
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
            Task { await openIdentity() }
        }
    }

    private func openIdentity() async {
        let owner = await AppIdentity.currentOwner()
        guard owner != accountID else { checkingSession = false; return }
        habitStore.activate(owner: owner, adoptingFrom: AppIdentity.previousOwner(for: owner))
        // Friends use the same iCloud account (nil without iCloud: Friends asks to sign in to iCloud).
        journeyService.activate(account: AppIdentity.iCloudRecordName(of: owner), store: habitStore)
        accountID = owner
        // Existing users (data or a previous sign-in) skip the welcome screen.
        if Auth.auth().currentUser != nil || !habitStore.habits.isEmpty
            || HabitStore.accountDefaults(for: owner).bool(forKey: "hasCompletedOnboarding") {
            hasStarted = true
        }
        signedIn = hasStarted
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

                Spacer()
                    .frame(height: 50)

                Text("وهج")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(
                        AppTheme.text
                    )

                Text("عاداتك اليومية تضوي نجمتك، نجمة بعد نجمة")
                    .font(.system(size: 14))
                    .foregroundStyle(secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)

                VStack(spacing: 14) {
                    // زر Apple الأصلي بدون تعديل على شكله، حسب إرشادات Apple.
                    // مخفي لين يتفعّل حساب Apple Developer (شوف AppleSignIn.isEnabled).
                    if AppleSignIn.isEnabled {
                        SignInWithAppleButton(.signIn) { request in
                            appleNonce = AppleSignIn.randomNonce()
                            request.requestedScopes = [.fullName, .email]
                            request.nonce = AppleSignIn.sha256(appleNonce)
                        } onCompletion: { result in
                            signInWithApple(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(width: 280, height: 60)
                        .clipShape(Capsule())
                        .disabled(appleSigningIn)
                        .overlay {
                            if appleSigningIn { ProgressView() }
                        }
                    }

                    Button {
                        // No password sign-in: the data belongs to the device's iCloud account.
                        hasStarted = true
                        signedIn = true
                    } label: {
                        Text("ابدأ")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(
                                AppTheme.background
                            )
                            .frame(width: 280, height: 60)
                            .background(AppTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 48)

                Spacer()

                Text("بالمتابعة توافق على الشروط والخصوصية")
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryText)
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
            ForEach(AppLanguage.allCases) { option in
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("اللغة")
    }

    // يحوّل بيانات Apple لحساب Firebase، فتبقى العادات والأصدقاء على نفس النظام
    // (نفس هوية Apple ترجع لنفس الحساب، ما ينسوى حساب ثاني).
    private func signInWithApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            // إذا المستخدم قفل النافذة بنفسه ما نعرض خطأ
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            AuthErrorDiagnostics.log(error, operation: "appleAuthorization")
            appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")

        case .success(let authorization):
            guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = apple.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                appleError = String(localized: "صار خطأ مع Apple، نحاول مرة ثانية؟")
                return
            }
            let credential = OAuthProvider.appleCredential(
                withIDToken: idToken,
                rawNonce: appleNonce,
                fullName: apple.fullName
            )
            appleSigningIn = true
            Task { @MainActor in
                defer { appleSigningIn = false }
                do {
                    let auth = try await Auth.auth().signIn(with: credential)
                    // Apple يرسل الاسم أول مرة بس، فنحفظه في الحساب
                    if auth.user.displayName?.isEmpty ?? true,
                       let name = apple.fullName?.givenName, !name.isEmpty {
                        let change = auth.user.createProfileChangeRequest()
                        change.displayName = name
                        try? await change.commitChanges()
                    }
                } catch {
                    AuthErrorDiagnostics.log(error, operation: "appleSignIn")
                    appleError = String(localized: "صار خطأ في الدخول، نحاول مرة ثانية؟")
                }
            }
        }
    }
}

// أدوات nonce لـ Sign in with Apple مع Firebase
enum AppleSignIn {
    // مقفول لين يتأكد اشتراك Apple Developer: Sign in with Apple يحتاج
    // Capability في الحساب المدفوع، وتفعيل مزوّد Apple في Firebase.
    static let isEnabled = false

    static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in
            charset[Int.random(in: 0..<charset.count, using: &generator)]
        })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

private struct EmailLoginView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var creatingAccount = false
    @State private var isLoading = false
    @State private var message = ""
    @State private var showMessage = false

    private let pink = AppTheme.accent

    private var cleanEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SpaceBackground()

                ScrollView {
                    VStack(spacing: 20) {
                        AnimatedStar(
                            imageName: "starCharacter",
                            size: 100
                        )
                        .padding(.top, 30)

                        Text(
                            creatingAccount
                            ? String(localized: "ابدأ رحلتك معنا")
                            : String(localized: "نورت من جديد")
                        )
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(AppTheme.text)

                        Text(
                            creatingAccount
                            ? String(localized: "أنشئ حسابك بالإيميل وكلمة المرور")
                            : String(localized: "سجّل دخولك بالإيميل وكلمة المرور")
                        )
                        .font(.system(size: 14))
                        .foregroundStyle(pink.opacity(0.85))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("البريد الإلكتروني")

                            TextField(
                                "name@example.com",
                                text: $email
                            )
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(16)
                            .background(
                                AppTheme.field,
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                            .environment(
                                \.layoutDirection,
                                .leftToRight
                            )

                            Text("كلمة المرور")
                                .padding(.top, 8)

                            SecureField(
                                String(localized: "كلمة المرور"),
                                text: $password
                            )
                            .textContentType(
                                creatingAccount
                                ? .newPassword
                                : .password
                            )
                            .padding(16)
                            .background(
                                AppTheme.field,
                                in: RoundedRectangle(cornerRadius: 16)
                            )

                            if creatingAccount {
                                Text("تأكيد كلمة المرور")
                                    .padding(.top, 8)

                                SecureField(
                                    String(localized: "أعد كتابة كلمة المرور"),
                                    text: $confirmPassword
                                )
                                .textContentType(.newPassword)
                                .padding(16)
                                .background(
                                    AppTheme.field,
                                    in: RoundedRectangle(cornerRadius: 16)
                                )
                            }
                        }
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.text)
                        .disabled(isLoading)

                        if !creatingAccount {
                            Button("نسيت كلمة المرور؟") {
                                resetPassword()
                            }
                            .foregroundStyle(pink)
                            .frame(
                                maxWidth: .infinity,
                                alignment: .trailing
                            )
                            .disabled(isLoading)
                        }

                        Button {
                            authenticate()
                        } label: {
                            Group {
                                if isLoading {
                                    ProgressView()
                                        .tint(
                                            AppTheme.onAccent
                                        )
                                } else {
                                    Text(
                                        creatingAccount
                                        ? String(localized: "إنشاء حساب")
                                        : String(localized: "تسجيل الدخول")
                                    )
                                    .fontWeight(.bold)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .foregroundStyle(
                                AppTheme.onAccent
                            )
                            .background(pink, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(
                            isLoading ||
                            cleanEmail.isEmpty ||
                            password.isEmpty ||
                            (
                                creatingAccount &&
                                confirmPassword.isEmpty
                            )
                        )
                        .opacity(
                            cleanEmail.isEmpty || password.isEmpty
                            ? 0.6
                            : 1
                        )

                        Button {
                            creatingAccount.toggle()
                            password = ""
                            confirmPassword = ""
                        } label: {
                            Text(
                                creatingAccount
                                ? String(localized: "عندك حساب؟ سجّل دخولك")
                                : String(localized: "ما عندك حساب؟ أنشئ حسابًا")
                            )
                            .foregroundStyle(pink)
                        }
                        .disabled(isLoading)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(
                creatingAccount ? String(localized: "إنشاء حساب") : String(localized: "تسجيل الدخول")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("إغلاق") {
                        dismiss()
                    }
                    .foregroundStyle(pink)
                    .disabled(isLoading)
                }
            }
        }
        .environment(\.layoutDirection, appLayoutDirection)
        .interactiveDismissDisabled(isLoading)
        .alert("تنبيه", isPresented: $showMessage) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private func authenticate() {
        if creatingAccount {
            guard password == confirmPassword else {
                displayMessage(String(localized: "كلمتا المرور غير متطابقتين."))
                return
            }

            guard password.count >= 6 else {
                displayMessage(String(localized: "اكتب كلمة مرور من ٦ أحرف على الأقل."))
                return
            }
        }

        isLoading = true

        Task { @MainActor in
            defer { isLoading = false }

            do {
                if creatingAccount {
                    _ = try await Auth.auth().createUser(
                        withEmail: cleanEmail,
                        password: password
                    )
                } else {
                    _ = try await Auth.auth().signIn(
                        withEmail: cleanEmail,
                        password: password
                    )
                }

                password = ""
                confirmPassword = ""
                dismiss()
            } catch {
                AuthErrorDiagnostics.log(error, operation: creatingAccount ? "createUser" : "signIn")
                displayMessage(authenticationMessage(for: error))
            }
        }
    }

    private func resetPassword() {
        guard !cleanEmail.isEmpty else {
            displayMessage(String(localized: "اكتب بريدك الإلكتروني أولًا."))
            return
        }

        isLoading = true

        Task { @MainActor in
            defer { isLoading = false }

            do {
                try await Auth.auth().sendPasswordReset(
                    withEmail: cleanEmail
                )

                displayMessage(
                    String(localized: "إذا كان البريد مرتبطًا بحساب، بتوصلك رسالة لاستعادة كلمة المرور. شيّك البريد غير المرغوب أيضًا.")
                )
            } catch {
                AuthErrorDiagnostics.log(error, operation: "sendPasswordReset")
                displayMessage(authenticationMessage(for: error))
            }
        }
    }

    private func displayMessage(_ text: String) {
        message = text
        showMessage = true
    }

    private func authenticationMessage(for error: Error) -> String {
        switch (error as NSError).code {
        case AuthErrorCode.invalidEmail.rawValue:
            return String(localized: "صيغة البريد الإلكتروني غير صحيحة.")

        case AuthErrorCode.emailAlreadyInUse.rawValue:
            return String(localized: "البريد مسجّل من قبل. اختر تسجيل الدخول.")

        case AuthErrorCode.weakPassword.rawValue:
            return String(localized: "كلمة المرور ضعيفة. اختر كلمة أطول وأقوى.")

        case AuthErrorCode.wrongPassword.rawValue,
             AuthErrorCode.userNotFound.rawValue,
             AuthErrorCode.invalidCredential.rawValue:
            return String(localized: "تعذّر الدخول. تأكد من البريد وكلمة المرور.")

        case AuthErrorCode.networkError.rawValue:
            return String(localized: "تأكد من اتصال الإنترنت وحاول مرة ثانية.")

        case AuthErrorCode.operationNotAllowed.rawValue:
            return String(localized: "فعّل Email/Password من إعدادات Authentication في Firebase.")

        case AuthErrorCode.tooManyRequests.rawValue:
            return String(localized: "المحاولات كثيرة. انتظر قليلًا وحاول مرة ثانية.")

        case AuthErrorCode.userDisabled.rawValue:
            return String(localized: "هذا الحساب موقوف. تواصل مع مسؤول التطبيق.")

        default:
            return error.localizedDescription
        }
    }
}
