//
//  AccountDeletion.swift
//  Wahj
//
//  Permanently deletes the Wahj account that is signed in on this device:
//    1. Friends (CloudKit): the user's own journey zones (progress, invites,
//       encouragement), the public invite and directory records they created, and their
//       access to friends' journeys. Other members' own data is never touched.
//    2. Personal data (SwiftData, synced to the user's private iCloud): habits,
//       completions, taps, streak-saver uses, forgiven days and profile, deleted record
//       by record so the deletions reach iCloud too.
//    3. On this device: the account's settings and its local backups and reminders.
//  Then the Wahj session ends. iCloud itself is never signed out.
//
//  Sign in with Apple: revoking the app's Apple sign-in needs Apple's REST API with the
//  app's private key on a server, which Wahj doesn't have; the user is shown how to stop
//  using Sign in with Apple for Wahj in iPhone Settings instead.
//

import Foundation
import UserNotifications

enum AccountDeletionError: LocalizedError {
    case friends(Error)
    case personalData

    var errorDescription: String? {
        switch self {
        case .friends:
            return String(localized: "ما قدرنا نحذف بيانات الأصدقاء من iCloud. تأكد من الاتصال وحاول مرة ثانية. ما انحذف شي من بياناتك الشخصية.")
        case .personalData:
            return String(localized: "انحذفت بيانات الأصدقاء، لكن ما قدرنا نحذف عاداتك. حاول مرة ثانية.")
        }
    }
}

@MainActor
enum AccountDeletion {
    static let justDeletedKey = "accountJustDeleted"

    static func deleteAccount(owner: String, journeys: JourneyService) async throws {
        // 1. Friends first: if this fails, nothing else has been deleted yet.
        do {
            try await journeys.deleteMyFriendsData()
        } catch {
            throw AccountDeletionError.friends(error)
        }

        // 2. Personal data (and its iCloud copy).
        guard let store = PersonalStore(owner: owner), store.deleteAllData() else {
            throw AccountDeletionError.personalData
        }

        // 3. This device: settings, backups and reminders of the account.
        UserDefaults.standard.removePersistentDomain(forName: "wahj.account.\(owner)")
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: support.appendingPathComponent("WahjBackups/\(owner)"))
        }
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()

        // 4. End the Wahj session (the welcome screen shows; iCloud stays signed in) and let
        //    the welcome screen confirm the deletion once.
        UserDefaults.standard.set(true, forKey: justDeletedKey)
        AppIdentity.signOut()
    }
}
