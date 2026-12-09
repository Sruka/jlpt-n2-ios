// JLPTN2PracticeTests.swift
// 单元测试：今日选套、题库校验、连续天数统计、标记合并、真题计入统计。
//
// 工程里已有 JLPTN2PracticeTests target（Host Application：JLPTN2Practice），
// 本文件已加进该 target。GitHub Actions 的 build-ipa 工作流里有跑测试的一步
// （xcodebuild test），构建前先跑测试。
// 新增 SwiftData 模型字段后如需改模型，也先在这里补测试。

import XCTest
@testable import JLPTN2Practice

final class JLPTN2PracticeTests: XCTestCase {

    // MARK: - 测试工具

    /// 生成一道默认合法的题（答案文本与 options[correctIndex] 一致）。
    private func makeQuestion(
        id: String, group: String = "B", setDate: String = "2026-12-07",
        correctIndex: Int = 0, options: [String]? = nil
    ) -> Question {
        let opts = options ?? ["正解", "干扰1", "干扰2", "干扰3"]
        return Question(
            id: id, group: group, groupName: "词汇",
            setDate: setDate, stem: "题干 \(id)",
            options: opts, correctIndex: correctIndex,
            answerText: opts[correctIndex], explanation: "解析", difficulty: nil,
            passage: nil, question: nil, instruction: nil, format: nil, sourceFile: nil)
    }

    private func makeBank(_ questions: [Question]) -> QuestionBank {
        QuestionBank(
            meta: QuestionBank.Meta(title: "测试题库", sets: nil, totalQuestions: nil),
            questions: questions)
    }

    /// 一套 10 道题（id 唯一、答案一致），默认是 2026-12-07 的 B 组。
    private func makeSet(date: String = "2026-12-07", group: String = "B") -> [Question] {
        (1...10).map { makeQuestion(id: "\(date)-\(group)\($0)", group: group, setDate: date) }
    }

    private func date(daysAgo: Int, hour: Int = 12) -> Date {
        let calendar = Calendar.current
        let base = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
    }

    // MARK: - TodayPicker：日期缺口不导致错位（回归测试）

    func testGapDoesNotShiftToday() {
        let sets = ["2026-11-08", "2026-11-10", "2026-11-11"]
            .map { DailySet(setDate: $0, questions: []) }
        XCTAssertEqual(TodayPicker.pick(sets: sets, answeredIDs: [], todayKey: "2026-11-10")?.setDate,
                       "2026-11-10")
    }

    func testTodayPickerPrefersExactDate() {
        let sets = ["2026-12-07", "2026-12-08"]
            .map { DailySet(setDate: $0, questions: [makeQuestion(id: "\($0)-B1", setDate: $0)]) }
        XCTAssertEqual(
            TodayPicker.pick(sets: sets, answeredIDs: [], todayKey: "2026-12-08")?.setDate,
            "2026-12-08")
    }

    func testTodayPickerFallsBackToEarliestUnfinished() {
        let done = DailySet(setDate: "2026-12-07",
                            questions: [makeQuestion(id: "2026-12-07-B1", setDate: "2026-12-07")])
        let open = DailySet(setDate: "2026-12-08",
                            questions: [makeQuestion(id: "2026-12-08-B1", setDate: "2026-12-08")])
        let picked = TodayPicker.pick(
            sets: [done, open], answeredIDs: ["2026-12-07-B1"], todayKey: "2026-12-09")
        XCTAssertEqual(picked?.setDate, "2026-12-08")
    }

    func testTodayPickerReturnsNilWhenNothingToDo() {
        let done = DailySet(setDate: "2026-12-07",
                            questions: [makeQuestion(id: "2026-12-07-B1", setDate: "2026-12-07")])
        XCTAssertNil(TodayPicker.pick(
            sets: [done], answeredIDs: ["2026-12-07-B1"], todayKey: "2026-12-09"))
    }

    // MARK: - BankValidator

    func testValidatorAcceptsValidBank() {
        XCTAssertTrue(BankValidator.isValid(makeBank(makeSet())))
    }

