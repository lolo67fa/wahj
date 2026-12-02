//
//  SharedJourneys.swift
//  Shared
//
//  Habit journeys shared between friends, stored in iCloud (CloudKit).
//
//  Each member keeps their own part of a journey in a zone of their *own* private
//  iCloud database, named "journey-<journeyId>":
//    Journey     habit title/icon/days, constellation, creator (a copy in every member's zone)
//    Member      display name, role, streak, active, joined date
//    c-<day>     one Completion per completed day (so a day can never count twice)
//    invite-<code>  the member's own invites (to list and cancel them on any of their devices)
//    cheer-<day>-<member>  an encouragement sent to another member (one per friend per day)
//  The zone is shared with the other members READ-ONLY (a zone-wide CKShare), so
//  nobody can change anyone else's progress.
//
//  To find each other, members use a small directory in the app's public database
//  (each record can only be changed by the person who created it):
//    invite.<code>         the invite: journey summary, expiry, revoked
//    link.<journeyId>.<n>  one per member: the link to that member's read-only zone
//
//  Only the shared habit, the members' display names, streaks and completed days are
//  shared. Personal habits, emails and passwords never are.
//

import Foundation
import CloudKit
import Security
import UserNotifications
import os

// Step-by-step log for the friends feature: ids, counts and error codes only.
let journeyLog = Logger(subsystem: "com.ghalaalshreef.wahj", category: "journeys")

// Logs a friends-feature step (ids, counts, error codes; never names or emails).
// Debug builds also print it, so it shows in the device console.
func journeyTrace(_ message: String) {
    journeyLog.notice("\(message, privacy: .public)")
    #if DEBUG
    print("[Journeys] \(message)")
    #endif
}

// MARK: - Invite codes

enum InviteCode {
    // Crockford base32: no I, L, O, U, so codes are easy to read and type.
    nonisolated private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    nonisolated static let length = 20                 // 20 × 5 bits = 100 random bits
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    // The old invite page's address; links shared before are still recognized.
    static let legacyWebHost = "wahj-ad44b.web.app"

    static func make() -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        precondition(status == errSecSuccess, "No secure random bytes")
        // 256 is a multiple of 32, so `% 32` has no bias.
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    // Accepts what people paste or type: lower case, spaces, dashes, O/I/L look-alikes.
    nonisolated static func normalize(_ input: String) -> String? {
        var code = input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        code = String(code.map { $0 == "O" ? "0" : ($0 == "I" || $0 == "L") ? "1" : $0 })
        guard code.count == length, code.allSatisfy(alphabet.contains) else { return nil }
        return code
    }

    static func formatted(_ code: String) -> String {
        stride(from: 0, to: code.count, by: 5).map { start in
            let from = code.index(code.startIndex, offsetBy: start)
            let to = code.index(from, offsetBy: min(5, code.count - start))
            return String(code[from..<to])
        }.joined(separator: "-")
    }

    static func appLink(for code: String) -> URL { URL(string: "wahj://invite/\(code)")! }

    // wahj://invite/CODE (or an older https://wahj-ad44b.web.app/i/CODE link)
    static func from(url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "wahj", url.host == "invite" {
            return parts.first.flatMap(normalize)
        }
        if url.scheme == "https", url.host == legacyWebHost || url.host == "wahj-ad44b.firebaseapp.com",
           parts.count == 2, parts[0] == "i" {
            return normalize(parts[1])
        }
        return nil
    }
}

// An invite opened before signing in (or before onboarding) waits here on this
// device; RootView picks it up once the account is ready. It holds only the code.
@Observable
final class InviteInbox {
    private static let key = "pendingInviteCode"
    private(set) var code: String? = UserDefaults.standard.string(forKey: InviteInbox.key)

    func receive(_ code: String) {
        self.code = code
        UserDefaults.standard.set(code, forKey: Self.key)
    }

    func clear() {
        code = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}

// MARK: - Models

struct SharedJourney: Identifiable, Equatable {
    let id: String
    var habitTitle: String
    var habitIcon: String
    var habitDays: [Int]
    var constellationIndex: Int
    var createdBy: String
    var createdAt: Date?
}

struct JourneyMember: Identifiable, Equatable {
    let id: String          // the member's iCloud user record name
    var displayName: String
    var role: String        // "owner" or "member"
    var streak: Int
    var active: Bool
    var joinedAt: Date?
}

struct JourneyCompletion: Equatable {
    let uid: String
    let day: String
}

struct JourneyState: Identifiable, Equatable {
    var journey: SharedJourney
    var members: [JourneyMember]
    var completions: [JourneyCompletion]

    var id: String { journey.id }

    // Built only from this journey's completions; 5 each, complete at 100.
    var points: Int {
        min(completions.count * HabitProgress.pointsPerCompletion, HabitProgress.pointsPerConstellation)
    }

    func contribution(of uid: String) -> Int {
        completions.filter { $0.uid == uid }.count * HabitProgress.pointsPerCompletion
    }

    // The member completed the shared habit today.
    func didCompleteToday(_ uid: String, now: Date = .now) -> Bool {
        let today = DayKey.key(for: now)
        return completions.contains { $0.uid == uid && $0.day == today }
    }

