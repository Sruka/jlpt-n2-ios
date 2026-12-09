// MojiAPIService.swift
// Moji辞書查词：调 Moji 的 Parse 接口拿词条 JSON，供选词弹窗卡片用。
// 接口是 Moji 自己开源插件同款（2026-12-09 实测通过）：
//   搜索 POST /parse/functions/search-all，body {"types":["102","103","106","431"],"text":"<词>"}
//   详情 POST /parse/functions/ui-union-apis-word，body {"skipAccessories":false,"objectId":"<targetId>"}
//   发音 POST /parse/functions/tts-fetch，body {"voiceId":"f000","g_os":"iOS","tarId":"<targetId>","tarType":102}
// 注意：旧的 search_v3 已失效（400 Invalid function），不要用。
// 原生 App 没有 CORS 限制，直接用 URLSession 调。
// 发音说明：tts-fetch 匿名调用目前只返回 {"result":{"code":100000006}}，拿不到音频地址
// （Moji 音频要登录后的会话）；所以 audioURL 经常为 nil，卡片把喇叭按钮藏起来。
// 绝不用 AVSpeechSynthesizer 冒充 Moji 发音。

import Foundation

/// 查词结果的精简模型（卡片只用这些字段）。
struct MojiEntry {
    let targetId: String
    let spell: String          // 词（汉字/假名）
    let pron: String?          // 假名读音，如 べんきょう
    let romaji: String?
    let accent: String?        // 声调，如 ⓪
    let excerpt: String        // 词性 + 中文短释
    let subMeanings: [String]  // 分义项
    let examples: [MojiExample] // 最多 3 条
    let detailsURL: URL?       // Moji 详情页
    var audioURL: URL?         // 发音音频（可能没有；没有时卡片不显示喇叭按钮）
}

struct MojiExample {
    let japanese: String
    let chinese: String?
}

/// 搜索候选：search-all 可能返回多个同音/同形词（如 かける 有 5 个），
/// 卡片顶部显示候选列表，点一下切换详情。
struct MojiCandidate {
    let targetId: String
    let title: String       // 如“掛ける | かける ⓪”
    let excerpt: String?    // 词性 + 中文短释
}

enum MojiAPIService {
    private static let baseURLString = AppConfig.mojiAPIBaseURLString
    private static let applicationId = AppConfig.mojiAPIApplicationId
    private static let searchTypes = ["102", "103", "106", "431"]

    /// 查词内存缓存（最近 20 个词）：同一词反复查不再请求接口；
    /// tts-fetch 匿名拿不到音频的结论也随词条一起缓存，不会反复调。
    /// 只缓存“查到 / 未找到”，失败（网络/解析错误）不缓存，下次再试。
    private static var lookupCache: [String: CacheEntry] = [:]
    private static var lookupCacheOrder: [String] = []
    private static let lookupCacheLimit = 20
    private static let cacheLock = NSLock()

    private struct CacheEntry {
        let entry: MojiEntry?          // nil = 查过，不存在
        let candidates: [MojiCandidate]
    }

