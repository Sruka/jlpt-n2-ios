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

    private var category: CategoryInfo { question.category }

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
            usageNote
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 标题

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("第 \(index) 题")
                .font(.headline)
            Text("\(category.chineseName)（\(category.japaneseName)）")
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
            interactive: interactive,
            onMarksChanged: { marks in
                PracticeData.saveMarks(
                    context: modelContext, questionID: question.id,
                    field: "passage", marks: marks)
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
            interactive: interactive,
            onMarksChanged: { marks in
                PracticeData.saveMarks(
                    context: modelContext, questionID: question.id,
                    field: "stem", marks: marks)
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
        .accessibilityLabel("选项 \(index + 1)：\(text)")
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
        HStack(spacing: 6) {
            Image(systemName: answer.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
            Text(answer.isCorrect
                 ? "○ 答对了"
                 : "× 答错了，正确答案是第 \(question.correctIndex + 1) 项")
        }
        .font(.headline)
        .foregroundStyle(answer.isCorrect ? .green : .red)
        .accessibilityLabel(answer.isCorrect ? "答对了" : "答错了，正确答案是第 \(question.correctIndex + 1) 项")
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("解析")
                .font(.headline)
            Text(question.explanation)
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    private var usageNote: some View {
        Text(interactive
             ? "双击选中文字可以加黄色高亮或红色划线，也可以在 Moji辞書中打开选中的词；点一下已标记的文字可以改样式或取消。"
             : "黄色高亮与红色划线为你的标记。")
            .font(.footnote)
            .foregroundStyle(.tertiary)
    }
}
