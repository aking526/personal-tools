import SwiftUI

/// The fold control every section in the right pane shares: a chevron and a small caps label.
/// Deliberately just those two things — the caller puts its own buttons in an `HStack` around it, so
/// TASKS, its two groups, and SESSIONS can't drift apart in type, spacing, or the way they fold, while
/// each keeps the controls that belong to it.
struct SectionHeader: View {
    let title: String
    let isCollapsed: Bool
    /// Shown in the title when present. It is what tells you a folded group is holding something.
    /// An optional `var` already defaults to nil in the memberwise init, so callers that don't pass
    /// one get no count.
    var count: Int?
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                Text(label)
                    .tracking(0.8)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isCollapsed ? "Show \(title.lowercased())" : "Hide \(title.lowercased())")
    }

    private var label: String {
        guard let count else { return title }
        return "\(title) (\(count))"
    }
}

/// A task named in a capsule — the one drawing used wherever something says that a session is about a
/// task. The timer under the clock names the task in full; a session row shows only the mark, because
/// the note beside it is usually that same title already, and the mark answers the question the row is
/// asked — "is this one tagged?" — without repeating the text. Hovering says which task it is, which
/// is the one thing a bare mark can't say for itself.
struct TaskChip: View {
    let title: String
    /// The color of the task's project.
    let tint: Color
    /// Whether the title is drawn beside the mark. False where the surrounding row already names the
    /// task (a task's own disclosure) or already carries it as the note (the sessions list).
    var showsTitle = true
    /// What hovering explains. Defaults to naming the task.
    var help: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checklist")
                .imageScale(.small)
            if showsTitle {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(.caption)
        .foregroundStyle(tint)
        .padding(.horizontal, showsTitle ? 8 : 5)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12), in: Capsule())
        .help(help ?? title)
        .accessibilityLabel("Task: \(title)")
    }
}

/// The tasks that have time in the displayed week. Read-only: tasks are no longer made or worked,
/// but what was logged against them stays in view.
struct TasksSection: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "TASKS",
                              isCollapsed: app.isCollapsed(.tasks)) { app.toggleSection(.tasks) }
                Spacer(minLength: 0)
            }

            if !app.isCollapsed(.tasks) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(app.weekTasks) { TaskRow(todo: $0) }
                }
            }
        }
    }
}

/// One task: its title, the week's time on it, and the sessions behind that figure.
struct TaskRow: View {
    @Environment(AppState.self) private var app
    let todo: Todo

    @State private var isExpanded = false
    /// Which listed session has its editor open.
    @State private var editing: EditingSession?

    var body: some View {
        let sessions = app.weekSessions(forTodo: todo.id)

        VStack(alignment: .leading, spacing: 2) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Text(todo.title)
                        .font(.callout)
                        .strikethrough(todo.status == .done, color: .secondary)
                        .foregroundStyle(todo.status == .done ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(Format.short(sessions.reduce(0) { $0 + $1.duration }))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(todo.title)

            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(sessions) { session in
                        SessionRow(session: session, wrapNotes: false, showsTask: false) {
                            editing = EditingSession(id: session.id, focusNote: false)
                        }
                    }
                }
                .padding(.leading, 22)
            }
        }
        .sessionEditorSheet($editing)
    }
}
