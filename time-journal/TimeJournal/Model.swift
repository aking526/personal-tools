import Foundation

nonisolated struct Project: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var createdAt: Date
    /// The chosen `ProjectColor`, by name; nil for the default. A string rather than the enum so
    /// that a name this build doesn't know can't make the whole log unreadable.
    var color: String?
    /// The chosen icon's SF Symbol name; nil for the default. Both are optional so that a project
    /// saved before they existed still decodes.
    var icon: String?

    init(id: UUID = UUID(), name: String, createdAt: Date,
         color: String? = nil, icon: String? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.color = color
        self.icon = icon
    }
}

/// A thing to do later, against one project.
///
/// Named `Todo` rather than `Task` on purpose: `Task` is Swift Concurrency's type, and declaring
/// our own at module scope would shadow it for every file in the module — including the ticker in
/// `AppState`, which the compiler is entitled to use there.
nonisolated struct Todo: Codable, Identifiable, Hashable {
    /// `paused` is a state rather than a flag on `open`: it is what the IN PROGRESS group is made
    /// of, and it reads as "started, put down" instead of "not yet begun".
    nonisolated enum Status: String, Codable {
        case open, paused, done
    }

    let id: UUID
    var projectID: UUID
    var title: String
    var createdAt: Date
    var status: Status
    /// When it moved to `.done`; cleared if it is reopened. Only the DONE group's order needs it —
    /// nothing else is derived from it, so it can never disagree with the sessions behind it.
    var completedAt: Date?

    init(id: UUID = UUID(), projectID: UUID, title: String, createdAt: Date,
         status: Status = .open, completedAt: Date? = nil) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.createdAt = createdAt
        self.status = status
        self.completedAt = completedAt
    }
}

/// A date on the calendar, with no time of day and no time zone: a period that ends on the 31st
/// still ends on the 31st after a flight. Stored as "2026-10-01".
///
/// Always Gregorian, whatever calendar the Mac is set to, so the file means the same thing everywhere.
/// The `calendar` arguments below contribute only their time zone.
nonisolated struct CalendarDay: Codable, Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Noon on this day, so that a clock change at midnight can't move it onto a neighbour.
    func date(in calendar: Calendar) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        return Self.gregorian(calendar).date(from: parts) ?? .distantPast
    }

    static func < (a: CalendarDay, b: CalendarDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else {
            throw DecodingError.dataCorruptedError(in: container,
                                                   debugDescription: "Not a yyyy-MM-dd day: \(text)")
        }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(format: "%04d-%02d-%02d", year, month, day))
    }

    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

/// A named stretch of days that goals can be grouped under. Shared by every project.
nonisolated struct Period: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var start: CalendarDay
    var end: CalendarDay

    init(id: UUID = UUID(), name: String, start: CalendarDay, end: CalendarDay) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
    }

    func contains(_ day: CalendarDay) -> Bool { start <= day && day <= end }
}

/// A longer-term aim within one project. Sessions are filed under it by hand or by starting from
/// it; its dates never claim a session on their own.
nonisolated struct Goal: Codable, Identifiable, Hashable {
    let id: UUID
    var projectID: UUID
    /// nil for a goal in no period.
    var periodID: UUID?
    var name: String
    var start: CalendarDay
    var end: CalendarDay
    var createdAt: Date

    init(id: UUID = UUID(), projectID: UUID, periodID: UUID? = nil, name: String,
         start: CalendarDay, end: CalendarDay, createdAt: Date) {
        self.id = id
        self.projectID = projectID
        self.periodID = periodID
        self.name = name
        self.start = start
        self.end = end
        self.createdAt = createdAt
    }

    func contains(_ day: CalendarDay) -> Bool { start <= day && day <= end }

    /// A goal's dates may be narrower than its period's, never wider. Dates with no day in common
    /// with the period become the period's own.
    mutating func fit(into period: Period) {
        if end < period.start || start > period.end {
            (start, end) = (period.start, period.end)
        } else {
            (start, end) = (max(start, period.start), min(end, period.end))
        }
    }
}

/// A pause inside a session: time within its start and end that doesn't count as work.
nonisolated struct Break: Codable, Hashable {
    var start: Date
    var end: Date

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }

    /// The parts of `breaks` that fall between `start` and `end`.
    static func clip(_ breaks: [Break], from start: Date, to end: Date) -> [Break] {
        breaks.compactMap {
            let clipped = Break(start: max($0.start, start), end: min($0.end, end))
            return clipped.end > clipped.start ? clipped : nil
        }
    }

    static func total(_ breaks: [Break]) -> TimeInterval {
        breaks.reduce(0) { $0 + $1.duration }
    }
}