    // Today is one of the shared habit's days and this member hasn't completed it yet:
    // the moment a friend's encouragement helps most.
    func isWaitingToday(_ uid: String, now: Date = .now) -> Bool {
        guard journey.habitDays.contains(DayKey.weekdayIndex(of: now)) else { return false }
        let today = DayKey.key(for: now)
        return !completions.contains { $0.uid == uid && $0.day == today }
    }
}

struct InviteSummary: Identifiable, Equatable {
    let code: String
    let journeyId: String
    let inviterUid: String
    let inviterName: String
    let habitTitle: String
    let habitIcon: String
    let habitDays: [Int]
    let constellationIndex: Int
    let expiresAt: Date
    let revoked: Bool

    var id: String { code }
    var isExpired: Bool { expiresAt < .now }
}

enum InviteLookup: Equatable {
    case ready(InviteSummary)
    case invalid
    case expired
    case revoked
    case alreadyMember(journeyId: String)
}

enum InviteAcceptResult: Equatable {
    case joined(journeyId: String)
    case alreadyMember(journeyId: String)
    case invalid, expired, revoked
}

enum JourneyError: LocalizedError {
    case notSignedIn
    case invalid, expired, revoked

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return String(localized: "سجّل دخولك إلى iCloud في إعدادات الجوال لتستخدم الأصدقاء.")
        case .invalid: return String(localized: "رمز الدعوة غير صحيح.")
        case .expired: return String(localized: "انتهت صلاحية هذه الدعوة.")
        case .revoked: return String(localized: "أُلغيت هذه الدعوة.")
        }
    }
}

// MARK: - CloudKit layout

enum JourneyRecords {
    static let zonePrefix = "journey-"
    static let journeyType = "Journey"
    static let memberType = "Member"
    static let completionType = "Completion"
    static let inviteType = "Invite"
    static let cheerType = "Cheer"
    static let publicInviteType = "JourneyInvite"
    static let publicLinkType = "JourneyLink"

    static let journeyName = "journey"
    static let memberName = "member"

    static func zoneName(_ journeyId: String) -> String { zonePrefix + journeyId }

    static func journeyID(fromZone name: String) -> String? {
        name.hasPrefix(zonePrefix) ? String(name.dropFirst(zonePrefix.count)) : nil
    }

    static func completionName(_ day: String) -> String { "c-" + day }
    static func ownInviteName(_ code: String) -> String { "invite-" + code }
    static func cheerName(to member: String, day: String) -> String { "cheer-\(day)-\(member)" }
    static func publicInviteID(_ code: String) -> CKRecord.ID { CKRecord.ID(recordName: "invite." + code) }
    static func linkID(_ journeyId: String, _ index: Int) -> CKRecord.ID {
        CKRecord.ID(recordName: "link.\(journeyId).\(index)")
    }
}

// An encouragement one member sent another (kept in the sender's own zone).
private struct Cheer {
    var to: String
    var day: String
    var sentAt: Date
}

// What one member's zone holds.
private struct MemberZone {
    var journey: SharedJourney?
    var member: JourneyMember?
    var days: Set<String> = []
    var invites: [InviteSummary] = []
    var cheers: [Cheer] = []
}

// MARK: - Service

@Observable
final class JourneyService {
    // The iCloud user record name of the person using the app (nil without iCloud).
    private(set) var accountID: String?
    private(set) var states: [JourneyState] = []
    private(set) var syncError: String?
    // "journeyId|memberId" for friends the user already encouraged today.
    private(set) var cheeredToday: Set<String> = []
    // journeyId -> names of the friends who encouraged the user today (shown in the journey page).
    private(set) var cheersReceivedToday: [String: [String]] = [:]

    // The service in use, for iCloud pushes that arrive through the app delegate.
    @ObservationIgnored static weak var active: JourneyService?

    @ObservationIgnored private weak var store: HabitStore?
    @ObservationIgnored fileprivate var mine: [String: MemberZone] = [:]               // journeyId -> my zone
    @ObservationIgnored fileprivate var friends: [String: [String: MemberZone]] = [:]  // journeyId -> member -> zone
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var needsAnotherRefresh = false
    @ObservationIgnored private var generation = 0

    @ObservationIgnored private lazy var container = CKContainer(identifier: PersonalStore.cloudContainerID)
    private var privateDB: CKDatabase { container.privateCloudDatabase }
    private var sharedDB: CKDatabase { container.sharedCloudDatabase }
    private var publicDB: CKDatabase { container.publicCloudDatabase }

    // Called whenever the iCloud account changes (nil: no iCloud account on the device).
    func activate(account recordName: String?, store: HabitStore) {
        guard recordName != accountID else { return }
        stopListening()
        accountID = recordName
        self.store = store
        store.completionObserver = nil
        guard recordName != nil else { return }
        Self.active = self

        store.completionObserver = { [weak self] habit, day, done in
            self?.syncCompletion(of: habit, day: day, done: done)
        }
        let generation = generation
        Task {
            await subscribeToFriendsChanges()
            guard generation == self.generation else { return }
            refresh()
        }
        // Friends' progress arrives by fetching; this keeps the page current while the app is open.
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    func state(for journeyId: String) -> JourneyState? {
        states.first { $0.id == journeyId }
    }

    private var displayName: String {
        let name = store?.displayName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? String(localized: "صديق") : name
    }

    private func zoneID(_ journeyId: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: JourneyRecords.zoneName(journeyId), ownerName: CKCurrentUserDefaultName)
    }

    private func isMe(_ user: CKRecord.ID?) -> Bool {
        guard let name = user?.recordName else { return false }
        return name == CKCurrentUserDefaultName || name == accountID
    }

    // MARK: Loading

    private func stopListening() {
        generation += 1
        refreshTask?.cancel(); refreshTask = nil
        pollTask?.cancel(); pollTask = nil
        needsAnotherRefresh = false
        mine = [:]; friends = [:]
        states = []
        syncError = nil
    }

