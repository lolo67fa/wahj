//
//  PersonalStore.swift
//  Shared
//
//  SwiftData storage for one account's personal data (habits, completion log,
//  taps, forgiven days, streak-saver months). HabitStore keeps its interface;
//  this replaces where it saves.
//
//  The models are CloudKit-compatible (every property has a default, no unique
//  constraints, no required relationships), so personal iCloud sync can be
//  switched on later. For now sync is OFF: cloudKitDatabase is .none.
//
//  Safety:
//   - Before the first import, the old data is written to a backup file that is never deleted.
//   - The old UserDefaults data is never deleted; HabitStore keeps writing it too during the
//     transition, so an older build still finds everything (rollback).
//   - The import uses fixed IDs and is marked done only after it's saved and counted,
//     so an interrupted import simply runs again without duplicates.
//

import Foundation
import SwiftData
import CoreData
import os

// MARK: - Models

@Model
final class StoredHabit {
    var id: UUID = UUID()
    var owner: String = ""
    var order: Int = 0
    var name: String = ""
    var icon: String = "book"
    var days: [Int] = []
    var reminderEnabled: Bool = false
    var reminderTime: Date = Date.now
    var durationDays: Int = 21
    var dailyGoal: Int = 1
    var createdAt: Date?
    var lastResolvedDate: Date?
    var favorite: Bool?
    var constellationIndex: Int?
    var journeyStartDate: Date?
    var baselineCompletedDays: Int?
    var sharedJourneyID: String?

    init(owner: String, id: UUID) {
        self.owner = owner
        self.id = id
    }
}

// One completed day of one habit (the day counts once, even if stored twice).
@Model
final class StoredCompletion {
    var owner: String = ""
    var habitID: UUID = UUID()
    var day: String = ""
    var constellationIndex: Int = 0
    var recordedAt: Date = Date.now

    init(owner: String, habitID: UUID, day: String, constellationIndex: Int, recordedAt: Date) {
        self.owner = owner
        self.habitID = habitID
        self.day = day
        self.constellationIndex = constellationIndex
        self.recordedAt = recordedAt
    }
}

// One "+" tap (or the star, with the needed amount). Each tap has its own ID.
@Model
final class StoredTap {
    var id: UUID = UUID()
    var owner: String = ""
    var habitID: UUID = UUID()
    var day: String = ""
    var amount: Int = 1
    var undone: Bool = false
    var tappedAt: Date = Date.now

    init(owner: String, habitID: UUID, day: String, amount: Int) {
        self.owner = owner
        self.habitID = habitID
        self.day = day
        self.amount = amount
    }
}

@Model
final class StoredForgivenDay {
    var owner: String = ""
    var habitID: UUID = UUID()
    var day: String = ""

    init(owner: String, habitID: UUID, day: String) {
        self.owner = owner
        self.habitID = habitID
        self.day = day
    }
}

// The streak saver: one use per calendar month ("yyyy-MM").
@Model
final class StoredSaverUse {
    var owner: String = ""
    var month: String = ""
    var usedAt: Date = Date.now

    init(owner: String, month: String, usedAt: Date) {
        self.owner = owner
        self.month = month
        self.usedAt = usedAt
    }
}

// Written only after the import from the old storage was saved and verified.
@Model
final class StoredMigration {
    var owner: String = ""
    var migratedAt: Date = Date.now
    var habitCount: Int = 0
    var completionCount: Int = 0

    init(owner: String, habitCount: Int, completionCount: Int) {
        self.owner = owner
        self.habitCount = habitCount
        self.completionCount = completionCount
    }
}

// MARK: - Store

// The account's synced settings (name, onboarding, chosen star, celebrations, appearance, color theme).
// The screens keep reading them with @AppStorage; HabitStore mirrors them here.
@Model
final class StoredProfile {
    var owner: String = ""
    var displayName: String = ""
    var hasCompletedOnboarding: Bool = false
    var selectedStarIndex: Int = 0
    var celebrated: String = ""          // "0,1" — constellations whose celebration played
    var appearance: String = ""
    var colorTheme: String = ""         // "purple" or "navy" (empty: not chosen yet)
    var updatedAt: Date = Date.distantPast

