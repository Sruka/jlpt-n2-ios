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
    /// 传的是中文原文，显示时再按当前语言翻译（两者都是字典 key）。
    var returnLabel: String = "回到今日页"
    /// 结果页标题：每日练习默认“练习结果”，真题页传入“真题结果”。
    /// 同上，显示时翻译。
    var title: String = "练习结果"

    @EnvironmentObject private var languageStore: LanguageStore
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
                Button(languageStore.t(returnLabel)) { path = NavigationPath() }
                    .buttonStyle(.borderedProminent)
                if !wrongQuestions.isEmpty {
                    mistakesBlock
                }
            }
            .padding()
        }
        .navigationTitle(languageStore.t(title))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showRedo) {
            // 重做错题：把本套的错题拼成一套新的练习，重做时答对即清掉错题。
            // 用重做模式：这些题都有旧记录，普通模式下选项会被锁定、点不了。
            PracticeView(
                set: DailySet(setDate: set.setDate, questions: wrongQuestions),
                path: $path, resultsTitle: title, redoMode: true)
        }
    }

    private var scoreBlock: some View {
        VStack(spacing: 8) {
            Text(languageStore.tf("results.score", estimatedScore))
                .font(.largeTitle)
                .bold()
                .monospacedDigit()
            Text(languageStore.tf("results.correctCount", correctCount, set.questions.count, Int(Double(correctCount) / Double(max(set.questions.count, 1)) * 100)))
                .font(.title3)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(languageStore.t("按 JLPT 换算思路估算：难题分值高、易题分值低，\n仅供参考，不是官方分数。"))
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            if correctCount == set.questions.count && !set.questions.isEmpty {
                Text(languageStore.t("全对，漂亮。"))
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
                Text(languageStore.tf("results.reviewTitle", wrongQuestions.count))
                    .font(.title3)
                    .bold()
                Spacer()
                Button(languageStore.t("重做错题")) { showRedo = true }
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
