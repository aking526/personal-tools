import Testing
import Foundation
@testable import TimeJournal

private func weekTestCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    cal.locale = Locale(identifier: "en_US")
    return cal
}

private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    weekTestCalendar().date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

@MainActor
private func makeState(now: @escaping () -> Date) -> AppState {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("TimeJournalTests-\(UUID().uuidString)")
    return AppState(storage: Storage(url: dir.appendingPathComponent("store.json")),
                    now: now,
                    calendar: weekTestCalendar())
}

@MainActor
struct AppStateSessionEditTests {
    @Test func updateReplacesTheSessionInPlace() throws {
        var clock = at(2026, 2, 4, 9, 0)
        let state = makeState(now: { clock })
        let project = state.addProject(name: "Thesis")
        state.start(projectID: project.id)
        clock = at(2026, 2, 4, 21, 0)      // "left it running all day"
        state.stop()

        var session = try #require(state.store.sessions.first)
        session.end = at(2026, 2, 4, 11, 0)
        session.note = "fixed ch.3"
        state.updateSession(session)

        #expect(state.store.sessions.count == 1)
        // `as TimeInterval` is load-bearing: inside #expect, an optional-chained Double
        // compared against compound integer-literal arithmetic gets the right side boxed
        // as Int rather than promoted to Double, and the expectation fails on a correct
        // value. A bare literal (== 7200) or a non-optional receiver would be fine.
        #expect(state.store.sessions.first?.duration == 2 * 3600 as TimeInterval)
        #expect(state.store.sessions.first?.note == "fixed ch.3")
        #expect(try state.storage.load().sessions.first?.note == "fixed ch.3")
    }

    @Test func deleteRemovesOnlyThatSession() {
        var clock = at(2026, 2, 2, 9, 0)
        let state = makeState(now: { clock })
        let project = state.addProject(name: "Thesis")
        state.start(projectID: project.id)
        clock = at(2026, 2, 2, 10, 0)
        state.stop()
        state.start(projectID: project.id)
        clock = at(2026, 2, 2, 12, 0)
        state.stop()

        let first = state.store.sessions[0].id
        state.deleteSession(first)

        #expect(state.store.sessions.count == 1)
        #expect(state.store.sessions.first?.id != first)
    }
}

@MainActor
struct AppStateWeekNavigationTests {
    @Test func opensOnTheCurrentWeek() {
        let state = makeState(now: { at(2026, 2, 4, 15, 0) })   // a Wednesday
        #expect(state.displayedWeekStart == at(2026, 2, 2))
        #expect(state.isCurrentWeek)
        #expect(state.weekLabel == "Feb 2 – 8")
    }

    @Test func pagingMovesByWholeWeeks() {
        let state = makeState(now: { at(2026, 2, 4, 15, 0) })

        state.goToWeek(offset: -1)
        #expect(state.displayedWeekStart == at(2026, 1, 26))
        #expect(!state.isCurrentWeek)

        state.goToWeek(offset: 1)
        #expect(state.displayedWeekStart == at(2026, 2, 2))
        #expect(state.isCurrentWeek)

        state.goToWeek(offset: -3)
        state.goToCurrentWeek()
        #expect(state.displayedWeekStart == at(2026, 2, 2))
    }

