import Foundation
import Observation

/// The two ways the left pane can draw the same week: totals per day, or where the work
/// actually sat in the day.
nonisolated enum WeekViewMode: String, CaseIterable {
    case bars, calendar
    /// Not a drawing of the week: longer-term goals, in the same pane.
    case goals
}

/// The folds in the right pane. A view preference for the same reason `viewMode` is one: how the
/// pane is arranged is not part of the time log, and `Store` is the time log.
///
/// `sessions` was `notes` before the section was renamed: the raw value is what is persisted, so an
/// older fold set naming `notes` simply no longer decodes and that section comes back expanded. A
/// view preference is allowed to be forgotten; the log is not, which is why only `Store` has a
/// migration story.
nonisolated enum PaneSection: String, CaseIterable {
    case tasks, sessions
}

/// Something the user deleted, with what it takes to put it back. Held in memory only: the log on
/// disk already reflects the deletion, so quitting the app is what makes it final.
nonisolated enum Deletion: Hashable {
    case session(Session, index: Int)
    /// `runningSince` is the start of the timer the goal was running, so that the link comes back
    /// with it. Its sessions never lose theirs.
    case goal(Goal, index: Int, runningSince: Date?)
    /// `goalIDs` are the goals the period held, which deleting it left in no period.
    case period(Period, index: Int, goalIDs: [UUID])

    /// nil for a period, which every project shares.
    var projectID: UUID? {
        switch self {
        case .session(let session, _): session.projectID
        case .goal(let goal, _, _): goal.projectID
        case .period: nil
        }
    }
}

/// The single mutable object and the single writer. Views read it and call its methods;
/// no view touches Storage directly.
@Observable
@MainActor
final class AppState {
    private(set) var store: Store
    var loadError: String?

    /// Bumped once a second while a timer runs, purely to drive re-renders.
    var tickNow: Date
    /// Set whenever a session lands in the sessions list — by `stop()` or by `addSession` —
    /// so the list can put the cursor in its note.
    var focusSessionID: UUID?
    /// The session the pause limit ended, until it is annotated, dismissed or another one starts.
    private(set) var autoEndedSessionID: UUID?
    /// The period picked in the Goals view. nil until one is picked; see `displayedPeriod`.
    var displayedPeriodID: UUID?
    /// What has been deleted since launch, newest last.
    private(set) var deletions: [Deletion] = []
    /// Monday 00:00 of the week both panels are showing.
    var displayedWeekStart: Date
    /// Which drawing of the week the left pane shows. A view preference, not user data —
    /// it lives in UserDefaults deliberately. Adding a field to `Store` would make every
    /// store.json written before this feature fail to decode, and `init` below treats a
    /// decode failure as corruption.
    var viewMode: WeekViewMode {
        didSet { defaults.set(viewMode.rawValue, forKey: Self.viewModeKey) }
    }
    /// Which sections of the right pane the user has folded away. Held as a set of the collapsed
    /// ones rather than a flag per section so that "add another section" can't forget to default
    /// one of them, and so the stored value stays a short list of exceptions.
    var collapsedSections: Set<PaneSection> {
        didSet {
            defaults.set(collapsedSections.map(\.rawValue).sorted(),
                         forKey: Self.collapsedSectionsKey)
        }
    }

    @ObservationIgnored let storage: Storage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var ticker: Timer?
    /// The week that was current the last time the day changed under us. It's what lets
    /// `followDayChange()` tell "still parked on the current week" apart from "deliberately
    /// paged back to the week that happens to have been current".
    @ObservationIgnored private var lastCurrentWeekStart: Date

    /// A pause this long ends the session, as of when the pause began.
    static let pauseLimit: TimeInterval = 15 * 60

    private static let viewModeKey = "weekViewMode"
    private static let collapsedSectionsKey = "collapsedPaneSections"

