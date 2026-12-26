import SwiftUI

/// The colors a project can be given. A fixed set of system colors, so each one reads in light and
/// dark. Red is left out because it already means Stop. The raw value is what is saved.
enum ProjectColor: String, CaseIterable, Identifiable {
    case blue, indigo, purple, pink, orange, brown, green, mint, teal, gray

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .orange: .orange
        case .brown: .brown
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .gray: .gray
        }
    }
}

extension Project {
    static let defaultIcon = "folder.fill"

    /// The icons offered, as SF Symbol names.
    static let icons = [
        defaultIcon, "book.fill", "graduationcap.fill", "pencil", "doc.text.fill", "briefcase.fill",
        "laptopcomputer", "chevron.left.forwardslash.chevron.right", "terminal.fill", "hammer.fill",
        "wrench.and.screwdriver.fill", "function", "atom", "flask.fill", "brain.head.profile",
        "lightbulb.fill", "paintbrush.fill", "music.note", "camera.fill", "gamecontroller.fill",
        "figure.run", "dumbbell.fill", "heart.fill", "leaf.fill", "house.fill", "cart.fill",
        "globe", "airplane", "person.2.fill", "star.fill",
    ]

    /// The system accent until a color is chosen.
    var tint: Color { color.flatMap(ProjectColor.init(rawValue:))?.color ?? .accentColor }

    var symbol: String { icon ?? Self.defaultIcon }
}

extension AppState {
    /// A project's color, or the accent when there is no such project.
    func tint(for projectID: UUID?) -> Color {
        projectID.flatMap { project($0) }?.tint ?? .accentColor
    }

    /// For everything that follows the project switcher.
    var selectedTint: Color { tint(for: store.selectedProjectID) }
}

/// The popover that picks a project's color and icon. A click applies at once.
struct ProjectStylePicker: View {
    @Environment(AppState.self) private var app
    let projectID: UUID

    private let columns = Array(repeating: GridItem(.fixed(28), spacing: 6), count: 6)

    var body: some View {
        if let project = app.project(projectID) {
            VStack(alignment: .leading, spacing: 10) {
                heading("COLOR")
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(ProjectColor.allCases) { choice in
                        colorButton(choice, for: project)
                    }
                }

                heading("ICON")
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Project.icons, id: \.self) { icon in
                        iconButton(icon, for: project)
                    }
                }

                Button("Reset to Default") {
                    app.setAppearance(project.id, color: nil, icon: nil)
                }
                .buttonStyle(.accessoryBar)
                .disabled(project.color == nil && project.icon == nil)
            }
            .padding(14)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .tracking(0.8)
    }

    private func colorButton(_ choice: ProjectColor, for project: Project) -> some View {
        let isSelected = project.color == choice.rawValue
        return Button {
            app.setAppearance(project.id, color: choice.rawValue, icon: project.icon)
        } label: {
            Circle()
                .fill(choice.color)
                .frame(width: 20, height: 20)
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(choice.rawValue.capitalized)
        .accessibilityLabel(choice.rawValue.capitalized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func iconButton(_ icon: String, for project: Project) -> some View {
        let isSelected = project.symbol == icon
        let name = icon.replacingOccurrences(of: ".fill", with: "")
            .replacingOccurrences(of: ".", with: " ")
        return Button {
            app.setAppearance(project.id, color: project.color, icon: icon)
        } label: {
            Image(systemName: icon)
                .foregroundStyle(isSelected ? project.tint : .primary)
                .frame(width: 28, height: 28)
                .background(isSelected ? project.tint.opacity(0.18) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name.capitalized)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
