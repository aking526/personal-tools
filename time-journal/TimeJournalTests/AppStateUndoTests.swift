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