    @Test func aWindowOnTheCurrentWeekFollowsThatWeekAcrossMidnight() {
        var clock = at(2026, 2, 8, 23, 59)          // Sunday, last minute of the week
        let state = makeState(now: { clock })
        #expect(state.displayedWeekStart == at(2026, 2, 2))

        clock = at(2026, 2, 9, 0, 1)                // Monday, one minute in
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 2, 9))
        #expect(state.isCurrentWeek)
    }

    /// A closed window hears none of the midnights it sleeps through, so reopening makes one late
    /// call — which has to land on today's week, however many went by.
    @Test func aWindowReopenedWeeksLaterCatchesUpInOneCall() {
        var clock = at(2026, 2, 4, 12, 0)
        let state = makeState(now: { clock })

        clock = at(2026, 2, 25, 9, 0)               // three weeks on, nothing called in between
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 2, 23))
        #expect(state.isCurrentWeek)
    }

    @Test func aWindowPagedBackKeepsItsPlaceAcrossMidnight() {
        var clock = at(2026, 2, 8, 23, 59)
        let state = makeState(now: { clock })
        state.goToWeek(offset: -1)                  // reviewing the week just gone

        clock = at(2026, 2, 9, 0, 1)
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 1, 26))

        // ...and the week that WAS current isn't mistaken for the week the user chose, so the
        // next midnight doesn't drag them forward either.
        clock = at(2026, 2, 16, 0, 1)
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 1, 26))
        #expect(!state.isCurrentWeek)
    }

    @Test func aDayChangeInsideTheSameWeekLeavesTheWeekAlone() {
        var clock = at(2026, 2, 4, 23, 59)          // Wednesday
        let state = makeState(now: { clock })
        clock = at(2026, 2, 5, 0, 1)                // Thursday, same week
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 2, 2))
        #expect(state.currentDate == at(2026, 2, 5, 0, 1))
    }

    @Test func returningToTheCurrentWeekByHandRearmsTheFollowing() {
        var clock = at(2026, 2, 4, 12, 0)
        let state = makeState(now: { clock })
        state.goToWeek(offset: -1)
        state.goToCurrentWeek()

        clock = at(2026, 2, 9, 0, 1)                // next Monday
        state.followDayChange()
        #expect(state.displayedWeekStart == at(2026, 2, 9))
    }

    @Test func derivedTotalsFollowTheDisplayedWeek() {
        var clock = at(2026, 2, 3, 9, 0)
        let state = makeState(now: { clock })
        let project = state.addProject(name: "Thesis")

        // One hour on Tue Feb 3 (current week).
        state.start(projectID: project.id)
        clock = at(2026, 2, 3, 10, 0)
        state.stop()

        // Two hours on Tue Jan 27 (previous week).
        clock = at(2026, 1, 27, 9, 0)
        state.start(projectID: project.id)
        clock = at(2026, 1, 27, 11, 0)
        state.stop()

        clock = at(2026, 2, 3, 12, 0)
        #expect(state.weekTotal == 3600)
        #expect(state.dayTotals.count == 7)
        #expect(state.dayTotals[1].seconds == 3600)
        #expect(state.weekSessions.count == 1)

        state.goToWeek(offset: -1)
        #expect(state.weekTotal == 2 * 3600)
        #expect(state.dayTotals[1].seconds == 2 * 3600)
        #expect(state.weekSessions.count == 1)
    }

    /// The day figure beside the week total answers "today", not "today in the week I'm looking
    /// at" — paging back through history must leave it alone.
    @Test func theDayTotalIgnoresTheDisplayedWeek() {
        var clock = at(2026, 2, 4, 9, 0)            // Wednesday
        let state = makeState(now: { clock })
        let project = state.addProject(name: "Thesis")

        // An hour on Tuesday, then two on Wednesday.
        clock = at(2026, 2, 3, 9, 0)
        state.start(projectID: project.id)
        clock = at(2026, 2, 3, 10, 0)
        state.stop()
        clock = at(2026, 2, 4, 9, 0)
        state.start(projectID: project.id)
        clock = at(2026, 2, 4, 11, 0)
        state.stop()

        #expect(state.dayTotal(for: state.currentDate) == 2 * 3600)
        #expect(state.weekTotal == 3 * 3600)

        state.goToWeek(offset: -1)
        #expect(state.weekTotal == 0)
        #expect(state.dayTotal(for: state.currentDate) == 2 * 3600)
    }

    @Test func menuBarTotalsUseTheSelectedProjectAndCurrentWeek() {
        let today = at(2026, 2, 4, 15, 0)
        let state = makeState(now: { today })
        let thesis = state.addProject(name: "Thesis")
        let client = state.addProject(name: "Client")

        state.addSession(projectID: thesis.id, start: at(2026, 2, 3, 9), end: at(2026, 2, 3, 10))
        state.addSession(projectID: thesis.id, start: at(2026, 2, 4, 9), end: at(2026, 2, 4, 11))
        state.addSession(projectID: thesis.id, start: at(2026, 1, 27, 9), end: at(2026, 1, 27, 13))
        state.addSession(projectID: client.id, start: at(2026, 2, 4, 9), end: at(2026, 2, 4, 14))

        state.goToWeek(offset: -1)
        state.select(thesis.id)
        #expect(state.dayTotal(for: today) == 2 * 3600)
        #expect(state.currentWeekTotal(for: today) == 3 * 3600)
        #expect(state.weekTotal == 4 * 3600) // the window is showing the earlier week

        state.select(client.id)
        #expect(state.dayTotal(for: today) == 5 * 3600)
        #expect(state.currentWeekTotal(for: today) == 5 * 3600)
        #expect(state.currentWeekTotal(for: at(2026, 2, 9, 12)) == 0)
    }

    @Test func theDayTotalIsZeroWithNoProjectSelected() {
        let state = makeState(now: { at(2026, 2, 4, 15, 0) })
        #expect(state.dayTotal(for: state.currentDate) == 0)
        #expect(state.currentWeekTotal(for: state.currentDate) == 0)
    }

    @Test func weekSessionsAreNewestFirst() {
        var clock = at(2026, 2, 2, 9, 0)
        let state = makeState(now: { clock })
        let project = state.addProject(name: "Thesis")
        state.start(projectID: project.id)
        clock = at(2026, 2, 2, 10, 0)
        state.stop()
        clock = at(2026, 2, 5, 9, 0)
        state.start(projectID: project.id)
        clock = at(2026, 2, 5, 10, 0)
        state.stop()

        #expect(state.weekSessions.map(\.start) == [at(2026, 2, 5, 9, 0), at(2026, 2, 2, 9, 0)])
    }

    @Test func derivedValuesAreEmptyWithNoProjectSelected() {
        let state = makeState(now: { at(2026, 2, 4, 15, 0) })
        #expect(state.weekTotal == 0)
        #expect(state.weekSessions.isEmpty)
        #expect(state.dayTotals.count == 7)
        #expect(state.dayTotals.allSatisfy { $0.seconds == 0 })
    }
}