    // Fetches everything again: the user's own zones, new members, and friends' zones.
    // Calls made while a refresh is running are merged into one more refresh.
    func refresh() {
        guard accountID != nil else { return }
        guard refreshTask == nil else { needsAnotherRefresh = true; return }
        let generation = generation
        refreshTask = Task {
            await load(generation: generation)
            guard generation == self.generation else { return }
            refreshTask = nil
            if needsAnotherRefresh {
                needsAnotherRefresh = false
                refresh()
            }
        }
    }

    // A refresh the caller can wait for (an iCloud push in the background).
    func refreshNow() async {
        refresh()
        await refreshTask?.value
    }

    private func load(generation: Int) async {
        do {
            var mineNow: [String: MemberZone] = [:]
            for zone in try await privateDB.allRecordZones() {
                guard let journeyId = JourneyRecords.journeyID(fromZone: zone.zoneID.zoneName) else { continue }
                mineNow[journeyId] = parse(try await records(in: zone.zoneID, of: privateDB), owner: accountID ?? "")
            }
            let joined = mineNow.filter { $0.value.member?.active == true }.map(\.key)

            // Members who joined since last time: open their read-only zones.
            for journeyId in joined { await acceptNewMembers(of: journeyId) }

            var friendsNow: [String: [String: MemberZone]] = [:]
            for zone in try await sharedDB.allRecordZones() {
                guard let journeyId = JourneyRecords.journeyID(fromZone: zone.zoneID.zoneName),
                      joined.contains(journeyId),
                      let content = try? await records(in: zone.zoneID, of: sharedDB) else { continue }
                friendsNow[journeyId, default: [:]][zone.zoneID.ownerName] = parse(content, owner: zone.zoneID.ownerName)
            }

            guard generation == self.generation else { return }
            mine = mineNow
            friends = friendsNow
            publish()
            syncError = nil
            await deliverCheers()
            journeyTrace("refresh:\(joined.count) journeys, \(friendsNow.values.map(\.count).reduce(0, +)) friend zones")
            await reconcile()
        } catch {
            journeyTrace("refresh failed: \(Self.describe(error))")
            if generation == self.generation { syncError = error.localizedDescription }
        }
    }

    // Every record in a zone (the zones are small: one journey).
    private func records(in zoneID: CKRecordZone.ID, of database: CKDatabase) async throws -> [CKRecord] {
        var result: [CKRecord] = []
        var token: CKServerChangeToken?
        var more = true
        while more {
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            result += changes.modificationResultsByID.values.compactMap { try? $0.get().record }
            token = changes.changeToken
            more = changes.moreComing
        }
        return result
    }

    fileprivate func parse(_ records: [CKRecord], owner: String) -> MemberZone {
        var zone = MemberZone()
        for record in records {
            switch record.recordType {
            case JourneyRecords.journeyType:
                guard let journeyId = JourneyRecords.journeyID(fromZone: record.recordID.zoneID.zoneName) else { break }
                zone.journey = Self.journey(from: record, id: journeyId)
            case JourneyRecords.memberType:
                zone.member = Self.member(from: record, id: owner)
            case JourneyRecords.completionType:
                if let day = record["day"] as? String { zone.days.insert(day) }
            case JourneyRecords.inviteType:
                if let invite = Self.ownInvite(from: record, inviter: owner) { zone.invites.append(invite) }
            case JourneyRecords.cheerType:
                if let to = record["to"] as? String, let day = record["day"] as? String {
                    zone.cheers.append(Cheer(to: to, day: day, sentAt: record["sentAt"] as? Date ?? .distantPast))
                }
            default:
                break
            }
        }
        return zone
    }

    fileprivate func publish() {
        guard let me = accountID else { states = []; cheeredToday = []; cheersReceivedToday = [:]; return }
        let today = DayKey.key(for: .now)
        cheeredToday = Set(mine.flatMap { journeyId, zone in
            zone.cheers.filter { $0.day == today }.map { "\(journeyId)|\($0.to)" }
        })
        cheersReceivedToday = friends.compactMapValues { zones in
            let names = zones.values
                .filter { zone in zone.cheers.contains { $0.to == me && $0.day == today } }
                .compactMap { $0.member?.displayName }
                .sorted()
            return names.isEmpty ? nil : names
        }
        states = mine.compactMap { journeyId, own -> JourneyState? in
            guard let ownMember = own.member, ownMember.active else { return nil }
            let others = friends[journeyId] ?? [:]
            // The creator's copy of the journey is the reference; every member keeps one.
            let creatorCopy = others.values.first { $0.member?.role == "owner" }?.journey
            guard let journey = creatorCopy ?? own.journey ?? others.values.compactMap(\.journey).first else { return nil }

            var members = [ownMember]
            var completions = own.days.map { JourneyCompletion(uid: me, day: $0) }
            for (uid, zone) in others where uid != me {
                guard let member = zone.member else { continue }
                members.append(member)
                completions += zone.days.map { JourneyCompletion(uid: uid, day: $0) }
            }
            return JourneyState(
                journey: journey,
                members: members.sorted { ($0.joinedAt ?? .distantPast) < ($1.joinedAt ?? .distantPast) },
                completions: completions.sorted { ($0.day, $0.uid) < ($1.day, $1.uid) }
            )
        }
        .sorted { ($0.journey.createdAt ?? .distantPast) > ($1.journey.createdAt ?? .distantPast) }
    }

    // MARK: Directory of members

