import SwiftUI

/// Pause, or Resume when already paused. Drawn beside Stop in the window and the menu bar.
struct PauseButton: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Button {
            if app.isPaused { app.resume() } else { app.pause() }
        } label: {
            Label(app.isPaused ? "Resume" : "Pause",
                  systemImage: app.isPaused ? "play.fill" : "pause.fill")
                .frame(maxWidth: .infinity)
        }
    }
}

/// How long the pause has before it ends the session. Nothing while the clock is going.
struct PauseCountdown: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let left = app.pauseTimeLeft {
            Text("Paused, ends in \(Format.countdown(left))")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// Says that the pause limit ended a session, and offers to annotate it.
struct AutoEndNotice: View {
    @Environment(AppState.self) private var app
    let session: Session
    let onAddNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ended at \(Format.time(session.end, calendar: app.calendar)) after a \(Int(AppState.pauseLimit / 60))-minute pause")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Add note", action: onAddNote)
                Button("Dismiss") { app.dismissAutoEndNotice() }
            }
            .buttonStyle(.accessoryBar)
        }
    }
}
