// MistakesView.swift
// 错题页：所有答错过的题（每日练习 + 真题都算），最新在前；
// 点开看完整卡片，可点「重新作答」把这道题重做一遍（答对即清掉错题）。
// 顶部有「开始复习」按钮（按当前筛选把错题拼成一套重做一遍），
// 可按类别、来源筛选；列表左滑即可移出错题，并提供撤销。

import SwiftUI
import SwiftData

struct MistakesView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @Query(sort: \AnswerRecord.answeredDate, order: .reverse) private var allAnswers: [AnswerRecord]

    @State private var path = NavigationPath()
    /// 类别筛选：nil = 全部，否则 A–F。
    @State private var selectedCategory: String? = nil
    /// 来源筛选：nil = 全部；.daily 每日练习；.papers 真题。
    @State private var selectedSource: MistakeSource? = nil
    /// 开始复习（弹练习页）。
    @State private var showReview = false
    /// 刚左滑移出的题（用来显示撤销条）。
    @State private var recentlyArchivedID: String? = nil
    /// 撤销条自动消失的任务（新移出时重置）。
    @State private var undoTask: Task<Void, Never>? = nil

    private enum MistakeSource {
        case daily, papers
    }

    /// 每日题库 + 真题合并后的题库（id 不冲突，共用一个 questionByID）。
    private var mergedBank: QuestionBank {
        QuestionBank.merged([bankStore.bank, papersStore.bank])
    }

    /// 错题（已移出的不在这里显示，在「我的」>「以往错题」里看）。
    private var wrongQuestions: [(question: Question, answer: AnswerRecord)] {
        PracticeStats.wrongAnswers(
            answers: allAnswers, questionByID: mergedBank.questionByID,
            excluding: archive.archivedIDs)
    }

    /// 筛选后的错题（类别 + 来源）。
    private var filteredQuestions: [(question: Question, answer: AnswerRecord)] {
        wrongQuestions.filter { item in
            if let category = selectedCategory, item.question.group != category {
                return false
            }
            if let source = selectedSource {
                // 真题题号以 PP- 开头，每日题不是。
                let isPaper = item.question.id.hasPrefix("PP-")
                if source == .daily && isPaper { return false }
                if source == .papers && !isPaper { return false }
            }
            return true
        }
    }

    /// 复习套卷：当前筛选下的错题拼成一套（最新在前）。
    private var reviewSet: DailySet? {
        let questions = filteredQuestions.map(\.question)
        guard !questions.isEmpty else { return nil }
        return DailySet(setDate: "review-mistakes", questions: questions)
    }

    /// 该题在原套里的真实位置（第几题 / 共几题），用于详情页标题。
    private func position(of question: Question) -> (index: Int, total: Int) {
        guard let set = mergedBank.sets.first(where: { $0.setDate == question.setDate }),
              let idx = set.questions.firstIndex(of: question) else { return (1, 1) }
        return (idx + 1, set.questions.count)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if wrongQuestions.isEmpty {
                    ContentUnavailableView(
                        languageStore.t("暂无错题"),
                        systemImage: "checkmark.circle",
                        description: Text(languageStore.t("答错的题目会出现在这里，方便随时回顾。")))
                } else {
                    VStack(spacing: 0) {
                        Button(languageStore.t("开始复习")) { showReview = true }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal)
                            .padding(.top, 12)
                            .disabled(filteredQuestions.isEmpty)
                        filterBar
                        if filteredQuestions.isEmpty {
                            // 当前筛选下没有错题：给空状态说明，而不是只留一个
                            // 被禁用的按钮和空白列表（灰着没解释）。
                            ContentUnavailableView(
                                languageStore.t("当前筛选下暂无错题"),
                                systemImage: "line.3.horizontal.decrease.circle",
                                description: Text(languageStore.t("换个类别或来源试试。")))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            List(filteredQuestions, id: \.question.id) { item in
                            NavigationLink {
                                let pos = position(of: item.question)
                                MistakeDetailView(
                                    question: item.question,
                                    index: pos.index, total: pos.total)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("\(item.question.group) \(languageStore.categoryName(for: item.question.group))")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(answeredDateText(item.answer.answeredDate))
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Text(item.question.listTitle)
                                        .font(.body)
                                        .lineLimit(2)
                                }
                                .padding(.vertical, 4)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    archiveWithUndo(item.question.id)
                                } label: {
                                    Label(languageStore.t("移出错题"), systemImage: "archivebox")
                                }
                            }
                        }
                        }
                    }
                    .overlay(alignment: .bottom) { undoBanner }
                }
            }
            .navigationTitle(languageStore.t("错题"))
            .navigationDestination(isPresented: $showReview) {
                if let set = reviewSet {
                    // 错题复习用重做模式：复习套卷全是答错过的题，普通模式下
                    // 选项会被旧记录锁定、点不了；重做模式本轮可答，答完覆盖旧记录。
                    PracticeView(set: set, path: $path, resultsTitle: "复习结果", titleOverride: "错题复习", redoMode: true)
                }
            }
        }
    }

    // MARK: - 筛选

    private var filterBar: some View {
        HStack(spacing: 12) {
            Menu {
                Button(languageStore.t("全部")) { selectedCategory = nil }
                ForEach(CategoryInfo.all, id: \.letter) { info in
                    Button("\(info.letter) \(languageStore.categoryName(for: info.letter))") {
                        selectedCategory = info.letter
                    }
                }
            } label: {
                filterLabel(
                    title: languageStore.t("类别"),
                    value: selectedCategory ?? languageStore.t("全部"))
            }
            Menu {
                Button(languageStore.t("全部")) { selectedSource = nil }
                Button(languageStore.t("每日练习")) { selectedSource = .daily }
                Button(languageStore.t("真题")) { selectedSource = .papers }
            } label: {
                filterLabel(
                    title: languageStore.t("来源"),
                    value: sourceLabel(selectedSource))
            }
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func sourceLabel(_ source: MistakeSource?) -> String {
        switch source {
        case nil: return languageStore.t("全部")
        case .daily: return languageStore.t("每日练习")
        case .papers: return languageStore.t("真题")
        }
    }

    private func filterLabel(title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Text(value)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 左滑移出 + 撤销

    /// 左滑移出错题，底部弹出撤销条（5 秒后自动消失）。
    private func archiveWithUndo(_ questionID: String) {
        archive.archive(questionID)
        undoTask?.cancel()
        recentlyArchivedID = questionID
        undoTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if recentlyArchivedID == questionID {
                recentlyArchivedID = nil
            }
        }
    }

    private var undoBanner: some View {
        Group {
            if let id = recentlyArchivedID {
                HStack {
                    Text(languageStore.t("已移出错题"))
                        .font(.subheadline)
                    Spacer()
                    Button(languageStore.t("撤销")) {
                        archive.unarchive(id)
                        recentlyArchivedID = nil
                        undoTask?.cancel()
                    }
                    .font(.subheadline)
                    .bold()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
    }

    private func answeredDateText(_ date: Date) -> String {
        languageStore.monthDayString(from: date)
    }
}

struct MistakeDetailView: View {
    let question: Question
    /// 该题在原套里的真实位置（由错题页算好传进来）。
    let index: Int
    let total: Int

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    /// 正在重做这道题（卡片切到可交互模式）。
    @State private var redoing = false

    /// 当前的答题记录（重做后自动更新，卡片随之显示新结果）。
    private var currentAnswer: AnswerRecord? {
        allAnswers.first { $0.questionID == question.id }
    }

    /// 这道题是否已移出（归档）：在错题页显示「移出错题」，在以往错题里显示「移回错题」。
    private var isArchived: Bool {
        archive.isArchived(question.id)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if redoing {
                    QuestionCardView(
                        question: question,
                        index: index,
                        total: total,
                        answer: nil,
                        allMarks: allMarks,
                        interactive: true,
                        onAnswer: { selected in
                            PracticeData.saveAnswer(
                                context: modelContext, question: question,
                                selectedIndex: selected)
                            // 重做即取消移出：重做后答错了会重新回到错题页，
                            // 答对了则直接不再是错题。
                            archive.unarchive(question.id)
                            redoing = false
                        })
                        .padding(.horizontal)
                } else {
                    QuestionCardView(
                        question: question,
                        index: index,
                        total: total,
                        answer: currentAnswer,
                        allMarks: allMarks,
                        interactive: false)
                        .padding(.horizontal)
                    HStack(spacing: 12) {
                        Button(languageStore.t("重新作答")) { redoing = true }
                            .buttonStyle(.borderedProminent)
                        if isArchived {
                            Button(languageStore.t("移回错题")) {
                                archive.unarchive(question.id)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button(languageStore.t("移出错题")) {
                                archive.archive(question.id)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(languageStore.t("错题详情"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
