import SwiftUI
import UserNotifications
import CoreData   // .NSPersistentStoreRemoteChange (SwiftData's iCloud sync runs on Core Data)

// A single habit the user is tracking.
// `dailyGoal` is how many times per day (e.g. drink water 15 times),
// `todayCount` is how many times they've logged it today.
struct Habit: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var icon: String
    var days: Set<Int>          // 0 = Saturday ... 6 = Friday
    var reminderEnabled: Bool
    var reminderTime: Date
    var durationDays: Int
    var dailyGoal: Int
    var todayCount = 0
    var completedDays = 0
    var lastLogDate: Date?

    // Used to detect missed days. Optional so older saved habits still load.
    var createdAt: Date? = .now
    var lastCompletedDate: Date?
    var previousCompletedDate: Date?   // restored when today's completion is undone
    var lastResolvedDate: Date?        // last time a missed day was handled
    // Optional so habits saved before these existed still load.
    var favorite: Bool?
    var streakCount: Int?              // completed days in a row (reset by "start a new streak")
    // The constellation chosen on the star selection screen when the habit was created.
    var constellationIndex: Int?
    // Set by "start a new streak": the journey counts again from this day.
    var journeyStartDate: Date?
    // Days completed before the completion log existed (imported from older data).
    var baselineCompletedDays: Int?
    // Example habits for previews only, never part of a real account.
    var isDemo: Bool?
    // The friends journey (CloudKit journey id) this habit is shared in, if any.
    var sharedJourneyID: String?

    var isFavorite: Bool { favorite ?? false }
    var streak: Int { streakCount ?? 0 }

    var isDoneToday: Bool { todayCount >= dailyGoal }
    var isFinished: Bool { completedDays >= durationDays }
    var isScheduledToday: Bool { days.contains(Habit.dayIndex(of: .now)) }
    var canLogToday: Bool { isScheduledToday && !isFinished && !isDoneToday }
    var todayProgress: Double { Double(todayCount) / Double(max(dailyGoal, 1)) }

    // Converts a date to our day index (0 = Saturday ... 6 = Friday).
    // Calendar weekdays are 1 = Sunday ... 7 = Saturday, so `% 7` maps Saturday to 0.
    static func dayIndex(of date: Date) -> Int {
        Calendar.current.component(.weekday, from: date) % 7
    }
}

extension Habit: ProgressTrackable {
    var isDemoData: Bool { isDemo ?? false }
}

// Holds all habits and the completion log for the signed-in account and saves
// them in SwiftData (synced through the user's private iCloud database; the old
// per-account UserDefaults is still written for rollback). Points, unlocked constellations and streaks are always
// recomputed from the log, so undoing a completion can't leave stale points.
@Observable
final class HabitStore {
    var habits: [Habit] = [] {
        didSet { if canPersist { save() } }
    }
    // True only while a signed-in account's data is loaded.
    @ObservationIgnored private var canPersist = false
    @ObservationIgnored private var includeDemo = false
    @ObservationIgnored private var defaults: UserDefaults = .standard

    // The account whose data is loaded ("apple-…" or "local", see AppIdentity; nil when signed out).
    private(set) var accountID: String?
    private(set) var log = HabitLog()

    // Computed from the log by recompute().
    private(set) var constellations = HabitProgress.Constellations()
    private(set) var appStreak = 0
    // The real current day (not the day selected in the UI).
    private(set) var today = Calendar.current.startOfDay(for: .now)

    // Told when today's completion of a shared habit is added or removed
    // (habit after recompute, day key, done). Set by JourneyService.
    @ObservationIgnored var completionObserver: ((Habit, String, Bool) -> Void)?

    // The name chosen during onboarding, for this account.
    // Empty once signed out, so the previous account's name never shows.
    var displayName: String { canPersist ? defaults.string(forKey: "displayName") ?? "" : "" }

