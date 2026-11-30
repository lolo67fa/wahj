//
//  LegacyJourneyImport.swift
//  Shared
//
//  Reads friends journeys and invites from the old Firebase storage so they can move
//  to iCloud (see JourneyService.importLegacyJourneys). Read-only: nothing in Firebase
//  is changed or deleted. Only works while the old Firebase session is still on the
//  device. This whole file goes away with Firebase (phase 6).
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

enum LegacyJourneyImport {
    struct Item {
        var journey: SharedJourney
        var member: JourneyMember
        var days: [String]
    }

    // The signed-in Firebase user's journeys, their own member details and completed days.
    static func myJourneys() async -> (firebaseUID: String, journeys: [Item])? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        let db = Firestore.firestore()
        do {
            let index = try await db.collection("users").document(uid).collection("journeys").getDocuments()
            var items: [Item] = []
            for entry in index.documents {
                let ref = db.collection("journeys").document(entry.documentID)
                let journeyDoc = try await ref.getDocument()
                guard let title = journeyDoc.get("habitTitle") as? String else { continue }
                let journey = SharedJourney(
                    id: journeyDoc.documentID,
                    habitTitle: title,
                    habitIcon: journeyDoc.get("habitIcon") as? String ?? "star",
                    habitDays: journeyDoc.get("habitDays") as? [Int] ?? Array(0...6),
                    constellationIndex: journeyDoc.get("constellationIndex") as? Int ?? 0,
                    createdBy: journeyDoc.get("createdBy") as? String ?? "",
                    createdAt: (journeyDoc.get("createdAt") as? Timestamp)?.dateValue()
                )
                let memberDoc = try await ref.collection("members").document(uid).getDocument()
                guard memberDoc.exists, memberDoc.get("active") as? Bool ?? true else { continue }
                let member = JourneyMember(
                    id: uid,
                    displayName: memberDoc.get("displayName") as? String ?? String(localized: "صديق"),
                    role: memberDoc.get("role") as? String ?? "member",
                    streak: memberDoc.get("streak") as? Int ?? 0,
                    active: true,
                    joinedAt: (memberDoc.get("joinedAt") as? Timestamp)?.dateValue()
                )
                let completions = try await ref.collection("completions").whereField("uid", isEqualTo: uid).getDocuments()
                let days = completions.documents.compactMap { $0.get("day") as? String }
                items.append(Item(journey: journey, member: member, days: Array(Set(days)).sorted()))
            }
            journeyTrace("legacy: \(items.count) journeys to move")
            return (uid, items)
        } catch {
            journeyTrace("legacy read failed: \((error as NSError).domain) \((error as NSError).code)")
            return nil
        }
    }

    // An invite created before Friends moved to iCloud.
    static func invite(code: String) async -> InviteSummary? {
        guard Auth.auth().currentUser != nil,
              let doc = try? await Firestore.firestore().collection("invites").document(code).getDocument(),
              doc.exists,
              let journeyId = doc.get("journeyId") as? String,
              let expires = (doc.get("expiresAt") as? Timestamp)?.dateValue() else { return nil }
        return InviteSummary(
            code: code,
            journeyId: journeyId,
            inviterUid: doc.get("inviterUid") as? String ?? "",
            inviterName: doc.get("inviterName") as? String ?? String(localized: "صديق"),
            habitTitle: doc.get("habitTitle") as? String ?? "",
            habitIcon: doc.get("habitIcon") as? String ?? "star",
            habitDays: doc.get("habitDays") as? [Int] ?? Array(0...6),
            constellationIndex: doc.get("constellationIndex") as? Int ?? 0,
            expiresAt: expires,
            revoked: doc.get("revoked") as? Bool ?? false
        )
    }
}