    init(storage: Storage = .appSupport(),
         now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current,
         defaults: UserDefaults = .standard) {
        self.storage = storage
        self.now = now
        self.calendar = calendar
        self.defaults = defaults
        self.tickNow = now()
        self.viewMode = WeekViewMode(rawValue: defaults.string(forKey: Self.viewModeKey) ?? "") ?? .bars
        self.collapsedSections = defaults.stringArray(forKey: Self.collapsedSectionsKey)
            .map { Set($0.compactMap(PaneSection.init(rawValue:))) } ?? []
        do {
            self.store = try storage.load()
        } catch {
            // Move the unreadable file aside BEFORE anything can overwrite it. Without this,
            // the next mutation the user makes — creating a project, starting a timer — saves
            // an empty store straight over a file that may still hold years of history.
            self.store = Store()
            // A UUID rather than a timestamp: two failures in the same second would collide,
            // and a collision makes moveItem throw. `kept` reflects whether THIS move actually
            // succeeded — checking that the destination merely exists would report success
            // while the corrupt file sat at the original path waiting to be overwritten.
            let backup = storage.url.appendingPathExtension("corrupt-\(UUID().uuidString)")
            let kept = (try? FileManager.default.moveItem(at: storage.url, to: backup)) != nil
            self.loadError = "Could not read your saved time log at \(storage.url.path).\n\n\(error.localizedDescription)"
                + (kept
                   ? "\n\nThe unreadable file has been kept at \(backup.path)."
                   : "\n\nIt could NOT be moved aside — back it up by hand before making any changes.")
        }
        let currentWeek = Week.start(of: now(), calendar: calendar)
        self.displayedWeekStart = currentWeek
        self.lastCurrentWeekStart = currentWeek
        if store.running != nil { startTicking() }
        expirePauseIfNeeded()   // the limit keeps counting while the app is closed
    }

    // MARK: - Pane sections

    func isCollapsed(_ section: PaneSection) -> Bool { collapsedSections.contains(section) }

    func toggleSection(_ section: PaneSection) {
        if collapsedSections.contains(section) {
            collapsedSections.remove(section)
        } else {
            collapsedSections.insert(section)
        }
    }

    /// For something landing that the user has to be able to see. Without this, a stopped session
    /// would open its note in a popover attached to a row inside a folded section: no row is
    /// drawn, so nothing opens, and the dead-end is the one `toggle()` already warns about.
    func expandSection(_ section: PaneSection) {
        collapsedSections.remove(section)
    }

    // MARK: - Derived

    /// The wall clock the app runs on. Views that need the date rather than an elapsed count —
    /// the timeline opens on today — read it here instead of calling `Date()`, so a test that
    /// injects a clock still describes the whole app.
    var currentDate: Date { now() }

    var selectedProject: Project? {
        store.projects.first { $0.id == store.selectedProjectID }
    }

    /// Time worked in the running session; it holds still during a pause.
    var elapsed: TimeInterval {
        store.running?.worked(at: tickNow) ?? 0
    }

    /// Whether there is a session in progress, paused or not.
    var isRunning: Bool { store.running != nil }

    var isPaused: Bool { store.running?.pausedAt != nil }

    /// How long a pause has left before it ends the session.
    var pauseTimeLeft: TimeInterval? {
        guard let pausedAt = store.running?.pausedAt else { return nil }
        return max(0, Self.pauseLimit - tickNow.timeIntervalSince(pausedAt))
    }

    var autoEndedSession: Session? {
        autoEndedSessionID.flatMap { id in store.sessions.first { $0.id == id } }
    }

    // MARK: - Projects

    @discardableResult
    func addProject(name: String) -> Project {
        let project = Project(name: name, createdAt: now())
        store.projects.append(project)
        store.selectedProjectID = project.id
        save()
        return project
    }

    func select(_ id: UUID) {
        store.selectedProjectID = id
        save()
    }

    /// nil puts either one back to the default.
    func setAppearance(_ id: UUID, color: String?, icon: String?) {
        guard let index = store.projects.firstIndex(where: { $0.id == id }) else { return }
        store.projects[index].color = color
        store.projects[index].icon = icon
        save()
    }

