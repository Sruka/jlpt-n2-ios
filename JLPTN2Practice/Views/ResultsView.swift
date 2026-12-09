// ResultsView.swift
// 结果页：答对 X / 10 题与正确率；全对显示「全对，漂亮。」；
// 下方是错题回顾（错题的完整卡片，只读，不可再答），可点「重做错题」
// 把错题当成一套新的练习重做一遍。
// 标题按场景显示：每日练习是“练习结果”，真题是“真题结果”。

import SwiftUI
import SwiftData

struct ResultsView: View {
    let set: DailySet
    @Binding var path: NavigationPath
    /// 返回按钮文案：每日练习默认“回到今日页”；真题页传入“回到真题”。
    var returnLabel: String = "回到今日页"
    /// 结果页标题：每日练习默认“练习结果”，真题页传入“真题结果”。
    var title: String = "练习结果"

    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    @State private var showRedo = false

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var correctCount: Int {
        return set.questions.filter { answersByID[$0.id]?.isCorrect == true }.count
    }

    private var correctIDs: Set<String> {
        Set(set.questions.filter { answersByID[$0.id]?.isCorrect == true }.map { $0.id })
    }

    private var estimatedScore: Int {
        ScoreEstimator.estimatedScore(questions: set.questions, correctIDs: correctIDs)
    }

    private var wrongQuestions: [Question] {
        return set.questions.filter { question in
            guard let answer = answersByID[question.id] else { return false }
            return !answer.isCorrect
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                scoreBlock
                Button(returnLabel) { path = NavigationPath() }
                    .buttonStyle(.borderedProminent)
                if !wrongQuestions.isEmpty {
                    mistakesBlock
                }
            }
            .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showRedo) {
            // 重做错题：把本套的错题拼成一套新的练习，重做时答对即清掉错题。
            PracticeView(
                set: DailySet(setDate: set.setDate, questions: wrongQuestions),
                path: $path, resultsTitle: title)
        }
    }

    private var scoreBlock: some View {
        VStack(spacing: 8) {
            Text("估分 \(estimatedScore)")
                .font(.largeTitle)
                .bold()
                .monospacedDigit()
            Text("答对 \(correctCount) / \(set.questions.count) 题 · 正确率 \(Int(Double(correctCount) / Double(max(set.questions.count, 1)) * 100))%")
                .font(.title3)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text("按 JLPT 换算思路估算：难题分值高、易题分值低，\n仅供参考，不是官方分数。")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            if correctCount == set.questions.count && !set.questions.isEmpty {
                Text("全对，漂亮。")
                    .font(.headline)
                    .foregroundStyle(.green)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var mistakesBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("错题回顾 (\(wrongQuestions.count))")
                    .font(.title3)
                    .bold()
                Spacer()
                Button("重做错题") { showRedo = true }
                    .buttonStyle(.bordered)
            }
            ForEach(Array(wrongQuestions.enumerated()), id: \.element.id) { offset, question in
                QuestionCardView(
                    question: question,
                    index: (set.questions.firstIndex(of: question) ?? offset) + 1,
                    total: set.questions.count,
                    answer: answersByID[question.id],
                    allMarks: allMarks,
                    interactive: false)
            }
        }
    }
}
