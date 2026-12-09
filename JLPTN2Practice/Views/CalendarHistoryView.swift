// CalendarHistoryView.swift
// 日历打卡：按月显示哪天练了、哪天没练，点某天看那天的题目。
// 替代了原来越拉越长的历史记录列表。
// 圆点：绿色 = 当天 10 题全做完，琥珀色 = 做了一部分；没圆点 = 当天没做。
// 没有题目的日子（休息日 / 题库还没出到那天 / 未来）显示为灰色，不可点。

import SwiftUI

struct MonthCalendarView: View {
    let sets: [DailySet]
    let answersByID: [String: AnswerRecord]
    let onSelect: (String) -> Void

    @State private var visibleMonth: Date = Calendar.current.date(
        from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()

    private var calendar: Calendar { Calendar.current }

    private var setsByDate: [String: DailySet] {
        Dictionary(sets.map { ($0.setDate, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    /// 当月的日历格子：nil 为空白格（补齐到整周）。
    private var monthDays: [Date?] {
        guard let monthStart = calendar.date(
                  from: calendar.dateComponents([.year, .month], from: visibleMonth)),
              let range = calendar.range(of: .day, in: .month, for: monthStart)
        else { return [] }
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingBlanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in range {
            days.append(calendar.date(byAdding: .day, value: day - 1, to: monthStart))
        }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    /// 星期头：按系统首日（如周日或周一）排序。
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(visibleMonth, equalTo: Date(), toGranularity: .month)
    }

    /// 有题库的月份范围（最早一套的月份 ~ 最晚一套的月份或本月，取较晚者）：
    /// 月份翻页不超出这个范围，翻不到没有题的月份。
    private var availableMonthRange: (min: Date, max: Date)? {
        let dates = sets.compactMap { AppConfig.setDateFormatter.date(from: $0.setDate) }
        guard let first = dates.min(), let last = dates.max(),
              let minMonth = calendar.date(
                  from: calendar.dateComponents([.year, .month], from: first)),
              var maxMonth = calendar.date(
                  from: calendar.dateComponents([.year, .month], from: last))
        else { return nil }
        let thisMonth = calendar.date(
            from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        if thisMonth > maxMonth { maxMonth = thisMonth }
        return (minMonth, maxMonth)
    }

    private var canGoToPreviousMonth: Bool {
        guard let range = availableMonthRange else { return true }
        return visibleMonth > range.min
    }

    private var canGoToNextMonth: Bool {
        guard let range = availableMonthRange else { return true }
        return visibleMonth < range.max
    }

    var body: some View {
        VStack(spacing: 12) {
            // 月份切换（不超出有题库的月份范围）
            HStack {
                Button { shiftMonth(by: -1) } label: {
                    Image(systemName: "chevron.left")
                        .foregroundStyle(.secondary)
                }
                .disabled(!canGoToPreviousMonth)
                Spacer()
                Text(Self.monthFormatter.string(from: visibleMonth))
                    .font(.headline)
                Spacer()
                Button { shiftMonth(by: 1) } label: {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
                .disabled(!canGoToNextMonth)
            }
            if !isCurrentMonth {
                Button("回到本月") {
                    visibleMonth = calendar.date(
                        from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
                }
                .font(.footnote)
            }
            // 星期头
            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            // 日期格
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                spacing: 8
            ) {
                ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                    if let date {
                        dayCell(date)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
            // 图例：灰色 = 当天没有题（休息日 / 题库还没出到那天 / 未来）。
            HStack(spacing: 16) {
                legendDot(.green)
                Text("做完了")
                legendDot(.orange)
                Text("做了一部分")
                legendDot(Color(.systemGray5))
                Text("没有题")
                Spacer()
                Text("点某天看那天的题目")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func legendDot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }

    private func dayCell(_ date: Date) -> some View {
        let key = AppConfig.setDateFormatter.string(from: date)
        let set = setsByDate[key]
        let status = dayStatus(for: set)
        let isToday = calendar.isDateInToday(date)
        return Button {
            if let set {
                onSelect(set.setDate)
            }
        } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.subheadline)
                    .monospacedDigit()
                    .frame(width: 32, height: 32)
                    .background(isToday ? Color.accentColor.opacity(0.18) : Color.clear)
                    .clipShape(Circle())
                    .foregroundStyle(set == nil ? .tertiary : .primary)
                switch status {
                case .complete:
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                case .partial:
                    Circle().fill(Color.orange).frame(width: 6, height: 6)
                case .none:
                    Circle().fill(Color.clear).frame(width: 6, height: 6)
                }
            }
            .frame(height: 44)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(set == nil)
    }

    private enum DayStatus { case none, partial, complete }

    private func dayStatus(for set: DailySet?) -> DayStatus {
        guard let set else { return .none }
        let answered = set.questions.filter { answersByID[$0.id] != nil }.count
        if answered == 0 { return .none }
        if answered < set.questions.count { return .partial }
        return .complete
    }

    private func shiftMonth(by value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: visibleMonth) else { return }
        if let range = availableMonthRange {
            guard next >= range.min, next <= range.max else { return }
        }
        visibleMonth = next
    }
}