    /// For views that hold a session's `projectID` rather than the selection — the session
    /// editor names the project it is about to write to.
    func project(_ id: UUID) -> Project? {
        store.projects.first { $0.id == id }
    }

    func sessionCount(for id: UUID) -> Int {
        store.sessions.count { $0.projectID == id }
    }

    /// Destructive and irreversible — callers must confirm first.
    func deleteProject(_ id: UUID) {
        if store.running?.projectID == id {
            store.running = nil
            stopTicking()
        }
        store.sessions.removeAll { $0.projectID == id }
        store.todos.removeAll { $0.projectID == id }   // a task without its project has no project to run against
        store.goals.removeAll { $0.projectID == id }   // periods stay: other projects share them
        store.projects.removeAll { $0.id == id }
        deletions.removeAll { $0.projectID == id }   // nothing left to restore them into
        if store.selectedProjectID == id {
            store.selectedProjectID = store.projects.first?.id
        }
        save()
    }

    // MARK: - Tasks

    // Tasks can no longer be made or changed. The ones on file are still shown beside the time
    // already logged against them.

    /// The selected project's tasks with a session in the displayed week, in creation order.
    var weekTasks: [Todo] {
        let worked = Set(weekSessions.compactMap(\.todoID))
        return store.todos.filter { worked.contains($0.id) }
    }

    /// The displayed week's sessions for one task, newest first.
    func weekSessions(forTodo id: UUID) -> [Session] {
        weekSessions.filter { $0.todoID == id }
    }

    /// The task the running session was started from, if it was — what the chip under the clock
    /// and the highlighted row are drawn from. Looked up across all projects rather than the
    /// selection: it describes the timer, not the pane.
    var runningTodo: Todo? {
        guard let id = store.running?.todoID else { return nil }
        return todo(id)
    }

    func todo(_ id: UUID) -> Todo? {
        store.todos.first { $0.id == id }
    }

    func todoCount(for projectID: UUID) -> Int {
        store.todos.count { $0.projectID == projectID }
    }

    // MARK: - Periods

    /// Every period, earliest first.
    var periods: [Period] {
        store.periods.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    func period(_ id: UUID) -> Period? {
        store.periods.first { $0.id == id }
    }

    /// The picked period; failing that the one today falls in, and failing that the latest.
    var displayedPeriod: Period? {
        if let id = displayedPeriodID, let period = period(id) { return period }
        let today = CalendarDay(now(), calendar: calendar)
        return periods.last { $0.contains(today) } ?? periods.last
    }

    /// nil when refused: a period needs a name, and can't end before it starts.
    @discardableResult
    func addPeriod(name: String, start: CalendarDay, end: CalendarDay) -> Period? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, start <= end else { return nil }
        let period = Period(name: trimmed, start: start, end: end)
        store.periods.append(period)
        displayedPeriodID = period.id
        save()
        return period
    }

