// HistoryView.swift
// 历史详情：某一套的 10 道题按顺序完整展示（只读，含答案与解析；未作答的题不显示解析）。

import SwiftUI
import SwiftData

struct HistoryDetailView: View {
    let set: DailySet

    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var answeredCount: Int {
        return set.questions.filter { answersByID[$0.id] != nil }.count
    }

    private var isComplete: Bool {
        !set.questions.isEmpty && answeredCount == set.questions.count
    }

    private var estimatedScore: Int {
        let correctIDs = Set(set.questions.filter { answersByID[$0.id]?.isCorrect == true }.map { $0.id })
        return ScoreEstimator.estimatedScore(questions: set.questions, correctIDs: correctIDs)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if isComplete {
                    HStack {
                        Text("估分 \(estimatedScore)")
                            .font(.title2)
                            .bold()
                            .monospacedDigit()
                        Spacer()
                        Text("答对 \(set.questions.filter { answersByID[$0.id]?.isCorrect == true }.count)/\(set.questions.count) 题")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                ForEach(Array(set.questions.enumerated()), id: \.element.id) { offset, question in
                    let answer = answersByID[question.id]
                    VStack(alignment: .leading, spacing: 8) {
                        QuestionCardView(
                            question: question,
                            index: offset + 1,
                            total: set.questions.count,
                            answer: answer,
                            allMarks: allMarks,
                            interactive: false)
                        if answer == nil {
                            Text("未作答")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 4)
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("\(formattedDate) · \(answeredCount)/\(set.questions.count) 题")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var formattedDate: String {
        if let date = AppConfig.setDateFormatter.date(from: set.setDate) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M月d日"
            return formatter.string(from: date)
        }
        return set.setDate
    }
}