    // All member links of a journey: link.<id>.0, .1, … are claimed in order, never deleted.
    private func links(of journeyId: String) async throws -> [CKRecord] {
        var found: [CKRecord] = []
        var start = 0
        while start < 200 {
            let ids = (start..<start + 10).map { JourneyRecords.linkID(journeyId, $0) }
            let results = try await publicDB.records(for: ids)
            var reachedEnd = false
            for id in ids {
                if case .success(let record)? = results[id] { found.append(record) } else { reachedEnd = true }
            }
            if reachedEnd { break }
            start += 10
        }
        return found
    }

    // Publishes the link to the user's read-only zone so the other members can open it.
    // A slot already taken by someone else can't be overwritten (only its creator can
    // change a public record), so the user takes the next free one.
    private func publishLink(journeyId: String, shareURL: URL) async throws {
        let existing = try await links(of: journeyId)
        if let own = existing.first(where: { isMe($0.creatorUserRecordID) }) {
            guard own["shareURL"] as? String != shareURL.absoluteString else { return }
            own["shareURL"] = shareURL.absoluteString
            _ = try await publicDB.modifyRecords(saving: [own], deleting: [], savePolicy: .changedKeys)
            return
        }
        var index = existing.count
        while index < existing.count + 50 {
            let record = CKRecord(recordType: JourneyRecords.publicLinkType, recordID: JourneyRecords.linkID(journeyId, index))
            record["journeyID"] = journeyId
            record["shareURL"] = shareURL.absoluteString
            let result = try await publicDB.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
            switch result.saveResults[record.recordID] {
            case .success?:
                journeyTrace("publishLink: slot \(index)")
                return
            case .failure(let error)?:
                let code = (error as? CKError)?.code
                guard code == .serverRecordChanged || code == .permissionFailure else { throw error }
                index += 1      // someone else has this slot
            case nil:
                index += 1
            }
        }
        throw JourneyError.invalid
    }

    // Opens (accepts) the read-only zones of members this device hasn't opened yet.
    private func acceptNewMembers(of journeyId: String) async {
        guard let me = accountID, let links = try? await links(of: journeyId) else { return }
        let key = "journeys.opened.\(me)"
        var opened = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        for link in links where !isMe(link.creatorUserRecordID) {
            guard let text = link["shareURL"] as? String, !opened.contains(text), let url = URL(string: text) else { continue }
            do {
                let metadata = try await container.shareMetadata(for: url)
                if metadata.participantRole != .owner {
                    _ = try await container.accept(metadata)
                }
                opened.insert(text)
                journeyTrace("opened a member zone of \(journeyId)")
            } catch {
                journeyTrace("open member zone failed: \(Self.describe(error))")
            }
        }
        UserDefaults.standard.set(Array(opened), forKey: key)
    }

    // MARK: Writing the user's own zone

