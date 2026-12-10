// PastPapersView.swift
// 真题页：套卷列表（按考试日期倒序，最新在前），点进一套用现有
// 练习流程（PracticeView）做完整卷；做完用 ResultsView 显示结果
// （含按难度系数的估分）。答题记录与每日练习共用同一套机制
// （AnswerRecord 按 questionID 存，PP- 开头的 id 不会与每日题冲突）。
// 答案为非官方参考答案（见页脚说明）；真题无逐题解析，
// 卡片不显示解析区（QuestionCardView 已按 explanation 为空时隐藏）。

import SwiftUI
import SwiftData

enum PapersRoute: Hashable {
    case practice(String)   // setDate（考试日期）
    case results(String)    // setDate
}

struct PastPapersView: View {
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var languageStore: LanguageStore
    @Query private var allAnswers: [AnswerRecord]

    @State private var path = NavigationPath()
    @State private var isSyncing = false
    @State private var syncMessage: String?

    private var bank: QuestionBank { papersStore.bank }

    /// 套卷按考试日期倒序（最新在前）。
    private var sessions: [DailySet] {
        bank.sets.sorted { $0.setDate > $1.setDate }
    }

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView {
                        Label(languageStore.t("还没有真题"), systemImage: "doc.text")
                    } description: {
                        Text(languageStore.t("真题正在导入，稍后再来看看。"))
                    }
                } else {
                    List {
                        Section {
                            ForEach(sessions) { set in
                                sessionRow(set)
                            }
                        } footer: {
                            Text(languageStore.tf("papers.footer", bank.sets.count, bank.questions.count)
                                 + (syncMessage.map { "\n\($0)" } ?? ""))
                        }
                    }
                }
            }
            .navigationTitle(languageStore.t("真题"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await syncPapers() }
                    } label: {
                        if isSyncing {
                            ProgressView()
                        } else {
                            Label(languageStore.t("同步"), systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(isSyncing)
                }
            }
            .navigationDestination(for: PapersRoute.self) { route in
                switch route {
                case .practice(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        PracticeView(set: set, path: $path, resultsTitle: "真题结果")
                    }
                case .results(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        ResultsView(set: set, path: $path, returnLabel: "回到真题", title: "真题结果")
                    }
                }
            }
        }
    }

    // MARK: - 套卷行

    private func sessionRow(_ set: DailySet) -> some View {
        let answered = set.questions.filter { answersByID[$0.id] != nil }.count
        let total = set.questions.count
        let done = answered == total && total > 0
        return Button {
            // 没做完的点开直接继续做，做完的点开看结果。
            path.append(done ? PapersRoute.results(set.setDate)
                            : PapersRoute.practice(set.setDate))
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(sessionTitle(for: set.setDate))
                        .font(.headline)
                    Text(sessionSubtitle(answered: answered, total: total, done: done))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// 套卷副标题："X 题 · 已完成 / 未开始 / 已答 Y / X 题"。
    private func sessionSubtitle(answered: Int, total: Int, done: Bool) -> String {
        let count = languageStore.tf("papers.totalQuestions", total)
        if done { return "\(count) · \(languageStore.t("已完成"))" }
        if answered == 0 { return "\(count) · \(languageStore.t("未开始"))" }
        return "\(count) · \(languageStore.tf("answered.count", answered, total))"
    }

    /// 场次名：考试年月，如“2024年12月”。
    private func sessionTitle(for setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return languageStore.yearMonthString(from: date)
        }
        return setDate
    }

    /// 手动同步真题（不受 6 小时自动刷新节流限制）。
    private func syncPapers() async {
        isSyncing = true
        syncMessage = nil
        let result = await papersStore.refreshFromRemote()
        isSyncing = false
        syncMessage = result.message
    }
}
