// QuestionCardView.swift
// 一道题的完整卡片：标题、文章（灰框）、题干（可标记）、4 个选项、反馈与解析。
// 练习模式可作答、可标记；回顾模式只读（标记照常显示）。
// 选词工具栏「问AI」打开底部弹层（AskAIView），不跳 Tab，关掉回到原题。
// 长阅读分栏布局（PracticeView）时，文章区和答题区拆开用：
// 文章区在主滚动区，题干 + 选项 + 反馈 + 解析放在可拉起的底部面板里。

import SwiftUI
import SwiftData

/// 卡片弹出的弹层：Moji 查词卡片 / 问 AI。
/// QuestionCardView 和长阅读分栏布局共用这一个弹层类型，
/// 同一视图只挂一个 .sheet，避免两个 sheet 互相顶掉。
enum QuestionSheet: Identifiable {
    case moji(word: String)
    case askAI

    var id: String {
        switch self {
        case .moji(let word): return "moji-\(word)"
        case .askAI: return "askAI"
        }
    }
}

extension View {
    /// 挂一个题目弹层（Moji 查词 / 问 AI），中号 + 大号两档，可拖拽。
    func questionSheet(_ sheet: Binding<QuestionSheet?>) -> some View {
        self.sheet(item: sheet) { item in
            switch item {
            case .moji(let word):
                MojiLookupCardView(word: word)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .askAI:
                AskAIView(onClose: { sheet.wrappedValue = nil })
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

/// 关键句（显示解析时用）：解析开头的 "..." 引用句，
/// 一般是长文章里支撑答案的那句原文；在文章/题干里标淡蓝底。
/// 只在已作答（显示解析）时算，没作答时不标，避免提前泄露答案依据。
/// 找不到 "..." 引用或引用太短时返回 nil，不标。
func keySentence(for question: Question, answer: AnswerRecord?) -> String? {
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

struct QuestionCardView: View {
    let question: Question
    let index: Int            // 本套内第几题（1-based）
    let total: Int
    let answer: AnswerRecord? // nil = 未作答
    /// 该题所属页一次查出的全部标记（由父视图传下来，避免每张卡片各查一次全表）。
    let allMarks: [MarkRecord]
    var interactive: Bool = true
    /// 是否显示文章区（长阅读分栏布局时文章区单独放主滚动区，这里只留答题区）。
    var showPassage: Bool = true
    var onAnswer: ((Int) -> Void)?

    @EnvironmentObject private var router: AppRouter

    /// 当前弹出的弹层（Moji 查词 / 问 AI），同一视图只挂一个 sheet。
    @State private var activeSheet: QuestionSheet?

    private var keyHighlight: String? {
        keySentence(for: question, answer: answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            QuestionHeaderContent(question: question, index: index, total: total)
            if showPassage {
                QuestionPassageContent(
                    question: question,
                    allMarks: allMarks,
                    interactive: interactive,
                    keyHighlightText: keyHighlight,
                    onMojiLookup: { word in activeSheet = .moji(word: word) },
                    onAskAI: { text in
                        router.askAIPrefill = text
                        activeSheet = .askAI
                    }
                )
            }
            QuestionAnswerContent(
                question: question,
                index: index,
                total: total,
                answer: answer,
                allMarks: allMarks,
                interactive: interactive,
                keyHighlightText: keyHighlight,
                onAnswer: onAnswer,
                onMojiLookup: { word in activeSheet = .moji(word: word) },
                onAskAI: { text in
                    router.askAIPrefill = text
                    activeSheet = .askAI
                }
            )
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .questionSheet($activeSheet)
    }
}

// MARK: - 标题

/// 卡片标题：题号 + 类别（中文名 / 日文名）+ 第 x / 共 y 题。
struct QuestionHeaderContent: View {
    let question: Question
    let index: Int
    let total: Int

    @EnvironmentObject private var languageStore: LanguageStore

    private var category: CategoryInfo { question.category }

    var body: some View {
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
}

// MARK: - 文章区（导入语 + 文章框）

/// 文章区：导入语 + 文章（灰框，可标记）。长阅读分栏布局时单独放在主滚动区。
struct QuestionPassageContent: View {
    let question: Question
    let allMarks: [MarkRecord]
    let interactive: Bool
    let keyHighlightText: String?
    var onMojiLookup: ((String) -> Void)?
    var onAskAI: ((String) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var readingSettings: ReadingSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let instruction = question.instruction, !instruction.isEmpty {
                Text(instruction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let passage = question.passage, !passage.isEmpty {
                MarkableTextView(
                    text: passage,
                    font: readingSettings.scaledFont(.questionPassage),
                    marks: PracticeData.marks(from: allMarks, questionID: question.id, field: "passage"),
                    keyHighlightText: keyHighlightText,
                    allowMarking: interactive,
                    lineSpacing: readingSettings.lineSpacingValue,
                    onMarksChanged: { marks in
                        PracticeData.saveMarks(
                            context: modelContext, questionID: question.id,
                            field: "passage", marks: marks)
                    },
                    onMojiLookup: onMojiLookup,
                    onAskAI: onAskAI
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

// MARK: - 答题区（题干 + 选项 + 反馈 + 解析）

/// 答题区：题干（可标记）、4 个选项、反馈与解析。
/// 长阅读分栏布局时放在可拉起的底部面板里。
struct QuestionAnswerContent: View {
    let question: Question
    let index: Int
    let total: Int
    let answer: AnswerRecord?
    let allMarks: [MarkRecord]
    let interactive: Bool
    let keyHighlightText: String?
    var onAnswer: ((Int) -> Void)?
    var onMojiLookup: ((String) -> Void)?
    var onAskAI: ((String) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var languageStore: LanguageStore
    @EnvironmentObject private var readingSettings: ReadingSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !question.displayStem.isEmpty {
                MarkableTextView(
                    text: question.displayStem,
                    font: readingSettings.scaledFont(.questionStem),
                    marks: PracticeData.marks(from: allMarks, questionID: question.id, field: "stem"),
                    keyHighlightText: keyHighlightText,
                    allowMarking: interactive,
                    lineSpacing: readingSettings.lineSpacingValue,
                    onMarksChanged: { marks in
                        PracticeData.saveMarks(
                            context: modelContext, questionID: question.id,
                            field: "stem", marks: marks)
                    },
                    onMojiLookup: onMojiLookup,
                    onAskAI: onAskAI
                )
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    .font(.japaneseBody(scaledBy: readingSettings.fontScale))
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
                font: readingSettings.scaledFont(UIFont.preferredFont(forTextStyle: .body)),
                marks: [],
                textColor: .secondaryLabel,
                allowMarking: false,
                lineSpacing: readingSettings.lineSpacingValue,
                onMojiLookup: onMojiLookup,
                onAskAI: onAskAI
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
