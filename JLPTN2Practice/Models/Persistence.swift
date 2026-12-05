// Persistence.swift
// SwiftData 持久化：答题记录与高亮/划线标记。全部只存本机，不上云。
// 答题按 questionID 去重（同一题以后轮换回来再答会覆盖旧记录）；
// 标记按字符偏移（UTF-16）保存：questionID + 字段（stem / passage）+ 起止 + 种类。

import Foundation
import SwiftData

@Model
final class AnswerRecord {
    @Attribute(.unique) var questionID: String
    var selectedIndex: Int
    var isCorrect: Bool
    var answeredDate: Date
    var setDate: String

    init(questionID: String, selectedIndex: Int, isCorrect: Bool, answeredDate: Date, setDate: String) {
        self.questionID = questionID
        self.selectedIndex = selectedIndex
        self.isCorrect = isCorrect
        self.answeredDate = answeredDate
        self.setDate = setDate
    }
}

@Model
final class MarkRecord {
    var questionID: String
    var field: String        // "stem" 或 "passage"
    var start: Int           // UTF-16 偏移
    var end: Int             // UTF-16 偏移（不含）
    var kind: String         // "highlight" 或 "underline"

    init(questionID: String, field: String, start: Int, end: Int, kind: String) {
        self.questionID = questionID
        self.field = field
        self.start = start
        self.end = end
        self.kind = kind
    }
}

/// 标记的值类型（UI 层用，与 MarkRecord 一一对应）。
struct TextMark: Equatable, Hashable {
    enum Kind: String {
        case highlight
        case underline
    }

    var start: Int
    var end: Int
    var kind: Kind

    var recordKind: String { kind.rawValue }

    init(start: Int, end: Int, kind: Kind) {
        self.start = start
        self.end = end
        self.kind = kind
    }

    init(record: MarkRecord) {
        self.start = record.start
        self.end = record.end
        self.kind = Kind(rawValue: record.kind) ?? .highlight
    }
}

// MARK: - 答题 / 标记的读写（由各 View 通过 ModelContext 调用）

enum PracticeData {
    /// 保存一题的答案（首次作答即锁定；同一题以后再答会覆盖旧记录）。
    static func saveAnswer(
        context: ModelContext, question: Question, selectedIndex: Int
    ) {
        let qid = question.id
        let descriptor = FetchDescriptor<AnswerRecord>(
            predicate: #Predicate { $0.questionID == qid })
        if let existing = try? context.fetch(descriptor).first {
            existing.selectedIndex = selectedIndex
            existing.isCorrect = (selectedIndex == question.correctIndex)
            existing.answeredDate = Date()
            existing.setDate = question.setDate
        } else {
            context.insert(AnswerRecord(
                questionID: qid,
                selectedIndex: selectedIndex,
                isCorrect: selectedIndex == question.correctIndex,
                answeredDate: Date(),
                setDate: question.setDate))
        }
        try? context.save()
    }

    /// 整段文字的标记整体替换（UITextView 回调给出的已合并好的完整列表）。
    static func saveMarks(
        context: ModelContext, questionID: String, field: String, marks: [TextMark]
    ) {
        let qid = questionID
        let f = field
        let descriptor = FetchDescriptor<MarkRecord>(
            predicate: #Predicate { $0.questionID == qid && $0.field == f })
        if let old = try? context.fetch(descriptor) {
            for record in old { context.delete(record) }
        }
        for mark in marks {
            context.insert(MarkRecord(
                questionID: questionID, field: field,
                start: mark.start, end: mark.end, kind: mark.recordKind))
        }
        try? context.save()
    }

    /// 某题某字段的标记（从已取出的全部 MarkRecord 里过滤）。
    static func marks(
        from all: [MarkRecord], questionID: String, field: String
    ) -> [TextMark] {
        all.filter { $0.questionID == questionID && $0.field == field }
            .map(TextMark.init(record:))
            .sorted { $0.start < $1.start }
    }
}

// MARK: - 统计（由已存答案实时算出）

struct PracticeStats {
    let totalAnswered: Int
    let totalCorrect: Int
    let answeredDays: Int       // 累计练习天数
    let streakDays: Int         // 连续练习天数（终点为今天或昨天）
    let perCategory: [String: CategoryStat]

    struct CategoryStat {
        let answered: Int
        let correct: Int
    }

    var accuracy: Double {
        totalAnswered == 0 ? 0 : Double(totalCorrect) / Double(totalAnswered)
    }

    static func compute(answers: [AnswerRecord], bank: QuestionBank) -> PracticeStats {
        let calendar = Calendar.current
        let dayStrings = Set(answers.map {
            AppConfig.setDateFormatter.string(from: calendar.startOfDay(for: $0.answeredDate))
        })
        // 连续天数：从今天（或昨天，若今天还没练）往回数。
        var streak = 0
        var cursor = calendar.startOfDay(for: Date())
        if !dayStrings.contains(AppConfig.setDateFormatter.string(from: cursor)) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        while dayStrings.contains(AppConfig.setDateFormatter.string(from: cursor)) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }

        let byID = bank.questionByID
        var perCategory: [String: CategoryStat] = [:]
        for answer in answers {
            guard let question = byID[answer.questionID] else { continue }
            let current = perCategory[question.group]
                ?? CategoryStat(answered: 0, correct: 0)
            perCategory[question.group] = CategoryStat(
                answered: current.answered + 1,
                correct: current.correct + (answer.isCorrect ? 1 : 0))
        }

        return PracticeStats(
            totalAnswered: answers.count,
            totalCorrect: answers.filter(\.isCorrect).count,
            answeredDays: dayStrings.count,
            streakDays: streak,
            perCategory: perCategory)
    }
}
