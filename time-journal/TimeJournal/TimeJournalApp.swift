import SwiftUI

@main
struct TimeJournalApp: App {
    @State private var app = AppState()

    var body: some Scene {
        WindowGroup("Time Journal", id: "main", for: String.self) { _ in
            ContentView()
                .environment(app)
        } defaultValue: {
            "main"
        }
        .defaultSize(width: 880, height: 540)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        MenuBarExtra {
            MenuBarPanel()
                .environment(app)
        } label: {
            // A problem reading or saving the log shows here until it is dismissed, because the
            // window that raises the alert may not be open.
            if app.isRunning {
                HStack {
                    if app.loadError != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .accessibilityLabel("Time log problem")
                    }
                    if app.isPaused {
                        Image(systemName: "pause.fill")
                            .accessibilityLabel("Paused")
                    } else if app.loadError == nil,
                       // The running project's icon, once one has been chosen for it.
                       let icon = app.store.running.flatMap({ app.project($0.projectID) })?.icon {
                        Image(systemName: icon)
                    }
                    Text(Format.clock(app.elapsed))
                        .monospacedDigit()
                }
            } else if app.loadError != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .accessibilityLabel("Time log problem")
            } else {
                Image(systemName: "timer")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
