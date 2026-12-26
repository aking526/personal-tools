import SwiftUI

/// Left pane, goals mode: the selected project's goals in one period, then those in none.
struct GoalsView: View {
    @Environment(AppState.self) private var app
    @State private var periodDraft: PeriodDraft?
    @State private var goalDraft: GoalDraft?

    var body: some View {
        let period = app.displayedPeriod
        let ungrouped = app.goals(inPeriod: nil)

        VStack(alignment: .leading, spacing: 16) {
            header(period)

            if app.selectedProject == nil {
                placeholder("Create a project first.")
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let period {
                            section(period)
                        } else {
                            placeholder("No periods yet.")
                        }

                        if !ungrouped.isEmpty {
                            Divider()
                            Text("NO PERIOD")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .tracking(0.8)
                            rows(ungrouped)
                        }
                    }
                    // Clear of the scroller, which is drawn over the content; see `TimerPanel`.
                    .padding(.trailing, 20)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $periodDraft) { draft in
            PeriodEditor(period: draft.period).environment(app)
        }
        .sheet(item: $goalDraft) { draft in
            GoalEditor(goal: draft.goal, periodID: draft.periodID).environment(app)
        }
    }

    private func header(_ period: Period?) -> some View {
        HStack(spacing: 8) {
            if let period {
                Menu {
                    ForEach(app.periods) { choice in
                        Button {
                            app.displayedPeriodID = choice.id
                        } label: {
                            if choice.id == period.id {
                                Label(choice.name, systemImage: "checkmark")
                            } else {
                                Text(choice.name)
                            }
                        }
                    }
                    Divider()
                    Button("Edit \(period.name)…") { periodDraft = PeriodDraft(period: period) }
                    Button("Delete \(period.name)", role: .destructive) { app.deletePeriod(period.id) }
                } label: {
                    Text(period.name)
                        .font(.callout.weight(.medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Period")
            } else {
                Text("GOALS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.8)
            }

            Spacer(minLength: 0)

            ViewModePicker()

            Menu {
                Button("New Goal…") { goalDraft = GoalDraft(periodID: period?.id) }
                    .disabled(app.selectedProject == nil)
                Button("New Period…") { periodDraft = PeriodDraft() }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("New goal or period")
            .accessibilityLabel("New goal or period")
        }
    }

    @ViewBuilder
    private func section(_ period: Period) -> some View {
        let goals = app.goals(inPeriod: period.id)

        Text(Format.dayRange(period.start, period.end, calendar: app.calendar))
            .font(.caption)
            .foregroundStyle(.secondary)

        if goals.isEmpty {
            placeholder("No goals in this period.")
        } else {
            rows(goals)

            HStack {
                Text("Total")
                Spacer()
                Text(Format.total(app.total(inPeriod: period.id)))
                    .monospacedDigit()
            }
            .font(.callout.weight(.medium))
        }
    }

    /// Bars are relative to the busiest goal of the same group, as the week's are to its busiest day.
    private func rows(_ goals: [Goal]) -> some View {
        let scale = max(goals.map { app.total(forGoal: $0.id) }.max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(goals) { goal in
                GoalRow(goal: goal, scale: scale) { goalDraft = GoalDraft(goal: goal, periodID: goal.periodID) }
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.tertiary)
    }
}

/// What the period sheet is open on: an existing period, or nil for a new one.
private struct PeriodDraft: Identifiable {
    let id = UUID()
    var period: Period?
}

private struct GoalDraft: Identifiable {
    let id = UUID()
    var goal: Goal?
    var periodID: UUID?
}

/// One goal: start a session toward it, its dates and hours, and its sessions underneath.
private struct GoalRow: View {
    @Environment(AppState.self) private var app
    let goal: Goal
    let scale: TimeInterval
    let onEdit: () -> Void

    @State private var isExpanded = false
    @State private var editingSessionID: UUID?

    private var isRunning: Bool { app.runningGoal?.id == goal.id }

    var body: some View {
        let sessions = app.sessions(forGoal: goal.id)
        let total = app.total(forGoal: goal.id)

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    if isRunning {
                        app.stopAndReveal()
                    } else {
                        app.start(goalID: goal.id)
                    }
                } label: {
                    Image(systemName: isRunning ? "stop.fill" : "play.fill")
                        .foregroundStyle(isRunning ? Color.red : app.tint(for: goal.projectID))
                }
                .buttonStyle(.accessoryBar)
                .frame(width: 14)
                .help(isRunning ? "Stop this session" : "Start a session on this goal")

                Text(goal.name)
                    .font(.callout)
                    .foregroundStyle(isRunning ? app.tint(for: goal.projectID) : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(goal.name)

                Text(Format.total(total))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                if sessions.isEmpty {
                    Color.clear.frame(width: 14, height: 1)
                } else {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .buttonStyle(.accessoryBar)
                    .frame(width: 14)
                    .help(isExpanded ? "Hide this goal's sessions" : "Show this goal's sessions")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(Format.dayRange(goal.start, goal.end, calendar: app.calendar))
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(app.tint(for: goal.projectID).opacity(0.45))
                        .frame(width: max(0, geometry.size.width * (total / scale)))
                }
                .frame(height: 8)

                if isExpanded {
                    ForEach(sessions) { session in
                        SessionRow(session: session,
                                   wrapNotes: false,
                                   showsDate: true,
                                   isEditing: editingBinding(for: session.id),
                                   focusNoteOnOpen: false,
                                   onEdit: { _ in editingSessionID = session.id })
                    }
                }
            }
            .padding(.leading, 22)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Edit Goal…", action: onEdit)
            Button("Delete Goal", role: .destructive) { app.deleteGoal(goal.id) }
        }
    }

    private func editingBinding(for sessionID: UUID) -> Binding<Bool> {
        Binding(
            get: { editingSessionID == sessionID },
            set: { isEditing in
                if isEditing {
                    editingSessionID = sessionID
                } else if editingSessionID == sessionID {
                    editingSessionID = nil
                }
            }
        )
    }
}
