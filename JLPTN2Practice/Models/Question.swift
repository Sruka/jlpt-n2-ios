// Question.swift
// 题库数据模型：与 Questions/ 下的周文件结构一一对应。
// 每周文件顶层 {"meta": {...}, "questions": [...]}；每题字段见 Question。
// manifest（Questions/manifest.json）列出各周文件的相对路径，
// App 拉取后把各周的 questions 合并成一个 QuestionBank。

import Foundation

/// 题库清单：各周文件的相对路径（相对 Questions/），按时间顺序。
struct BankManifest: Decodable {
    let version: Int?
    let files: [String]
}

/// 一套题（同一 setDate 的 10 道题）。
struct DailySet: Identifiable, Hashable {
    var id: String { setDate }
    let setDate: String
    let questions: [Question]

    /// 这套题覆盖的两个类别，例如 ["A", "B"]。
    var groups: [String] {
        var seen: [String] = []
        for q in questions where !seen.contains(q.group) { seen.append(q.group) }
        return seen
    }
}

struct QuestionBank: Codable {
    struct Meta: Codable {
        let title: String?
        let sets: Int?
        let totalQuestions: Int?
    }

    let meta: Meta?
    let questions: [Question]
    /// 按 setDate 分组，日期升序；解码时算一次，不再每次访问重算。
    let sets: [DailySet]
    /// 按 id 查题；重复 id 时保留第一个，不会崩溃（重复 id 本身由 BankValidator 拦住）。
    let questionByID: [String: Question]

    init(meta: Meta?, questions: [Question]) {
        self.meta = meta
        self.questions = questions
        let grouped = Dictionary(grouping: questions, by: \.setDate)
        self.sets = grouped.keys.sorted().map { date in
            DailySet(setDate: date, questions: (grouped[date] ?? []).sorted { $0.id < $1.id })
        }
        self.questionByID = Dictionary(questions.map { ($0.id, $0) },
                                       uniquingKeysWith: { first, _ in first })
    }

    /// 合并各周文件时合成的 meta：标题固定，套数与总题数按实际算出。
    static func mergedMeta(questions: [Question]) -> Meta {
        Meta(title: "JLPT N2 每日练习题库",
             sets: Set(questions.map(\.setDate)).count,
             totalQuestions: questions.count)
    }

    /// 合并多个题库（每日题库 + 真题）：题目直接拼接。
    /// id 不会冲突（每日题 id 是日期 + 组别，真题是 PP- 开头），
    /// 合并后的 questionByID 供错题页、统计、错题角标共用。
    static func merged(_ banks: [QuestionBank]) -> QuestionBank {
        let questions = banks.flatMap(\.questions)
        return QuestionBank(meta: banks.compactMap(\.meta).first, questions: questions)
    }

    private enum CodingKeys: String, CodingKey { case meta, questions }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(meta: try container.decodeIfPresent(Meta.self, forKey: .meta),
                  questions: try container.decode([Question].self, forKey: .questions))
    }

    /// 编码时只写 meta 与 questions（sets / questionByID 是解码时算出的派生值）。
    /// 缓存用：合并后的题库以此形式存为 questions-remote.json。
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(meta, forKey: .meta)
        try container.encode(questions, forKey: .questions)
    }

    static let empty = QuestionBank(meta: nil, questions: [])
}

struct Question: Codable, Identifiable, Hashable {
    let id: String
    let group: String            // "A"..."F"
    let groupName: String
    let setDate: String          // "yyyy-MM-dd"
    let stem: String
    let options: [String]        // 恰好 4 项
    let correctIndex: Int        // 0-based
    let answerText: String
    let explanation: String      // 中文解析
    let difficulty: Double?      // 难度系数（1.0–2.0，见 scripts/assign_difficulty.py）；
                                 // 缺失时按分组权重兜底（兼容旧缓存题库）
    let passage: String?         // E / F 有：文章或通知正文
    let question: String?        // E / F 有：问题句
    let instruction: String?     // E 有：导入语
    let format: String?          // E 有："short-quote" / "full-article"
    let sourceFile: String?

    /// 类别信息（中文名 / 日文名），见 CategoryInfo。
    var category: CategoryInfo { CategoryInfo.forGroup(group) }

    /// 展示用的题干：去掉题干里与 passage / instruction 重复的部分，
    /// 只留真正的问题句，避免同一段文字出现两次。
    /// - F：题干以通知（passage）开头，去掉通知，只留条件句。
    /// - E 短引用：题干 = 导入语 + 「引用」+ 问题句，去掉导入语与引用，只留问题句。
    /// - E 整篇：题干 = 导入语 + 全文（passage），导入语本身就是问题句，
    ///   去掉后为空——此时卡片只显示导入语与文章框，不再重复显示题干。
    /// 注意：stem 字段上的高亮/划线偏移以这份展示文本为准。
    var displayStem: String {
        var text = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        if let instruction, !instruction.isEmpty, text.hasPrefix(instruction) {
            text = String(text.dropFirst(instruction.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let passage, !passage.isEmpty else { return text }
        if text == passage { return "" }
        if text.hasPrefix(passage) {
            return String(text.dropFirst(passage.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let quoted = "「\(passage)」"
        if let range = text.range(of: quoted) {
            return String(text[range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// 列表行用的标题：题干为空（E 整篇阅读，displayStem 为空）时用导入语，
    /// 再没有就用文章开头，方便在错题列表里认出是哪道题。
    var listTitle: String {
        if !displayStem.isEmpty { return displayStem }
        if let instruction, !instruction.isEmpty { return instruction }
        if let passage, !passage.isEmpty {
            return String(passage.prefix(30))
        }
        return ""
    }
}

/// 类别 A–F 的中文名 / 日文名（与网页版练习空间一致）。
struct CategoryInfo: Hashable {
    let letter: String
    let chineseName: String
    let japaneseName: String

    static let all: [CategoryInfo] = [
        CategoryInfo(letter: "A", chineseName: "文法·句子排序", japaneseName: "文法・並べ替え"),
        CategoryInfo(letter: "B", chineseName: "词汇·用法与近义", japaneseName: "語彙"),
        CategoryInfo(letter: "C", chineseName: "文法·敬语授受接续", japaneseName: "文法・敬語"),
        CategoryInfo(letter: "D", chineseName: "短篇阅读", japaneseName: "読解・短文"),
        CategoryInfo(letter: "E", chineseName: "长篇阅读·作者观点", japaneseName: "読解・長文"),
        CategoryInfo(letter: "F", chineseName: "信息检索", japaneseName: "情報検索"),
    ]

    static func forGroup(_ letter: String) -> CategoryInfo {
        all.first { $0.letter == letter }
            ?? CategoryInfo(letter: letter, chineseName: "练习", japaneseName: "")
    }
}
