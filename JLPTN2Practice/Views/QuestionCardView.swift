// QuestionCardView.swift
// 一道题的完整卡片：标题、文章（灰框）、题干（可标记）、4 个选项、反馈与解析。
// 练习模式可作答、可标记；回顾模式只读（标记照常显示）。

import SwiftUI
import SwiftData

struct QuestionCardView: View {
    let question: Question
    let index: Int            // 本套内第几题（1-based）
    let total: Int
    let answer: AnswerRecord? // nil = 未作答
    /// 该题所属页一次查出的全部标记（由父视图传下来，避免每张卡片各查一次全表）。
    let allMarks: [MarkRecord]
    var interactive: Bool = true
    var onAnswer: ((Int) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var languageStore: LanguageStore

    /// 正在查词的词（点工具栏「Moji辞書」时由 MarkableTextView 回调进来），
    /// 弹出 Moji 查词卡片；为空时不弹。
    @State private var mojiLookupWord: String?
    @State private var isMojiCardPresented = false

    private var category: CategoryInfo { question.category }

    /// 关键句（显示解析时用）：解析开头的 "..." 引用句，
    /// 一般是长文章里支撑答案的那句原文；在文章/题干里标淡蓝底。
    /// 只在已作答（显示解析）时算，没作答时不标，避免提前泄露答案依据。
    /// 找不到 "..." 引用或引用太短时返回 nil，不标。
    private var keySentence: String? {
        guard answer != nil else { return nil }
        let explanation = question.explanation
        guard let start = explanation.firstIndex(of: "\""),
              let afterStart = explanation.index(start, offsetBy: 1, limitedBy: explanation.endIndex),
              let end = explanation[afterStart...].firstIndex(of: "\"")
        else { return nil }
        let quote = String(explanation[afterStart..<end])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard quote.count >= 4 else { return nil }
        return quote
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let instruction = question.instruction, !instruction.isEmpty {
                Text(instruction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let passage = question.passage, !passage.isEmpty {
                passageBox(passage)
            }
            if !question.displayStem.isEmpty {
                stemText
            }
            optionsList
            if let answer {
                feedback(answer: answer)
                // 真题解析为空时不显示解析区（JEES 不公布官方答案，
                // 真题 explanation 全部为空；每日题解析非空，不受影响）。
                if !question.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    explanation
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $isMojiCardPresented) {
            if let word = mojiLookupWord {
                MojiLookupCardView(word: word)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - 标题

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(languageStore.tf("question.number", index))
                .font(.headline)
            Text("\(languageStore.categoryName(for: category.letter))（\(category.japaneseName)）")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(index) / \(total)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    // MARK: - 文章（灰框，直接整段铺开，不做容器内滑动，外层 ScrollView 负责滚动）

    private func passageBox(_ passage: String) -> some View {
        MarkableTextView(
            text: passage,
            font: .questionPassage,
            marks: PracticeData.marks(from: allMarks, questionID: question.id, field: "passage"),
            keyHighlightText: keySentence,
            allowMarking: interactive,
            onMarksChanged: { marks in
                PracticeData.saveMarks(
                    context: modelContext, questionID: question.id,
                    field: "passage", marks: marks)
            },
            onMojiLookup: { word in
                mojiLookupWord = word
                isMojiCardPresented = true
            },
            onAskAI: { text in
                router.askAI(with: text)
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 题干（粗体，可标记）

    private var stemText: some View {
        MarkableTextView(
            text: question.displayStem,
            font: .questionStem,
            marks: PracticeData.marks(from: allMarks, questionID: question.id, field: "stem"),
            keyHighlightText: keySentence,
            allowMarking: interactive,
            onMarksChanged: { marks in
                PracticeData.saveMarks(
                    context: modelContext, questionID: question.id,
                    field: "stem", marks: marks)
            },
            onMojiLookup: { word in
                mojiLookupWord = word
                isMojiCardPresented = true
            },
            onAskAI: { text in
                router.askAI(with: text)
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 选项

    private var optionsList: some View {
        VStack(spacing: 10) {
            ForEach(Array(question.options.enumerated()), id: \.offset) { offset, option in
                optionRow(index: offset, text: option)
            }
        }
    }

    private func optionRow(index: Int, text: String) -> some View {
        let isAnswered = answer != nil
        let isCorrectOption = index == question.correctIndex
        let isSelected = answer?.selectedIndex == index

        var background: Color {
            guard isAnswered else { return Color(.tertiarySystemGroupedBackground) }
            if isCorrectOption { return Color.green.opacity(0.15) }
            if isSelected { return Color.red.opacity(0.12) }
            return Color(.tertiarySystemGroupedBackground)
        }
        var border: Color {
            guard isAnswered else { return Color(.separator) }
            if isCorrectOption { return .green }
            if isSelected { return .red }
            return Color(.separator)
        }

        return Button {
            guard !isAnswered else { return }
            onAnswer?(index)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text("\(index + 1)")
                    .font(.headline)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(numberBackground(isAnswered: isAnswered, isCorrectOption: isCorrectOption, isSelected: isSelected)))
                    .foregroundStyle(numberForeground(isAnswered: isAnswered, isCorrectOption: isCorrectOption, isSelected: isSelected))
                Text(text)
                    .font(.japaneseBody)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
                Spacer()
                if isAnswered && isCorrectOption {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else if isAnswered && isSelected {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }
            .padding(12)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isAnswered || !interactive)
        .accessibilityLabel(languageStore.tf("question.optionAccessibility", index + 1, text))
    }

    private func numberBackground(isAnswered: Bool, isCorrectOption: Bool, isSelected: Bool) -> Color {
        if isAnswered && isCorrectOption { return .green }
        if isAnswered && isSelected { return .red }
        return Color(.systemGray5)
    }

    private func numberForeground(isAnswered: Bool, isCorrectOption: Bool, isSelected: Bool) -> Color {
        if isAnswered && (isCorrectOption || isSelected) { return .white }
        return .primary
    }

    // MARK: - 反馈与解析

    private func feedback(answer: AnswerRecord) -> some View {
        let text = answer.isCorrect
            ? languageStore.t("○ 答对了")
            : languageStore.tf("question.wrongFeedback", question.correctIndex + 1)
        return Text(text)
            .font(.headline)
            .foregroundStyle(answer.isCorrect ? .green : .red)
            .accessibilityLabel(text)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(languageStore.t("解析"))
                .font(.headline)
            // 解析用可选中文本（回顾模式：只选词查 Moji，不显示高亮/划线），
            // 解析里引用的日文词也能选中查 Moji、问AI；之前是纯 Text，选不了词。
            MarkableTextView(
                text: question.explanation,
                font: UIFont.preferredFont(forTextStyle: .body),
                marks: [],
                textColor: .secondaryLabel,
                allowMarking: false,
                onMojiLookup: { word in
                    mojiLookupWord = word
                    isMojiCardPresented = true
                },
                onAskAI: { text in
                    router.askAI(with: text)
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
