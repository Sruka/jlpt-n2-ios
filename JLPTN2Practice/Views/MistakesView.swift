// MistakesView.swift
// 错题页：所有答错过的题（每日练习 + 真题都算），最新在前；
// 点开看完整卡片，可点「重新作答」把这道题重做一遍（答对即清掉错题）。

import SwiftUI
import SwiftData

struct MistakesView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @Query(sort: \AnswerRecord.answeredDate, order: .reverse) private var allAnswers: [AnswerRecord]

    /// 每日题库 + 真题合并后的题库（id 不冲突，共用一个 questionByID）。
    private var mergedBank: QuestionBank {
        QuestionBank.merged([bankStore.bank, papersStore.bank])
    }

    private var wrongQuestions: [(question: Question, answer: AnswerRecord)] {
        PracticeStats.wrongAnswers(
            answers: allAnswers, questionByID: mergedBank.questionByID)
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
                        "暂无错题",
                        systemImage: "checkmark.circle",
                        description: Text("答错的题目会出现在这里，方便随时回顾。"))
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
                                    Text("\(item.question.group) \(item.question.category.chineseName)")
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
            .navigationTitle("错题")
        }
    }

    private func answeredDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }
}

struct MistakeDetailView: View {
    let question: Question
    /// 该题在原套里的真实位置（由错题页算好传进来）。
    let index: Int
    let total: Int

    @Environment(\.modelContext) private var modelContext
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    /// 正在重做这道题（卡片切到可交互模式）。
    @State private var redoing = false

    /// 当前的答题记录（重做后自动更新，卡片随之显示新结果）。
    private var currentAnswer: AnswerRecord? {
        allAnswers.first { $0.questionID == question.id }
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
                    Button("重新作答") { redoing = true }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("错题详情")
        .navigationBarTitleDisplayMode(.inline)
    }
}
