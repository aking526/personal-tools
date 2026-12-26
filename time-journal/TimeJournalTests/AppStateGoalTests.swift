import Testing
import Foundation
@testable import TimeJournal

private func testCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    cal.locale = Locale(identifier: "en_US")
    return cal
}

private func day(_ month: Int, _ day: Int) -> CalendarDay {
    CalendarDay(year: 2026, month: month, day: day)
}

private func noon(_ month: Int, _ d: Int) -> Date {
    day(month, d).date(in: testCalendar())
}

private func tempStorage() -> Storage {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return Storage(url: dir.appendingPathComponent("store.json"))
}

private func write(_ text: String, to storage: Storage) throws {
    try FileManager.default.createDirectory(at: storage.url.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    try Data(text.utf8).write(to: storage.url)
}

/// The shape of a `store.json` written just before goals existed: tasks, and `todoID`s, but no
/// `periods`, `goals` or `goalID`.
private let preGoalsJSON = """
{
  "projects" : [
    { "createdAt" : "2026-08-08T09:00:00Z", "id" : "2C451A9E-E412-46AB-9AC7-E5E962C5D95C", "name" : "Thesis" }
  ],
  "running" : {
    "projectID" : "2C451A9E-E412-46AB-9AC7-E5E962C5D95C",
    "start" : "2026-08-09T12:00:00Z",
    "todoID" : "D0000000-0000-4000-8000-000000000001"
  },
  "selectedProjectID" : "2C451A9E-E412-46AB-9AC7-E5E962C5D95C",
  "sessions" : [
    {
      "end" : "2026-08-09T11:00:00Z",
      "id" : "B1F0E3C4-0000-4000-8000-000000000001",
      "note" : "fixed ch.3",
      "projectID" : "2C451A9E-E412-46AB-9AC7-E5E962C5D95C",
      "start" : "2026-08-09T10:00:00Z",
      "todoID" : "D0000000-0000-4000-8000-000000000001"
    }
  ],
  "todos" : [
    {
      "createdAt" : "2026-08-08T09:00:00Z",
      "id" : "D0000000-0000-4000-8000-000000000001",
      "projectID" : "2C451A9E-E412-46AB-9AC7-E5E962C5D95C",
      "status" : "open",
      "title" : "Draft"
    }
  ]
}
"""

struct GoalStorageTests {
    @Test func preGoalsStoreDecodes() throws {
        let storage = tempStorage()
        try write(preGoalsJSON, to: storage)

        let store = try storage.load()

        #expect(store.sessions.map(\.note) == ["fixed ch.3"])
        #expect(store.sessions.first?.todoID == store.todos.first?.id)
        #expect(store.sessions.first?.goalID == nil)
        #expect(store.running?.todoID == store.todos.first?.id)
        #expect(store.running?.goalID == nil)
        #expect(store.periods.isEmpty)
        #expect(store.goals.isEmpty)
    }

    @Test func oldFileIsCopiedOnceBeforeItIsFirstOverwritten() throws {
        let storage = tempStorage()
        try write(preGoalsJSON, to: storage)
        var store = try storage.load()

        try storage.save(store)
        #expect(try String(contentsOf: storage.preGoalsCopy, encoding: .utf8) == preGoalsJSON)

        store.sessions = []
        try storage.save(store)
        #expect(try String(contentsOf: storage.preGoalsCopy, encoding: .utf8) == preGoalsJSON)
    }

    @Test func aStoreThatStartedWithGoalsKeepsNoCopy() throws {
        let storage = tempStorage()
        try storage.save(Store())
        try storage.save(Store())
        #expect(!FileManager.default.fileExists(atPath: storage.preGoalsCopy.path))
    }

    @Test func goalsAndPeriodsRoundTripWithPlainDates() throws {
        let storage = tempStorage()
        let period = Period(name: "Q4", start: day(10, 1), end: day(12, 31))
        let goal = Goal(projectID: UUID(), periodID: period.id, name: "Ship",
                        start: day(10, 5), end: day(11, 1), createdAt: Date(timeIntervalSince1970: 0))
        try storage.save(Store(periods: [period], goals: [goal],
                               running: Running(projectID: goal.projectID,
                                                start: Date(timeIntervalSince1970: 0), goalID: goal.id)))

        let loaded = try storage.load()

        #expect(loaded.periods == [period])
        #expect(loaded.goals == [goal])
        #expect(loaded.running?.goalID == goal.id)
        #expect(try String(contentsOf: storage.url, encoding: .utf8).contains("\"2026-10-05\""))
    }

    @Test func aDayDoesNotMoveWithTheTimeZone() {
        var tokyo = testCalendar()
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let stored = day(10, 1)
        #expect(CalendarDay(stored.date(in: tokyo), calendar: tokyo) == stored)
        #expect(CalendarDay(noon(10, 1), calendar: testCalendar()) == stored)
    }
}

@MainActor
struct AppStateGoalTests {
    private final class Clock { var now = noon(10, 15) }

    private func makeState(_ clock: Clock = Clock()) -> AppState {
        AppState(storage: tempStorage(), now: { clock.now }, calendar: testCalendar())
    }

    private func quarter(_ state: AppState) throws -> Period {
        try #require(state.addPeriod(name: "Q4", start: day(10, 1), end: day(12, 31)))
    }

    @Test func aNewGoalTakesThePeriodsDatesAndCanOnlyNarrowThem() throws {
        let state = makeState()
        state.addProject(name: "Thesis")
        let period = try quarter(state)

        let whole = try #require(state.addGoal(name: "Ship", periodID: period.id))
        let wide = try #require(state.addGoal(name: "Wide", periodID: period.id,
                                              start: day(9, 1), end: day(11, 1)))

        #expect((whole.start, whole.end) == (period.start, period.end))
        #expect((wide.start, wide.end) == (day(10, 1), day(11, 1)))
        #expect(state.addGoal(name: "Backwards", periodID: period.id,
                              start: day(11, 2), end: day(11, 1)) == nil)
        #expect(state.addGoal(name: "No dates") == nil)
        #expect(state.addGoal(name: "  ", periodID: period.id) == nil)
    }

    @Test func redatingAPeriodKeepsItsGoalsInside() throws {
        let state = makeState()
        state.addProject(name: "Thesis")
        let period = try quarter(state)
        let whole = try #require(state.addGoal(name: "Whole", periodID: period.id))
        let early = try #require(state.addGoal(name: "Early", periodID: period.id,
                                               start: day(10, 1), end: day(10, 20)))

        state.updatePeriod(period.id, name: "Q4", start: day(10, 10), end: day(12, 15))

        #expect(state.goal(whole.id)?.start == day(10, 10))
        #expect(state.goal(whole.id)?.end == day(12, 15))
        #expect(state.goal(early.id)?.start == day(10, 10))
        #expect(state.goal(early.id)?.end == day(10, 20))
    }

    @Test func startingFromAGoalFilesTheSessionUnderIt() throws {
        let clock = Clock()
        let state = makeState(clock)
        let project = state.addProject(name: "Thesis")
        let goal = try #require(state.addGoal(name: "Ship", start: day(10, 1), end: day(10, 31)))
        state.addProject(name: "Other")

        state.start(goalID: goal.id)
        #expect(state.store.selectedProjectID == project.id)
        #expect(state.store.running?.goalID == goal.id)
        clock.now += 3600
        let session = try #require(state.stop())

        #expect(session.goalID == goal.id)
        #expect(session.note == "Ship")
        #expect(state.total(forGoal: goal.id) == 3600)
    }

    @Test func nothingIsAssignedUnlessAsked() throws {
        let clock = Clock()
        let state = makeState(clock)
        let project = state.addProject(name: "Thesis")
        _ = try #require(state.addGoal(name: "Ship", start: day(10, 1), end: day(10, 31)))
        let todo = try #require(state.addTodo(title: "Draft"))

        state.start(todoID: todo.id)
        clock.now += 60
        #expect(state.stop()?.goalID == nil)
        state.start(projectID: project.id)
        clock.now += 60
        #expect(state.stop()?.goalID == nil)
    }

    @Test func theRunningGoalCanChangeButNotToAnotherProjects() throws {
        let clock = Clock()
        let state = makeState(clock)
        let thesis = state.addProject(name: "Thesis")
        let goal = try #require(state.addGoal(name: "Ship", start: day(10, 1), end: day(10, 31)))
        state.addProject(name: "Other")
        let foreign = try #require(state.addGoal(name: "Else", start: day(10, 1), end: day(10, 31)))

        state.start(projectID: thesis.id)
        state.setRunningGoal(goal.id)
        state.setRunningGoal(foreign.id)

        #expect(try state.storage.load().running?.goalID == goal.id)
        clock.now += 60
        #expect(state.stop()?.goalID == goal.id)
    }

    @Test func choicesListGoalsActiveOnTheDayFirst() throws {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let past = try #require(state.addGoal(name: "Past", start: day(9, 1), end: day(9, 30)))
        let current = try #require(state.addGoal(name: "Now", start: day(10, 1), end: day(10, 15)))

        let choices = state.goalChoices(for: project.id, on: noon(10, 15))

        #expect(choices.active == [current])
        #expect(choices.other == [past])
    }

    @Test func periodTotalSumsTheProjectsGoalRows() throws {
        let state = makeState()
        let thesis = state.addProject(name: "Thesis")
        let period = try quarter(state)
        let a = try #require(state.addGoal(name: "A", periodID: period.id))
        let b = try #require(state.addGoal(name: "B", periodID: period.id))
        // A session outside the goal's dates still counts: it was filed there by hand.
        state.addSession(projectID: thesis.id, start: noon(9, 1), end: noon(9, 1) + 3600, goalID: a.id)
        state.addSession(projectID: thesis.id, start: noon(10, 2), end: noon(10, 2) + 1800, goalID: b.id)
        state.addSession(projectID: thesis.id, start: noon(10, 2), end: noon(10, 2) + 900)

        #expect(state.total(inPeriod: period.id) == 5400)
    }

    @Test func deletingAGoalKeepsItsSessionsAndUndoRestoresIt() throws {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let goal = try #require(state.addGoal(name: "Ship", start: day(10, 1), end: day(10, 31)))
        state.addSession(projectID: project.id, start: noon(10, 2), end: noon(10, 2) + 60, goalID: goal.id)
        state.start(goalID: goal.id)

        state.deleteGoal(goal.id)
        #expect(state.store.sessions.count == 1)
        #expect(state.store.running?.goalID == nil)
        state.undoDelete()

        #expect(state.goals(for: project.id) == [goal])
        #expect(state.sessions(forGoal: goal.id).count == 1)
        #expect(state.store.running?.goalID == goal.id)
    }

    @Test func deletingAPeriodUngroupsItsGoalsAndUndoRegroupsThem() throws {
        let state = makeState()
        state.addProject(name: "Thesis")
        let period = try quarter(state)
        let goal = try #require(state.addGoal(name: "Ship", periodID: period.id))

        state.deletePeriod(period.id)
        #expect(state.store.periods.isEmpty)
        #expect(state.goals(inPeriod: nil).map(\.id) == [goal.id])
        state.undoDelete()

        #expect(state.store.periods == [period])
        #expect(state.goals(inPeriod: period.id) == [goal])
    }

    @Test func deletingAProjectRemovesItsGoalsButKeepsPeriods() throws {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let period = try quarter(state)
        let goal = try #require(state.addGoal(name: "Ship", periodID: period.id))
        _ = try #require(state.addGoal(name: "Gone", periodID: period.id))
        state.deleteGoal(goal.id)

        state.deleteProject(project.id)

        #expect(state.store.goals.isEmpty)
        #expect(state.store.periods == [period])
        #expect(state.deletions.isEmpty)
    }

    @Test func theDisplayedPeriodIsTheOneTodayFallsInUntilAnotherIsPicked() throws {
        let state = makeState()
        let current = try quarter(state)
        let next = try #require(state.addPeriod(name: "Q1", start: CalendarDay(year: 2027, month: 1, day: 1),
                                                end: CalendarDay(year: 2027, month: 3, day: 31)))
        #expect(state.displayedPeriod == next)   // just created
        state.displayedPeriodID = nil
        #expect(state.displayedPeriod == current)
    }
}
