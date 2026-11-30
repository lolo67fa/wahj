//
//  AppIdentity.swift
//  Shared
//
//  Who the app's personal data belongs to.
//
//  The Wahj account is the user's Apple ID through Sign in with Apple. Apple gives the
//  app a stable user identifier for each Apple ID (the same on all of the user's
//  devices), and the data is kept under "apple-<identifier>". Signing out of Wahj only
//  ends the Wahj session: the data stays on the device and in the user's iCloud under
//  that identifier, and comes back when the same Apple ID signs in again. Another Apple
//  ID signing in gets its own, separate data. Signing out of Wahj never signs the user
//  out of iCloud.
//
//  Without signing in, Wahj can be used on the device only ("local").
//
//  Data stored on the device before Sign in with Apple (the iCloud-based identity
//  "icloud-<recordName>", "local", or an old Firebase account) is adopted once, by the
//  first Apple ID that signs in on this device. Backups are written first; the old data
//  is kept.
//
//  Personal data syncs through the iPhone's iCloud account (private CloudKit database),
//  and Friends use the iCloud identity (CloudKit sharing needs it), see iCloudRecordName().
//

import Foundation
import CloudKit
import AuthenticationServices

@MainActor
enum AppIdentity {
    static let localOwner = "local"

    // Device-level session, read by ContentView with @AppStorage.
    static let appleUserKey = "signedInAppleUserID"
    static let withoutAccountKey = "usesWahjWithoutAccount"
    private static let adoptedKey = "legacyDataAdopted"

    static func owner(forAppleUser id: String) -> String { "apple-" + id }

    // The owner whose data to open now, or nil when signed out (welcome screen).
    // A saved Apple sign-in is checked with Apple: revoked (the user stopped using
    // Sign in with Apple for Wahj in Settings) or not found ends the session. When
    // Apple can't answer (offline) the session stays.
    static func signedInOwner() async -> String? {
        if let id = UserDefaults.standard.string(forKey: appleUserKey) {
            let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: id)
            if state == .revoked || state == .notFound {
                signOut()
                return nil
            }
            return owner(forAppleUser: id)
        }
        return UserDefaults.standard.bool(forKey: withoutAccountKey) ? localOwner : nil
    }

    static func signIn(appleUserID id: String) {
        UserDefaults.standard.set(false, forKey: withoutAccountKey)
        UserDefaults.standard.set(id, forKey: appleUserKey)
    }

    static func continueWithoutAccount() {
        UserDefaults.standard.set(true, forKey: withoutAccountKey)
    }

    // Ends the Wahj session only. Nothing is deleted; iCloud stays signed in.
    static func signOut() {
        UserDefaults.standard.removeObject(forKey: appleUserKey)
        UserDefaults.standard.set(false, forKey: withoutAccountKey)
    }

    static var isSignedInWithApple: Bool {
        UserDefaults.standard.string(forKey: appleUserKey) != nil
    }

    // The iCloud account on the device, for CloudKit (Friends). Right after the device
    // starts, iCloud can answer "not determined yet"; that's retried for a few seconds
    // instead of being treated as "no iCloud".
    static func iCloudRecordName() async -> String? {
        let container = CKContainer(identifier: PersonalStore.cloudContainerID)
        for attempt in 0..<5 {
            switch try? await container.accountStatus() {
            case .available?:
                return try? await container.userRecordID().recordName
            case .couldNotDetermine?, .temporarilyUnavailable?, nil:
                if attempt < 4 { try? await Task.sleep(for: .seconds(1)) }
            default:
                return nil
            }
        }
        return nil
    }

    // The data on this device from before Sign in with Apple, if this is the first Apple
    // ID signing in here. Later Apple IDs never adopt it (it isn't theirs).
    static func legacyOwner(for owner: String) async -> String? {
        guard owner.hasPrefix("apple-"), !UserDefaults.standard.bool(forKey: adoptedKey) else { return nil }
        let stored = storedAccountIDs().filter { !$0.hasPrefix("apple-") }
        if let name = await iCloudRecordName() {
            let icloudOwner = "icloud-" + name
            // On this device, or synced from the user's other devices before Sign in with Apple.
            if stored.contains(icloudOwner) || PersonalStore(owner: icloudOwner)?.isMigrated == true {
                return icloudOwner
            }
        }
        if stored.count == 1 { return stored[0] }
        if stored.contains(localOwner) { return localOwner }
        return nil
    }

    static func markLegacyAdopted() {
        UserDefaults.standard.set(true, forKey: adoptedKey)
    }

    // Accounts that have data on this device (UserDefaults suites "wahj.account.<id>").
    static func storedAccountIDs() -> [String] {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let preferences = library.appendingPathComponent("Preferences")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: preferences.path)) ?? []
        return files.compactMap { name in
            guard name.hasPrefix("wahj.account."), name.hasSuffix(".plist") else { return nil }
            let id = String(name.dropFirst("wahj.account.".count).dropLast(".plist".count))
            let defaults = UserDefaults(suiteName: "wahj.account.\(id)")
            return defaults?.data(forKey: "savedHabits.v2") != nil ? id : nil
        }
    }
}
