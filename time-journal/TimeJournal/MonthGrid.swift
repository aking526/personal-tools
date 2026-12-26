import SwiftUI

/// A month of days to pick from, drawn in grays. It stands in for the graphical `DatePicker`, which
/// paints today and the selection in the system accent whatever tint it is given.
struct MonthGrid: View {
    /// Picking a day changes the date and leaves the time of day alone.
    @Binding var date: Date
    /// The days that can be picked.
    var range: ClosedRange<Date> = Date.distantPast...Date.distantFuture
    let calendar: Calendar

    /// Any moment in the month on show; nil until the arrows move away from the selection's.
    @State private var shown: Date?

    private static let cell: CGFloat = 28

    private var month: Date {
        calendar.dateInterval(of: .month, for: shown ?? date)?.start ?? date
    }

    /// Six weeks from the one the month begins in, so the grid keeps its height between months.
    private var days: [Date] {
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: month) }
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(Self.cell), spacing: 2), count: 7)

        VStack(spacing: 4) {
            HStack {
                Text(month.formatted(style.month(.wide).year()))
                    .font(.callout.weight(.semibold))
                Spacer()
                arrow("chevron.left", "Previous month", by: -1)
                arrow("chevron.right", "Next month", by: 1)
            }
            .padding(.leading, 6)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                ForEach(days, id: \.self, content: dayButton)
            }
        }
        .frame(width: Self.cell * 7 + 12)
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    }

    private func arrow(_ symbol: String, _ name: String, by months: Int) -> some View {
        Button {
            shown = calendar.date(byAdding: .month, value: months, to: month)
        } label: {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(name)
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: date)
        let isToday = calendar.isDateInToday(day)
        let inMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let isAllowed = day >= calendar.startOfDay(for: range.lowerBound) && day <= range.upperBound

        return Button {
            let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                 to: calendar.startOfDay(for: day)).day ?? 0
            date = calendar.date(byAdding: .day, value: offset, to: date) ?? date
            shown = nil
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.callout.weight(isToday ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                                 : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(width: Self.cell, height: Self.cell)
                .background(isSelected ? Color.primary.opacity(0.7) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if isToday && !isSelected {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.3))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAllowed)
        .opacity(isAllowed ? 1 : 0.3)
        .accessibilityLabel(day.formatted(style.month(.wide).day().year()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
