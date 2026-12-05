// HomeView.swift
// 今日页：今日卡片（日期、题数、类别、进度、开始/继续/查看结果按钮）、
// 统计条（连续/累计天数、总正确率、各类别正确率）、历史记录（最新在前）。

import SwiftUI
import SwiftData

enum HomeRoute: Hashable {
    case practice(String)   // setDate
    case results(String)    // setDate
    case history(String)    // setDate
}

struct HomeView: View {
    @EnvironmentObject private var bankStore: BankStore
    @Query private var allAnswers: [AnswerRecord]

    @State private var path = NavigationPath()

    private var bank: QuestionBank { bankStore.bank }

    private var todaySet: DailySet? { bankStore.todaySet }

    private var answersByID: [String: AnswerRecord] {
        Dictionary(uniqueKeysWithValues: allAnswers.map { ($0.questionID, $0) })
    }

    private var stats: PracticeStats {
        PracticeStats.compute(answers: allAnswers, bank: bank)
    }

    /// 历史记录：题库里日期不晚于今天的各套，最新在前。
    private var historySets: [DailySet] {
        let today = AppConfig.setDateFormatter.string(from: Date())
        return bank.sets.filter { $0.setDate <= today }.reversed()
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 20) {
                    todayCard
                    if stats.totalAnswered > 0 {
                        statsBlock
                    }
                    historyBlock
                    bankSourceFootnote
                }
                .padding()
            }
            .navigationTitle("今日")
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .practice(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        PracticeView(set: set, path: $path)
                    }
                case .results(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        ResultsView(set: set, path: $path)
                    }
                case .history(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        HistoryDetailView(set: set)
                    }
                }
            }
        }
    }

    // MARK: - 今日卡片

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppConfig.displayDateFormatter.string(from: Date()))
                .font(.title3)
                .bold()
            if let set = todaySet {
                let answered = set.questions.filter { answersByID[$0.id] != nil }.count
                Text("今天共 \(set.questions.count) 题")
                    .font(.headline)
                Text(categoryLine(for: set))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(answered), total: Double(max(set.questions.count, 1)))
                Text("已答 \(answered) / \(set.questions.count) 题")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button {
                    if answered == 0 {
                        path.append(HomeRoute.practice(set.setDate))
                    } else if answered < set.questions.count {
                        path.append(HomeRoute.practice(set.setDate))
                    } else {
                        path.append(HomeRoute.results(set.setDate))
                    }
                } label: {
                    Text(buttonTitle(answered: answered, total: set.questions.count))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Text("题库暂无题目，请稍后再试。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func buttonTitle(answered: Int, total: Int) -> String {
        if answered == 0 { return "开始练习" }
        if answered < total { return "继续练习" }
        return "查看结果与错题"
    }

    private func categoryLine(for set: DailySet) -> String {
        set.groups
            .map { letter in
                let info = CategoryInfo.forGroup(letter)
                return "\(letter) \(info.chineseName)"
            }
            .joined(separator: " · ")
    }

    // MARK: - 统计

    private var statsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statCell(value: "\(stats.streakDays)", label: "连续练习（天）")
                Divider().padding(.horizontal, 8)
                statCell(value: "\(stats.answeredDays)", label: "累计练习（天）")
                Divider().padding(.horizontal, 8)
                statCell(value: "\(Int(stats.accuracy * 100))%", label: "总正确率")
            }
            Divider()
            ForEach(CategoryInfo.all, id: \.letter) { info in
                categoryRow(info)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2)
                .bold()
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func categoryRow(_ info: CategoryInfo) -> some View {
        let stat = stats.perCategory[info.letter]
        let answered = stat?.answered ?? 0
        let correct = stat?.correct ?? 0
        let accuracy = answered == 0 ? 0 : Double(correct) / Double(answered)
        return HStack(spacing: 10) {
            Text(info.letter)
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color(.systemGray5)))
            VStack(alignment: .leading, spacing: 2) {
                Text(info.chineseName)
                    .font(.subheadline)
                ProgressView(value: accuracy)
                    .tint(accuracy >= 0.8 ? .green : accuracy >= 0.5 ? .orange : .red)
            }
            Spacer()
            Text(answered == 0 ? "未练" : "\(Int(accuracy * 100))% · \(answered)题")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    // MARK: - 历史记录

    private var historyBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("历史记录")
                .font(.title3)
                .bold()
            ForEach(historySets) { set in
                Button { path.append(HomeRoute.history(set.setDate)) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(formattedSetDate(set.setDate))
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(categoryLine(for: set))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(historyStatus(for: set))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func historyStatus(for set: DailySet) -> String {
        let answered = set.questions.filter { answersByID[$0.id] != nil }.count
        if answered == 0 { return "未作答" }
        let correct = set.questions.filter { answersByID[$0.id]?.isCorrect == true }.count
        let percent = Int(Double(correct) / Double(max(answered, 1)) * 100)
        if answered < set.questions.count {
            return "答了 \(answered)/\(set.questions.count) 题"
        }
        return "\(answered)/\(set.questions.count) 题 · \(percent)%"
    }

    private func formattedSetDate(_ setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return AppConfig.displayDateFormatter.string(from: date)
        }
        return setDate
    }

    private var bankSourceFootnote: some View {
        Text("题库共 \(bank.sets.count) 套 · \(bank.questions.count) 题 · 来源：\(bankStore.source.label)")
            .font(.footnote)
            .foregroundStyle(.tertiary)
    }
}
