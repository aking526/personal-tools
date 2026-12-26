import SwiftUI

/// Says what was just deleted and offers to put it back. Drawn in the window and the menu bar.
struct UndoBar: View {
    @Environment(AppState.self) private var app
    /// Only the window claims Cmd-Z. Its text fields live in popovers and alerts, which keep their
    /// own text undo.
    var usesShortcut = false

    var body: some View {
        if let deletion = app.deletions.last {
            HStack(spacing: 8) {
                Text(message(for: deletion))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                Button("Undo") { app.undoDelete() }
                    .keyboardShortcut(usesShortcut ? KeyboardShortcut("z", modifiers: .command) : nil)

                Button {
                    app.dismissUndo()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.accessoryBar)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
        }
    }

    private func message(for deletion: Deletion) -> String {
        switch deletion {
        case .session(let session, _):
            session.note.isEmpty ? "Session deleted" : "Deleted “\(session.note)”"
        case .todo(let todo, _, _):
            "Deleted task “\(todo.title)”"
        case .goal(let goal, _, _):
            "Deleted goal “\(goal.name)”"
        case .period(let period, _, _):
            "Deleted period “\(period.name)”"
        }
    }
}
