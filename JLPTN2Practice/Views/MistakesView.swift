// MistakesView.swift
// 错题页：所有答错过的题，最新在前；点开看完整卡片（只读，含解析与标记）。

import SwiftUI
import SwiftData

struct MistakesView: View {
    @EnvironmentObject private var bankStore: BankStore
    @Query(sort: \AnswerRecord.answeredDate, order: .reverse) private var allAnswers: [AnswerRecord]

    private var wrongQuestions: [(question: Question, answer: AnswerRecord)] {
        let byID = bankStore.bank.questionByID
        return allAnswers.compactMap { answer in
            guard !answer.isCorrect, let question = byID[answer.questionID] else { return nil }
            return (question, answer)
        }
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
                            MistakeDetailView(question: item.question, answer: item.answer)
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
                                Text(item.question.displayStem)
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
    let answer: AnswerRecord

    @Query private var allMarks: [MarkRecord]

    var body: some View {
        ScrollView {
            QuestionCardView(
                question: question,
                index: 1,
                total: 1,
                answer: answer,
                allMarks: allMarks,
                interactive: false)
                .padding()
        }
        .navigationTitle("错题详情")
        .navigationBarTitleDisplayMode(.inline)
    }
}
