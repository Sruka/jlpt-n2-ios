// MistakesView.swift
// 错题页：所有答错过的题（每日练习 + 真题都算），最新在前；
// 点开看完整卡片，可点「重新作答」把这道题重做一遍（答对即清掉错题）。

import SwiftUI
import SwiftData

struct MistakesView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @Query(sort: \AnswerRecord.answeredDate, order: .reverse) private var allAnswers: [AnswerRecord]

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

    /// 该题在原套里的真实位置（第几题 / 共几题），用于详情页标题。
    private func position(of question: Question) -> (index: Int, total: Int) {
        guard let set = mergedBank.sets.first(where: { $0.setDate == question.setDate }),
              let idx = set.questions.firstIndex(of: question) else { return (1, 1) }
        return (idx + 1, set.questions.count)
    }

    var body: some View {
        NavigationStack {
            Group {
                if wrongQuestions.isEmpty {
                    ContentUnavailableView(
                        languageStore.t("暂无错题"),
                        systemImage: "checkmark.circle",
                        description: Text(languageStore.t("答错的题目会出现在这里，方便随时回顾。")))
                } else {
                    List(wrongQuestions, id: \.question.id) { item in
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
                    }
                }
            }
            .navigationTitle(languageStore.t("错题"))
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