    private static func cachedLookup(for word: String) -> Outcome? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let cached = lookupCache[word] else { return nil }
        if let entry = cached.entry {
            return .found(entry: entry, candidates: cached.candidates)
        }
        return .notFound
    }

    private static func cacheLookup(word: String, entry: MojiEntry?, candidates: [MojiCandidate]) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if lookupCache[word] == nil { lookupCacheOrder.append(word) }
        lookupCache[word] = CacheEntry(entry: entry, candidates: candidates)
        while lookupCacheOrder.count > lookupCacheLimit {
            lookupCache.removeValue(forKey: lookupCacheOrder.removeFirst())
        }
    }

    /// 远程请求专用 session：10 秒超时。
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        return URLSession(configuration: config)
    }()

    /// 查词结果：查到 / 未找到 / 失败（网络或解析错误）。
    enum Outcome {
        case found(entry: MojiEntry, candidates: [MojiCandidate])
        case notFound
        case failed(Error)
    }

    /// 查一个词：搜索 → 详情 → 发音（发音与详情并行拉，
    /// 发音失败时 audioURL 为 nil，不影响词条本身）。
    /// 有缓存时直接返回，不再请求接口。
    static func lookup(word: String) async -> Outcome {
        if let cached = cachedLookup(for: word) { return cached }
        do {
            let candidates = try await search(word: word)
            guard !candidates.isEmpty else {
                cacheLookup(word: word, entry: nil, candidates: [])
                return .notFound
            }
            let targetId = candidates[0].targetId
            async let audioURL = fetchAudioURL(targetId: targetId)
            guard var entry = try await fetchWord(targetId: targetId) else {
                cacheLookup(word: word, entry: nil, candidates: candidates)
                return .notFound
            }
            entry.audioURL = await audioURL
            cacheLookup(word: word, entry: entry, candidates: candidates)
            return .found(entry: entry, candidates: candidates)
        } catch {
            return .failed(error)
        }
    }

    /// 搜索：返回全部候选（按 Moji 的排序）；无结果返回空数组。
    static func search(word: String) async throws -> [MojiCandidate] {
        let response: SearchResponse = try await post(
            function: "search-all",
            body: ["types": searchTypes, "text": word])
        return (response.result.result.word?.searchResult ?? []).map { hit in
            MojiCandidate(targetId: hit.targetId, title: hit.title ?? "", excerpt: hit.excerpt)
        }
    }

    /// 详情：取回词条并精简成 MojiEntry（不含发音）；词条为空返回 nil。
    static func fetchWord(targetId: String) async throws -> MojiEntry? {
        let response: WordDetailResponse = try await post(
            function: "ui-union-apis-word",
            body: ["skipAccessories": false, "objectId": targetId])
        guard let detail = response.result.result.first else { return nil }
        let word = detail.word
        guard let spell = word.spell?.trimmingCharacters(in: .whitespacesAndNewlines),
              !spell.isEmpty else { return nil }
        let subMeanings = (detail.subdetails ?? [])
            .compactMap { $0.title?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let examples = (detail.examples ?? []).prefix(3).compactMap { example -> MojiExample? in
            guard let japanese = example.title?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !japanese.isEmpty else { return nil }
            return MojiExample(japanese: japanese, chinese: example.trans)
        }
        return MojiEntry(
            targetId: targetId,
            spell: spell,
            pron: word.pron,
            romaji: word.romaji,
            accent: word.accent,
            excerpt: word.excerpt ?? "",
            subMeanings: subMeanings,
            examples: examples,
            detailsURL: URL(string: "https://www.mojidict.com/details/\(targetId)"),
            audioURL: nil)
    }

    /// 发音：拿到音频地址；任何失败都返回 nil（不抛错，不阻塞词条）。
    /// 只有返回的 code 为 200 且带 url 时才算拿到。
    static func fetchAudioURL(targetId: String) async -> URL? {
        do {
            let response: TTSResponse = try await post(
                function: "tts-fetch",
                body: ["voiceId": "f000", "g_os": "iOS", "tarId": targetId, "tarType": 102])
            guard response.result.code == 200,
                  let urlString = response.result.result?.url,
                  !urlString.isEmpty,
                  let url = URL(string: urlString) else { return nil }
            return url
        } catch {
            return nil
        }
    }

    // MARK: - 请求与解析

    private static func post<T: Decodable>(
        function: String, body: [String: Any]
    ) async throws -> T {
        guard let url = URL(string: "\(baseURLString)/\(function)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(applicationId, forHTTPHeaderField: "X-Parse-Application-Id")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - 返回结构（只解卡片要用的字段，其余忽略）

    /// 搜索返回：{"result":{"code":...,"result":{"word":{"searchResult":[...]},...}}}
    private struct SearchResponse: Decodable {
        let result: SearchPayload

        struct SearchPayload: Decodable {
            let code: Int?
            let result: SearchInner
        }

        struct SearchInner: Decodable {
            let word: SearchWord?
        }

        struct SearchWord: Decodable {
            let searchResult: [SearchHit]?
        }

        struct SearchHit: Decodable {
            let targetId: String
            let targetType: Int?
            let title: String?
            let excerpt: String?
            let excerptB: String?

            enum CodingKeys: String, CodingKey {
                case targetId, targetType, title, excerpt, excerptB
            }

            /// targetId 通常是字符串；个别情况下可能是数字，两种都接受。
            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                if let stringValue = try? container.decode(String.self, forKey: .targetId) {
                    targetId = stringValue
                } else {
                    targetId = String(try container.decode(Int.self, forKey: .targetId))
                }
                targetType = try? container.decode(Int.self, forKey: .targetType)
                title = try container.decodeIfPresent(String.self, forKey: .title)
                excerpt = try container.decodeIfPresent(String.self, forKey: .excerpt)
                excerptB = try container.decodeIfPresent(String.self, forKey: .excerptB)
            }
        }
    }

    /// 详情返回：{"result":{"result":[{word, details, subdetails, examples}],...}}
    /// 注意 result.result 是数组，取第 0 项。
    private struct WordDetailResponse: Decodable {
        let result: WordDetailPayload

        struct WordDetailPayload: Decodable {
            let result: [WordDetail]
            let code: Int?
        }

        struct WordDetail: Decodable {
            let word: WordInfo
            let details: [Detail]?
            let subdetails: [SubDetail]?
            let examples: [WordExampleJSON]?
        }

        struct WordInfo: Decodable {
            let spell: String?
            let pron: String?
            let romaji: String?
            let accent: String?
            let excerpt: String?
            let excerptB: String?
            let objectId: String?
        }

        struct Detail: Decodable {
            let title: String?
        }

        struct SubDetail: Decodable {
            let title: String?
        }

        struct WordExampleJSON: Decodable {
            let title: String?
            let trans: String?
        }
    }

    /// 发音返回：{"result":{"code":200,"result":{"url":"..."}}}。
    /// code 不是 200（如匿名调用的 100000006）或没有 url 时，视为拿不到音频。
    private struct TTSResponse: Decodable {
        let result: TTSPayload

        struct TTSPayload: Decodable {
            let code: Int?
            let result: TTSResult?
        }

        struct TTSResult: Decodable {
            let url: String?
        }
    }
}
