import SwiftUI
import AppKit

/// Repairs the inevitable "left it running overnight", logs the block of work you forgot to
/// start the clock for, and is the one place a session's note and its times can be corrected
/// together. Duration is derived from the two dates and updates live, so there is no way to
/// enter an inconsistent session.
struct SessionEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var start: Date
    @State private var end: Date
    @State private var note: String
    @FocusState private var isNoteFocused: Bool
    /// The note as the editor opened with it, so that closing saves only what was typed here.
    @State private var initialNote: String
    /// Which row has its month grid open, if either. It lives here rather than in the row so
    /// that opening one closes the other — two grids at once would make the editor very tall.
    @State private var openDay: Field?
    /// nil when logging time after the fact — nothing exists yet to update or delete.
    private let session: Session?
    private let projectID: UUID
    /// The goal this session counts toward, changed by its picker.
    @State private var goalID: UUID?
    /// The session's breaks. Deleting one here counts that time as work once saved.
    @State private var breaks: [Break]
    /// When true (post-stop annotate), keep the note field focused and
    /// put the caret at the end so typing doesn't wipe an existing note. When false (a click
    /// on a row or calendar block, Edit Times…), refuse AppKit's automatic first-responder so
    /// the note isn't selected for someone who opened the editor to read or adjust times.
    private let focusNoteOnOpen: Bool
    /// The menu bar embeds this editor and returns to its project list after Save/Cancel/Delete.
    /// Window callers present it as a sheet, which is dismissed as usual.
    private var onFinish: (() -> Void)? = nil
    private var savesNoteOnDisappear = false
    @State private var didFinish = false

    private enum Field { case start, end }

    init(session: Session, focusNoteOnOpen: Bool = false,
         savesNoteOnDisappear: Bool = false, onFinish: (() -> Void)? = nil) {
        self.session = session
        self.projectID = session.projectID
        self.focusNoteOnOpen = focusNoteOnOpen
        self.savesNoteOnDisappear = savesNoteOnDisappear
        self.onFinish = onFinish
        _breaks = State(initialValue: session.breaks ?? [])
        _goalID = State(initialValue: session.goalID)
        _start = State(initialValue: session.start)
        _end = State(initialValue: session.end)
        _note = State(initialValue: session.note)
        _initialNote = State(initialValue: session.note)
    }

    init(newSessionFor projectID: UUID, start: Date, end: Date) {
        self.session = nil
        self.projectID = projectID
        self.focusNoteOnOpen = false
        _breaks = State(initialValue: [])
        _start = State(initialValue: start)
        _end = State(initialValue: end)
        _note = State(initialValue: "")
        _initialNote = State(initialValue: "")
    }

    /// The breaks as they would be saved: trimmed to the times on screen. A session moved clear of
    /// where it was, to fix a wrong date say, takes its breaks with it.
    private var keptBreaks: [Break] {
        var shift: TimeInterval = 0
        if let session, end <= session.start || start >= session.end {
            shift = start.timeIntervalSince(session.start)
        }
        let moved = breaks.map { Break(start: $0.start + shift, end: $0.end + shift) }
        return Break.clip(moved, from: start, to: end)
    }

    private var duration: TimeInterval {
        max(0, end.timeIntervalSince(start) - Break.total(keptBreaks))
    }

    /// Equal times are rejected as well as inverted ones: a 0:00 row is never what anyone meant.
    private var isValid: Bool { end > start && duration > 0 }

    private let labelWidth: CGFloat = 70

    /// Whether this is the window's sheet rather than the editor inside the menu bar panel.
    private var isSheet: Bool { onFinish == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                header
                noteField
            }

            if taggedTask != nil || !app.goals(for: projectID).isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    if let todo = taggedTask {
                        taskRow(todo)
                    }
                    if !app.goals(for: projectID).isEmpty {
                        goalRow
                    }
                }
                .padding(.horizontal, 12)
            }

            VStack(alignment: .leading, spacing: 8) {
                timeGroup
                if !isValid {
                    Text(end > start ? "The breaks cover the whole session." : "The end must be after the start.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            buttons
        }
        .padding(isSheet ? 22 : 6)
        .frame(width: isSheet ? 440 : 380)
        .neutralControls()
        .onAppear {
            if focusNoteOnOpen {
                DispatchQueue.main.async { isNoteFocused = true }
            }
        }
        .onDisappear {
            // Clicking away keeps a typed title. Time/task changes require Save; never
            // overwrite a saved edit or restore a deleted entry.
            guard savesNoteOnDisappear, !didFinish, note != initialNote, let session,
                  var current = app.store.sessions.first(where: { $0.id == session.id }),
                  current.note != note else { return }
            current.note = note
            app.updateSession(current)
        }
        .background { InitialNoteFocus(keepFocus: focusNoteOnOpen) }
    }

    /// nil leaves Escape to whatever is around the editor: in the menu bar it closes the panel.
    private var escapeFromNote: (() -> Void)? {
        guard isSheet else { return nil }
        return { discard() }
    }

    private func discard() {
        didFinish = true
        finish()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(!isSheet ? "Session Stopped" : session == nil ? "Log Time" : "Edit Session")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if let project = app.project(projectID) {
                HStack(spacing: 5) {
                    Image(systemName: project.symbol)
                    Text(project.name)
                        .lineLimit(1)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
    }

    /// The note is the session's title, so it sits where a title goes and carries a title's
    /// weight. It is drawn as a field rather than as bare text on purpose: this editor could
    /// already correct a session's times, and nothing said its words could be corrected too.
    private var noteField: some View {
        TextField("What did you do?", text: $note)
            .textFieldStyle(.plain)
            .font(.system(size: 15, weight: .medium))
            .focused($isNoteFocused)
            // The focused field takes Escape itself, so the Cancel button never hears it.
            .onExitCommand(perform: escapeFromNote)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(0.05))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(isNoteFocused ? 0.4 : 0.12))
                    }
            }
    }

    private var taggedTask: Todo? {
        session?.todoID.flatMap { app.todo($0) }
    }

    /// The task an older session was logged against. Shown, not changed.
    private func taskRow(_ todo: Todo) -> some View {
        HStack(spacing: 10) {
            Text("Task")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)

            Text(todo.title)
                .font(.callout)
                .lineLimit(1)
                .help(todo.title)

            Spacer(minLength: 0)
        }
    }

    /// Which goal this session counts toward. Goals active on the session's day come first, and any
    /// of the project's can be picked.
    private var goalRow: some View {
        HStack(spacing: 10) {
            Text("Goal")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)

            GoalPicker(projectID: projectID, day: start, selection: $goalID)
                .frame(maxWidth: 280, alignment: .leading)

            Spacer(minLength: 0)
        }
    }

    /// Start, end and the duration they make, boxed together.
    private var timeGroup: some View {
        VStack(alignment: .leading, spacing: 9) {
            row(.start, label: "Start", date: $start)
            Divider()
            row(.end, label: "End", date: $end)
            Divider()
            if !keptBreaks.isEmpty {
                breakRows
                Divider()
            }
            durationRow
        }
        .padding(12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ field: Field, label: String, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: labelWidth, alignment: .leading)

                // A button onto a month grid rather than the textual date picker's date half:
                // that control reserves two digits for the month and for the day, so the ninth
                // of August reads as "8/ 9/2026" — gaps that look like a mistake in the data.
                Button {
                    openDay = (openDay == field) ? nil : field
                } label: {
                    HStack(spacing: 4) {
                        Text(Format.day(date.wrappedValue, calendar: app.calendar))
                            .font(.callout)
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("\(label) day")

                Spacer(minLength: 0)

                // Only the clock: the day above is the button's job, so nothing here pads.
                DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("\(label) time")
            }

            if openDay == field {
                MonthGrid(date: date, calendar: app.calendar)
                    .padding(.leading, labelWidth + 10)
                    // Picking a day is the only reason the grid is open, so it puts itself away
                    // again. Changing the time leaves it alone — that isn't what it was for.
                    .onChange(of: date.wrappedValue) { was, now in
                        if !app.calendar.isDate(was, inSameDayAs: now) { openDay = nil }
                    }
            }
        }
    }

    private var breakRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(keptBreaks.enumerated()), id: \.offset) { index, pause in
                HStack(spacing: 10) {
                    Text(index == 0 ? "Breaks" : "")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: labelWidth, alignment: .leading)

                    Text("\(Format.range(pause.start, pause.end, calendar: app.calendar)) (\(Format.total(pause.duration)))")
                        .font(.callout)
                        .monospacedDigit()

                    Spacer(minLength: 0)

                    Button {
                        // Kept, not raw, so the row removed is the row clicked.
                        var remaining = keptBreaks
                        remaining.remove(at: index)
                        breaks = remaining
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.accessoryBar)
                    .help("Count this break as work")
                    .accessibilityLabel("Delete break")
                }
            }
        }
    }

    private var durationRow: some View {
        HStack(spacing: 10) {
            Text("Duration")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: labelWidth, alignment: .leading)

            Text(Format.clock(duration))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(isValid ? Color.primary : .red)

            Spacer(minLength: 0)
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if let session {
                Button("Delete", role: .destructive) {
                    app.deleteSession(session.id)
                    finish()
                }
            }
            Spacer()
            // Only the sheet takes Escape for this: in the menu bar it closes the whole panel.
            Button("Cancel", role: .cancel, action: discard)
                .keyboardShortcut(isSheet ? KeyboardShortcut.cancelAction : nil)
            Button(session == nil ? "Add" : "Save") {
                if var updated = session {
                    updated.start = start
                    updated.end = end
                    updated.note = note
                    updated.breaks = keptBreaks.isEmpty ? nil : keptBreaks
                    updated.goalID = goalID
                    app.updateSession(updated)
                } else {
                    app.addSession(projectID: projectID, start: start, end: end, note: note,
                                   goalID: goalID)
                }
                finish()
            }
            .keyboardShortcut(.defaultAction)
            .neutralProminent()
            .disabled(!isValid)
        }
        .controlSize(.large)
    }

    private func finish() {
        didFinish = true
        if let onFinish {
            onFinish()
        } else {
            dismiss()
        }
    }
}

