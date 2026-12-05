// BankStore.swift
// 题库加载：内置 → 缓存的远程题库 → 启动 / 回到前台时异步拉取远程题库。
// 拉取失败或无网时静默兜底，不阻塞界面、不弹提示；
// 拉取成功且校验通过后，@Published 的 bank 会更新，首页今日题集自动刷新。

import Foundation

enum BankSource: Equatable {
    /// 打包进 App 的 Questions/questions.json。
    case bundled
    /// 上次成功拉取后缓存在 Application Support 的远程题库。
    case cached
    /// 本次启动刚拉取到的远程题库。
    case remote

    var label: String {
        switch self {
        case .bundled: return "内置题库"
        case .cached: return "远程题库（上次更新）"
        case .remote: return "远程题库（已更新）"
        }
    }
}

/// 今日题集选择：按日期选，不再用取模（取模会在题库日期缺口时整体错位）。
enum TodayPicker {
    /// 优先：setDate == 今天
    /// 其次：补做——日期早于今天、且还没做完的最早一套
    /// 都没有：返回 nil（题库没有今天的新题）
    static func pick(sets: [DailySet], answeredIDs: Set<String>, todayKey: String) -> DailySet? {
        if let exact = sets.first(where: { $0.setDate == todayKey }) { return exact }
        return sets.first { set in
            set.setDate < todayKey && !set.questions.allSatisfy { answeredIDs.contains($0.id) }
        }
    }
}

@MainActor
final class BankStore: ObservableObject {
    @Published private(set) var bank: QuestionBank
    @Published private(set) var source: BankSource

    /// 崩溃循环断路器：应用远程题库后若没撑到“健康”就退出，
    /// 下次启动丢弃缓存，避免坏题库导致每次启动都崩。
    private static let pendingKey = "bank.remoteApplyPending"

    /// 远程拉取专用 session：10 秒超时，缓存按需 revalidate。
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.requestCachePolicy = .reloadRevalidatingCacheData
        return URLSession(configuration: config)
    }()

    /// 上次尝试拉取远程题库的时间（用于前台刷新节流）。
    private var lastAttempt: Date?

    init() {
        // 断路器：上次应用远程题库后没撑到“健康”，先丢弃缓存再走正常流程。
        if UserDefaults.standard.bool(forKey: Self.pendingKey) {
            if let url = Self.cacheURL { try? FileManager.default.removeItem(at: url) }
            UserDefaults.standard.set(false, forKey: Self.pendingKey)
        }
        // 1. 先用内置题库，保证界面立刻可用。
        self.bank = Self.loadBundled() ?? .empty
        self.source = .bundled
        // 2. 有缓存的远程题库就先用它（比内置新）。
        if let cached = Self.loadCached(), BankValidator.isValid(cached) {
            self.bank = cached
            self.source = .cached
        }
        // 3. 远程拉取不在 init 里做：App 回到前台（启动时也会触发一次）
        //    时由 refreshIfStale() 调用。
    }

    /// 应用已健康运行：清除断路器标记。HomeView 在出现 3 秒后调用。
    func markHealthy() {
        UserDefaults.standard.set(false, forKey: Self.pendingKey)
    }

    /// 回到前台时刷新远程题库，距上次尝试不足 minInterval 时跳过。
    func refreshIfStale(minInterval: TimeInterval = 6 * 3600) async {
        if let last = lastAttempt, Date().timeIntervalSince(last) < minInterval { return }
        lastAttempt = Date()
        await refreshFromRemote()
    }

    /// 手动同步的结果（供“我的”页的同步按钮显示）。
    enum SyncResult {
        case updated(sets: Int, questions: Int)  // 拉到了新题库并已应用
        case unchanged                            // 远程题库与当前一致，无需更新
        case failed                               // 全部源都失败 / 校验失败 / 题库缩水
    }

    /// 拉取远程题库：按 AppConfig.remoteQuestionsURLs 的顺序逐个尝试，
    /// 某源网络失败 / 非 2xx / 解析失败时换下一个源；校验失败或题库缩水时直接停下。
    /// 返回本次同步的结果（refreshIfStale 调用时忽略返回值）。
    @discardableResult
    func refreshFromRemote() async -> SyncResult {
        let cachedData: Data? = {
            guard let url = Self.cacheURL else { return nil }
            return try? Data(contentsOf: url)
        }()
        for url in AppConfig.remoteQuestionsURLs {
            do {
                let (data, response) = try await Self.session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else {
                    continue // 换下一个源
                }
                let decoded = try JSONDecoder().decode(QuestionBank.self, from: data)
                guard BankValidator.isValid(decoded) else { return .failed }
                guard decoded.sets.count >= bank.sets.count else { return .failed } // 误推送导致题库变少时拒绝
                let unchanged = (cachedData == data)
                    || (cachedData == nil
                        && decoded.sets.count == bank.sets.count
                        && decoded.questions.count == bank.questions.count)
                Self.saveCache(data)
                self.bank = decoded
                self.source = .remote
                // 最后一行：标记“刚应用了远程题库”，撑到健康才由 markHealthy() 清除。
                UserDefaults.standard.set(true, forKey: Self.pendingKey)
                if unchanged {
                    return .unchanged
                }
                return .updated(sets: decoded.sets.count, questions: decoded.questions.count)
            } catch {
                continue // 网络失败 / 解析失败：换下一个源；都失败则静默兜底
            }
        }
        return .failed
    }

    // MARK: - 内置题库与缓存

    private static func loadBundled() -> QuestionBank? {
        guard let url = Bundle.main.url(forResource: "questions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(QuestionBank.self, from: data)
    }

    static var cacheURL: URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(AppConfig.remoteCacheFileName)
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

/// 远程题库结构校验：与内置题库一致才算通过。
/// 要求：meta 存在；questions 非空；每题 id 唯一、group 在 A–F、
/// groupName / 题干 / 答案文本 / 解析 / setDate 非空、options 恰好 4 项、
/// correctIndex 在范围内、answerText 与 options[correctIndex] 一致（去空白后）、
/// setDate 能解析；至少能分出 1 套，且每套恰好 10 题。
enum BankValidator {
    static func isValid(_ bank: QuestionBank) -> Bool {
        guard bank.meta != nil, !bank.questions.isEmpty else { return false }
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
                  !q.explanation.isEmpty,
                  !q.setDate.isEmpty,
                  AppConfig.setDateFormatter.date(from: q.setDate) != nil
            else { return false }
        }
        guard !bank.sets.isEmpty else { return false }
        return bank.sets.allSatisfy { $0.questions.count == 10 }    // 每套 10 题
    }
}