    // The habit to show on the "missed habit" screen, if any.
    var missedHabit: Habit?
    // Set when a habit reaches its full duration, to show a congratulations alert.
    var justFinished: Habit?
    // Missed habits the user closed with X button; asked again next time the app opens.
    private var skippedMissedIDs: Set<UUID> = []

    private let storageKey = "savedHabits.v2"
    private let logKey = "habitLog.v1"
    private let saverKey = "lastStreakSaverDate"

    // Nothing is loaded until an account signs in; see activate(account:).
    init() {
        UNUserNotificationCenter.current().delegate = ReminderPresenter.shared
    }

    // For SwiftUI previews only: example habits, marked as demo, never saved.
    init(previewHabits: [Habit]) {
        includeDemo = true
        habits = previewHabits
        recompute()
    }

    static var preview: HabitStore { HabitStore(previewHabits: samples) }

    // For previews only: the first constellation just got full, to watch the
    // completion celebration in «سمائي».
    static var previewFinishedConstellation: HabitStore {
        let store = HabitStore(previewHabits: samples)
        let calendar = DayKey.calendar()
        let needed = HabitProgress.pointsPerConstellation / HabitProgress.pointsPerCompletion

        store.log.records = (1...needed).map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            return CompletionRecord(
                habitID: samples[0].id,
                day: DayKey.key(for: date, calendar: calendar),
                constellationIndex: 0,
                recordedAt: date,
                isDemo: true
            )
        }
        store.recompute()
        return store
    }

    // MARK: - Accounts

    // Each account keeps its data in its own UserDefaults suite.
    // One shared instance per account, so settings written by sync are seen by @AppStorage right away.
    @MainActor private static var defaultsCache: [String: UserDefaults] = [:]
    @MainActor static func accountDefaults(for accountID: String) -> UserDefaults {
        if let cached = defaultsCache[accountID] { return cached }
        // suiteName only returns nil for the app's own bundle ID or the global domain.
        let defaults = UserDefaults(suiteName: "wahj.account.\(accountID)")!
        defaultsCache[accountID] = defaults
        return defaults
    }

    // The account's SwiftData storage (Lamis/Persistence/PersonalStore.swift).
    // nil if it couldn't be opened; the old storage below is then used on its own.
    @ObservationIgnored private var sync: PersonalStore?

    // True while a new device is still receiving the account's data, so a returning
    // user isn't shown onboarding meanwhile. Used once personal iCloud sync is on.
    private(set) var isRestoringAccount = false

    func finishedRestoringAccount() {
        if isRestoringAccount { isRestoringAccount = false }
    }

    // Opens the account's SwiftData storage. The first time, it imports the old storage
    // after writing a backup file; until that import is verified the old storage stays in use.
    private func openPersonalStore(for accountID: String) {
        guard let store = PersonalStore(owner: accountID) else { return }
        if !store.isMigrated {
            var settings: [String: String] = [:]
            for key in ["displayName", "hasCompletedOnboarding", "selectedStarIndex", saverKey] {
                if let value = defaults.object(forKey: key) { settings[key] = "\(value)" }
            }
            guard PersonalStore.writeBackup(owner: accountID, habits: habits, log: log, settings: settings) != nil,
                  store.importFromOldStorage(habits: habits, log: log,
                                             saverDate: defaults.object(forKey: saverKey) as? Date) else { return }
        }
        let loaded = store.load(keepingLocalFieldsFrom: habits)
        habits = loaded.habits + habits.filter(\.isDemoData)
        log = loaded.log
        sync = store
        store.saveProfile(from: defaults)
        store.applyProfile(to: defaults)
        observeCloudChanges()
    }

    // Opens `owner`'s data. The first time, it adopts `previous` (data from before Sign in with Apple, or
    // the "local" data on this device): that account is imported (with its backup) and its
    // records and settings move to `owner`. The previous account's old storage is kept.
    func activate(owner: String, adoptingFrom previous: String?) {
        if let previous, previous != owner,
           let target = PersonalStore(owner: owner), !target.isMigrated {
            activate(account: previous)   // imports + backs up the previous account if needed
            if let source = sync, source.isMigrated, source.reassign(to: owner) {
                let from = Self.accountDefaults(for: previous)
                let to = Self.accountDefaults(for: owner)
                for key in ["displayName", "hasCompletedOnboarding", "selectedStarIndex", "sky.celebrated.v1",
                            "sky.lastSeenPoints.v1", storageKey, logKey, saverKey]
                where to.object(forKey: key) == nil {
                    if let value = from.object(forKey: key) { to.set(value, forKey: key) }
                }
            }
            activate(account: nil)
        }
        activate(account: owner)
    }

    // MARK: - iCloud changes

    @ObservationIgnored private var cloudObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var profileTask: Task<Void, Never>?

    // Another device's changes arrive through iCloud into the store: re-read them.
    // Settings changed on this device are mirrored into the synced profile.
    private func observeCloudChanges() {
        cloudObservers.forEach(NotificationCenter.default.removeObserver)
        cloudObservers = [
            NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCloudReload() }
            },
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleProfileSave() }
            }
        ]
    }

    private func scheduleCloudReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.reloadFromStore()
        }
    }

    private func scheduleProfileSave() {
        profileTask?.cancel()
        profileTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.canPersist else { return }
            self.sync?.saveProfile(from: self.defaults)
        }
    }

    // Reads the merged data from the store (each completion counts once) and recomputes
    // points, stars and streaks from it.
    func reloadFromStore() {
        guard canPersist, let store = sync else { return }
        store.refresh()
        let loaded = store.load(keepingLocalFieldsFrom: habits)
        let demo = habits.filter(\.isDemoData)
        if loaded.log != log { log = loaded.log }
        let merged = loaded.habits + demo
        if merged != habits { habits = merged }
        store.applyProfile(to: defaults)
        // Taps from several devices reached today's goal together: today counts as done (once).
        for index in habits.indices
        where habits[index].todayCount > 0 && habits[index].isDoneToday && !isCompleted(habits[index], on: .now) {
            addCompletion(at: index)
        }
        recompute()
    }

    // Loads the data of the account that just signed in (or clears it on sign-out).
    func activate(account newAccountID: String?) {
        guard newAccountID != accountID else { return }

        // Reminders belong to the previous account; don't show its habit names to the next one.
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        sync = nil
        isRestoringAccount = false
        canPersist = false
        accountID = newAccountID
        habits = []
        log = HabitLog()
        missedHabit = nil
        justFinished = nil
        skippedMissedIDs = []

        guard let newAccountID else {
            // Signed out: nothing of the previous account stays in memory.
            // Its saved data stays in its own defaults for the next sign-in.
            defaults = .standard
            recompute()
            return
        }
        defaults = Self.accountDefaults(for: newAccountID)
        habits = loadHabits()
        log = loadLog()
        openPersonalStore(for: newAccountID)
        canPersist = true
        checkForNewDay()
    }

    // Adds habits from data saved on this device before accounts were separated.
    // Only called after the user agrees (see LegacyHabitMigration).
    func importLegacyHabits(_ legacy: [Habit]) {
        guard canPersist else { return }
        let existing = Set(habits.map(\.id))
        let new = legacy.filter { !existing.contains($0.id) }.map { old -> Habit in
            var habit = old
            // Their earlier progress has no log entries: keep it as the journey's baseline
            // (shown on the habit card), without inventing points or streak days.
            habit.baselineCompletedDays = old.completedDays
            habit.todayCount = 0
            return habit
        }
        habits.append(contentsOf: new)
        recompute()
    }

    // MARK: - Shared journeys

    private func notifyShared(at index: Int, done: Bool) {
        guard habits.indices.contains(index), habits[index].sharedJourneyID != nil else { return }
        completionObserver?(habits[index], DayKey.key(for: .now), done)
    }

    func habit(forJourney journeyID: String) -> Habit? {
        habits.first { $0.sharedJourneyID == journeyID }
    }

    // Links (or unlinks) one of the user's habits to a friends journey. Only
    // completions made after linking are shared; the personal log is unchanged.
    func linkHabit(_ id: UUID, toJourney journeyID: String?) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[index].sharedJourneyID = journeyID
    }

    // After accepting an invite: the shared habit joins the user's own habits.
    func addSharedHabit(title: String, icon: String, days: Set<Int>, journeyID: String) {
        guard canPersist, habit(forJourney: journeyID) == nil else { return }
        var habit = Habit(
            name: title, icon: icon, days: days.isEmpty ? Set(0...6) : days,
            reminderEnabled: false, reminderTime: .now, durationDays: 21, dailyGoal: 1
        )
        habit.sharedJourneyID = journeyID
        habits.append(habit)
        recompute()
    }

    // MARK: - Reading progress

    func isCompleted(_ habit: Habit, on date: Date) -> Bool {
        let key = DayKey.key(for: date)
        return log.records.contains { $0.habitID == habit.id && $0.day == key }
    }

    // Whether the habit is due that day (its weekday, after it was created, journey not finished).
    func isDue(_ habit: Habit, on date: Date) -> Bool {
        timeline(for: habit).isDue(date, key: DayKey.key(for: date))
    }

    // Only today's completions can be changed for now; past days are read-only
    // and future days can't be completed.
    func canEditCompletion(on date: Date) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: .now)
    }

    func constellationPoints(_ index: Int) -> Int {
        constellations.points.indices.contains(index) ? constellations.points[index] : 0
    }

    func isConstellationUnlocked(_ index: Int) -> Bool {
        constellations.isUnlocked(index)
    }

    private func timeline(for habit: Habit) -> HabitProgress.Timeline {
        HabitProgress.Timeline(habit: habit, log: log, includeDemo: includeDemo, calendar: DayKey.calendar())
    }

    // Everything derived from the log: journey days, streaks, points, unlocked constellations.
    private func recompute() {
        let calendar = DayKey.calendar()
        today = Calendar.current.startOfDay(for: .now)

        var updated = habits
        for index in updated.indices {
            let line = timeline(for: updated[index])
            updated[index].completedDays = min(line.journeyCompletions(), updated[index].durationDays)
            updated[index].streakCount = HabitProgress.streak(timelines: [line], today: .now, calendar: calendar)
            if let lastKey = line.completedKeys.last,
               let lastRecord = log.records.last(where: { $0.habitID == updated[index].id && $0.day == lastKey }) {
                updated[index].lastCompletedDate = lastRecord.recordedAt
            } else if updated[index].baselineCompletedDays == nil {
                updated[index].lastCompletedDate = nil
            }
        }
        if updated != habits { habits = updated }

        constellations = HabitProgress.constellations(from: log.records, includeDemo: includeDemo)
        appStreak = HabitProgress.appStreak(habits: habits, log: log, today: .now,
                                            calendar: calendar, includeDemo: includeDemo)
        refreshNotifications()
    }

    // MARK: - Notifications

    @ObservationIgnored private var notificationTask: Task<Void, Never>?

    // Rebuilds Nujaima's notifications from the current progress (see NujaimaNotifications.swift).
    // Debounced, so several changes in a row schedule once.
    func refreshNotifications() {
        guard canPersist, !includeDemo else { return }
        notificationTask?.cancel()
        notificationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, self.canPersist else { return }
            await NujaimaNotifications.reschedule(NotificationPlanner.plan(self.notificationSnapshot()))
        }
    }

    private func notificationSnapshot() -> NotificationPlanner.Snapshot {
        let index = min(max(defaults.integer(forKey: "selectedStarIndex"), 0), HabitProgress.constellationCount - 1)
        return NotificationPlanner.Snapshot(
            habits: habits,
            isDue: { [unowned self] habit, day in self.isDue(habit, on: day) },
            isCompletedToday: { [unowned self] habit in self.isCompleted(habit, on: .now) },
            streak: appStreak,
            constellationName: StarProgress.names[index],
            constellationPoints: constellationPoints(index),
            name: displayName
        )
    }

    // MARK: - Completion log

    // Adds today's completion once; pressing again or relaunching never adds a second one.
    private func addCompletion(at index: Int) {
        let habit = habits[index]
        let key = DayKey.key(for: .now)
        guard !log.records.contains(where: { $0.habitID == habit.id && $0.day == key }) else { return }

        let selected = defaults.object(forKey: "selectedStarIndex") as? Int ?? 0
        let constellation = min(max(habit.constellationIndex ?? selected, 0), HabitProgress.constellationCount - 1)
        log.records.append(CompletionRecord(
            habitID: habit.id, day: key, constellationIndex: constellation,
            recordedAt: .now, isDemo: habit.isDemo
        ))
        saveLog()
    }

    private func removeCompletion(at index: Int) {
        let id = habits[index].id
        let key = DayKey.key(for: .now)
        log.records.removeAll { $0.habitID == id && $0.day == key }
        saveLog()
    }

    // MARK: - Adding, editing, deleting

    func add(_ habit: Habit) {
        habits.append(habit)
        recompute()   // also refreshes Nujaima's notifications
    }

    // Saves edited settings and keeps today's progress consistent with them.
    func update(_ habit: Habit) {
        resetCountsIfNewDay()
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        let old = habits[index]

        // Adding days shouldn't turn past days into "missed" ones.
        // Only forgive the past if nothing was actually missed before the edit.
        let hadMissed = hasMissedDay(old)

        var updated = habit
        // Progress always comes from the stored habit, not the edit-screen copy.
        updated.todayCount = min(old.todayCount, habit.dailyGoal)
        updated.completedDays = min(old.completedDays, habit.durationDays)
        updated.lastLogDate = old.lastLogDate
        updated.lastCompletedDate = old.lastCompletedDate
        updated.previousCompletedDate = old.previousCompletedDate
        updated.lastResolvedDate = old.lastResolvedDate
        updated.streakCount = old.streakCount
        updated.favorite = old.favorite
        updated.journeyStartDate = old.journeyStartDate
        updated.baselineCompletedDays = old.baselineCompletedDays
        updated.isDemo = old.isDemo
        updated.sharedJourneyID = old.sharedJourneyID
        updated.createdAt = old.createdAt
        if habit.days != old.days && !hadMissed {
            updated.lastResolvedDate = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        }
        habits[index] = updated

        // A new daily goal can change whether today counts as done.
        let wasDone = old.isDoneToday && old.todayCount > 0
        let isDone = habits[index].isDoneToday && habits[index].todayCount > 0
        if wasDone && !isDone {
            removeCompletion(at: index)
        } else if !wasDone && isDone {
            habits[index].lastLogDate = .now
            addCompletion(at: index)
        }
        recompute()
        if wasDone != isDone { notifyShared(at: index, done: isDone) }

        // A shorter duration can finish the journey right away.
        if habits[index].isFinished && !old.isFinished {
            justFinished = habits[index]
        }

    }

    // The star on the left of each card.
    func toggleFavorite(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].favorite = !habits[index].isFavorite
    }

    // Its log entries stay, so points already earned aren't taken away.
    func delete(_ habit: Habit) {
        habits.removeAll { $0.id == habit.id }
        recompute()
    }

    // MARK: - Logging

    // The + button: logs one more time for today (e.g. "I drank a glass of water").
    func logOnce(_ habit: Habit) {
        resetCountsIfNewDay()
        guard let index = habits.firstIndex(where: { $0.id == habit.id }),
              habits[index].canLogToday else { return }

        habits[index].todayCount += 1
        habits[index].lastLogDate = .now
        // Each tap is its own event (unique ID), so it's counted once on every device.
        sync?.recordTap(habitID: habits[index].id, amount: 1)
        if habits[index].isDoneToday {
            completeToday(at: index)
        }
    }

    // Undoes the last + tap (or today's star).
    func undoOnce(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }),
              habits[index].todayCount > 0 else { return }

        if habits[index].isDoneToday {
            uncompleteToday(at: index)
        }
        habits[index].todayCount -= 1
        sync?.undoTaps(habitID: habits[index].id, all: false)
    }

    // The star: marks the whole habit as done (or not done) for today.
    func toggleDone(_ habit: Habit) {
        resetCountsIfNewDay()
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }

        if habits[index].isDoneToday {
            uncompleteToday(at: index)
            habits[index].todayCount = 0
            sync?.undoTaps(habitID: habits[index].id, all: true)
        } else if habits[index].canLogToday {
            sync?.recordTap(habitID: habits[index].id,
                            amount: habits[index].dailyGoal - habits[index].todayCount)
            habits[index].todayCount = habits[index].dailyGoal
            habits[index].lastLogDate = .now
            completeToday(at: index)
        }
    }

    private func completeToday(at index: Int) {
        let wasFinished = habits[index].isFinished
        addCompletion(at: index)
        recompute()
        notifyShared(at: index, done: true)

        if habits[index].isFinished && !wasFinished {
            justFinished = habits[index]
        }
    }

    private func uncompleteToday(at index: Int) {
        removeCompletion(at: index)
        recompute()
        notifyShared(at: index, done: false)

    }

    // MARK: - New day & missed days

    // Called when the app opens, comes back to the front, or passes midnight:
    // resets today's counters and asks about any missed habit again.
    func checkForNewDay() {
        // iCloud change notifications aren't guaranteed: also re-read the store when
        // the app comes back to the front.
        reloadFromStore()
        resetCountsIfNewDay()
        recompute()
        skippedMissedIDs = []
        showNextMissed()
    }

    // Today's counters start from zero each new day.
    private func resetCountsIfNewDay() {
        for index in habits.indices {
            if let last = habits[index].lastLogDate, !Calendar.current.isDateInToday(last),
               habits[index].todayCount != 0 {
                habits[index].todayCount = 0
            }
        }
    }

    // Shows the next missed habit (if any) that the user hasn't closed with X button.
    func showNextMissed() {
        missedHabit = habits.first { hasMissedDay($0) && !skippedMissedIDs.contains($0.id) }
    }

    // X button on the missed page: don't ask again until the app is opened next time.
    func skipMissed(_ habit: Habit) {
        skippedMissedIDs.insert(habit.id)
    }

    // A habit is missed if one of its chosen days passed (before today) without being completed.
    private func hasMissedDay(_ habit: Habit) -> Bool {
        !missedDays(of: habit).isEmpty
    }

    // The habit's chosen days that passed (before today, after it was last handled) without
    // being completed or restored with the monthly saver.
    private func missedDays(of habit: Habit) -> [Date] {
        guard !habit.isFinished else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let lastHandled = [habit.createdAt, habit.lastCompletedDate, habit.lastResolvedDate]
            .compactMap { $0 }
            .max() ?? .now

        guard var day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastHandled)) else {
            return []
        }
        let line = timeline(for: habit)
        var missed: [Date] = []
        while day < today {
            let key = DayKey.key(for: day)
            if habit.days.contains(Habit.dayIndex(of: day)), !line.isCompleted(key), !line.isForgiven(key) {
                missed.append(day)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return missed
    }

    // The calendar day the monthly saver restores: the most recent missed day of any habit.
    var saverDate: Date? {
        habits.flatMap(missedDays(of:)).max()
    }

    // The streak saver can be used once per calendar month.
    var canUseSaver: Bool {
        // Already used this month on any of the account's devices.
        if sync?.saverUsed(in: .now) == true { return false }
        guard let last = defaults.object(forKey: saverKey) as? Date else { return true }
        return !Calendar.current.isDate(last, equalTo: .now, toGranularity: .month)
    }

    // "Use this month's chance": keep the progress and forgive the missed day.
    // Restores one missed calendar day (saverDate) for every habit that was due and not done
    // on it, so that day keeps the streak. Other missed days, completions and points are
    // unchanged. A habit whose only miss was that day stops asking; others still ask about
    // their other missed days. Once per calendar month.
    func useSaver(_ habit: Habit) {
        guard canUseSaver, let day = saverDate else { return }
        if canPersist { defaults.set(Date.now, forKey: saverKey) }
        sync?.recordSaverUse()
        restoreDay(day)
        recompute()
    }

    private func restoreDay(_ day: Date) {
        let key = DayKey.key(for: day)
        for habit in habits {
            let line = timeline(for: habit)
            if line.isDue(day, key: key) && !line.isCompleted(key) && !line.isForgiven(key) {
                log.forgiven.append(ForgivenDay(habitID: habit.id, day: key))
            }
        }
        saveLog()
    }

    // "Start a new streak": progress goes back to zero.
    func restart(_ habit: Habit) {
        resolveMissed(habit, resetProgress: true)
    }

    private func resolveMissed(_ habit: Habit, resetProgress: Bool) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        // Mark everything up to yesterday as handled.
        habits[index].lastResolvedDate = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        if resetProgress {
            // The journey starts again today; earlier log entries (and their points) stay.
            habits[index].journeyStartDate = Calendar.current.startOfDay(for: .now)
            habits[index].baselineCompletedDays = 0
        }
        recompute()
        // The next missed habit (if any) is shown after this page closes; see RootView.
    }

    // MARK: - Saving

    private func save() {
        if let data = try? JSONEncoder().encode(habits) {
            defaults.set(data, forKey: storageKey)   // kept during the transition (rollback)
        }
        sync?.save(habits: habits)
    }

    private func saveLog() {
        guard canPersist, let data = try? JSONEncoder().encode(log) else { return }
        defaults.set(data, forKey: logKey)   // kept during the transition (rollback)
        sync?.save(log: log)
    }

    private func loadHabits() -> [Habit] {
        guard let data = defaults.data(forKey: storageKey),
              var saved = try? JSONDecoder().decode([Habit].self, from: data) else { return [] }
        // Habits saved before missed-day tracking existed start counting from now.
        for index in saved.indices where saved[index].createdAt == nil {
            saved[index].createdAt = .now
        }
        return saved
    }

    private func loadLog() -> HabitLog {
        guard let data = defaults.data(forKey: logKey),
              let saved = try? JSONDecoder().decode(HabitLog.self, from: data) else { return HabitLog() }
        return saved
    }

    static let samples: [Habit] = [
        Habit(name: "قراءة ١٠ صفحات", icon: "book", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 21, dailyGoal: 1, completedDays: 4,
              favorite: true, streakCount: 4, baselineCompletedDays: 4, isDemo: true),
        Habit(name: "شرب الماء", icon: "waterbottle.fill", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 14, dailyGoal: 15, completedDays: 5, streakCount: 5,
              baselineCompletedDays: 5, isDemo: true),
        Habit(name: "مشي ٢٠ دقيقة", icon: "figure.walk", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 7, dailyGoal: 1, todayCount: 1, completedDays: 3,
              lastLogDate: .now, lastCompletedDate: .now, streakCount: 3,
              baselineCompletedDays: 3, isDemo: true)
    ]
}

// By default iOS hides notifications while the app is open.
// This makes reminders show as a banner (with sound) even then.
final class ReminderPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderPresenter()

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

// True when Wahj is shown in Arabic (its own setting, see AppLanguage); false in English.
var appUsesArabic: Bool {
    AppLanguage.current == .arabic
}

// The locale for dates and times in the app's language.
var appLocale: Locale {
    AppLanguage.current.locale
}

// Formats numbers in the app's language: Arabic digits (١٢٣) in Arabic, 123 in English.
func arabicNumber(_ value: Int) -> String {
    value.formatted(.number.locale(Locale(identifier: appUsesArabic ? "ar@numbers=arab" : "en")))
}