    init(owner: String) {
        self.owner = owner
    }
}

@MainActor
final class PersonalStore {
    let owner: String
    private var context: ModelContext

    static let schema = Schema([
        StoredHabit.self, StoredCompletion.self, StoredTap.self,
        StoredForgivenDay.self, StoredSaverUse.self, StoredMigration.self, StoredProfile.self
    ])

    static let cloudContainerID = "iCloud.com.Lamis-AlJabli.wahj"

    // Personal data syncs through the user's private iCloud database (CloudKit,
    // Development environment until promoted). If iCloud can't be used, the same
    // store opens without sync, so nothing on the device is lost.
    // nil only if the store can't be opened at all; HabitStore then uses the old storage.
    static let container: ModelContainer? = {
        let synced = ModelConfiguration("WahjPersonal", schema: schema,
                                        cloudKitDatabase: .private(cloudContainerID))
        if let container = try? ModelContainer(for: schema, configurations: synced) {
            isSyncing = true
            watchCloudEvents()
            return container
        }
        let local = ModelConfiguration("WahjPersonal", schema: schema, cloudKitDatabase: .none)
        return try? ModelContainer(for: schema, configurations: local)
    }()

    // Whether the store opened with iCloud sync.
    private(set) static var isSyncing = false

    // The last iCloud sync events (setup, import, export), for diagnostics and Settings.
    private(set) static var lastExport: (date: Date, succeeded: Bool)?
    private(set) static var lastImport: (date: Date, succeeded: Bool)?
    // Logger is thread-safe (Sendable), so the CloudKit event observer can use it from any thread.
    nonisolated private static let cloudLog = Logger(subsystem: "com.Lamis-AlJabli.wahj", category: "icloud-sync")
    private static var eventObserver: NSObjectProtocol?

