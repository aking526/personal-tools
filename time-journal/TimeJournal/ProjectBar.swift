import SwiftUI

/// Top row: which project everything below refers to, plus create and delete.
struct ProjectBar: View {
    @Environment(AppState.self) private var app

    @State private var isNaming = false
    @State private var draftName = ""
    @State private var pendingDeletion: Project?
    @State private var isStyling = false

    var body: some View {
        HStack(spacing: 12) {
            if app.store.projects.isEmpty {
                Text("No projects yet")
                    .foregroundStyle(.secondary)
            } else {
                // Beside the menu rather than inside its label, which macOS draws without color.
                if let selected = app.selectedProject {
                    Button {
                        isStyling = true
                    } label: {
                        Image(systemName: selected.symbol)
                            .font(.title3)
                            .foregroundStyle(selected.tint)
                            .frame(width: 24, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Choose this project's color and icon")
                    .accessibilityLabel("Color and icon")
                    .popover(isPresented: $isStyling, arrowEdge: .bottom) {
                        ProjectStylePicker(projectID: selected.id)
                            .environment(app)
                    }
                }

                Menu {
                    ForEach(app.store.projects) { project in
                        // A toggle draws the menu's own checkmark, which leaves the label's image
                        // for the project's icon.
                        Toggle(isOn: Binding(get: { project.id == app.store.selectedProjectID },
                                             set: { _ in app.select(project.id) })) {
                            Label(project.name, systemImage: project.symbol)
                        }
                    }
                    Divider()
                    if let selected = app.selectedProject {
                        Button("Color and Icon…") { isStyling = true }
                        Button("Delete \(selected.name)…", role: .destructive) {
                            pendingDeletion = selected
                        }
                    }
                } label: {
                    Text(app.selectedProject?.name ?? "Select a project")
                        .font(.title3.weight(.medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Spacer()

            Button {
                draftName = ""
                isNaming = true
            } label: {
                Label("New", systemImage: "plus")
            }
            .buttonStyle(.accessoryBar)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .alert("New Project", isPresented: $isNaming) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                app.addProject(name: name)
            }
        }
        .confirmationDialog(
            "Delete “\(pendingDeletion?.name ?? "")”?",
            isPresented: Binding(get: { pendingDeletion != nil },
                                 set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { project in
            Button(deleteLabel(for: project), role: .destructive) {
                app.deleteProject(project.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { project in
            if app.store.running?.projectID == project.id {
                Text("Its timer is still running — that time will be discarded too. This cannot be undone.")
            } else {
                Text("This cannot be undone.")
            }
        }
    }

    /// Names everything the confirm is about to destroy. The sessions are the irreplaceable part; the
    /// tasks and goals go too, because neither means anything without its project. With neither, the
    /// sentence is word-for-word what it was before tasks existed.
    private func deleteLabel(for project: Project) -> String {
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
        var parts = [count(app.sessionCount(for: project.id), "Session")]
        let tasks = app.todoCount(for: project.id)
        if tasks > 0 { parts.append(count(tasks, "Task")) }
        let goals = app.goalCount(for: project.id)
        if goals > 0 { parts.append(count(goals, "Goal")) }
        guard parts.count > 1 else { return "Delete Project and \(parts[0])" }
        return "Delete Project, \(parts.dropLast().joined(separator: ", ")) and \(parts[parts.count - 1])"
    }
}
