import SwiftUI

/// The goal picker under the running clock and in the session editor.
struct GoalPicker: View {
    @Environment(AppState.self) private var app
    let projectID: UUID
    /// The session's day: goals whose dates include it are listed first.
    let day: Date
    @Binding var selection: UUID?

    var body: some View {
        let choices = app.goalChoices(for: projectID, on: day)
        // A deleted goal's id stays on its sessions for undo; shown as no goal meanwhile.
        let shown = Binding<UUID?>(
            get: { selection.flatMap { app.goal($0)?.id } },
            set: { selection = $0 })

        Picker("", selection: shown) {
            Text("No goal").tag(UUID?.none)
            if !choices.active.isEmpty {
                Section("Active on this day") {
                    ForEach(choices.active) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            if !choices.other.isEmpty {
                Section("Other goals") {
                    ForEach(choices.other) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
        }
        .labelsHidden()
        .accessibilityLabel("Goal")
    }
}

/// Creates a period, or renames and re-dates one.
struct PeriodEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    private let period: Period?
    @State private var name: String
    @State private var start: CalendarDay?
    @State private var end: CalendarDay?

    init(period: Period?) {
        self.period = period
        _name = State(initialValue: period?.name ?? "")
        _start = State(initialValue: period?.start)
        _end = State(initialValue: period?.end)
    }

    /// A new period opens as the three months from today, to be adjusted.
    private var from: CalendarDay { start ?? CalendarDay(app.currentDate, calendar: app.calendar) }
    private var to: CalendarDay {
        end ?? app.calendar.date(byAdding: DateComponents(month: 3, day: -1), to: from.date(in: app.calendar))
            .map { CalendarDay($0, calendar: app.calendar) } ?? from
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && from <= to
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(period == nil ? "New Period" : "Edit Period")
                .font(.headline)
            TextField("Name", text: $name)
            DayRange(start: Binding(get: { from }, set: { start = $0 }),
                     end: Binding(get: { to }, set: { end = $0 }))
            HStack {
                if let period {
                    Button("Delete", role: .destructive) {
                        app.deletePeriod(period.id)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(period == nil ? "Create" : "Save") {
                    if let period {
                        app.updatePeriod(period.id, name: name, start: from, end: to)
                    } else {
                        app.addPeriod(name: name, start: from, end: to)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .neutralProminent()
                .disabled(!isValid)
            }
        }
        .padding(16)
        .frame(width: 340)
        .neutralControls()
    }
}

/// Creates a goal in the selected project, or renames, re-dates and re-files one.
struct GoalEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    private let goal: Goal?
    @State private var name: String
    @State private var periodID: UUID?
    @State private var start: CalendarDay?
    @State private var end: CalendarDay?

    init(goal: Goal?, periodID: UUID?) {
        self.goal = goal
        _name = State(initialValue: goal?.name ?? "")
        _periodID = State(initialValue: periodID)
        _start = State(initialValue: goal?.start)
        _end = State(initialValue: goal?.end)
    }

    private var period: Period? { periodID.flatMap { app.period($0) } }
    private var today: CalendarDay { CalendarDay(app.currentDate, calendar: app.calendar) }
    private var from: CalendarDay { start ?? period?.start ?? today }
    private var to: CalendarDay { end ?? period?.end ?? max(from, today) }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && from <= to
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(goal == nil ? "New Goal" : "Edit Goal")
                .font(.headline)
            TextField("Name", text: $name)
            Picker("Period", selection: $periodID) {
                Text("No period").tag(UUID?.none)
                ForEach(app.periods) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            // Another period brings its own dates; they can then be narrowed.
            .onChange(of: periodID) {
                if let period { (start, end) = (period.start, period.end) }
            }
            DayRange(start: Binding(get: { from }, set: { start = $0 }),
                     end: Binding(get: { to }, set: { end = $0 }),
                     bounds: period.map { ($0.start, $0.end) })
            HStack {
                if let goal {
                    Button("Delete", role: .destructive) {
                        app.deleteGoal(goal.id)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(goal == nil ? "Create" : "Save") {
                    if let goal {
                        app.updateGoal(goal.id, name: name, periodID: periodID, start: from, end: to)
                    } else {
                        app.addGoal(name: name, periodID: periodID, start: from, end: to)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .neutralProminent()
                .disabled(!isValid)
            }
        }
        .padding(16)
        .frame(width: 340)
        .neutralControls()
    }
}

/// Start and end days, each a button onto a month grid for the reason the session editor's are.
private struct DayRange: View {
    @Environment(AppState.self) private var app
    @Binding var start: CalendarDay
    @Binding var end: CalendarDay
    /// The days that can be picked, when a period limits them.
    var bounds: (CalendarDay, CalendarDay)?

    @State private var open: Field?

    private enum Field { case start, end }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row(.start, label: "Start", day: $start)
            row(.end, label: "End", day: $end)
            if end < start {
                Text("The end can't be before the start.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func row(_ field: Field, label: String, day: Binding<CalendarDay>) -> some View {
        let date = Binding<Date>(
            get: { day.wrappedValue.date(in: app.calendar) },
            set: {
                let picked = CalendarDay($0, calendar: app.calendar)
                // Picking a day is why the grid is open, so that is what puts it away.
                if picked != day.wrappedValue { open = nil }
                day.wrappedValue = picked
            })
        let range = bounds.map { first, last in
            app.calendar.startOfDay(for: first.date(in: app.calendar))...last.date(in: app.calendar)
        } ?? Date.distantPast...Date.distantFuture

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
                Button {
                    open = (open == field) ? nil : field
                } label: {
                    HStack(spacing: 4) {
                        Text(Format.day(date.wrappedValue, calendar: app.calendar))
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("\(label) day")
            }
            if open == field {
                MonthGrid(date: date, range: range, calendar: app.calendar)
                    .padding(.leading, 54)
            }
        }
    }
}
