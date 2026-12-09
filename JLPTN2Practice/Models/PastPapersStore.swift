// PastPapersStore.swift
// 真题加载：内置 → 缓存的远程真题 → 启动 / 回到前台时异步拉取远程真题。
// 与 BankStore 同构，但校验用 PastPaperValidator：
// 真题解析全部为空、每套 65–73 题，不适用每日题库的
// “解析非空 / 每套 10 题”规则，绝对不要复用 BankValidator。
// 缓存与每日题库分开存（pastpapers-remote.json）。
// 拉取失败时静默用缓存或内置题库兜底，不阻塞界面；
// 只有确认 GitHub 连不上时才弹提示（自动同步弹提示，手动同步写进结果文案）。
// 拉取成功且校验通过后，@Published 的 bank 会更新，真题列表自动刷新。

import Foundation

@MainActor
final class PastPapersStore: ObservableObject {
    @Published private(set) var bank: QuestionBank
    @Published private(set) var source: BankSource

    /// 远程拉取专用 session：15 秒超时（真题单文件约 1.4 MB，比周文件大），
    /// 缓存按需 revalidate。
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadRevalidatingCacheData
        return URLSession(configuration: config)
    }()

    /// 上次成功拉取远程真题的时间（用于前台刷新节流）。
    /// 只有成功才更新；失败不更新（见 refreshIfStale）。
    private var lastAttempt: Date?

    /// 上次拉取失败的时间：失败后 15 分钟内不再自动重试。
    private var lastFailure: Date?

    init() {
        // 1. 先用内置真题，保证界面立刻可用。
        self.bank = Self.loadBundled() ?? .empty
        self.source = .bundled
        // 2. 有缓存的远程真题就先用它（比内置新）。
        if let cached = Self.loadCached(), PastPaperValidator.isValid(cached) {
            self.bank = cached
            self.source = .cached
        }
        // 3. 远程拉取不在 init 里做：App 回到前台（启动时也会触发一次）
        //    时由 refreshIfStale() 调用。
    }

    /// 回到前台时刷新远程真题，距上次成功不足 minInterval 时跳过（返回 nil）。
    /// 失败不占节流窗口：失败后只等 retryInterval（默认 15 分钟）就可再试。
    /// 返回本次同步的结果（跳过时返回 nil），供调用方在 GitHub 不可达时提示。
    @discardableResult
    func refreshIfStale(
        minInterval: TimeInterval = 6 * 3600, retryInterval: TimeInterval = 15 * 60
    ) async -> BankStore.SyncResult? {
        if let last = lastAttempt, Date().timeIntervalSince(last) < minInterval { return nil }
        if let failure = lastFailure, Date().timeIntervalSince(failure) < retryInterval { return nil }
        let result = await refreshFromRemote()
        switch result {
        case .updated, .unchanged:
            lastAttempt = Date()
            lastFailure = nil
        case .networkFailed, .invalidBank, .shrunk, .githubUnreachable:
            lastFailure = Date()
        }
        return result
    }

    /// 拉取远程真题：按 AppConfig.remotePastPapersURLs 的顺序逐个尝试
    /// （GitHub raw → jsDelivr），某源失败 / 解析失败时换下一个源；
    /// 校验失败或套卷变少时直接停下（不换源、不应用）。
    @discardableResult
    func refreshFromRemote() async -> BankStore.SyncResult {
        let cachedData: Data? = {
            guard let url = Self.cacheURL else { return nil }
            return try? Data(contentsOf: url)
        }()
        for pastPapersURL in AppConfig.remotePastPapersURLs {
            do {
                let remote = try await Self.fetchRemoteBank(from: pastPapersURL)
                if let reason = PastPaperValidator.validationError(remote) {
                    return .invalidBank(reason: reason)
                }
                guard remote.sets.count >= bank.sets.count else { return .shrunk } // 误推送导致套卷变少时拒绝
                // 缓存存拉到的真题（编码后写 pastpapers-remote.json）；
                // 与缓存字节一致即为“已是最新”。
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let encoded = try encoder.encode(remote)
                let unchanged = (cachedData == encoded)
                Self.saveCache(encoded)
                self.bank = remote
                self.source = .remote
                if unchanged {
                    return .unchanged
                }
                return .updated(sets: remote.sets.count, questions: remote.questions.count)
            } catch {
                continue // 该源失败：换下一个源；都失败则探一下 GitHub 再报
            }
        }
        // 全部源都失败：探一下 GitHub 是否可达（见 BankStore.isGitHubReachable），
        // 区分“GitHub 访问问题”还是别的网络问题。
        let githubReachable = await BankStore.isGitHubReachable()
        if !githubReachable {
            return .githubUnreachable
        }
        return .networkFailed
    }

    /// 从一个源拉取并解析 pastpapers.json（单文件）。
    private static func fetchRemoteBank(from url: URL) async throws -> QuestionBank {
        let (data, response) = try await Self.session.data(from: url)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(QuestionBank.self, from: data)
    }

    // MARK: - 内置真题与缓存

    /// 内置真题：读包内 Questions/ 文件夹的 pastpapers.json。
    /// Questions 是工程里的 folder reference，文件随包一起发布。
    private static func loadBundled() -> QuestionBank? {
        guard let questionsDir = Bundle.main.resourceURL?.appendingPathComponent("Questions"),
              let data = try? Data(contentsOf: questionsDir.appendingPathComponent("pastpapers.json"))
        else { return nil }
        return try? JSONDecoder().decode(QuestionBank.self, from: data)
    }

    static var cacheURL: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(AppConfig.pastPapersCacheFileName)
    }

    private static func loadCached() -> QuestionBank? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(QuestionBank.self, from: data)
    }

    private static func saveCache(_ data: Data) {
        guard let url = cacheURL else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// 真题结构校验：与 BankValidator 不同——真题解析为空、每套 65–73 题。
/// 要求：meta 存在；questions 非空；每题 id 唯一且非空、group 在 A–F、
/// groupName / 题干 / 答案文本 / setDate 非空、options 恰好 4 项、
/// correctIndex 在范围内、answerText 与 options[correctIndex] 一致（去空白后）、
/// difficulty 存在且在 1.0–2.0、setDate 能解析；
/// 至少能分出 1 套，每套至少 1 题；
/// meta 的 sets / totalQuestions 若存在，须与实际套数 / 题数一致。
/// 解析（explanation）不校验——真题解析全部为空，绝不能要求非空。
enum PastPaperValidator {
    /// 校验失败时返回原因（供同步文案照实显示）；通过返回 nil。
    static func validationError(_ bank: QuestionBank) -> String? {
        guard let meta = bank.meta else { return "真题没有 meta" }
        guard !bank.questions.isEmpty else { return "真题没有题目" }
        var seen = Set<String>()
        for q in bank.questions {
            if !seen.insert(q.id).inserted { return "\(q.id)：题号重复" }
            if q.id.isEmpty { return "有题目缺少题号" }
            if !["A", "B", "C", "D", "E", "F"].contains(q.group) {
                return "\(q.id)：类别 \(q.group) 不在 A–F 内"
            }
            if q.groupName.isEmpty { return "\(q.id)：缺少类别名" }
            if q.stem.isEmpty { return "\(q.id)：题干为空" }
            if q.options.count != 4 { return "\(q.id)：选项不是 4 项" }
            if !(0..<4).contains(q.correctIndex) { return "\(q.id)：correctIndex 越界" }
            if q.options[q.correctIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                != q.answerText.trimmingCharacters(in: .whitespacesAndNewlines) {
                return "\(q.id)：答案文本与选项不一致"
            }
            if q.answerText.isEmpty { return "\(q.id)：答案文本为空" }
            if q.setDate.isEmpty { return "\(q.id)：缺少 setDate" }
            if AppConfig.setDateFormatter.date(from: q.setDate) == nil {
                return "\(q.id)：setDate \(q.setDate) 不是合法日期"
            }
            guard let difficulty = q.difficulty, (1.0...2.0).contains(difficulty) else {
                return "\(q.id)：difficulty 缺失或不在 1.0–2.0 内"
            }
        }
        if let sets = meta.sets, sets != bank.sets.count {
            return "meta 套数 \(sets) 与实际 \(bank.sets.count) 套不一致"
        }
        if let total = meta.totalQuestions, total != bank.questions.count {
            return "meta 总题数 \(total) 与实际 \(bank.questions.count) 题不一致"
        }
        guard !bank.sets.isEmpty else { return "真题分不出任何一套" }
        for set in bank.sets where set.questions.isEmpty {
            return "\(set.setDate) 套没有题目"
        }
        return nil
    }

    static func isValid(_ bank: QuestionBank) -> Bool {
        validationError(bank) == nil
    }
}
