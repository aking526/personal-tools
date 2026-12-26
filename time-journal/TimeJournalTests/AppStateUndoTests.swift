import Testing
import Foundation
@testable import TimeJournal

@MainActor
private func makeState() -> AppState {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return AppState(storage: Storage(url: dir.appendingPathComponent("store.json")),
                    now: { Date(timeIntervalSince1970: 1_000_000) },
                    calendar: .current)
}

@MainActor
struct AppStateUndoTests {
    @Test func undoRestoresADeletedSessionAndSavesIt() throws {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let session = state.addSession(projectID: project.id,
                                       start: Date(timeIntervalSince1970: 990_000),
                                       end: Date(timeIntervalSince1970: 993_600), note: "Read")
        state.deleteSession(session.id)
        #expect(state.store.sessions.isEmpty)

        state.undoDelete()

        #expect(state.store.sessions == [session])
        #expect(try state.storage.load().sessions.map(\.id) == [session.id])
        #expect(state.deletions.isEmpty)
    }

    @Test func undoRestoresATaskWithItsSessionsAndRunningTimer() throws {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let todo = try #require(state.addTodo(title: "Draft"))
        state.addSession(projectID: project.id,
                         start: Date(timeIntervalSince1970: 990_000),
                         end: Date(timeIntervalSince1970: 993_600), todoID: todo.id)
        state.start(todoID: todo.id)

        state.deleteTodo(todo.id)
        #expect(state.store.running?.todoID == nil)
        state.undoDelete()

        #expect(state.todos == [todo])
        #expect(state.store.sessions.first?.todoID == todo.id)
        #expect(state.store.running?.todoID == todo.id)
    }

    @Test func deletingAProjectForgetsItsDeletions() {
        let state = makeState()
        let project = state.addProject(name: "Thesis")
        let session = state.addSession(projectID: project.id,
                                       start: Date(timeIntervalSince1970: 990_000),
                                       end: Date(timeIntervalSince1970: 993_600))
        state.deleteSession(session.id)
        state.deleteProject(project.id)

        #expect(state.deletions.isEmpty)
    }
}
