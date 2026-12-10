// PracticeView.swift
// 练习页：一次一题。进入时恢复上次看到的位置（没有时跳到第一道未作答的题）；
// 离开自动保存进度。顶部有题号跳转（九宫格，标出已答对/答错/未答）与
// 「跳到下一道未答题」；底部导航：上一题 / 下一题，全部答完时无论在哪一题
// 都显示「看结果」（只在最后一题且没答完时「看结果」不可用）。

import SwiftUI
import SwiftData

struct PracticeView: View {
    let set: DailySet
    @Binding var path: NavigationPath
    /// 结果页标题：每日练习默认“练习结果”，真题页传入“真题结果”。
    /// 传的是中文原文，到 ResultsView 显示时再按当前语言翻译（两者都是字典 key）。
    var resultsTitle: String = "练习结果"

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var languageStore: LanguageStore
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    @State private var currentIndex: Int = 0
    @State private var showResults = false
    @State private var showQuestionGrid = false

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

    /// 上次看到的位置（按套存本机）：回到练习页时恢复，而不是总跳到第一道未答题。
    private static func lastIndexKey(for setDate: String) -> String {
        "practice.lastIndex.\(setDate)"
    }

    private var savedIndex: Int? {
        guard let saved = UserDefaults.standard.object(
            forKey: Self.lastIndexKey(for: set.setDate)) as? Int,
              saved >= 0, saved < set.questions.count else { return nil }
        return saved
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
        .onAppear {
            // 恢复上次看到的位置；没有记录时跳到第一道未作答的题。
            currentIndex = savedIndex ?? firstUnansweredIndex
        }
        .onChange(of: currentIndex) { _, newValue in
            UserDefaults.standard.set(
                newValue, forKey: Self.lastIndexKey(for: set.setDate))
        }
        .sheet(isPresented: $showQuestionGrid) {
            questionGridSheet
        }
        .navigationDestination(isPresented: $showResults) {
            ResultsView(set: set, path: $path, title: resultsTitle)
        }
    }

    private var setTitle: String {
        let date = AppConfig.setDateFormatter.date(from: set.setDate)
        if let date {
            return languageStore.displayDateString(from: date)
        }
        return set.setDate
    }

    // MARK: - 顶部进度

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(languageStore.tf("answered.count", answeredCount, set.questions.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(Double(answeredCount) / Double(max(set.questions.count, 1)) * 100))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button {
                    showQuestionGrid = true
                } label: {
                    Image(systemName: "square.grid.3x3")
                        .font(.subheadline)
                }
                .accessibilityLabel(languageStore.t("题号跳转"))
            }
            ProgressView(value: Double(answeredCount), total: Double(max(set.questions.count, 1)))
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - 题号跳转

    private var questionGridSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if !allAnswered {
                    Button {
                        if let next = set.questions.firstIndex(where: { answersByID[$0.id] == nil }) {
                            currentIndex = next
                            showQuestionGrid = false
                        }
                    } label: {
                        Label(languageStore.t("跳到下一道未答题"), systemImage: "arrow.right.circle")
                    }
                    .buttonStyle(.bordered)
                }
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5),
                    spacing: 10
                ) {
                    ForEach(Array(set.questions.enumerated()), id: \.element.id) { offset, question in
                        let status = questionStatus(question)
                        Button {
                            currentIndex = offset
                            showQuestionGrid = false
                        } label: {
                            Text("\(offset + 1)")
                                .font(.headline)
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(status.background)
                                .foregroundStyle(status.foreground)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(offset == currentIndex ? Color.accentColor : Color.clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(languageStore.tf("question.numberAccessibility", offset + 1, languageStore.t(status.label)))
                    }
                }
                HStack(spacing: 16) {
                    legendDot(.green)
                    Text(languageStore.t("答对"))
                    legendDot(.red)
                    Text(languageStore.t("答错"))
                    legendDot(Color(.systemGray5))
                    Text(languageStore.t("未答"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle(languageStore.t("题号跳转"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(languageStore.t("关闭")) { showQuestionGrid = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private enum QuestionStatus {
        case unanswered, correct, wrong

        var background: Color {
            switch self {
            case .unanswered: return Color(.systemGray5)
            case .correct: return Color.green.opacity(0.18)
            case .wrong: return Color.red.opacity(0.15)
            }
        }

        var foreground: Color {
            switch self {
            case .unanswered: return .primary
            case .correct: return .green
            case .wrong: return .red
            }
        }

        var label: String {
            switch self {
            case .unanswered: return "未答"
            case .correct: return "答对"
            case .wrong: return "答错"
            }
        }
    }

    private func questionStatus(_ question: Question) -> QuestionStatus {
        guard let answer = answersByID[question.id] else { return .unanswered }
        return answer.isCorrect ? .correct : .wrong
    }

    private func legendDot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }

    // MARK: - 底部导航（Liquid Glass）

    private var bottomNav: some View {
        HStack(spacing: 12) {
            Button {
                if currentIndex > 0 { currentIndex -= 1 }
            } label: {
                Label(languageStore.t("上一题"), systemImage: "chevron.left")
            }
            .disabled(currentIndex == 0)

            Spacer()

            // 全部答完时，无论在哪一题都显示「看结果」。
            if allAnswered {
                Button(languageStore.t("看结果")) { showResults = true }
                    .buttonStyle(.borderedProminent)
            }
            if currentIndex == set.questions.count - 1 {
                if !allAnswered {
                    Button(languageStore.t("看结果")) { showResults = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(true)
                }
            } else {
                Button {
                    if currentIndex < set.questions.count - 1 { currentIndex += 1 }
                } label: {
                    Label(languageStore.t("下一题"), systemImage: "chevron.right")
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