    func testValidatorRejectsDuplicateIDs() {
        var questions = makeSet()
        questions[1] = makeQuestion(id: "2026-12-07-B1", group: "B", setDate: "2026-12-07")
        XCTAssertFalse(BankValidator.isValid(makeBank(questions)))
    }

    func testValidatorRejectsAnswerTextMismatch() {
        var questions = makeSet()
        let first = questions[0]
        questions[0] = Question(
            id: first.id, group: first.group, groupName: first.groupName,
            setDate: first.setDate, stem: first.stem, options: first.options,
            correctIndex: first.correctIndex, answerText: "不是正确答案",
            explanation: first.explanation, difficulty: first.difficulty,
            passage: nil, question: nil,
            instruction: nil, format: nil, sourceFile: nil)
        XCTAssertFalse(BankValidator.isValid(makeBank(questions)))
    }

    func testValidatorRejectsShortSet() {
        let questions = Array(makeSet().dropLast()) // 9 题
        XCTAssertFalse(BankValidator.isValid(makeBank(questions)))
    }

    func testValidatorRejectsBadGroup() {
        var questions = makeSet()
        questions[0] = makeQuestion(id: "2026-12-07-B1", group: "G", setDate: "2026-12-07")
        XCTAssertFalse(BankValidator.isValid(makeBank(questions)))
    }

    func testValidatorRejectsBadSetDate() {
        var questions = makeSet()
        questions[0] = makeQuestion(id: "2026-12-07-B1", setDate: "2026-13-40")
        XCTAssertFalse(BankValidator.isValid(makeBank(questions)))
    }

    func testValidatorRejectsEmptyBank() {
        XCTAssertFalse(BankValidator.isValid(.empty))
    }

    // MARK: - PracticeStats.compute：连续天数

    func testStreakCountsConsecutiveDays() {
        let bank = makeBank(makeSet())
        let answers = [0, 1, 2].map { daysAgo in
            AnswerRecord(questionID: "2026-12-07-B\(daysAgo + 1)", selectedIndex: 0,
                         isCorrect: true, answeredDate: date(daysAgo: daysAgo),
                         setDate: "2026-12-07")
        }
        let stats = PracticeStats.compute(answers: answers, bank: bank)
        XCTAssertEqual(stats.streakDays, 3)
        XCTAssertEqual(stats.answeredDays, 3)
    }

    func testStreakBreaksOnGap() {
        let bank = makeBank(makeSet())
        let answers = [0, 3].map { daysAgo in
            AnswerRecord(questionID: "2026-12-07-B\(daysAgo + 1)", selectedIndex: 0,
                         isCorrect: true, answeredDate: date(daysAgo: daysAgo),
                         setDate: "2026-12-07")
        }
        let stats = PracticeStats.compute(answers: answers, bank: bank)
        XCTAssertEqual(stats.streakDays, 1) // 今天练了，昨天断了
        XCTAssertEqual(stats.answeredDays, 2)
    }

    func testStreakAnchorsAtYesterdayWhenTodayNotPracticed() {
        let bank = makeBank(makeSet())
        let answers = [1, 2].map { daysAgo in
            AnswerRecord(questionID: "2026-12-07-B\(daysAgo + 1)", selectedIndex: 0,
                         isCorrect: true, answeredDate: date(daysAgo: daysAgo),
                         setDate: "2026-12-07")
        }
        let stats = PracticeStats.compute(answers: answers, bank: bank)
        XCTAssertEqual(stats.streakDays, 2)
        XCTAssertEqual(stats.answeredDays, 2)
    }

