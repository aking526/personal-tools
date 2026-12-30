import Testing
import Foundation
@testable import TimeJournal

@MainActor
private func makeState(now: @escaping () -> Date = { Date(timeIntervalSince1970: 1_000_000) }) -> AppState {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return AppState(storage: Storage(url: dir.appendingPathComponent("store.json")),
                    now: now,
                    calendar: .current)
}

/// A state with a preferences domain of its own — for the tests that assert on pane folds.
///
/// `AppState`'s `defaults` parameter defaults to `UserDefaults.standard`, which is the *test host's*
/// real domain. `expandSectionIsIdempotent` failed exactly because of that: it persisted an empty
/// fold set into the host on one run and read it back on the next. A fresh suite per call also keeps
/// the developer's own pane state out of the test.
@MainActor
private func makeStateWithOwnDefaults() throws -> AppState {
    let defaults = try #require(UserDefaults(suiteName: "TimeJournalTests-\(UUID().uuidString)"))
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return AppState(storage: Storage(url: dir.appendingPathComponent("store.json")),
                    calendar: .current,
                    defaults: defaults)
}

/// A temp store.json already holding `legacyStoreJSON` — the pre-tasks on-disk shape — so a test
/// can drive `AppState.init` down the path that would quarantine a real file.
private func legacyStorage() throws -> Storage {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    let storage = Storage(url: dir.appendingPathComponent("store.json"))
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(legacyStoreJSON.utf8).write(to: storage.url)
    return storage
}

/// A state loaded from a file that already holds tasks, which is the only way there are any now.
@MainActor
private func makeState(todos: [Todo], sessions: [Session] = [], running: Running? = nil,
                       project: Project, now: @escaping () -> Date) throws -> AppState {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    let storage = Storage(url: dir.appendingPathComponent("store.json"))
    try storage.save(Store(projects: [project], sessions: sessions, todos: todos,
                           running: running, selectedProjectID: project.id))
    return AppState(storage: storage, now: now, calendar: .current)
}

@MainActor
struct AppStateTodoTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let project = Project(name: "Thesis", createdAt: Date(timeIntervalSince1970: 0))

    private func todo(_ title: String, status: Todo.Status = .open) -> Todo {
        Todo(projectID: project.id, title: title, createdAt: now, status: status)
    }

    private func session(_ todo: Todo?, start: Date, minutes: Double) -> Session {
        Session(projectID: project.id, start: start,
                end: start.addingTimeInterval(minutes * 60), todoID: todo?.id)
    }

    @Test func aWeekListsOnlyTheTasksWithTimeInIt() throws {
        let worked = todo("Read the paper", status: .done)
        let older = todo("Draft slides")
        let never = todo("Never started")
        let lastWeek = now.addingTimeInterval(-7 * 86_400)
        let state = try makeState(todos: [worked, older, never],
                                  sessions: [session(worked, start: now, minutes: 30),
                                             session(older, start: lastWeek, minutes: 10),
                                             session(nil, start: now, minutes: 5)],
                                  project: project, now: { now })

        #expect(state.weekTasks == [worked])
        #expect(state.weekSessions(forTodo: worked.id).count == 1)

        state.goToWeek(offset: -1)
        #expect(state.weekTasks == [older])

        state.goToWeek(offset: -1)
        #expect(state.weekTasks.isEmpty)
        #expect(state.store.todos.count == 3)   // hidden, not removed
    }

    /// A timer started on a task before tasks were retired still finishes as one.
    @Test func aTimerStartedOnATaskKeepsItsLink() throws {
        var clock = now
        let task = todo("Read the paper")
        let state = try makeState(todos: [task],
                                  running: Running(projectID: project.id, start: now, todoID: task.id),
                                  project: project, now: { clock })

        clock += 3600
        let stopped = try #require(state.stop())
        #expect(stopped.todoID == task.id)
        #expect(stopped.note == "Read the paper")
    }

    /// The end-to-end version of `StorageTests.legacyStoreWithoutTodosDecodes`: this drives the
    /// actual `AppState.init`, where a decode failure would move the real file aside and come up
    /// empty. If this fails, the user's history is one launch away from being quarantined.
    @Test func aStoreFromBeforeTasksExistedIsNotQuarantined() throws {
        let storage = try legacyStorage()
        let state = AppState(storage: storage,
                             now: { Date(timeIntervalSince1970: 1_000_000) },
                             calendar: .current)

        #expect(state.loadError == nil)
        #expect(state.store.projects.map(\.name) == ["Thesis"])
        #expect(state.store.sessions.count == 1)
        #expect(state.store.sessions.first?.note == "fixed ch.3")
        #expect(state.store.todos.isEmpty)

        let siblings = try FileManager.default.contentsOfDirectory(
            atPath: storage.url.deletingLastPathComponent().path)
        #expect(!siblings.contains { $0.contains("corrupt") })
        #expect(siblings.contains("store.json"))
    }

    @Test func foldedSectionsOutliveTheWindow() throws {
        let first = try makeStateWithOwnDefaults()
        #expect(first.collapsedSections.isEmpty)
        first.toggleSection(.sessions)
        #expect(first.isCollapsed(.sessions))
    }

    @Test func expandSectionIsIdempotent() throws {
        let state = try makeStateWithOwnDefaults()
        state.toggleSection(.sessions)
        state.expandSection(.sessions)
        state.expandSection(.sessions)
        #expect(state.collapsedSections.isEmpty)
    }
}
