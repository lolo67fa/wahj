//
//  AccountMenu.swift
//  Wahj
//
//  Settings entry on the home page, and Settings → الحساب: the name (editable)
//  and the iCloud account the data belongs to. Wahj has no separate sign-in:
//  the account is the iCloud account on the iPhone (see AppIdentity).
//

import SwiftUI

// Gear button on the home page that opens Lamis's Settings page.
struct SettingsButton: View {
    var body: some View {
        NavigationLink {
            SettingsView()
        } label: {
            Image(systemName: "gearshape")
                .font(.title3)
                .foregroundStyle(Theme.pink)
                .frame(width: 44, height: 44)
                .background(Theme.card, in: Circle())
                .overlay(Circle().stroke(Theme.border, lineWidth: 1))
        }
        .accessibilityLabel("الإعدادات")
    }
}

// The account section in Settings: the name and the iCloud account status.
struct AccountSection: View {
    @AppStorage("displayName") private var displayName = ""

    @State private var iCloudConnected = true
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

            // The account is the iCloud account on this iPhone (see AppIdentity); there's
            // no separate Wahj sign-in, so switching accounts happens in iPhone Settings.
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: iCloudConnected ? "checkmark.icloud" : "icloud.slash")
                    .foregroundStyle(Theme.pink)
                    .frame(width: 32, height: 32)
                    .background(Theme.pink.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(iCloudConnected ? String(localized: "متصل بحساب iCloud") : String(localized: "غير متصل بـ iCloud"))
                        .foregroundStyle(Theme.text)
                    Text(iCloudConnected
                         ? String(localized: "عاداتك ونقاطك تتزامن مع أجهزتك. لتبديل الحساب، غيّر حساب iCloud من إعدادات الجوال.")
                         : String(localized: "عاداتك محفوظة على هذا الجهاز. سجّل دخولك إلى iCloud من إعدادات الجوال لتتزامن مع أجهزتك."))
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        }
        .task { iCloudConnected = await AppIdentity.currentOwner() != AppIdentity.localOwner }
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
