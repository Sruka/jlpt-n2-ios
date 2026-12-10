// BankStore.swift
// 题库加载：内置 → 缓存的远程题库 → 启动 / 回到前台时异步拉取远程题库。
// 拉取失败时静默用缓存或内置题库兜底，不阻塞界面；
// 只有确认 GitHub 连不上时才弹提示（自动同步弹提示，手动同步写进结果文案）。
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
        case .bundled: return LanguageStore.localized("source.bundled")
        case .cached: return LanguageStore.localized("source.cached")
        case .remote: return LanguageStore.localized("source.remote")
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

    /// 上次成功拉取远程题库的时间（用于前台刷新节流）。
    /// 只有成功才更新；失败不更新（见 refreshIfStale）。
    private var lastAttempt: Date?

    /// 上次拉取失败的时间：失败后 15 分钟内不再自动重试，
    /// 避免没网时每次回到前台都白拉一次。
    private var lastFailure: Date?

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

    /// 回到前台时刷新远程题库，距上次成功不足 minInterval 时跳过（返回 nil）。
    /// 失败不占节流窗口：失败后只等 retryInterval（默认 15 分钟）就可再试。
    /// 返回本次同步的结果（跳过时返回 nil），供调用方在 GitHub 不可达时提示。
    @discardableResult
    func refreshIfStale(
        minInterval: TimeInterval = 6 * 3600, retryInterval: TimeInterval = 15 * 60
    ) async -> SyncResult? {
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

    /// 手动同步的结果（供“我的”页的同步按钮显示）。
    /// 失败原因分开：网络失败 / 校验失败 / 题库缩水，文案照实写。
    enum SyncResult: Equatable {
        case updated(sets: Int, questions: Int)  // 拉到了新题库并已应用
        case unchanged                            // 远程题库与当前一致，无需更新
        case networkFailed                        // 全部源都拉取/解析失败（但 GitHub 能连上）
        case githubUnreachable                    // 探测确认 GitHub 连不上（国内网络常见）
        case invalidBank(reason: String)          // 远程题库校验没通过
        case shrunk                               // 远程题库套数比当前少（疑似误推送）

        /// 给用户看的同步结果文案（失败原因照实写，不甩锅给网络）。
        /// 按当前语言翻译（静态方法，按 UserDefaults 里的语言查字典）。
        var message: String {
            switch self {
            case .updated(let sets, let questions):
                return LanguageStore.localizedFormat("sync.updated", sets, questions)
            case .unchanged:
                return LanguageStore.localized("sync.unchanged")
            case .networkFailed:
                return LanguageStore.localized("sync.networkFailed")
            case .githubUnreachable:
                return LanguageStore.localized("sync.githubUnreachable")
            case .invalidBank(let reason):
                return LanguageStore.localizedFormat("sync.invalidBank", reason)
            case .shrunk:
                return LanguageStore.localized("sync.shrunk")
            }
        }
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
                if let reason = BankValidator.validationError(merged) {
                    return .invalidBank(reason: reason)
                }
                guard merged.sets.count >= bank.sets.count else { return .shrunk } // 误推送导致题库变少时拒绝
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
                continue // 该源失败：换下一个源；都失败则探一下 GitHub 再报
            }
        }
        // 全部源都失败：探一下 GitHub 是否可达，区分“GitHub 访问问题”
        // 还是别的网络问题；探测本身不抛异常、不阻塞界面。
        let githubReachable = await Self.isGitHubReachable()
        if !githubReachable {
            return .githubUnreachable
        }
        return .networkFailed
    }

    /// GitHub 可达性探测：向 api.github.com 发一个 GET 请求（5 秒超时），
    /// 判断是不是 GitHub 访问问题。收到任何 HTTP 响应即为可达；
    /// 请求失败 / 超时即为不可达。探测本身不抛异常，失败只返回 false。
    static func isGitHubReachable() async -> Bool {
        guard let url = URL(string: AppConfig.githubProbeURLString) else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return response is HTTPURLResponse
        } catch {
            return false
        }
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
    /// 校验失败时返回原因（供同步文案照实显示）；通过返回 nil。
    static func validationError(_ bank: QuestionBank) -> String? {
        guard bank.meta != nil else { return "题库没有 meta" }
        guard !bank.questions.isEmpty else { return "题库没有题目" }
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
            if q.explanation.isEmpty { return "\(q.id)：解析为空" }
            if q.setDate.isEmpty { return "\(q.id)：缺少 setDate" }
            if AppConfig.setDateFormatter.date(from: q.setDate) == nil {
                return "\(q.id)：setDate \(q.setDate) 不是合法日期"
            }
        }
        guard !bank.sets.isEmpty else { return "题库分不出任何一套" }
        for set in bank.sets where set.questions.count != 10 {
            return "\(set.setDate) 套只有 \(set.questions.count) 题（应为 10 题）"
        }
        return nil
    }

    static func isValid(_ bank: QuestionBank) -> Bool {
        validationError(bank) == nil
    }
}
