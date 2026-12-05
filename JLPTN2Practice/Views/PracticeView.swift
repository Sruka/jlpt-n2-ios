// PracticeView.swift
// 练习页：一次一题。进入时跳到第一道未作答的题；离开自动保存进度。
// 底部导航：上一题 / 下一题，最后一题为「看结果」（10 题全答完才可用）。

import SwiftUI
import SwiftData

struct PracticeView: View {
    let set: DailySet
    @Binding var path: NavigationPath

    @Environment(\.modelContext) private var modelContext
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    @State private var currentIndex: Int = 0
    @State private var showResults = false

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var answeredCount: Int {
        return set.questions.filter { answersByID[$0.id] != nil }.count
    }

    private var allAnswered: Bool { answeredCount == set.questions.count }

    private var firstUnansweredIndex: Int {
        return set.questions.firstIndex { answersByID[$0.id] == nil } ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            progressHeader
            ScrollView {
                if !set.questions.isEmpty {
                    let question = set.questions[currentIndex]
                    QuestionCardView(
                        question: question,
                        index: currentIndex + 1,
                        total: set.questions.count,
                        answer: answersByID[question.id],
                        allMarks: allMarks,
                        interactive: true,
                        onAnswer: { selected in
                            PracticeData.saveAnswer(
                                context: modelContext, question: question,
                                selectedIndex: selected)
                        }
                    )
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 96)
                    .id(question.id)
                }
            }
        }
        .navigationTitle(setTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomNav }
        .onAppear { currentIndex = firstUnansweredIndex }
        .navigationDestination(isPresented: $showResults) {
            ResultsView(set: set, path: $path)
        }
    }

    private var setTitle: String {
        let date = AppConfig.setDateFormatter.date(from: set.setDate)
        if let date {
            return AppConfig.displayDateFormatter.string(from: date)
        }
        return set.setDate
    }

    // MARK: - 顶部进度

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("已答 \(answeredCount) / \(set.questions.count) 题")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(Double(answeredCount) / Double(max(set.questions.count, 1)) * 100))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: Double(answeredCount), total: Double(max(set.questions.count, 1)))
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - 底部导航（Liquid Glass）

    private var bottomNav: some View {
        HStack(spacing: 12) {
            Button {
                if currentIndex > 0 { currentIndex -= 1 }
            } label: {
                Label("上一题", systemImage: "chevron.left")
            }
            .disabled(currentIndex == 0)

            Spacer()

            if currentIndex == set.questions.count - 1 {
                Button("看结果") { showResults = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(!allAnswered)
            } else {
                Button {
                    if currentIndex < set.questions.count - 1 { currentIndex += 1 }
                } label: {
                    Label("下一题", systemImage: "chevron.right")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
