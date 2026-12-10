// AIService.swift
// AI 解析：用户在「我的」>「AI解析」里自己设置 API、模型和密钥，
// 在题目里选词点工具栏「问AI」，跳到问AI页提问。
// API 是 OpenAI 兼容的 chat completions 接口（/chat/completions），
// 密钥存在钥匙串（Keychain），不在 UserDefaults 明文存；
// API 地址和模型存在 UserDefaults（@AppStorage）。
// 系统提示词由 App 内置，用户不用自己写。

import Foundation
import Security
import SwiftUI

// MARK: - 钥匙串（只存 API 密钥）

enum KeychainHelper {
    static func save(_ value: String, forKey key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func read(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - AI 设置

final class AISettings: ObservableObject {
    /// API 地址（OpenAI 兼容 base URL，如 https://api.openai.com/v1）。
    @AppStorage("ai.baseURL") var baseURL: String = "https://api.openai.com/v1"
    /// 模型名，如 gpt-4o-mini（用户按自己的 API 提供商填）。
    @AppStorage("ai.model") var model: String = "gpt-4o-mini"

    static let keychainKey = "ai.apiKey"

    /// API 密钥：存在钥匙串，改动即写回；清空即删除。
    @Published var apiKey: String {
        didSet {
            if apiKey.isEmpty {
                KeychainHelper.delete(forKey: Self.keychainKey)
            } else {
                KeychainHelper.save(apiKey, forKey: Self.keychainKey)
            }
        }
    }

    init() {
        self.apiKey = KeychainHelper.read(forKey: Self.keychainKey) ?? ""
    }

    /// 三项都填了才算配好，没配好时问AI页会提示去「我的」>「AI解析」设置。
    var isConfigured: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - AI 请求

enum AIService {
    /// 系统提示词（App 内置）：JLPT N2 日语老师，用简体中文讲解用户选中的日文。
    /// 用户只管在「我的」>「AI解析」里填 API、模型和密钥，不用自己写提示词。
    static let systemPrompt = """
    你是一位经验丰富的 JLPT N2 日语老师，熟悉 N2 考试的出题方式、高频考点和中国学生常犯的错误，擅长用简体中文把日语讲透。
    用户会发来一段从 N2 练习题里选中的日文（单词、短语、句子或语法点），也可能接着追问。请按下面的方式回答：

    一、先判断输入是什么，再按对应结构讲
    1. 单词/短语
       - 读音（假名，标注重音更好）、词性、中文意思；先讲它在这道题语境里的具体含义，不要只给词典释义。
       - 讲清用法和语感：正式还是口语、书面还是日常、褒义还是贬义。
       - 列出 1-2 个 N2 常考的近义词，讲清区别：什么时候用这个词、什么时候用那个词，不要只说“意思相近”。
       - 指出常见误用、固定搭配（常跟什么连用、不能跟什么连用）。
    2. 句子
       - 先给整句的中文翻译，再拆解语法结构（主谓、修饰关系、关键语法点）。
       - 讲清句中难词、固定搭配和语气。
       - 指出这句话在 N2 里常考的点（比如某个语法、某个易混词）。
    3. 语法点
       - 讲清接续（前面接什么形式：动词什么形、名词+什么）、意思、语感。
       - 和 1-2 个近义语法对比，讲清区别和使用场景。
       - 给 1-2 个例句。

    二、回答格式要求
    - 全程用简体中文回答，日文一律标注假名读音。
    - 结构清晰，用小标题分段，重点加粗或单独成行，不要写成一大段。
    - 每个讲解配 1-2 个贴切的例句，例句带中文翻译，例句尽量贴近 N2 真题语境。
    - 遇到敬语、授受关系、接续、副词辨析等 N2 高频考点，要特别点出来。
    - 用户追问时，继续用同样的方式回答，保持上下文连贯。

    三、准确性要求
    - 不确定的地方要明说“不确定”，不要编造读音、意思或用法。
    - 不要讲和这段日文无关的内容，不要跑题。
    - 简明扼要，重点突出，不要绕弯子；一般回答控制在 300 字以内，复杂语法可适当放宽。
    """

    struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let temperature: Double
    }

    struct ChatResponse: Codable {
        struct Choice: Codable {
            struct Message: Codable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    enum AIError: LocalizedError {
        case notConfigured
        case badURL
        case httpError(Int, String)
        case emptyResponse
        case decodeError

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return LanguageStore.localized("ai.error.notConfigured")
            case .badURL:
                return LanguageStore.localized("ai.error.badURL")
            case .httpError(let code, let body):
                return LanguageStore.localizedFormat("ai.error.http", code, body)
            case .emptyResponse:
                return LanguageStore.localized("ai.error.empty")
            case .decodeError:
                return LanguageStore.localized("ai.error.decode")
            }
        }
    }

    /// 发一次提问：系统提示词 + 用户问题，走 OpenAI 兼容的 /chat/completions。
    static func ask(question: String, settings: AISettings) async throws -> String {
        guard settings.isConfigured else { throw AIError.notConfigured }
        var base = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/chat/completions") else { throw AIError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Bearer \(settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))",
            forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        let body = ChatRequest(
            model: settings.model.trimmingCharacters(in: .whitespacesAndNewlines),
            messages: [
                ChatMessage(role: "system", content: systemPrompt),
                ChatMessage(role: "user", content: question),
            ],
            temperature: 0.3)
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.decodeError }
        guard (200..<300).contains(http.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpError(http.statusCode, String(bodyText.prefix(200)))
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw AIError.emptyResponse }
        return content
    }
}