    /// Its goals move with it: one that spanned the whole period still does, and a narrowed one is
    /// trimmed to fit.
    func updatePeriod(_ id: UUID, name: String, start: CalendarDay, end: CalendarDay) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, start <= end,
              let index = store.periods.firstIndex(where: { $0.id == id }) else { return }
        let old = store.periods[index]
        let new = Period(id: id, name: trimmed, start: start, end: end)
        store.periods[index] = new
        for goal in store.goals.indices where store.goals[goal].periodID == id {
            if store.goals[goal].start == old.start && store.goals[goal].end == old.end {
                (store.goals[goal].start, store.goals[goal].end) = (start, end)
            } else {
                store.goals[goal].fit(into: new)
            }
        }
        save()
    }

    /// Its goals stay, in no period.
    func deletePeriod(_ id: UUID) {
        guard let index = store.periods.firstIndex(where: { $0.id == id }) else { return }
        let goalIDs = store.goals.filter { $0.periodID == id }.map(\.id)
        deletions.append(.period(store.periods[index], index: index, goalIDs: goalIDs))
        for goal in store.goals.indices where store.goals[goal].periodID == id {
            store.goals[goal].periodID = nil
        }
        store.periods.remove(at: index)
        save()
    }

    // MARK: - Goals

    func goal(_ id: UUID) -> Goal? {
        store.goals.first { $0.id == id }
    }

    /// Any project's goals, in creation order.
    func goals(for projectID: UUID) -> [Goal] {
        store.goals.filter { $0.projectID == projectID }
    }

    /// The selected project's goals in one period, or in none when `periodID` is nil.
    func goals(inPeriod periodID: UUID?) -> [Goal] {
        guard let projectID = store.selectedProjectID else { return [] }
        return goals(for: projectID).filter { $0.periodID == periodID }
    }

    func goalCount(for projectID: UUID) -> Int {
        store.goals.count { $0.projectID == projectID }
    }

    /// A project's goals as a picker lists them: those whose dates include the session's day, then
    /// the rest. Any of them can be picked.
    func goalChoices(for projectID: UUID, on date: Date) -> (active: [Goal], other: [Goal]) {
        let day = CalendarDay(date, calendar: calendar)
        let all = goals(for: projectID)
        return (all.filter { $0.contains(day) }, all.filter { !$0.contains(day) })
    }

    var runningGoal: Goal? {
        store.running?.goalID.flatMap { goal($0) }
    }

    /// Every session filed under this goal, newest first, whatever its date.
    func sessions(forGoal id: UUID) -> [Session] {
        store.sessions.filter { $0.goalID == id }.sorted { $0.start > $1.start }
    }

    func total(forGoal id: UUID) -> TimeInterval {
        store.sessions.reduce(0) { total, session in
            session.goalID == id ? total + session.duration : total
        }
    }

    /// The sum of the goal rows shown for a period.
    func total(inPeriod periodID: UUID?) -> TimeInterval {
        goals(inPeriod: periodID).reduce(0) { $0 + total(forGoal: $1.id) }
    }

    /// Adds a goal to the selected project. In a period, dates left nil are the period's, and dates
    /// given are held inside it. Outside one, both are needed. nil when refused.
    @discardableResult
    func addGoal(name: String, periodID: UUID? = nil,
                 start: CalendarDay? = nil, end: CalendarDay? = nil) -> Goal? {
        guard let projectID = store.selectedProjectID else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let period = periodID.flatMap { self.period($0) }
        guard !trimmed.isEmpty,
              let start = start ?? period?.start,
              let end = end ?? period?.end,
              start <= end else { return nil }
        var goal = Goal(projectID: projectID, periodID: period?.id, name: trimmed,
                        start: start, end: end, createdAt: now())
        if let period { goal.fit(into: period) }
        store.goals.append(goal)
        save()
        return goal
    }

    func updateGoal(_ id: UUID, name: String, periodID: UUID?,
                    start: CalendarDay, end: CalendarDay) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, start <= end,
              let index = store.goals.firstIndex(where: { $0.id == id }) else { return }
        let period = periodID.flatMap { self.period($0) }
        var goal = store.goals[index]
        goal.name = trimmed
        goal.periodID = period?.id
        (goal.start, goal.end) = (start, end)
        if let period { goal.fit(into: period) }
        store.goals[index] = goal
        save()
    }

    /// As with a task: its sessions are kept, and so is a timer running toward it. The sessions
    /// keep the id, which names nothing until an undo brings the goal back.
    func deleteGoal(_ id: UUID) {
        guard let index = store.goals.firstIndex(where: { $0.id == id }) else { return }
        let runningSince = store.running?.goalID == id ? store.running?.start : nil
        deletions.append(.goal(store.goals[index], index: index, runningSince: runningSince))
        if store.running?.goalID == id { store.running?.goalID = nil }
        store.goals.remove(at: index)
        save()
    }

    // MARK: - Timer

    func start(projectID: UUID) {
        start(projectID: projectID, goalID: nil)
    }

    /// Starts a session toward a goal, in the goal's project.
    func start(goalID: UUID) {
        guard let goal = goal(goalID) else { return }
        start(projectID: goal.projectID, goalID: goal.id)
    }

    /// Files the running session under a goal, or under none. A goal of another project is refused.
    func setRunningGoal(_ goalID: UUID?) {
        guard let running = store.running else { return }
        if let goalID, goal(goalID)?.projectID != running.projectID { return }
        store.running?.goalID = goalID
        save()
    }

    private func start(projectID: UUID, goalID: UUID?) {
        if store.running != nil { stop() }
        autoEndedSessionID = nil
        store.selectedProjectID = projectID   // both panels must describe the same project
        store.running = Running(projectID: projectID, start: now(), goalID: goalID)
        tickNow = now()
        startTicking()
        save()
    }

    func pause() {
        guard store.running != nil, !isPaused else { return }
        tickNow = now()
        store.running?.pausedAt = tickNow
        save()
    }

    /// Picks the paused session back up, recording the pause as a break. One that has already
    /// run past the limit ends instead.
    func resume() {
        guard !expirePauseIfNeeded(), let pausedAt = store.running?.pausedAt else { return }
        tickNow = now()
        if tickNow.timeIntervalSince(pausedAt) >= 1 {
            let breaks = (store.running?.breaks ?? []) + [Break(start: pausedAt, end: tickNow)]
            store.running?.breaks = breaks
        }
        store.running?.pausedAt = nil
        save()
    }

    /// Ends a session whose pause has reached the limit. It doesn't take focus: whoever paused it
    /// may well be away, so it is announced instead.
    @discardableResult
    func expirePauseIfNeeded() -> Bool {
        guard let pausedAt = store.running?.pausedAt,
              now().timeIntervalSince(pausedAt) >= Self.pauseLimit else { return false }
        autoEndedSessionID = stop(focusNote: false)?.id
        return true
    }

    /// Brings the auto-ended session into view and asks for its note.
    func annotateAutoEndedSession() {
        guard let session = autoEndedSession else { return }
        select(session.projectID)
        displayedWeekStart = Week.start(of: session.start, calendar: calendar)
        focusSessionID = session.id
        autoEndedSessionID = nil
    }

    func dismissAutoEndNotice() {
        autoEndedSessionID = nil
    }

    @discardableResult
    func stop(focusNote: Bool = true) -> Session? {
        guard let running = store.running else { return nil }
        // Stopped during a pause, the session ended when the pause began.
        let ended = running.pausedAt ?? now()
        store.running = nil
        stopTicking()

        var stoppedSession: Session?
        if running.worked(at: ended) >= 1 {
            // A session started from a task is described by that task for free: its title becomes
            // the note. That is only a default — the popover that opens on this session edits the
            // note like any other, and `focusNoteOnOpen` puts the caret at the end of the title so
            // typing extends it instead of wiping it. A task deleted mid-session contributes
            // nothing, which is why the lookup is by id here rather than trusted from the timer.
            let todo = running.todoID.flatMap { id in store.todos.first { $0.id == id } }
            let goal = running.goalID.flatMap { goal($0) }
            let session = Session(projectID: running.projectID, start: running.start, end: ended,
                                  note: todo?.title ?? goal?.name ?? "",
                                  todoID: todo?.id, goalID: goal?.id, breaks: running.breaks)
            store.sessions.append(session)
            stoppedSession = session
            focusSessionID = focusNote ? session.id : nil
        } else {
            focusSessionID = nil
        }
        save()
        return stoppedSession
    }

    /// Stops the clock with the session it is about to commit already in view — its project, and the
    /// week it sits in.
    ///
    /// Nothing stops you switching project or paging weeks while a timer runs. Stop while looking
    /// elsewhere and the new session isn't in `weekSessions`: its row never renders, the annotate
    /// popover has nothing to attach to, and stop-then-annotate dead-ends. Correcting state first
    /// means the row exists by the time `focusSessionID` changes and the popover opens.
    ///
    /// It lives here rather than in the control that calls it because three controls now stop the
    /// clock — the main button, a task row's own button, and the menu bar — and all three need that
    /// same ordering to be right.
    @discardableResult
    func stopAndReveal(focusNote: Bool = true) -> Session? {
        guard let running = store.running else { return nil }
        if store.selectedProjectID != running.projectID { select(running.projectID) }
        if !isCurrentWeek { goToCurrentWeek() }
        return stop(focusNote: focusNote)
    }

    // MARK: - Sessions

    /// What a manually added session should default to: the hour before now, or the hour
    /// before midday when browsing another week — defaulting to today would file the entry
    /// into a week the user isn't looking at.
    var newSessionSpan: (start: Date, end: Date) {
        let end = isCurrentWeek
            ? now()
            : calendar.date(bySettingHour: 13, minute: 0, second: 0, of: displayedWeekStart) ?? displayedWeekStart
        return (end.addingTimeInterval(-3600), end)
    }

    /// Logs time after the fact. The displayed week follows the new session, so an entry dated
    /// outside the week on screen doesn't vanish the moment it's saved. A blank note takes the
    /// goal's name, as `stop()` does.
    @discardableResult
    func addSession(projectID: UUID, start: Date, end: Date, note: String = "",
                    goalID: UUID? = nil) -> Session {
        let goal = goalID.flatMap { goal($0) }
        let session = Session(projectID: projectID, start: start, end: end,
                              note: note.isEmpty ? (goal?.name ?? "") : note,
                              goalID: goal?.id)
        store.sessions.append(session)
        store.selectedProjectID = projectID
        displayedWeekStart = Week.start(of: start, calendar: calendar)
        focusSessionID = session.id
        save()
        return session
    }

    func updateSession(_ session: Session) {
        guard let index = store.sessions.firstIndex(where: { $0.id == session.id }) else { return }
        store.sessions[index] = session
        save()
    }

    func deleteSession(_ id: UUID) {
        guard let index = store.sessions.firstIndex(where: { $0.id == id }) else { return }
        deletions.append(.session(store.sessions[index], index: index))
        store.sessions.remove(at: index)
        save()
    }

    // MARK: - Undo

    /// Puts back the most recent deletion, and brings it into view.
    func undoDelete() {
        guard let deletion = deletions.popLast() else { return }
        switch deletion {
        case .session(let session, let index):
            store.sessions.insert(session, at: min(index, store.sessions.count))
            displayedWeekStart = Week.start(of: session.start, calendar: calendar)
        case .goal(let goal, let index, let runningSince):
            store.goals.insert(goal, at: min(index, store.goals.count))
            if let periodID = goal.periodID { displayedPeriodID = periodID }
            if let runningSince, store.running?.start == runningSince, store.running?.goalID == nil {
                store.running?.goalID = goal.id
            }
        case .period(let period, let index, let goalIDs):
            store.periods.insert(period, at: min(index, store.periods.count))
            displayedPeriodID = period.id
            // Only goals still in no period: one since moved elsewhere stays where it was put.
            for goal in store.goals.indices
            where goalIDs.contains(store.goals[goal].id) && store.goals[goal].periodID == nil {
                store.goals[goal].periodID = period.id
                store.goals[goal].fit(into: period)
            }
        }
        if let projectID = deletion.projectID { store.selectedProjectID = projectID }
        save()
    }

    func dismissUndo() {
        deletions.removeAll()
    }

    // MARK: - Week navigation

    var isCurrentWeek: Bool {
        displayedWeekStart == Week.start(of: now(), calendar: calendar)
    }

    var weekLabel: String {
        Week.label(weekStart: displayedWeekStart, calendar: calendar)
    }

    func goToWeek(offset: Int) {
        displayedWeekStart = Week.shift(displayedWeekStart, byWeeks: offset, calendar: calendar)
    }

    func goToCurrentWeek() {
        displayedWeekStart = Week.start(of: now(), calendar: calendar)
        lastCurrentWeekStart = displayedWeekStart
    }

    /// Midnight has passed with the app still open. A window sitting on the current week
    /// follows the clock into the new one; a window paged back to an older week stays where
    /// the user left it, because moving that would lose their place mid-review.
    func followDayChange() {
        let currentWeek = Week.start(of: now(), calendar: calendar)
        guard currentWeek != lastCurrentWeekStart else { return }
        if displayedWeekStart == lastCurrentWeekStart {
            displayedWeekStart = currentWeek
        }
        lastCurrentWeekStart = currentWeek
    }

    /// Always seven entries, zero-filled — and all zeroes when no project is selected.
    var dayTotals: [DayTotal] {
        guard let projectID = store.selectedProjectID else {
            return Week.days(from: displayedWeekStart, calendar: calendar)
                .map { DayTotal(date: $0, seconds: 0) }
        }
        return Stats.dayTotals(sessions: store.sessions,
                               projectID: projectID,
                               weekStart: displayedWeekStart,
                               calendar: calendar)
    }

    var weekTotal: TimeInterval {
        dayTotals.reduce(0) { $0 + $1.seconds }
    }

    /// The selected project's current week, regardless of which week the main window is showing.
    /// Like the window's totals, this counts completed sessions; the running timer has its own clock.
    func currentWeekTotal(for date: Date) -> TimeInterval {
        guard let projectID = store.selectedProjectID else { return 0 }
        return Stats.weekTotal(sessions: store.sessions,
                               projectID: projectID,
                               weekStart: Week.start(of: date, calendar: calendar),
                               calendar: calendar)
    }

    /// One day's total for the selected project, independent of the week on screen — paging back
    /// through history doesn't change what today came to. Stored sessions only, like `weekTotal`:
    /// a timer still running is the stopwatch's business, not the day's tally.
    ///
    /// The day is passed in rather than read from the clock here, because a view can't observe
    /// `now()` — the panel holds the day in state so it can re-ask after midnight.
    func dayTotal(for date: Date) -> TimeInterval {
        guard let projectID = store.selectedProjectID else { return 0 }
        return Stats.dayTotal(sessions: store.sessions,
                              projectID: projectID,
                              day: date,
                              calendar: calendar)
    }

    /// Sessions of the selected project in the displayed week, newest first.
    var weekSessions: [Session] {
        guard let projectID = store.selectedProjectID else { return [] }
        let weekEnd = Week.shift(displayedWeekStart, byWeeks: 1, calendar: calendar)
        return store.sessions
            .filter { $0.projectID == projectID && $0.start >= displayedWeekStart && $0.start < weekEnd }
            .sorted { $0.start > $1.start }
    }

    // MARK: - Persistence

    /// Saving is best-effort at the UI layer: a failed write is surfaced, never swallowed,
    /// but it must not prevent the in-memory state from advancing.
    private func save() {
        do {
            try storage.save(store)
        } catch {
            loadError = "Could not save your time log.\n\n\(error.localizedDescription)"
        }
    }

    // MARK: - Ticking

    private func startTicking() {
        stopTicking()
        // The Timer callback is nonisolated, but RunLoop.main guarantees it fires on the
        // main thread. `assumeIsolated` states that without hopping through a Task —
        // wrapping the body in `Task { @MainActor in ... }` instead captures `self`
        // across a concurrency boundary and is an error in the Swift 6 language mode.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.tickNow = self.now()
                self.expirePauseIfNeeded()   // also the first tick after the Mac wakes
            }
        }
        RunLoop.main.add(timer, forMode: .common)   // .common keeps it ticking during menu tracking
        ticker = timer
    }

    private func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }
}
