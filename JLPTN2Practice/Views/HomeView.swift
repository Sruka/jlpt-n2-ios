// HomeView.swift
// 今日页：今日卡片（日期、连续天数、题数、类别、进度、开始/继续/查看结果按钮）、
// 学习统计（默认折叠：连续/累计天数、总正确率、各类别正确率，点类别行可专项练习）、
// 历史记录（最新在前）。备份入口和题库来源说明在「我的」页。

import SwiftUI
import SwiftData

enum HomeRoute: Hashable {
    case practice(String)   // setDate
    case results(String)    // setDate
    case history(String)    // setDate
    case focus(String)      // 类别字母：专项练习该类别
}

struct HomeView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var languageStore: LanguageStore
    @Query private var allAnswers: [AnswerRecord]

    @Binding var selectedTab: Int

    @State private var path = NavigationPath()

    // 空题库状态下的就地同步
    @State private var isSyncingBank = false
    @State private var todaySyncMessage: String?

    private var bank: QuestionBank { bankStore.bank }

    /// 今日题集：按日期选（优先当天，其次补做最早未完成的一套）。
    private var todaySet: DailySet? {
        TodayPicker.pick(
            sets: bank.sets,
            answeredIDs: Set(allAnswers.map(\.questionID)),
            todayKey: AppConfig.setDateFormatter.string(from: Date()))
    }

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var stats: PracticeStats {
        // 统计含真题成绩：每日题库 + 真题合并后算。
        PracticeStats.compute(
            answers: allAnswers,
            bank: QuestionBank.merged([bankStore.bank, papersStore.bank]))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 20) {
                    // answersByID 在 body 里取一次，再传给各区块，避免每行都重建字典。
                    let byID = answersByID
                    todayCard(byID: byID)
                    // 统计块一直显示：答题数为 0 时各分类行显示“尚未练习”空状态，
                    // 新用户也能点分类行进专项练习；默认折叠，不挡日历。
                    statsBlock
                    MonthCalendarView(
                        sets: bank.sets,
                        answersByID: byID
                    ) { date in
                        // 没做完的点开直接补做，做完的点开看只读回顾。
                        if let set = bank.sets.first(where: { $0.setDate == date }) {
                            let answered = set.questions.filter { byID[$0.id] != nil }.count
                            path.append(answered < set.questions.count ? HomeRoute.practice(set.setDate)
                                                                       : HomeRoute.history(set.setDate))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(languageStore.t("今日"))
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
                case .focus(let letter):
                    if let set = focusedSet(for: letter) {
                        // 专项练习用重做模式：未答题正常做，已答题补齐的部分
                        // 也能重做（不锁定），答完覆盖旧记录。
                        PracticeView(set: set, path: $path, titleOverride: "专项练习", redoMode: true)
                    }
                }
            }
            .task {
                // 断路器：撑过 3 秒没崩就算“健康”，清除远程应用标记。
                try? await Task.sleep(for: .seconds(3))
                bankStore.markHealthy()
            }
        }
    }

    // MARK: - 今日卡片

    private func todayCard(byID: [String: AnswerRecord]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(languageStore.displayDateString(from: Date()))
                .font(.title3)
                .bold()
            if stats.streakDays > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(.orange)
                    Text(languageStore.tf("streak.days", stats.streakDays))
                        .font(.subheadline)
                        .bold()
                }
            }
            if let set = todaySet {
                let answered = set.questions.filter { byID[$0.id] != nil }.count
                Text(languageStore.tf("today.count", set.questions.count))
                    .font(.headline)
                Text(categoryLine(for: set))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(answered), total: Double(max(set.questions.count, 1)))
                Text(languageStore.tf("answered.count", answered, set.questions.count))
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
            } else if !bank.sets.isEmpty {
                let latest = bank.sets.last?.setDate ?? ""
                Text(languageStore.tf("home.noNewToday", shortMonthDay(latest)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(languageStore.t("去复习错题")) { selectedTab = 1 }
                    .buttonStyle(.bordered)
            } else {
                Text(languageStore.t("题库暂无题目，请稍后再试。"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await syncBankForToday() }
                } label: {
                    HStack {
                        Text(languageStore.t("立即同步"))
                        if isSyncingBank {
                            ProgressView()
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isSyncingBank)
                if let todaySyncMessage {
                    Text(todaySyncMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func buttonTitle(answered: Int, total: Int) -> String {
        if answered == 0 { return languageStore.t("开始练习") }
        if answered < total { return languageStore.t("继续练习") }
        return languageStore.t("查看结果与错题")
    }

    private func categoryLine(for set: DailySet) -> String {
        set.groups
            .map { letter in
                "\(letter) \(languageStore.categoryName(for: letter))"
            }
            .joined(separator: " · ")
    }

    // MARK: - 统计（默认折叠，只露标题；点开看连续/累计天数、总正确率和各类别）

    private var statsBlock: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    statCell(value: "\(stats.streakDays)", label: languageStore.t("连续练习（天）"))
                    Divider().padding(.horizontal, 8)
                    statCell(value: "\(stats.answeredDays)", label: languageStore.t("累计练习（天）"))
                    Divider().padding(.horizontal, 8)
                    statCell(value: "\(Int(stats.accuracy * 100))%", label: languageStore.t("总正确率"))
                }
                Divider()
                ForEach(CategoryInfo.all, id: \.letter) { info in
                    categoryRow(info)
                }
            }
            .padding(.top, 12)
        } label: {
            Text(languageStore.t("学习统计"))
                .font(.headline)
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

    /// 类别行：点一下就开始该类别的专项练习（未做过的题优先，最多 10 道）。
    /// 没练过的类别显示空状态（不画 0 进度条）。
    private func categoryRow(_ info: CategoryInfo) -> some View {
        let stat = stats.perCategory[info.letter]
        let answered = stat?.answered ?? 0
        let correct = stat?.correct ?? 0
        let accuracy = answered == 0 ? 0 : Double(correct) / Double(answered)
        return Button {
            path.append(HomeRoute.focus(info.letter))
        } label: {
            HStack(spacing: 10) {
                Text(info.letter)
                    .font(.headline)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(.systemGray5)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(languageStore.categoryName(for: info.letter))
                        .font(.subheadline)
                    if answered == 0 {
                        Text(languageStore.t("尚未练习，点击开始"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ProgressView(value: accuracy)
                            .tint(accuracy >= 0.8 ? .green : accuracy >= 0.5 ? .orange : .red)
                    }
                }
                Spacer()
                Text(answered == 0 ? languageStore.t("未练") : languageStore.tf("home.categoryAccuracy", Int(accuracy * 100), answered))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }

    /// 专项练习：该类别未做过的题优先，最多 10 道；不够时用已做过的补齐。
    /// 题源是每日题库 + 真题合并后的题库。
    private func focusedSet(for letter: String) -> DailySet? {
        let merged = QuestionBank.merged([bankStore.bank, papersStore.bank])
        let ofGroup = merged.questions.filter { $0.group == letter }
        guard !ofGroup.isEmpty else { return nil }
        let byID = answersByID
        let unanswered = ofGroup.filter { byID[$0.id] == nil }
        let answered = ofGroup.filter { byID[$0.id] != nil }
        let picked = Array((unanswered + answered).prefix(10))
        return DailySet(setDate: "focus-\(letter)", questions: picked)
    }

    private func shortMonthDay(_ setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return languageStore.monthDayString(from: date)
        }
        return setDate
    }

    /// 空题库状态下的就地同步（不用跑去「我的」页）。
    private func syncBankForToday() async {
        isSyncingBank = true
        todaySyncMessage = nil
        let result = await bankStore.refreshFromRemote()
        isSyncingBank = false
        todaySyncMessage = result.message
    }
}