    // Creates (or reuses) the user's zone for a journey with its read-only share,
    // and publishes the share link. Returns nothing; the records are saved in `records`.
    private func writeOwnZone(journeyId: String, records: [CKRecord], title: String) async throws {
        let zoneID = zoneID(journeyId)
        _ = try await privateDB.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])

        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        var share: CKShare
        if let existing = try? await privateDB.record(for: shareID) as? CKShare {
            share = existing
        } else {
            share = CKShare(recordZoneID: zoneID)
            share.publicPermission = .readOnly
            share[CKShare.SystemFieldKey.title] = title
        }

        let result = try await privateDB.modifyRecords(saving: records + [share], deleting: [], savePolicy: .changedKeys)
        for case .failure(let error) in result.saveResults.values { throw error }
        if case .success(let saved as CKShare)? = result.saveResults[share.recordID] { share = saved }

        guard let url = share.url else { throw JourneyError.invalid }
        try await publishLink(journeyId: journeyId, shareURL: url)
    }

    private func journeyRecord(_ journey: SharedJourney) -> CKRecord {
        let record = CKRecord(recordType: JourneyRecords.journeyType,
                              recordID: CKRecord.ID(recordName: JourneyRecords.journeyName, zoneID: zoneID(journey.id)))
        record["habitTitle"] = journey.habitTitle
        record["habitIcon"] = journey.habitIcon
        record["habitDays"] = journey.habitDays.sorted()
        record["constellationIndex"] = journey.constellationIndex
        record["createdBy"] = journey.createdBy
        record["createdAt"] = journey.createdAt ?? .now
        return record
    }

    private func memberRecord(_ journeyId: String, fields: [String: CKRecordValue]) -> CKRecord {
        let record = CKRecord(recordType: JourneyRecords.memberType,
                              recordID: CKRecord.ID(recordName: JourneyRecords.memberName, zoneID: zoneID(journeyId)))
        for (key, value) in fields { record[key] = value }
        return record
    }

    private func completionRecord(_ journeyId: String, day: String, at date: Date = .now) -> CKRecord {
        let record = CKRecord(recordType: JourneyRecords.completionType,
                              recordID: CKRecord.ID(recordName: JourneyRecords.completionName(day), zoneID: zoneID(journeyId)))
        record["day"] = day
        record["recordedAt"] = date
        return record
    }

    // MARK: Creating a journey and invites

    // Shares one of the user's habits as a new journey. The user is its first member.
    func createJourney(for habit: Habit, constellationIndex: Int) async throws -> String {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        let journeyId = UUID().uuidString
        let journey = SharedJourney(id: journeyId, habitTitle: habit.name, habitIcon: habit.icon,
                                    habitDays: habit.days.sorted(), constellationIndex: constellationIndex,
                                    createdBy: me, createdAt: .now)
        let member = JourneyMember(id: me, displayName: displayName, role: "owner",
                                   streak: habit.streak, active: true, joinedAt: .now)
        journeyTrace("createJourney: saving \(journeyId)")
        do {
            try await writeOwnZone(journeyId: journeyId, records: [
                journeyRecord(journey),
                memberRecord(journeyId, fields: Self.fields(of: member))
            ], title: habit.name)
        } catch {
            journeyTrace("createJourney failed: \(Self.describe(error))")
            throw error
        }
        journeyTrace("createJourney: done")

        mine[journeyId] = MemberZone(journey: journey, member: member)
        publish()
        store?.linkHabit(habit.id, toJourney: journeyId)
        refresh()
        return journeyId
    }

    // A new random invite to an existing journey, valid for 7 days.
    func createInvite(for journeyId: String) async throws -> InviteSummary {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        guard let journey = state(for: journeyId)?.journey ?? mine[journeyId]?.journey else { throw JourneyError.invalid }

        let code = InviteCode.make()
        let expires = Date.now.addingTimeInterval(InviteCode.lifetime)
        let invite = InviteSummary(code: code, journeyId: journeyId, inviterUid: me, inviterName: displayName,
                                   habitTitle: journey.habitTitle, habitIcon: journey.habitIcon,
                                   habitDays: journey.habitDays, constellationIndex: journey.constellationIndex,
                                   expiresAt: expires, revoked: false)
        journeyTrace("createInvite: writing invite for journey \(journeyId)")
        defer { journeyTrace("createInvite: finished") }

        // The public invite (anyone with the code can read it; only the user can change it).
        let shared = CKRecord(recordType: JourneyRecords.publicInviteType, recordID: JourneyRecords.publicInviteID(code))
        shared["journeyID"] = journeyId
        shared["inviterName"] = invite.inviterName
        shared["habitTitle"] = invite.habitTitle
        shared["habitIcon"] = invite.habitIcon
        shared["habitDays"] = invite.habitDays
        shared["constellationIndex"] = invite.constellationIndex
        shared["expiresAt"] = expires
        shared["revoked"] = false
        let saved = try await publicDB.modifyRecords(saving: [shared], deleting: [], savePolicy: .ifServerRecordUnchanged)
        if case .failure(let error)? = saved.saveResults[shared.recordID] { throw error }

        // The user's own copy, to list and cancel it later on any of their devices.
        let own = CKRecord(recordType: JourneyRecords.inviteType,
                           recordID: CKRecord.ID(recordName: JourneyRecords.ownInviteName(code), zoneID: zoneID(journeyId)))
        own["code"] = code
        own["expiresAt"] = expires
        own["revoked"] = false
        _ = try await privateDB.modifyRecords(saving: [own], deleting: [], savePolicy: .changedKeys)
        mine[journeyId]?.invites.append(invite)
        return invite
    }

    // The user's own invites to a journey that can still be used.
    func activeInvites(for journeyId: String) async throws -> [InviteSummary] {
        guard let me = accountID else { return [] }
        let records = try await records(in: zoneID(journeyId), of: privateDB)
        let invites = parse(records, owner: me).invites
        mine[journeyId]?.invites = invites
        let journey = state(for: journeyId)?.journey
        return invites
            .filter { !$0.revoked && !$0.isExpired }
            .map { invite in
                InviteSummary(code: invite.code, journeyId: journeyId, inviterUid: me, inviterName: displayName,
                              habitTitle: journey?.habitTitle ?? "", habitIcon: journey?.habitIcon ?? "star",
                              habitDays: journey?.habitDays ?? Array(0...6),
                              constellationIndex: journey?.constellationIndex ?? 0,
                              expiresAt: invite.expiresAt, revoked: false)
            }
            .sorted { $0.expiresAt > $1.expiresAt }
    }

    func revokeInvite(_ code: String) async throws {
        let shared = try await publicDB.record(for: JourneyRecords.publicInviteID(code))
        shared["revoked"] = true
        _ = try await publicDB.modifyRecords(saving: [shared], deleting: [], savePolicy: .changedKeys)

        if let journeyId = shared["journeyID"] as? String {
            let own = CKRecord(recordType: JourneyRecords.inviteType,
                               recordID: CKRecord.ID(recordName: JourneyRecords.ownInviteName(code), zoneID: zoneID(journeyId)))
            own["revoked"] = true
            _ = try? await privateDB.modifyRecords(saving: [own], deleting: [], savePolicy: .changedKeys)
        }
    }

    // MARK: Opening and accepting an invite

    func lookup(_ code: String) async throws -> InviteLookup {
        guard accountID != nil else { throw JourneyError.notSignedIn }
        journeyTrace("lookup invite")
        let invite: InviteSummary
        do {
            let record = try await publicDB.record(for: JourneyRecords.publicInviteID(code))
            guard let parsed = Self.invite(from: record, code: code) else { return .invalid }
            invite = parsed
        } catch let error as CKError where error.code == .unknownItem {
            return .invalid
        }
        if invite.revoked { return .revoked }
        if invite.isExpired { return .expired }
        // Checked on the server too: the user may have joined on another of their devices.
        let memberOnServer = isActiveMember(of: invite.journeyId) ? true : (try? await ownMemberIsActive(invite.journeyId)) == true
        if memberOnServer { return .alreadyMember(journeyId: invite.journeyId) }
        return .ready(invite)
    }

    private func isActiveMember(of journeyId: String) -> Bool {
        mine[journeyId]?.member?.active == true
    }

    private func ownMemberIsActive(_ journeyId: String) async throws -> Bool {
        let record = try await privateDB.record(for: CKRecord.ID(recordName: JourneyRecords.memberName, zoneID: zoneID(journeyId)))
        return record["active"] as? Bool ?? true
    }

    // Joining twice (tapping twice, opening the link again, or the inviter opening
    // their own invite) never adds a second membership: each person has exactly one
    // zone and one member record per journey.
    func accept(_ invite: InviteSummary) async throws -> InviteAcceptResult {
        guard let me = accountID else { throw JourneyError.notSignedIn }
        journeyTrace("accept: checking the invite again")
        switch try await lookup(invite.code) {
        case .alreadyMember(let journeyId): return .alreadyMember(journeyId: journeyId)
        case .invalid: return .invalid
        case .expired: return .expired
        case .revoked: return .revoked
        case .ready: break
        }

        let journeyId = invite.journeyId
        let journey = SharedJourney(id: journeyId, habitTitle: invite.habitTitle, habitIcon: invite.habitIcon,
                                    habitDays: invite.habitDays, constellationIndex: invite.constellationIndex,
                                    createdBy: invite.inviterUid, createdAt: nil)
        // Someone who left and comes back keeps their earlier completions and join date.
        let previous = try? await privateDB.record(for: CKRecord.ID(recordName: JourneyRecords.memberName, zoneID: zoneID(journeyId)))
        let member = JourneyMember(id: me, displayName: displayName,
                                   role: previous?["role"] as? String ?? "member",
                                   streak: 0, active: true,
                                   joinedAt: previous?["joinedAt"] as? Date ?? .now)
        var fields = Self.fields(of: member)
        fields["inviteCode"] = invite.code as CKRecordValue
        try await writeOwnZone(journeyId: journeyId, records: [
            journeyRecord(journey), memberRecord(journeyId, fields: fields)
        ], title: invite.habitTitle)
        journeyTrace("accept: joined \(journeyId)")

        await acceptNewMembers(of: journeyId)
        mine[journeyId] = MemberZone(journey: journey, member: member)
        publish()
        if store?.habit(forJourney: journeyId) == nil {
            store?.addSharedHabit(title: invite.habitTitle, icon: invite.habitIcon,
                                  days: Set(invite.habitDays), journeyID: journeyId)
        }
        refresh()
        return .joined(journeyId: journeyId)
    }

    // MARK: Leaving

    // The member is marked inactive; their past completions stay in the journey.
    func leave(_ journeyId: String) async throws {
        guard accountID != nil else { throw JourneyError.notSignedIn }
        let record = memberRecord(journeyId, fields: ["active": false as CKRecordValue])
        let result = try await privateDB.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
        if case .failure(let error)? = result.saveResults[record.recordID] { throw error }
        mine[journeyId]?.member?.active = false
        publish()
        if let habit = store?.habit(forJourney: journeyId) {
            store?.linkHabit(habit.id, toJourney: nil)
        }
    }

    // MARK: Syncing progress

    // Mirrors a completion of a shared habit. The record is named after the day,
    // so syncing again can never count the same day twice.
    private func syncCompletion(of habit: Habit, day: String, done: Bool) {
        guard accountID != nil, let journeyId = habit.sharedJourneyID, isActiveMember(of: journeyId) else { return }
        if done { mine[journeyId]?.days.insert(day) } else { mine[journeyId]?.days.remove(day) }
        publish()
        Task {
            do {
                if done {
                    removePendingDeletion(journeyId, day)
                    _ = try await privateDB.modifyRecords(saving: [completionRecord(journeyId, day: day)],
                                                          deleting: [], savePolicy: .changedKeys)
                } else {
                    addPendingDeletion(journeyId, day)
                    try await deleteCompletion(journeyId, day)
                }
                try await syncStreak(of: habit, journeyId: journeyId)
            } catch {
                // Kept for the next refresh (adds come back from the personal log, deletions from the pending list).
                journeyTrace("syncCompletion failed: \(Self.describe(error))")
                syncError = error.localizedDescription
            }
        }
    }

    private func deleteCompletion(_ journeyId: String, _ day: String) async throws {
        let id = CKRecord.ID(recordName: JourneyRecords.completionName(day), zoneID: zoneID(journeyId))
        let result = try await privateDB.modifyRecords(saving: [], deleting: [id])
        if case .failure(let error)? = result.deleteResults[id], (error as? CKError)?.code != .unknownItem { throw error }
        removePendingDeletion(journeyId, day)
    }

    // Undone completions that couldn't reach iCloud yet (offline), retried on refresh.
    private var pendingKey: String { "journeys.pendingDeletions.\(accountID ?? "")" }
    private func pendingDeletions() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: pendingKey) ?? []) }
    private func addPendingDeletion(_ journeyId: String, _ day: String) {
        UserDefaults.standard.set(Array(pendingDeletions().union(["\(journeyId)|\(day)"])), forKey: pendingKey)
    }
    private func removePendingDeletion(_ journeyId: String, _ day: String) {
        UserDefaults.standard.set(Array(pendingDeletions().subtracting(["\(journeyId)|\(day)"])), forKey: pendingKey)
    }

    // Called when the app comes back to the front.
    func syncStreaks() {
        refresh()
    }

    private func syncStreak(of habit: Habit, journeyId: String) async throws {
        let current = store?.habits.first { $0.id == habit.id }?.streak ?? habit.streak
        guard mine[journeyId]?.member?.streak != current else { return }
        _ = try await privateDB.modifyRecords(saving: [memberRecord(journeyId, fields: ["streak": current as CKRecordValue])],
                                              deleting: [], savePolicy: .changedKeys)
        mine[journeyId]?.member?.streak = current
        publish()
    }

    // Brings the user's own zones up to date with their personal log: completions made
    // offline or on another device, undone ones, the streak and their display name.
    private func reconcile() async {
        guard let store else { return }
        for deletion in pendingDeletions() {
            let parts = deletion.split(separator: "|").map(String.init)
            guard parts.count == 2 else { continue }
            try? await deleteCompletion(parts[0], parts[1])
            mine[parts[0]]?.days.remove(parts[1])
        }
        let pending = pendingDeletions()
        let calendar = Calendar.current
        for habit in store.habits {
            guard let journeyId = habit.sharedJourneyID, let own = mine[journeyId],
                  let member = own.member, member.active else { continue }

            var missing: [CKRecord] = []
            var day = calendar.startOfDay(for: member.joinedAt ?? .now)
            let today = calendar.startOfDay(for: .now)
            var steps = 0
            while day <= today, steps < 400 {
                let key = DayKey.key(for: day)
                if store.isCompleted(habit, on: day), !own.days.contains(key), !pending.contains("\(journeyId)|\(key)") {
                    missing.append(completionRecord(journeyId, day: key, at: day))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
                steps += 1
            }

            var fields: [String: CKRecordValue] = [:]
            if member.streak != habit.streak { fields["streak"] = habit.streak as CKRecordValue }
            if member.displayName != displayName { fields["displayName"] = displayName as CKRecordValue }
            if !fields.isEmpty { missing.append(memberRecord(journeyId, fields: fields)) }
            guard !missing.isEmpty else { continue }

            do {
                _ = try await privateDB.modifyRecords(saving: missing, deleting: [], savePolicy: .changedKeys)
                for record in missing where record.recordType == JourneyRecords.completionType {
                    if let key = record["day"] as? String { mine[journeyId]?.days.insert(key) }
                }
                if fields["streak"] != nil { mine[journeyId]?.member?.streak = habit.streak }
                if fields["displayName"] != nil { mine[journeyId]?.member?.displayName = displayName }
                journeyTrace("reconcile \(journeyId): \(missing.count) updates")
            } catch {
                journeyTrace("reconcile failed: \(Self.describe(error))")
            }
        }
        publish()
    }

    // MARK: Account deletion

    // Removes everything this user put in iCloud for Friends: their own journey zones
    // (progress, invites, encouragement; the read-only shares end with them), the public
    // invite and directory records they created, and their access to friends' journeys.
    // Other members' own zones and data are never touched.
    func deleteMyFriendsData() async throws {
        guard let me = accountID else { return }
        let ownZones = try await privateDB.allRecordZones()
            .filter { JourneyRecords.journeyID(fromZone: $0.zoneID.zoneName) != nil }
        var publicIDs: [CKRecord.ID] = []
        for zone in ownZones {
            guard let journeyId = JourneyRecords.journeyID(fromZone: zone.zoneID.zoneName) else { continue }
            let content = parse((try? await records(in: zone.zoneID, of: privateDB)) ?? [], owner: me)
            publicIDs += content.invites.map { JourneyRecords.publicInviteID($0.code) }
            publicIDs += ((try? await links(of: journeyId)) ?? []).filter { isMe($0.creatorUserRecordID) }.map(\.recordID)
        }
        if !publicIDs.isEmpty {
            _ = try await publicDB.modifyRecords(saving: [], deleting: publicIDs)
        }
        if !ownZones.isEmpty {
            _ = try await privateDB.modifyRecordZones(saving: [], deleting: ownZones.map(\.zoneID))
        }
        // For a participant, deleting a shared zone only removes their access.
        let joined = try await sharedDB.allRecordZones()
            .filter { JourneyRecords.journeyID(fromZone: $0.zoneID.zoneName) != nil }
        if !joined.isEmpty {
            _ = try await sharedDB.modifyRecordZones(saving: [], deleting: joined.map(\.zoneID))
        }
        _ = try? await sharedDB.modifySubscriptions(saving: [], deleting: ["wahj-friends-changes"])
        for key in ["journeys.opened.", "journeys.cheersSeen.", "journeys.subscribed.", "journeys.pendingDeletions."] {
            UserDefaults.standard.removeObject(forKey: key + me)
        }
        journeyTrace("account deletion: \(ownZones.count) own zones, \(joined.count) joined, \(publicIDs.count) public records")
        stopListening()
    }

    // MARK: Encouragement

    func hasCheered(_ memberID: String, in journeyId: String) -> Bool {
        cheeredToday.contains("\(journeyId)|\(memberID)")
    }

    // Sends a friend encouragement: once per friend per day, saved in the user's own
    // zone. The friend's app finds it on its next refresh (an iCloud push when one
    // arrives, opening the app, or every minute while it's open) and shows a notification.
    func cheer(_ memberID: String, in journeyId: String) async throws {
        guard accountID != nil else { throw JourneyError.notSignedIn }
        guard isActiveMember(of: journeyId), !hasCheered(memberID, in: journeyId) else { return }
        let day = DayKey.key(for: .now)
        let record = CKRecord(recordType: JourneyRecords.cheerType,
                              recordID: CKRecord.ID(recordName: JourneyRecords.cheerName(to: memberID, day: day),
                                                    zoneID: zoneID(journeyId)))
        record["to"] = memberID
        record["day"] = day
        record["sentAt"] = Date.now
        let result = try await privateDB.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
        if case .failure(let error)? = result.saveResults[record.recordID] { throw error }
        mine[journeyId]?.cheers.append(Cheer(to: memberID, day: day, sentAt: .now))
        publish()
        journeyTrace("cheer sent in \(journeyId)")
    }

    // Shows a notification for each new encouragement sent to the user (once each;
    // older than two days are only marked as seen).
    private func deliverCheers() async {
        let fresh = takeNewCheers()
        guard !fresh.isEmpty else { return }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        for cheer in fresh {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "تشجيع من \(cheer.from)")
            content.body = String(localized: "\(cheer.from) يشجعك في «\(cheer.habit)». كمّلوا نجمتكم سوا!")
            content.sound = .default
            content.threadIdentifier = "wahj.cheers"
            let request = UNNotificationRequest(identifier: "wahj.cheer.\(cheer.id)", content: content, trigger: nil)
            try? await center.add(request)
        }
        journeyTrace("cheers: \(fresh.count) new")
    }

    // Encouragement sent to the user that wasn't shown yet; marks everything as seen.
    fileprivate func takeNewCheers() -> [(id: String, from: String, habit: String)] {
        guard let me = accountID else { return [] }
        let key = "journeys.cheersSeen.\(me)"
        var seen = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        var fresh: [(id: String, from: String, habit: String)] = []
        for (journeyId, zones) in friends {
            let habit = state(for: journeyId)?.journey.habitTitle ?? ""
            for (uid, zone) in zones {
                for cheer in zone.cheers where cheer.to == me {
                    let id = "\(journeyId)|\(uid)|\(cheer.day)"
                    guard seen.insert(id).inserted else { continue }
                    if cheer.sentAt > .now.addingTimeInterval(-2 * 24 * 60 * 60) {
                        fresh.append((id, zone.member?.displayName ?? String(localized: "صديق"), habit))
                    }
                }
            }
        }
        UserDefaults.standard.set(Array(seen), forKey: key)
        return fresh
    }

    // Asks iCloud to wake the app when a friend's zone changes (silent push).
    // Silent pushes are not guaranteed, so refreshes also run on opening and every minute.
    private func subscribeToFriendsChanges() async {
        guard let me = accountID else { return }
        let key = "journeys.subscribed.\(me)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: "wahj-friends-changes")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        do {
            _ = try await sharedDB.modifySubscriptions(saving: [subscription], deleting: [])
            UserDefaults.standard.set(true, forKey: key)
            journeyTrace("subscribed to friends changes")
        } catch {
            journeyTrace("subscribe failed: \(Self.describe(error))")
        }
    }

    // MARK: Parsing

    private static func fields(of member: JourneyMember) -> [String: CKRecordValue] {
        [
            "displayName": member.displayName as CKRecordValue,
            "role": member.role as CKRecordValue,
            "streak": member.streak as CKRecordValue,
            "active": member.active as CKRecordValue,
            "joinedAt": (member.joinedAt ?? .now) as CKRecordValue
        ]
    }

    private static func journey(from record: CKRecord, id: String) -> SharedJourney? {
        guard let title = record["habitTitle"] as? String else { return nil }
        return SharedJourney(
            id: id,
            habitTitle: title,
            habitIcon: record["habitIcon"] as? String ?? "star",
            habitDays: record["habitDays"] as? [Int] ?? Array(0...6),
            constellationIndex: record["constellationIndex"] as? Int ?? 0,
            createdBy: record["createdBy"] as? String ?? "",
            createdAt: record["createdAt"] as? Date
        )
    }

    private static func member(from record: CKRecord, id: String) -> JourneyMember {
        JourneyMember(
            id: id,
            displayName: record["displayName"] as? String ?? String(localized: "صديق"),
            role: record["role"] as? String ?? "member",
            streak: record["streak"] as? Int ?? 0,
            active: record["active"] as? Bool ?? true,
            joinedAt: record["joinedAt"] as? Date
        )
    }

    // The user's own invite copy (journey details are filled in by the caller).
    private static func ownInvite(from record: CKRecord, inviter: String) -> InviteSummary? {
        guard let code = record["code"] as? String, let expires = record["expiresAt"] as? Date,
              let journeyId = JourneyRecords.journeyID(fromZone: record.recordID.zoneID.zoneName) else { return nil }
        return InviteSummary(code: code, journeyId: journeyId, inviterUid: inviter, inviterName: "",
                             habitTitle: "", habitIcon: "star", habitDays: Array(0...6), constellationIndex: 0,
                             expiresAt: expires, revoked: record["revoked"] as? Bool ?? false)
    }

    private static func invite(from record: CKRecord, code: String) -> InviteSummary? {
        guard let journeyId = record["journeyID"] as? String,
              let expires = record["expiresAt"] as? Date else { return nil }
        return InviteSummary(
            code: code,
            journeyId: journeyId,
            inviterUid: record.creatorUserRecordID?.recordName ?? "",
            inviterName: record["inviterName"] as? String ?? String(localized: "صديق"),
            habitTitle: record["habitTitle"] as? String ?? "",
            habitIcon: record["habitIcon"] as? String ?? "star",
            habitDays: record["habitDays"] as? [Int] ?? Array(0...6),
            constellationIndex: record["constellationIndex"] as? Int ?? 0,
            expiresAt: expires,
            revoked: record["revoked"] as? Bool ?? false
        )
    }

    private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) \(ns.code)"
    }
}
