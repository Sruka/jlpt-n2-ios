// Persistence.swift
// SwiftData 持久化：答题记录与高亮/划线标记。全部只存本机，不上云。
// 答题按 questionID 去重（同一题以后轮换回来再答会覆盖旧记录）；
// 标记按字符偏移（UTF-16）保存：questionID + 字段（stem / passage）+ 起止 + 种类。

import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// SwiftData 模型版本（v1）：AnswerRecord + MarkRecord。
/// 以后改模型（增删改属性）时加 V2 + MigrationStage，不要直接改这里；
/// 容器创建失败时 App 降级为内存库并弹提示（见 JLPTN2PracticeApp）。
enum AppSchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [AnswerRecord.self, MarkRecord.self]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AppSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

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
        compute(answers: answers, questionByID: bank.questionByID)
    }

    /// 按 id 查题的版本：调用方可以先把每日题库 + 真题合并成一个
    /// questionByID 再算，错题页、统计、错题角标都走这里。
    static func compute(answers: [AnswerRecord], questionByID: [String: Question]) -> PracticeStats {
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

        let byID = questionByID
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

    /// 答错的题目（按传入顺序返回，调用方先按 answeredDate 排好序）：
    /// 每日题库 + 真题都算，题库里找不到的跳过。
    /// excluding：已移出（归档）的题号，这些题不算错题（在以往错题里看）。
    /// 错题页和错题 Tab 角标共用这里。
    static func wrongAnswers(
        answers: [AnswerRecord], questionByID: [String: Question],
        excluding archivedIDs: Set<String> = []
    ) -> [(question: Question, answer: AnswerRecord)] {
        answers.compactMap { answer in
            guard !answer.isCorrect,
                  !archivedIDs.contains(answer.questionID),
                  let question = questionByID[answer.questionID] else { return nil }
            return (question, answer)
        }
    }
}

// MARK: - 备份导出 / 导入（JSON 文件，手动备份用）
// 免费 Apple ID + SideStore 重签：卸载重装、换手机都会丢全部本机记录，
// 所以提供手动导出 / 导入。导入时只补缺失的记录，绝不覆盖本机已有数据。

struct BackupFile: Codable {
    var schemaVersion = 2
    var exportedAt = Date()
    var answers: [Answer]
    var marks: [Mark]
    struct Answer: Codable {
        var questionID: String; var selectedIndex: Int; var isCorrect: Bool
        var answeredDate: Date; var setDate: String
    }
    struct Mark: Codable {
        var questionID: String; var field: String; var start: Int; var end: Int; var kind: String
        /// 标记时选中的原文片段（v2 新增）：导入后用于题文改动时的重新定位。
        /// 旧版备份（v1）没有这个字段，解码时为 nil，不影响导入。
        var selectedText: String?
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
                    kind: $0.kind,
                    selectedText: $0.selectedText)
            })
    }

    /// 合并导入的备份，只补缺失的记录，不覆盖本机已有数据：
    /// 答案按 questionID，已存在则保留；标记按单条合并——
    /// 只有与本机完全相同的标记（同一题、同一字段、同一范围、同一
    /// 种类）才跳过，其余都补进来（以前是本机该字段已有任何标记时
    /// 整组跳过，粒度太粗）。保存失败会抛出，由调用方弹提示。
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

        var seenMarks = Set(
            (try context.fetch(FetchDescriptor<MarkRecord>()))
                .map { "\($0.questionID)|\($0.field)|\($0.start)|\($0.end)|\($0.kind)" })
        for mark in file.marks {
            guard TextMark.Kind(rawValue: mark.kind) != nil else { continue }
            let key = "\(mark.questionID)|\(mark.field)|\(mark.start)|\(mark.end)|\(mark.kind)"
            guard seenMarks.insert(key).inserted else { continue }
            context.insert(MarkRecord(
                questionID: mark.questionID, field: mark.field,
                start: mark.start, end: mark.end, kind: mark.kind,
                selectedText: mark.selectedText))
        }
        try context.save()
    }
}