    func testSameDayAnswersCountAsOneDay() {
        let bank = makeBank(makeSet())
        let calendar = Calendar.current
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
        let evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: Date()) ?? Date()
        let answers = [
            AnswerRecord(questionID: "2026-12-07-B1", selectedIndex: 0,
                         isCorrect: true, answeredDate: morning, setDate: "2026-12-07"),
            AnswerRecord(questionID: "2026-12-07-B2", selectedIndex: 1,
                         isCorrect: false, answeredDate: evening, setDate: "2026-12-07"),
        ]
        let stats = PracticeStats.compute(answers: answers, bank: bank)
        XCTAssertEqual(stats.answeredDays, 1)
        XCTAssertEqual(stats.streakDays, 1)
        XCTAssertEqual(stats.totalAnswered, 2)
        XCTAssertEqual(stats.totalCorrect, 1)
    }

    // MARK: - PracticeStats.compute：真题成绩计入统计（每日题库 + 真题合并）

    func testStatsIncludePastPapers() {
        let daily = makeBank(makeSet(date: "2026-12-07", group: "B"))
        let paper = makeBank([makeQuestion(
            id: "PP-2024-12-01", group: "B", setDate: "2024-12-01")])
        let merged = QuestionBank.merged([daily, paper])
        let answers = [
            AnswerRecord(questionID: "2026-12-07-B1", selectedIndex: 0,
                         isCorrect: true, answeredDate: date(daysAgo: 0),
                         setDate: "2026-12-07"),
            AnswerRecord(questionID: "PP-2024-12-01", selectedIndex: 1,
                         isCorrect: false, answeredDate: date(daysAgo: 0),
                         setDate: "2024-12-01"),
        ]
        let stats = PracticeStats.compute(answers: answers, bank: merged)
        XCTAssertEqual(stats.totalAnswered, 2)
        XCTAssertEqual(stats.totalCorrect, 1)
        XCTAssertEqual(stats.perCategory["B"]?.answered, 2)
        XCTAssertEqual(stats.perCategory["B"]?.correct, 1)
        // 错题页：真题错题能被找到
        let wrong = PracticeStats.wrongAnswers(
            answers: answers, questionByID: merged.questionByID)
        XCTAssertEqual(wrong.count, 1)
        XCTAssertEqual(wrong.first?.question.id, "PP-2024-12-01")
    }

    // MARK: - TextMark.merging：标记合并

    func testMergingOverlappingSameKind() {
        let merged = TextMark.merging(
            TextMark(start: 5, end: 10, kind: .highlight),
            into: [TextMark(start: 0, end: 7, kind: .highlight)])
        XCTAssertEqual(merged, [TextMark(start: 0, end: 10, kind: .highlight)])
    }

    func testMergingAdjacentSameKind() {
        let merged = TextMark.merging(
            TextMark(start: 5, end: 10, kind: .highlight),
            into: [TextMark(start: 0, end: 5, kind: .highlight)])
        XCTAssertEqual(merged, [TextMark(start: 0, end: 10, kind: .highlight)])
    }

    func testMergingKeepsDifferentKindSeparate() {
        let merged = TextMark.merging(
            TextMark(start: 3, end: 8, kind: .underline),
            into: [TextMark(start: 0, end: 5, kind: .highlight)])
        XCTAssertEqual(merged.count, 2)
        XCTAssertTrue(merged.contains(TextMark(start: 0, end: 5, kind: .highlight)))
        XCTAssertTrue(merged.contains(TextMark(start: 3, end: 8, kind: .underline)))
    }

    func testMergingKeepsNonOverlapping() {
        let merged = TextMark.merging(
            TextMark(start: 10, end: 15, kind: .highlight),
            into: [TextMark(start: 0, end: 5, kind: .highlight)])
        XCTAssertEqual(merged.count, 2)
    }

    func testMergingDropsSelectedTextWhenRangeGrows() {
        let merged = TextMark.merging(
            TextMark(start: 2, end: 5, kind: .highlight, selectedText: "CDE"),
            into: [TextMark(start: 0, end: 3, kind: .highlight, selectedText: "ABC")])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].start, 0)
        XCTAssertEqual(merged[0].end, 5)
        XCTAssertNil(merged[0].selectedText)
    }

    func testMergingKeepsSelectedTextWhenNewMarkCoversOld() {
        let merged = TextMark.merging(
            TextMark(start: 0, end: 10, kind: .highlight, selectedText: "0123456789"),
            into: [TextMark(start: 2, end: 5, kind: .highlight, selectedText: "234")])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].selectedText, "0123456789")
    }
}
