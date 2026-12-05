// Persistence.swift
// SwiftData 持久化：答题记录与高亮/划线标记。全部只存本机，不上云。
// 答题按 questionID 去重（同一题以后轮换回来再答会覆盖旧记录）；
// 标记按字符偏移（UTF-16）保存：questionID + 字段（stem / passage）+ 起止 + 种类。

import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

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
    /// 标记时选中的原文片段（可选）。渲染前用它校验偏移：
    /// 题文改动后偏移若对不上，就按这段文字重新定位，找不到则隐藏该标记。
    /// 旧记录为 nil 时保持现有行为（只按偏移渲染）。
    var selectedText: String?

    init(questionID: String, field: String, start: Int, end: Int, kind: String,
         selectedText: String? = nil) {
        self.questionID = questionID
        self.field = field
        self.start = start
        self.end = end
        self.kind = kind
        self.selectedText = selectedText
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
    /// 标记时选中的原文片段（可选），用于题文改动后的重新定位。
    var selectedText: String?

    var recordKind: String { kind.rawValue }

    init(start: Int, end: Int, kind: Kind, selectedText: String? = nil) {
        self.start = start
        self.end = end
        self.kind = kind
        self.selectedText = selectedText
    }

    init(record: MarkRecord) {
        self.start = record.start
        self.end = record.end
        self.kind = Kind(rawValue: record.kind) ?? .highlight
        self.selectedText = record.selectedText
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
        do {
            try context.save()
        } catch {
            print("[Persistence] 保存答案失败：\(error)")
        }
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
                start: mark.start, end: mark.end, kind: mark.recordKind,
                selectedText: mark.selectedText))
        }
        do {
            try context.save()
        } catch {
            print("[Persistence] 保存标记失败：\(error)")
        }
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

// MARK: - 备份导出 / 导入（JSON 文件，手动备份用）
// 免费 Apple ID + SideStore 重签：卸载重装、换手机都会丢全部本机记录，
// 所以提供手动导出 / 导入。导入时只补缺失的记录，绝不覆盖本机已有数据。

struct BackupFile: Codable {
    var schemaVersion = 1
    var exportedAt = Date()
    var answers: [Answer]
    var marks: [Mark]
    struct Answer: Codable {
        var questionID: String; var selectedIndex: Int; var isCorrect: Bool
        var answeredDate: Date; var setDate: String
    }
    struct Mark: Codable {
        var questionID: String; var field: String; var start: Int; var end: Int; var kind: String
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var file: BackupFile
    init(file: BackupFile) { self.file = file }
    init(configuration: ReadConfiguration) throws {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        file = try d.decode(BackupFile.self, from: configuration.file.regularFileContents ?? Data())
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try e.encode(file))
    }
}

enum BackupIO {
    /// 从当前记录生成备份文件内容。
    static func exportFile(answers: [AnswerRecord], marks: [MarkRecord]) -> BackupFile {
        BackupFile(
            answers: answers.map {
                BackupFile.Answer(
                    questionID: $0.questionID,
                    selectedIndex: $0.selectedIndex,
                    isCorrect: $0.isCorrect,
                    answeredDate: $0.answeredDate,
                    setDate: $0.setDate)
            },
            marks: marks.map {
                BackupFile.Mark(
                    questionID: $0.questionID,
                    field: $0.field,
                    start: $0.start,
                    end: $0.end,
                    kind: $0.kind)
            })
    }

    /// 合并导入的备份，只补缺失的记录，不覆盖本机已有数据：
    /// 答案按 questionID，已存在则保留；标记按 (questionID, field) 为单位，
    /// 本机该字段已有任何标记时整组跳过。保存失败会抛出，由调用方弹提示。
    static func merge(_ file: BackupFile, into context: ModelContext) throws {
        var seenAnswerIDs = Set(
            (try context.fetch(FetchDescriptor<AnswerRecord>())).map(\.questionID))
        for answer in file.answers {
            guard seenAnswerIDs.insert(answer.questionID).inserted else { continue }
            context.insert(AnswerRecord(
                questionID: answer.questionID,
                selectedIndex: answer.selectedIndex,
                isCorrect: answer.isCorrect,
                answeredDate: answer.answeredDate,
                setDate: answer.setDate))
        }

        let existingMarkFields = Set(
            (try context.fetch(FetchDescriptor<MarkRecord>()))
                .map { "\($0.questionID)|\($0.field)" })
        let marksByField = Dictionary(grouping: file.marks) { "\($0.questionID)|\($0.field)" }
        for (key, group) in marksByField {
            guard !existingMarkFields.contains(key) else { continue }
            for mark in group {
                guard TextMark.Kind(rawValue: mark.kind) != nil else { continue }
                context.insert(MarkRecord(
                    questionID: mark.questionID, field: mark.field,
                    start: mark.start, end: mark.end, kind: mark.kind))
            }
        }
        try context.save()
    }
}
