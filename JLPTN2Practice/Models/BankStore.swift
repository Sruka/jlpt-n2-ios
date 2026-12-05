// BankStore.swift
// 题库加载：内置 → 缓存的远程题库 → 启动时异步拉取远程题库。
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

@MainActor
final class BankStore: ObservableObject {
    @Published private(set) var bank: QuestionBank
    @Published private(set) var source: BankSource

    init() {
        // 1. 先用内置题库，保证界面立刻可用。
        self.bank = Self.loadBundled() ?? .empty
        self.source = .bundled
        // 2. 有缓存的远程题库就先用它（比内置新）。
        if let cached = Self.loadCached(), BankValidator.isValid(cached) {
            self.bank = cached
            self.source = .cached
        }
        // 3. 启动时异步拉取最新远程题库，不阻塞界面。
        Task { await refreshFromRemote() }
    }

    /// 今日题集：按 setDate 分组，基准日 2026-11-08，
    /// 下标 = 距基准日天数 mod 当前题库套数（远程题库套数变多时按新套数取模）。
    var todaySet: DailySet? {
        let sets = bank.sets
        guard !sets.isEmpty else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        guard let base = AppConfig.setDateFormatter.date(from: AppConfig.baseSetDateString) else {
            return sets.first
        }
        let baseDay = Calendar.current.startOfDay(for: base)
        let days = Calendar.current.dateComponents([.day], from: baseDay, to: today).day ?? 0
        let index = ((days % sets.count) + sets.count) % sets.count
        return sets[index]
    }

    /// 手动刷新远程题库（目前仅启动时自动调用一次；以后可在设置里加按钮）。
    func refreshFromRemote() async {
        guard let url = AppConfig.remoteQuestionsURL else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return // 静默兜底：保留当前题库
            }
            let decoded = try JSONDecoder().decode(QuestionBank.self, from: data)
            guard BankValidator.isValid(decoded) else { return }
            Self.saveCache(data)
            self.bank = decoded
            self.source = .remote
        } catch {
            // 网络失败 / 解析失败：静默兜底，不弹提示
        }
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
/// 要求：meta 存在；questions 非空；每题有 id / group / options / correctIndex 等，
/// options 恰好 4 项，correctIndex 在范围内，题干非空；至少能分出 1 套。
enum BankValidator {
    static func isValid(_ bank: QuestionBank) -> Bool {
        guard bank.meta != nil, !bank.questions.isEmpty else { return false }
        for q in bank.questions {
            guard !q.id.isEmpty,
                  ["A", "B", "C", "D", "E", "F"].contains(q.group),
                  !q.groupName.isEmpty,
                  !q.stem.isEmpty,
                  q.options.count == 4,
                  (0..<4).contains(q.correctIndex),
                  !q.answerText.isEmpty,
                  !q.setDate.isEmpty,
                  AppConfig.setDateFormatter.date(from: q.setDate) != nil
            else { return false }
        }
        return !bank.sets.isEmpty
    }
}