/// Which session's editor is up, and whether its title takes the caret.
struct EditingSession: Identifiable, Equatable {
    let id: UUID
    var focusNote: Bool
}

extension View {
    /// Presents the editor for `editing` as a sheet. Attach it to a view that is always drawn
    /// while the sessions it serves are listed, not to a row, which a lazy list may not have built.
    func sessionEditorSheet(_ editing: Binding<EditingSession?>,
                            onClose: @escaping (UUID) -> Void = { _ in }) -> some View {
        modifier(SessionEditorSheet(editing: editing, onClose: onClose))
    }

    /// Gray rather than the accent or a project's color, for the controls in an editor.
    func neutralControls() -> some View { tint(.gray) }

    /// The editor's main button: dark gray, which carries white text in light and dark alike.
    func neutralProminent() -> some View {
        buttonStyle(.borderedProminent).tint(Color(white: 0.32))
    }
}

private struct SessionEditorSheet: ViewModifier {
    @Environment(AppState.self) private var app
    @Binding var editing: EditingSession?
    let onClose: (UUID) -> Void

    private var session: Session? {
        editing.flatMap { editing in app.store.sessions.first { $0.id == editing.id } }
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { session == nil ? nil : editing },
                                 set: { if $0 == nil { close() } })) { shown in
                if let session = app.store.sessions.first(where: { $0.id == shown.id }) {
                    SessionEditor(session: session, focusNoteOnOpen: shown.focusNote,
                                  savesNoteOnDisappear: true)
                        .environment(app)
                }
            }
            // Deleted from elsewhere, say the menu bar: forget it, so an Undo doesn't reopen it.
            .onChange(of: session == nil) { _, gone in
                if gone { close() }
            }
    }

    private func close() {
        guard let id = editing?.id else { return }
        editing = nil
        onClose(id)
    }
}

/// AppKit hands first responder to the first text field in a popover or sheet, and a text field selects
/// everything it holds when it gets it, so the whole title opened highlighted. This watches the
/// editor's own window for that moment (the sheet may not be the key window yet) and either puts
/// the caret after the title or, when the caller didn't ask for focus, gives the focus back.
private struct InitialNoteFocus: NSViewRepresentable {
    let keepFocus: Bool

    func makeNSView(context: Context) -> Probe { Probe(keepFocus: keepFocus) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private let keepFocus: Bool
        /// 40 looks 20ms apart: long enough for a sheet to finish sliding in, too short to get
        /// in the way of someone selecting the title on purpose.
        private var looksLeft = 40

        init(keepFocus: Bool) {
            self.keepFocus = keepFocus
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            look()
        }

        private func look() {
            guard looksLeft > 0, let window else { return }
            looksLeft -= 1
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                if keepFocus {
                    let length = (editor.string as NSString).length
                    if length > 0, editor.selectedRange() == NSRange(location: 0, length: length) {
                        editor.setSelectedRange(NSRange(location: length, length: 0))
                    }
                } else {
                    window.makeFirstResponder(nil)
                    looksLeft = 0
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.look() }
        }
    }
}
