//
//  AppleSignInButton.swift
//  Wahj
//
//  Apple's system-provided Sign in with Apple button (SignInWithAppleButton, which is
//  ASAuthorizationAppleIDButton), as the Human Interface Guidelines recommend: iOS
//  draws the Apple logo, the title (localized by the system), the proportions and the
//  accessibility label. Wahj only picks the style for the background behind it and
//  the size and corner shape.
//
//  The title follows the app's language as iOS sees it. Wahj saves its own language
//  choice for iOS too (see AppLanguage), so after switching language the button shows
//  the new language from the next launch.
//

import SwiftUI
import AuthenticationServices

struct AppleSignInButton: View {
    let onCompletion: (Result<ASAuthorization, Error>) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            request.requestedScopes = [.fullName]
        } onCompletion: { result in
            onCompletion(result)
        }
        // White on Wahj's dark night background, black on the light one.
        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
        // Larger than Apple's minimum (140 × 30 pt); a full pill like Wahj's other buttons.
        .frame(width: 280, height: 56)
        .clipShape(Capsule())
    }
}

#Preview {
    VStack(spacing: 20) {
        AppleSignInButton { _ in }
        AppleSignInButton { _ in }
            .environment(\.colorScheme, .dark)
            .padding()
            .background(Color.black)
    }
}
