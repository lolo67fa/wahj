//
//  AppIdentity.swift
//  Shared
//
//  Who the device's personal data belongs to: the iCloud account signed into the
//  device (so it syncs to that person's other devices), or "local" when there is no
//  iCloud account (Wahj still works fully on the device).
//
//  Transition from Firebase accounts: the first time an identity is used on a device,
//  the data of the Firebase account that was signed in here (or the only account on the
//  device) is adopted into it. Backups are written first and the old data is kept.
//  FirebaseAuth is only read here to find that previous account; it's removed in phase 6.
//

import Foundation
import CloudKit
import FirebaseAuth

@MainActor
enum AppIdentity {
    static let localOwner = "local"

    // The owner key for this device's data right now.
    static func currentOwner() async -> String {
        let container = CKContainer(identifier: PersonalStore.cloudContainerID)
        guard (try? await container.accountStatus()) == .available,
              let recordID = try? await container.userRecordID() else { return localOwner }
        return "icloud-" + recordID.recordName
    }

    // The iCloud user record name inside an owner key ("icloud-<name>"), nil for "local".
    static func iCloudRecordName(of owner: String) -> String? {
        owner.hasPrefix("icloud-") ? String(owner.dropFirst("icloud-".count)) : nil
    }

    // The previous account whose data this owner should adopt, if any:
    // the Firebase account still signed in on this device, else the only account
    // stored on the device, else the "local" data from before iCloud was available.
    static func previousOwner(for owner: String) -> String? {
        if let uid = Auth.auth().currentUser?.uid, uid != owner { return uid }
        let accounts = storedAccountIDs().filter { $0 != owner && $0 != localOwner }
        if accounts.count == 1 { return accounts[0] }
        if owner != localOwner, storedAccountIDs().contains(localOwner) { return localOwner }
        return nil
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
