//
//  AccountMenu.swift
//  Wahj
//
//  Settings entry on the home page, and Settings → الحساب: the name (editable),
//  signing out of Wahj (Sign in with Apple, see AppIdentity) and the iCloud sync status.
//

import SwiftUI

// Gear button on the home page that opens Lamis's Settings page.
struct SettingsButton: View {
    // Settings stays open across the redraw after changing the color theme or the language.
    @SceneStorage("wahj.settingsOpen") private var isOpen = false

    var body: some View {
        Button {
            isOpen = true
        } label: {
            Image(systemName: "gearshape")
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .frame(width: 44, height: 44)
                .background(Theme.card, in: Circle())
                .overlay(Circle().stroke(Theme.border, lineWidth: 1))
        }
        .accessibilityLabel("الإعدادات")
        .navigationDestination(isPresented: $isOpen) {
            SettingsView()
        }
    }
}

// The account section in Settings: the name, sign out (or sign in with Apple) and iCloud sync.
struct AccountSection: View {
    @AppStorage("displayName") private var displayName = ""

    @State private var iCloudConnected = true
    @State private var isConfirmingSignOut = false
    private var signedInWithApple: Bool { AppIdentity.isSignedInWithApple }
    // Changing the name: only the name changes; the account and its progress stay the same.
    @State private var isEditingName = false
    @State private var newName = ""

    static let maxNameLength = 30

    var body: some View {
        VStack(spacing: 0) {
            Button {
                newName = displayName
                isEditingName = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle")
                        .foregroundStyle(Theme.pink)
                        .frame(width: 32, height: 32)
                        .background(Theme.pink.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                    Text(displayName.isEmpty ? String(localized: "أضف اسمك") : displayName)
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: "pencil")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(displayName.isEmpty ? String(localized: "أضف اسمك") : String(localized: "اسمك: \(displayName)"))
            .accessibilityHint("تغيير الاسم")

            Divider().overlay(Theme.border)

            // The Wahj account (Sign in with Apple) and the way out of it. Signing out ends
            // only the Wahj session: the data stays in the account and iCloud stays signed in.
            Button {
                if signedInWithApple { isConfirmingSignOut = true } else { AppIdentity.signOut() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: signedInWithApple ? "rectangle.portrait.and.arrow.right" : "apple.logo")
                        .foregroundStyle(signedInWithApple ? AppTheme.error : Theme.pink)
                        .frame(width: 32, height: 32)
                        .background((signedInWithApple ? AppTheme.error : Theme.pink).opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 10))
                    Text(signedInWithApple ? String(localized: "تسجيل الخروج") : String(localized: "سجّل دخولك بـ Apple"))
                        .foregroundStyle(signedInWithApple ? AppTheme.error : Theme.text)
                    Spacer()
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(signedInWithApple ? String(localized: "عاداتك ونقاطك تبقى محفوظة في حسابك")
                                                 : String(localized: "عاداتك على هذا الجهاز تنتقل لحسابك"))

            // Where the data syncs (the iPhone's iCloud account).
            Text(iCloudConnected
                 ? String(localized: "تتزامن عاداتك مع أجهزتك عن طريق iCloud.")
                 : String(localized: "iCloud غير متصل في هذا الجهاز: عاداتك محفوظة عليه، وتتزامن لما تسجّل دخولك إلى iCloud من الإعدادات."))
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
        }
        .task { iCloudConnected = await AppIdentity.iCloudRecordName() != nil }
        .confirmationDialog("تسجيل الخروج من وهج؟", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("تسجيل الخروج", role: .destructive) { AppIdentity.signOut() }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("عاداتك ونقاطك تبقى محفوظة في حسابك، وترجع لما تدخل بنفس Apple ID. حساب iCloud في جوالك ما يتأثر.")
        }
        .alert("تغيير الاسم", isPresented: $isEditingName) {
            TextField("اسمك", text: $newName)
                .textInputAutocapitalization(.words)
            Button("حفظ", action: saveName)
                .disabled(Self.cleaned(newName).isEmpty)
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("يظهر اسمك في الصفحة الرئيسية وعند أصدقائك في الرحلات المشتركة.")
        }
    }

    // Trimmed, single spaces, at most 30 characters.
    static func cleaned(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(maxNameLength))
    }

    // Saved in the account's settings: the iCloud profile carries it to the user's other
    // devices, and the friends' journeys pick it up on their next refresh.
    private func saveName() {
        let name = Self.cleaned(newName)
        guard !name.isEmpty, name != displayName else { return }
        displayName = name
        JourneyService.active?.refresh()
    }
}
