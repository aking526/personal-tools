import Testing
import Foundation
@testable import TimeJournal

private final class Clock {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(minutes: Double) { now += minutes * 60 }
}

private func temporaryStorage() -> Storage {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return Storage(url: dir.appendingPathComponent("store.json"))
}

@MainActor
private func running(_ clock: Clock, storage: Storage = temporaryStorage()) -> AppState {
    let state = AppState(storage: storage, now: { clock.now }, calendar: .current)
    let project = state.addProject(name: "Thesis")
    state.start(projectID: project.id)
    return state
}

@MainActor
struct PauseTests {
    @Test func aBreakIsNotCounted() throws {
        let clock = Clock()
        let state = running(clock)
        clock.advance(minutes: 30)
        state.pause()
        clock.advance(minutes: 10)
        state.tickNow = clock.now
        #expect(state.elapsed == 1800)           // holds still while paused
        #expect(state.pauseTimeLeft == 300)
        state.resume()
        clock.advance(minutes: 60)

        let session = try #require(state.stop())
        #expect(session.duration == 90 * 60)
        #expect(session.end.timeIntervalSince(session.start) == 100 * 60)
        #expect(session.breaksTaken.map(\.duration) == [600])
        #expect(try state.storage.load().sessions.first?.breaks == session.breaks)
    }

    @Test func stoppingWhilePausedEndsAtThePause() throws {
        let clock = Clock()
        let state = running(clock)
        clock.advance(minutes: 30)
        state.pause()
        let pausedAt = clock.now
        clock.advance(minutes: 5)

        let session = try #require(state.stop())
        #expect(session.end == pausedAt)
        #expect(session.breaks == nil)
        #expect(state.focusSessionID == session.id)
    }

    @Test func startingSomethingElseEndsThePausedSessionAtThePause() throws {
        let clock = Clock()
        let state = running(clock)
        let other = state.addProject(name: "Other")
        clock.advance(minutes: 30)
        state.pause()
        clock.advance(minutes: 5)
        state.start(projectID: other.id)

        #expect(state.store.sessions.first?.duration == 1800)
        #expect(!state.isPaused)
        #expect(state.store.running?.projectID == other.id)
    }

    @Test func aPauseAtTheLimitEndsTheSession() throws {
        let clock = Clock()
        let state = running(clock)
        clock.advance(minutes: 30)
        state.pause()
        let pausedAt = clock.now
        clock.advance(minutes: 14)
        #expect(!state.expirePauseIfNeeded())
        clock.advance(minutes: 1)
        state.resume()                            // too late: it ends instead

        #expect(state.store.running == nil)
        #expect(state.autoEndedSession?.end == pausedAt)
        #expect(state.focusSessionID == nil)      // no editor for someone who is away

        state.annotateAutoEndedSession()
        #expect(state.focusSessionID == state.store.sessions.first?.id)
        #expect(state.autoEndedSession == nil)
    }

    @Test func theLimitKeepsCountingWhileTheAppIsClosed() throws {
        let clock = Clock()
        let storage = temporaryStorage()
        let first = running(clock, storage: storage)
        clock.advance(minutes: 30)
        first.pause()

        clock.advance(minutes: 10)
        let soon = AppState(storage: storage, now: { clock.now }, calendar: .current)
        #expect(soon.isPaused)
        #expect(soon.elapsed == 1800)

        clock.advance(minutes: 60)
        let later = AppState(storage: storage, now: { clock.now }, calendar: .current)
        #expect(!later.isRunning)
        #expect(later.autoEndedSession?.duration == 1800)
    }

    @Test func aCopyIsKeptFromBeforeTheFirstPause() throws {
        let clock = Clock()
        let storage = temporaryStorage()
        let state = running(clock, storage: storage)
        #expect(!FileManager.default.fileExists(atPath: storage.preBreaksCopy.path))
        clock.advance(minutes: 1)
        state.pause()
        #expect(try Storage(url: storage.preBreaksCopy).load().running?.pausedAt == nil)
    }

    @Test func theCalendarBlockMarksItsBreaks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let week = Week.start(of: Date(timeIntervalSince1970: 1_000_000), calendar: calendar)
        let start = week.addingTimeInterval(6 * 3600)
        let session = Session(projectID: UUID(), start: start, end: start + 6 * 3600,
                              breaks: [Break(start: start + 3 * 3600, end: start + 4.5 * 3600)])

        let block = try #require(DayLayout.blocks(sessions: [session], weekStart: week,
                                                  calendar: calendar).first)
        #expect(block.gaps == [0.375...0.4375])
    }
}
