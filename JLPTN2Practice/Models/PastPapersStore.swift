// PastPapersStore.swift
// 真题加载：内置 → 缓存的远程真题 → 启动 / 回到前台时异步拉取远程真题。
// 与 BankStore 同构，但校验用 PastPaperValidator：
// 真题解析全部为空、每套 65–73 题，不适用每日题库的
// “解析非空 / 每套 10 题”规则，绝对不要复用 BankValidator。
// 缓存与每日题库分开存（pastpapers-remote.json）。
// 拉取失败或无网时静默兜底，不阻塞界面、不弹提示；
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

    /// 上次尝试拉取远程真题的时间（用于前台刷新节流）。
    private var lastAttempt: Date?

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

    /// 回到前台时刷新远程真题，距上次尝试不足 minInterval 时跳过。
    func refreshIfStale(minInterval: TimeInterval = 6 * 3600) async {
        if let last = lastAttempt, Date().timeIntervalSince(last) < minInterval { return }
        lastAttempt = Date()
        await refreshFromRemote()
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
                guard PastPaperValidator.isValid(remote) else { return .failed }
                guard remote.sets.count >= bank.sets.count else { return .failed } // 误推送导致套卷变少时拒绝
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
                continue // 该源失败：换下一个源；都失败则静默兜底
            }
        }
        return .failed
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
    static func isValid(_ bank: QuestionBank) -> Bool {
        guard let meta = bank.meta, !bank.questions.isEmpty else { return false }
        var seen = Set<String>()
        for q in bank.questions {
            guard seen.insert(q.id).inserted,                       // id 唯一
                  !q.id.isEmpty,
                  ["A", "B", "C", "D", "E", "F"].contains(q.group),
                  !q.groupName.isEmpty,
                  !q.stem.isEmpty,
                  q.options.count == 4,
                  (0..<4).contains(q.correctIndex),
                  q.options[q.correctIndex].trimmingCharacters(in: .whitespacesAndNewlines)
                      == q.answerText.trimmingCharacters(in: .whitespacesAndNewlines),
                  !q.answerText.isEmpty,
                  !q.setDate.isEmpty,
                  AppConfig.setDateFormatter.date(from: q.setDate) != nil,
                  let difficulty = q.difficulty, (1.0...2.0).contains(difficulty)
            else { return false }
        }
        if let sets = meta.sets, sets != bank.sets.count { return false }
        if let total = meta.totalQuestions, total != bank.questions.count { return false }
        guard !bank.sets.isEmpty else { return false }
        return bank.sets.allSatisfy { !$0.questions.isEmpty }     // 每套至少 1 题
    }
}
