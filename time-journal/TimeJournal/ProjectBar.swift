import SwiftUI

/// Top row: which project everything below refers to, plus create and delete.
struct ProjectBar: View {
    @Environment(AppState.self) private var app

    @State private var isNaming = false
    @State private var draftName = ""
    @State private var pendingDeletion: Project?
    @State private var isSwitching = false
    @State private var isShowingSettings = false

    var body: some View {
        HStack(spacing: 12) {
            if app.store.projects.isEmpty {
                Text("No projects yet")
                    .foregroundStyle(.secondary)
            } else {
                switcher
            }

            Spacer()

            if let selected = app.selectedProject {
                settingsButton(for: selected)
            }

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

    /// The icon and name as one control. A button and popover rather than a `Menu`, which macOS
    /// draws without the icons' colors.
    private var switcher: some View {
        Button {
            isSwitching = true
        } label: {
            HStack(spacing: 8) {
                if let selected = app.selectedProject {
                    Image(systemName: selected.symbol)
                        .foregroundStyle(selected.tint)
                        .frame(width: 24)
                }
                Text(app.selectedProject?.name ?? "Select a project")
                    .fontWeight(.medium)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.title3)
        }
        .buttonStyle(HoverRowStyle())
        .help("Switch project")
        .accessibilityLabel("Project: \(app.selectedProject?.name ?? "none selected")")
        .accessibilityHint("Switches project")
        .popover(isPresented: $isSwitching, arrowEdge: .bottom) {
            projectList
                .frame(width: 240)
                .environment(app)
        }
    }

    private var projectList: some View {
        let rowHeight: CGFloat = 30
        return VStack(alignment: .leading, spacing: 0) {
            // A scroll view takes all the height it is offered, so it is told how much the rows need.
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(app.store.projects) { project in
                        projectRow(project)
                            .frame(height: rowHeight)
                    }
                }
            }
            .frame(height: rowHeight * min(CGFloat(app.store.projects.count), 10))
        }
        .buttonStyle(HoverRowStyle())
        .padding(6)
    }

    private func projectRow(_ project: Project) -> some View {
        let isSelected = project.id == app.store.selectedProjectID
        return Button {
            app.select(project.id)
            isSwitching = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: project.symbol)
                    .foregroundStyle(project.tint)
                    .frame(width: 20)
                Text(project.name)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func settingsButton(for project: Project) -> some View {
        Button {
            isShowingSettings = true
        } label: {
            Image(systemName: "gearshape")
        }
        .buttonStyle(.accessoryBar)
        .help("Project settings")
        .accessibilityLabel("Project settings")
        .popover(isPresented: $isShowingSettings, arrowEdge: .bottom) {
            settings(for: project)
                .frame(width: 240)
                .environment(app)
        }
    }

    private func settings(for project: Project) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(project.name)
                .font(.headline)
                .lineLimit(1)
                .padding([.top, .horizontal], 14)
                .accessibilityAddTraits(.isHeader)

            ProjectStylePicker(projectID: project.id)

            Divider()

            Button(role: .destructive) {
                isShowingSettings = false
                pendingDeletion = project
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trash")
                    Text("Delete \(project.name)…")
                        .lineLimit(1)
                }
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(HoverRowStyle())
            .padding(6)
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

/// A borderless button that fills in behind itself under the pointer, so that its whole area reads
/// as clickable.
private struct HoverRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.08 : 0),
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}
