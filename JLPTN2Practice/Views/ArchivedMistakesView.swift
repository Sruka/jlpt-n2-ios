// ArchivedMistakesView.swift
// 以往错题（「我的」>「以往错题」）：
// 在错题详情里点「移出错题」的题会到这里，不再显示在错题页。
// 点开看完整卡片，可点「移回错题」把它放回错题页，也可「重新作答」。
// 重做后会自动取消移出（见 MistakeDetailView）。

import SwiftUI
import SwiftData

struct ArchivedMistakesView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @Query(sort: \AnswerRecord.answeredDate, order: .reverse) private var allAnswers: [AnswerRecord]

    /// 每日题库 + 真题合并后的题库（id 不冲突，共用一个 questionByID）。
    private var mergedBank: QuestionBank {
        QuestionBank.merged([bankStore.bank, papersStore.bank])
    }

    /// 已移出的错题：答错过、且在归档集合里、题库里找得到；最新在前。
    private var archivedQuestions: [(question: Question, answer: AnswerRecord)] {
        allAnswers.compactMap { answer in
            guard !answer.isCorrect,
                  archive.isArchived(answer.questionID),
                  let question = mergedBank.questionByID[answer.questionID] else { return nil }
            return (question, answer)
        }
    }

    /// 该题在原套里的真实位置（第几题 / 共几题），用于详情页标题。
    private func position(of question: Question) -> (index: Int, total: Int) {
        guard let set = mergedBank.sets.first(where: { $0.setDate == question.setDate }),
              let idx = set.questions.firstIndex(of: question) else { return (1, 1) }
        return (idx + 1, set.questions.count)
    }

    var body: some View {
        Group {
            if archivedQuestions.isEmpty {
                ContentUnavailableView(
                    languageStore.t("暂无以往错题"),
                    systemImage: "archivebox",
                    description: Text(languageStore.t("在错题详情里点「移出错题」，那道题会移到这里来。")))
            } else {
                List(archivedQuestions, id: \.question.id) { item in
                    NavigationLink {
                        let pos = position(of: item.question)
                        MistakeDetailView(
                            question: item.question,
                            index: pos.index, total: pos.total)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(item.question.group) \(languageStore.categoryName(for: item.question.group))")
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
        .navigationTitle(languageStore.t("以往错题"))
    }

    private func answeredDateText(_ date: Date) -> String {
        languageStore.monthDayString(from: date)
    }
}