nonisolated struct Session: Codable, Identifiable, Hashable {
    let id: UUID
    var projectID: UUID
    var start: Date
    var end: Date
    var note: String
    /// The task this session was started from, when it was started from one.
    ///
    /// Optional so that every session written before tasks existed still decodes: synthesized
    /// decoding uses `decodeIfPresent` for optionals. It does NOT fall back to a property's
    /// default value for a missing non-optional key — see `Store.init(from:)`.
    var todoID: UUID?
    /// The goal this session counts toward, if any. Optional for the same reason as `todoID`.
    var goalID: UUID?
    /// Pauses, in order. nil rather than empty when there were none, and optional for the same
    /// reason as `todoID`.
    var breaks: [Break]?

    init(id: UUID = UUID(), projectID: UUID, start: Date, end: Date, note: String = "",
         todoID: UUID? = nil, goalID: UUID? = nil, breaks: [Break]? = nil) {
        self.id = id
        self.projectID = projectID
        self.start = start
        self.end = end
        self.note = note
        self.todoID = todoID
        self.goalID = goalID
        self.breaks = breaks
    }

    /// The pauses that fall inside the session.
    var breaksTaken: [Break] { Break.clip(breaks ?? [], from: start, to: end) }

    /// Time worked: start to end, less the breaks.
    var duration: TimeInterval {
        max(0, end.timeIntervalSince(start) - Break.total(breaksTaken))
    }
}

nonisolated struct Running: Codable, Hashable {
    var projectID: UUID
    var start: Date
    /// Set when the running session was started from a task. Optional for the same reason as
    /// `Session.todoID`: a timer persisted by an earlier build has no such key, and losing an
    /// in-flight session to a decode failure is the one thing the persistence design refuses.
    /// An optional `var` already gets a default of nil in the memberwise init, so
    /// `Running(projectID:start:)` keeps working unchanged.
    var todoID: UUID?
    /// The goal the running session will count toward; `stop()` copies it onto the session.
    var goalID: UUID?
    /// When the current pause began; nil while the clock is going.
    var pausedAt: Date?
    /// The pauses already resumed from.
    var breaks: [Break]?

    /// Time worked up to `date`, or up to the pause if there is one.
    func worked(at date: Date) -> TimeInterval {
        max(0, (pausedAt ?? date).timeIntervalSince(start) - Break.total(breaks ?? []))
    }
}

nonisolated struct Store: Codable {
    var projects: [Project]
    var sessions: [Session]
    var todos: [Todo]
    var periods: [Period]
    var goals: [Goal]
    var running: Running?
    var selectedProjectID: UUID?

    /// The on-disk schema, spelled out because `init(from:)` below is hand-written. This list is
    /// the contract with every store.json already on disk, so it is worth reading at a glance.
    private enum CodingKeys: String, CodingKey {
        case projects, sessions, todos, periods, goals, running, selectedProjectID
    }

    init(projects: [Project] = [], sessions: [Session] = [], todos: [Todo] = [],
         periods: [Period] = [], goals: [Goal] = [],
         running: Running? = nil, selectedProjectID: UUID? = nil) {
        self.projects = projects
        self.sessions = sessions
        self.todos = todos
        self.periods = periods
        self.goals = goals
        self.running = running
        self.selectedProjectID = selectedProjectID
    }

    /// Hand-written rather than synthesized, and this is load-bearing.
    ///
    /// The synthesized decoder throws `keyNotFound` for a missing key **even when the property
    /// has a default value**. So adding `todos` to this struct without the decoder below would
    /// make every store.json written before tasks existed fail to decode — and `AppState.init`
    /// treats a decode failure as corruption: it moves the file aside and starts from an empty
    /// store, quarantining years of history for the crime of being old.
    ///
    /// `decodeIfPresent` on every field is what keeps the schema additive: old files load, new
    /// fields default, and no file is ever moved aside merely for predating a feature.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        projects          = try container.decodeIfPresent([Project].self, forKey: .projects) ?? []
        sessions          = try container.decodeIfPresent([Session].self, forKey: .sessions) ?? []
        todos             = try container.decodeIfPresent([Todo].self, forKey: .todos) ?? []
        periods           = try container.decodeIfPresent([Period].self, forKey: .periods) ?? []
        goals             = try container.decodeIfPresent([Goal].self, forKey: .goals) ?? []
        running           = try container.decodeIfPresent(Running.self, forKey: .running)
        selectedProjectID = try container.decodeIfPresent(UUID.self, forKey: .selectedProjectID)
    }
}
