// BankStore.swift
// 题库加载：内置 → 缓存的远程题库 → 启动 / 回到前台时异步拉取远程题库。
// 拉取失败或无网时静默兜底，不阻塞界面、不弹提示；
// 拉取成功且校验通过后，@Published 的 bank 会更新，首页今日题集自动刷新。

import Foundation

enum BankSource: Equatable {
    /// 打包进 App 的 Questions/ 文件夹（manifest + 各周文件）。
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

    /// 拉取远程题库：先拉 manifest，再并行拉各周文件合并。
    /// 按 AppConfig.remoteManifestURLs 的顺序逐个尝试（GitHub raw → jsDelivr），
    /// 某源 manifest 失败 / 任一周文件失败 / 解析失败时换下一个源；
    /// 校验失败或题库缩水时直接停下。
    /// 返回本次同步的结果（refreshIfStale 调用时忽略返回值）。
    @discardableResult
    func refreshFromRemote() async -> SyncResult {
        let cachedData: Data? = {
            guard let url = Self.cacheURL else { return nil }
            return try? Data(contentsOf: url)
        }()
        for manifestURL in AppConfig.remoteManifestURLs {
            do {
                let merged = try await Self.fetchRemoteBank(manifestURL: manifestURL)
                guard BankValidator.isValid(merged) else { return .failed }
                guard merged.sets.count >= bank.sets.count else { return .failed } // 误推送导致题库变少时拒绝
                // 缓存存合并后的题库（编码后写 questions-remote.json）；
                // 与缓存字节一致即为“已是最新”（含题目修正后题数不变的情况）。
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                let encoded = try encoder.encode(merged)
                let unchanged = (cachedData == encoded)
                Self.saveCache(encoded)
                self.bank = merged
                self.source = .remote
                // 最后一行：标记“刚应用了远程题库”，撑到健康才由 markHealthy() 清除。
                UserDefaults.standard.set(true, forKey: Self.pendingKey)
                if unchanged {
                    return .unchanged
                }
                return .updated(sets: merged.sets.count, questions: merged.questions.count)
            } catch {
                continue // 该源失败：换下一个源；都失败则静默兜底
            }
        }
        return .failed
    }

    /// 从一个 manifest 源拉取并合并全部周文件（任一文件失败即整体失败）。
    private static func fetchRemoteBank(manifestURL: URL) async throws -> QuestionBank {
        let (manifestData, manifestResponse) = try await Self.session.data(from: manifestURL)
        guard let http = manifestResponse as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let manifest = try JSONDecoder().decode(BankManifest.self, from: manifestData)
        guard !manifest.files.isEmpty else { throw URLError(.badServerResponse) }
        let allQuestions = try await withThrowingTaskGroup(of: [Question].self) { group in
            for file in manifest.files {
                guard let url = AppConfig.weeklyFileURL(relativePath: file, baseManifestURL: manifestURL) else {
                    throw URLError(.badURL) // 路径拼不出来是数据错误，整个源作废，换下一个源
                }
                group.addTask {
                    let (data, response) = try await Self.session.data(from: url)
                    guard let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode) else {
                        throw URLError(.badServerResponse)
                    }
                    return try JSONDecoder().decode(QuestionBank.self, from: data).questions
                }
            }
            var merged: [Question] = []
            for try await questions in group {
                merged.append(contentsOf: questions)
            }
            return merged
        }
        return QuestionBank(meta: QuestionBank.mergedMeta(questions: allQuestions), questions: allQuestions)
    }

    // MARK: - 内置题库与缓存

    /// 内置题库：读包内 Questions/ 文件夹的 manifest + 各周文件，合并后返回。
    private static func loadBundled() -> QuestionBank? {
        guard let questionsDir = Bundle.main.resourceURL?.appendingPathComponent("Questions"),
              let manifestData = try? Data(contentsOf: questionsDir.appendingPathComponent("manifest.json")),
              let manifest = try? JSONDecoder().decode(BankManifest.self, from: manifestData)
        else { return nil }
        var allQuestions: [Question] = []
        for file in manifest.files {
            guard let data = try? Data(contentsOf: questionsDir.appendingPathComponent(file)),
                  let bank = try? JSONDecoder().decode(QuestionBank.self, from: data)
            else { return nil }
            allQuestions.append(contentsOf: bank.questions)
        }
        guard !allQuestions.isEmpty else { return nil }
        return QuestionBank(meta: QuestionBank.mergedMeta(questions: allQuestions), questions: allQuestions)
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