    // SwiftData syncs through NSPersistentCloudKitContainer, which reports each setup,
    // import and export. Logged with types, results and error codes only (never data).
    private static func watchCloudEvents() {
        eventObserver = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
            let kind: String
            switch event.type {
            case .setup: kind = "setup"
            case .import: kind = "import"
            case .export: kind = "export"
            @unknown default: kind = "other"
            }
            let error = (event.error as NSError?).map { " error \($0.domain) \($0.code)" } ?? ""
            cloudLog.notice("iCloud \(kind, privacy: .public): \(event.succeeded ? "ok" : "failed", privacy: .public)\(error, privacy: .public)")
            #if DEBUG
            print("[iCloud] \(kind): \(event.succeeded ? "ok" : "failed")\(error)")
            #endif
            MainActor.assumeIsolated {
                if event.type == .export { lastExport = (event.endDate ?? .now, event.succeeded) }
                if event.type == .import { lastImport = (event.endDate ?? .now, event.succeeded) }
            }
        }
    }

    init?(owner: String) {
        guard let container = Self.container else { return nil }
        self.owner = owner
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    // A fresh context, so changes that iCloud imported in the background are read.
    func refresh() {
        guard let container = Self.container else { return }
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    // MARK: Profile (synced settings)

    // The settings keys mirrored into the profile; they live in the account's
    // UserDefaults (read by the screens with @AppStorage); "appearance" and "colorTheme" in .standard.
    // When the appearance or color theme was last chosen on this device (set by WahjApp).
    static let deviceSettingsChangedKey = "deviceSettingsChangedAt"

    static let profileKeys = ["displayName", "hasCompletedOnboarding", "selectedStarIndex", "sky.celebrated.v1"]

    // Saves the device's current settings into the profile.
    func saveProfile(from defaults: UserDefaults) {
        let profile = currentProfile()
        let name = defaults.string(forKey: "displayName") ?? ""
        let onboarded = defaults.bool(forKey: "hasCompletedOnboarding")
        let star = defaults.integer(forKey: "selectedStarIndex")
        let celebrated = Self.union(profile.celebrated, defaults.string(forKey: "sky.celebrated.v1") ?? "")
        let appearance = UserDefaults.standard.string(forKey: "appearance") ?? ""
        let colorTheme = UserDefaults.standard.string(forKey: ColorTheme.storageKey) ?? ""
        // Empty or missing values on a fresh device never overwrite what other devices synced.
        var changed = false
        if !name.isEmpty, profile.displayName != name { profile.displayName = name; changed = true }
        if onboarded && !profile.hasCompletedOnboarding { profile.hasCompletedOnboarding = true; changed = true }
        if defaults.object(forKey: "selectedStarIndex") != nil, profile.selectedStarIndex != star {
            profile.selectedStarIndex = star; changed = true
        }
        if profile.celebrated != celebrated { profile.celebrated = celebrated; changed = true }
        if !appearance.isEmpty, profile.appearance != appearance { profile.appearance = appearance; changed = true }
        if !colorTheme.isEmpty, profile.colorTheme != colorTheme { profile.colorTheme = colorTheme; changed = true }
        if changed { profile.updatedAt = .now }
        commit()
    }

    // Writes the profile (e.g. after another device changed it) into the device's settings.
    func applyProfile(to defaults: UserDefaults) {
        let profile = currentProfile()
        guard profile.updatedAt > .distantPast else { return }   // nothing saved yet
        if !profile.displayName.isEmpty, defaults.string(forKey: "displayName") != profile.displayName {
            defaults.set(profile.displayName, forKey: "displayName")
        }
        // Onboarding "done" is never undone.
        if profile.hasCompletedOnboarding, !defaults.bool(forKey: "hasCompletedOnboarding") {
            defaults.set(true, forKey: "hasCompletedOnboarding")
        }
        if defaults.integer(forKey: "selectedStarIndex") != profile.selectedStarIndex {
            defaults.set(profile.selectedStarIndex, forKey: "selectedStarIndex")
        }
        let celebrated = Self.union(profile.celebrated, defaults.string(forKey: "sky.celebrated.v1") ?? "")
        if defaults.string(forKey: "sky.celebrated.v1") != celebrated, !celebrated.isEmpty {
            defaults.set(celebrated, forKey: "sky.celebrated.v1")
        }
        // Appearance and color theme: a choice made on this device after the profile was
        // last saved wins (it's on its way to the profile), so it's never put back.
        let deviceChange = UserDefaults.standard.object(forKey: Self.deviceSettingsChangedKey) as? Date ?? .distantPast
        guard profile.updatedAt > deviceChange else { return }
        if !profile.appearance.isEmpty, UserDefaults.standard.string(forKey: "appearance") != profile.appearance {
            UserDefaults.standard.set(profile.appearance, forKey: "appearance")
        }
        if !profile.colorTheme.isEmpty, UserDefaults.standard.string(forKey: ColorTheme.storageKey) != profile.colorTheme {
            UserDefaults.standard.set(profile.colorTheme, forKey: ColorTheme.storageKey)
        }
    }

    // The one profile of this account. Two devices may each have created one before
    // syncing: they're merged (newest values, onboarding stays done, celebrations combined).
    private func currentProfile() -> StoredProfile {
        let owner = self.owner
        let all = fetch(FetchDescriptor<StoredProfile>(predicate: #Predicate { $0.owner == owner },
                                                       sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        guard let newest = all.first else {
            let profile = StoredProfile(owner: owner)
            context.insert(profile)
            return profile
        }
        for extra in all.dropFirst() {
            if extra.hasCompletedOnboarding { newest.hasCompletedOnboarding = true }
            newest.celebrated = Self.union(newest.celebrated, extra.celebrated)
            context.delete(extra)
        }
        return newest
    }

    private static func union(_ a: String, _ b: String) -> String {
        Set((a + "," + b).split(separator: ",").map(String.init).filter { !$0.isEmpty })
            .sorted().joined(separator: ",")
    }

    // MARK: Migration from the old storage

    var isMigrated: Bool {
        let owner = self.owner
        return !fetch(FetchDescriptor<StoredMigration>(predicate: #Predicate { $0.owner == owner })).isEmpty
    }

    // Imports the account's data from the old storage. Safe to run again: habits are matched
    // by ID and the log is replaced by the same set, so nothing is duplicated.
    // Returns false (and leaves the account unmarked) if anything didn't add up.
    func importFromOldStorage(habits: [Habit], log: HabitLog, saverDate: Date?) -> Bool {
        let realHabits = habits.filter { !$0.isDemoData }
        save(habits: realHabits)
        save(log: log)

        // Today's existing "+" count becomes one tap, so it isn't lost.
        let today = DayKey.key(for: .now)
        for habit in realHabits where habit.todayCount > 0 {
            guard let last = habit.lastLogDate, Calendar.current.isDateInToday(last),
                  todayCounts()[habit.id] == nil else { continue }
            context.insert(StoredTap(owner: owner, habitID: habit.id, day: today, amount: habit.todayCount))
        }
        if let saverDate, !saverUsed(in: saverDate) {
            context.insert(StoredSaverUse(owner: owner, month: Self.monthKey(saverDate), usedAt: saverDate))
        }
        guard commit() else { return false }

        // Verify before marking it done.
        let completions = Set(log.records.filter(\.isUserCompletion).map { "\($0.habitID)_\($0.day)" })
        guard storedHabits().count == realHabits.count,
              Set(storedCompletions().map { "\($0.habitID)_\($0.day)" }) == completions else { return false }

        context.insert(StoredMigration(owner: owner, habitCount: realHabits.count, completionCount: completions.count))
        return commit()
    }

    // Moves every record of this store's owner to `newOwner` (adopting a previous
    // account's data into the iCloud identity). Nothing is deleted.
    func reassign(to newOwner: String) -> Bool {
        let owner = self.owner
        for item in fetch(FetchDescriptor<StoredHabit>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredCompletion>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredTap>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredForgivenDay>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredSaverUse>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredProfile>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        for item in fetch(FetchDescriptor<StoredMigration>(predicate: #Predicate { $0.owner == owner })) { item.owner = newOwner }
        return commit()
    }

    // MARK: Reading

    // The account's habits (with today's count from taps) and its log.
    func load(keepingLocalFieldsFrom current: [Habit]) -> (habits: [Habit], log: HabitLog) {
        let currentByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let counts = todayCounts()
        let lastTaps = lastTapToday()

        let habits = storedHabits().map { stored -> Habit in
            var habit = currentByID[stored.id] ?? Habit(
                name: stored.name, icon: stored.icon, days: [], reminderEnabled: false,
                reminderTime: stored.reminderTime, durationDays: stored.durationDays, dailyGoal: stored.dailyGoal)
            habit.id = stored.id
            habit.name = stored.name
            habit.icon = stored.icon
            habit.days = Set(stored.days)
            habit.reminderEnabled = stored.reminderEnabled
            habit.reminderTime = stored.reminderTime
            habit.durationDays = stored.durationDays
            habit.dailyGoal = stored.dailyGoal
            habit.createdAt = stored.createdAt
            habit.lastResolvedDate = stored.lastResolvedDate
            habit.favorite = stored.favorite
            habit.constellationIndex = stored.constellationIndex
            habit.journeyStartDate = stored.journeyStartDate
            habit.baselineCompletedDays = stored.baselineCompletedDays
            habit.sharedJourneyID = stored.sharedJourneyID
            habit.isDemo = nil
            // Today's progress comes from the taps (each counted once).
            habit.todayCount = min(counts[stored.id] ?? 0, stored.dailyGoal)
            if let last = lastTaps[stored.id] { habit.lastLogDate = last }
            return habit
        }

        var log = HabitLog()
        // A day counts once even if it was stored twice (e.g. by two devices later on).
        var seen = Set<String>()
        for stored in storedCompletions().sorted(by: { $0.recordedAt < $1.recordedAt }) {
            let key = "\(stored.habitID)_\(stored.day)"
            guard seen.insert(key).inserted else { continue }
            log.records.append(CompletionRecord(habitID: stored.habitID, day: stored.day,
                                                constellationIndex: stored.constellationIndex,
                                                recordedAt: stored.recordedAt, isDemo: nil))
        }
        log.records.sort { ($0.day, $0.recordedAt) < ($1.day, $1.recordedAt) }
        let owner = self.owner
        var forgivenSeen = Set<String>()
        for stored in fetch(FetchDescriptor<StoredForgivenDay>(predicate: #Predicate { $0.owner == owner })) {
            if forgivenSeen.insert("\(stored.habitID)_\(stored.day)").inserted {
                log.forgiven.append(ForgivenDay(habitID: stored.habitID, day: stored.day))
            }
        }
        return (habits, log)
    }

    // Today's tap total per habit.
    func todayCounts() -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for tap in todayTaps() where !tap.undone { counts[tap.habitID, default: 0] += tap.amount }
        return counts
    }

    func saverUsed(in date: Date) -> Bool {
        let owner = self.owner
        let month = Self.monthKey(date)
        return !fetch(FetchDescriptor<StoredSaverUse>(
            predicate: #Predicate { $0.owner == owner && $0.month == month })).isEmpty
    }

    // MARK: Writing

    // Mirrors the habit list: updates by ID, adds new ones, removes deleted ones.
    // (Deleting a habit keeps its completions, so earned points stay.)
    func save(habits: [Habit]) {
        let real = habits.filter { !$0.isDemoData }
        var stored = Dictionary(storedHabits().map { ($0.id, $0) }, uniquingKeysWith: { a, b in
            context.delete(b)   // an accidental duplicate of the same habit: keep one
            return a
        })
        for (index, habit) in real.enumerated() {
            let record = stored.removeValue(forKey: habit.id) ?? {
                let new = StoredHabit(owner: owner, id: habit.id)
                context.insert(new)
                return new
            }()
            Self.copy(habit, order: index, into: record)
        }
        for leftover in stored.values { context.delete(leftover) }
        commit()
    }

    // Mirrors the completion log and forgiven days (demo entries are never stored).
    func save(log: HabitLog) {
        let wanted = Dictionary(
            log.records.filter(\.isUserCompletion).map { ("\($0.habitID)_\($0.day)", $0) },
            uniquingKeysWith: { a, _ in a })
        var have = Set<String>()
        for stored in storedCompletions() {
            let key = "\(stored.habitID)_\(stored.day)"
            if wanted[key] == nil || !have.insert(key).inserted { context.delete(stored) }
        }
        for (key, record) in wanted where !have.contains(key) {
            context.insert(StoredCompletion(owner: owner, habitID: record.habitID, day: record.day,
                                            constellationIndex: record.constellationIndex,
                                            recordedAt: record.recordedAt))
        }

        let owner = self.owner
        var forgivenHave = Set<String>()
        for stored in fetch(FetchDescriptor<StoredForgivenDay>(predicate: #Predicate { $0.owner == owner })) {
            forgivenHave.insert("\(stored.habitID)_\(stored.day)")
        }
        for day in log.forgiven where !forgivenHave.contains("\(day.habitID)_\(day.day)") {
            context.insert(StoredForgivenDay(owner: owner, habitID: day.habitID, day: day.day))
            forgivenHave.insert("\(day.habitID)_\(day.day)")
        }
        commit()
    }

    // A "+" tap: its own record with a unique ID.
    func recordTap(habitID: UUID, amount: Int) {
        guard amount > 0 else { return }
        context.insert(StoredTap(owner: owner, habitID: habitID, day: DayKey.key(for: .now), amount: amount))
        commit()
    }

    // Undo marks today's latest tap (or all of today's taps) as undone.
    func undoTaps(habitID: UUID, all: Bool) {
        let taps = todayTaps().filter { $0.habitID == habitID && !$0.undone }
            .sorted { $0.tappedAt > $1.tappedAt }
        for tap in (all ? taps : Array(taps.prefix(1))) { tap.undone = true }
        commit()
    }

    func recordSaverUse() {
        guard !saverUsed(in: .now) else { return }
        context.insert(StoredSaverUse(owner: owner, month: Self.monthKey(.now), usedAt: .now))
        commit()
    }

    // MARK: Helpers

    private func storedHabits() -> [StoredHabit] {
        let owner = self.owner
        return fetch(FetchDescriptor<StoredHabit>(predicate: #Predicate { $0.owner == owner },
                                           sortBy: [SortDescriptor(\.order)]))
    }

    private func storedCompletions() -> [StoredCompletion] {
        let owner = self.owner
        return fetch(FetchDescriptor<StoredCompletion>(predicate: #Predicate { $0.owner == owner }))
    }

    private func todayTaps() -> [StoredTap] {
        let owner = self.owner
        let today = DayKey.key(for: .now)
        return fetch(FetchDescriptor<StoredTap>(predicate: #Predicate { $0.owner == owner && $0.day == today }))
    }

    private func lastTapToday() -> [UUID: Date] {
        var last: [UUID: Date] = [:]
        for tap in todayTaps() where !tap.undone {
            last[tap.habitID] = max(last[tap.habitID] ?? .distantPast, tap.tappedAt)
        }
        return last
    }

    // MARK: Account deletion

    // Permanently deletes every record of this owner. Each object is deleted one by one
    // (not a batch delete) so the deletions also reach the user's iCloud.
    func deleteAllData() -> Bool {
        let owner = self.owner
        fetch(FetchDescriptor<StoredHabit>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredCompletion>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredTap>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredForgivenDay>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredSaverUse>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredMigration>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        fetch(FetchDescriptor<StoredProfile>(predicate: #Predicate { $0.owner == owner })).forEach(context.delete)
        return commit()
    }

    private func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) -> [T] {
        (try? context.fetch(descriptor)) ?? []
    }

    @discardableResult
    private func commit() -> Bool {
        guard context.hasChanges else { return true }
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            return false
        }
    }

    private static func copy(_ habit: Habit, order: Int, into record: StoredHabit) {
        if record.order != order { record.order = order }
        if record.name != habit.name { record.name = habit.name }
        if record.icon != habit.icon { record.icon = habit.icon }
        let days = habit.days.sorted()
        if record.days != days { record.days = days }
        if record.reminderEnabled != habit.reminderEnabled { record.reminderEnabled = habit.reminderEnabled }
        if record.reminderTime != habit.reminderTime { record.reminderTime = habit.reminderTime }
        if record.durationDays != habit.durationDays { record.durationDays = habit.durationDays }
        if record.dailyGoal != habit.dailyGoal { record.dailyGoal = habit.dailyGoal }
        if record.createdAt != habit.createdAt { record.createdAt = habit.createdAt }
        if record.lastResolvedDate != habit.lastResolvedDate { record.lastResolvedDate = habit.lastResolvedDate }
        if record.favorite != habit.favorite { record.favorite = habit.favorite }
        if record.constellationIndex != habit.constellationIndex { record.constellationIndex = habit.constellationIndex }
        if record.journeyStartDate != habit.journeyStartDate { record.journeyStartDate = habit.journeyStartDate }
        if record.baselineCompletedDays != habit.baselineCompletedDays { record.baselineCompletedDays = habit.baselineCompletedDays }
        if record.sharedJourneyID != habit.sharedJourneyID { record.sharedJourneyID = habit.sharedJourneyID }
    }

    static func monthKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    // MARK: Backup (never deleted)

    // A full copy of the account's old-storage data, written before the first import.
    static func writeBackup(owner: String, habits: [Habit], log: HabitLog, settings: [String: String]) -> URL? {
        struct Backup: Codable {
            var owner: String
            var date: Date
            var habits: [Habit]
            var log: HabitLog
            var settings: [String: String]
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("WahjBackups/\(owner)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "before-swiftdata-" + ISO8601DateFormatter().string(from: .now)
            .replacingOccurrences(of: ":", with: "-") + ".json"
        let url = folder.appendingPathComponent(name)
        let backup = Backup(owner: owner, date: .now, habits: habits, log: log, settings: settings)
        guard let data = try? JSONEncoder().encode(backup), (try? data.write(to: url, options: .atomic)) != nil else {
            return nil
        }
        return url
    }
}
