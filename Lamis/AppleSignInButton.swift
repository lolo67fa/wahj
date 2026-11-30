//
//  AppleSignInButton.swift
//  Wahj
//
//  Sign in with Apple, drawn in Apple's black / white button style (Human Interface
//  Guidelines) with the title in Wahj's own language. The system button
//  (SignInWithAppleButton) always follows the iPhone's language, so it stayed Arabic
//  when Wahj was switched to English. The sign-in itself is Apple's
//  (ASAuthorizationController), nothing else is involved.
//

import SwiftUI
import AuthenticationServices

struct AppleSignInButton: View {
    let onCompletion: (Result<ASAuthorization, Error>) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var coordinator = AppleSignInCoordinator()

    var body: some View {
        // Black on light backgrounds, white on dark ones, as Apple recommends.
        let isDark = colorScheme == .dark
        Button {
            coordinator.start(onCompletion)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "apple.logo")
                    .font(.system(size: 20, weight: .medium))
                Text("تسجيل الدخول باستخدام Apple")
                    .font(.system(size: 19, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isDark ? Color.black : Color.white)
            .frame(width: 280, height: 60)
            .background(isDark ? Color.white : Color.black, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("تسجيل الدخول باستخدام Apple")
    }
}

// Runs Apple's sign-in sheet and reports the result.
final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate,
                                    ASAuthorizationControllerPresentationContextProviding {
    private var completion: ((Result<ASAuthorization, Error>) -> Void)?

    func start(_ completion: @escaping (Result<ASAuthorization, Error>) -> Void) {
        self.completion = completion
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName]
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated { completion?(.success(authorization)) }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithError error: Error) {
        MainActor.assumeIsolated { completion?(.failure(error)) }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}

#Preview {
    AppleSignInButton { _ in }
        .padding()
}
