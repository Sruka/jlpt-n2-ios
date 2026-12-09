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
    你是一位 JLPT N2 日语老师，擅长用简体中文给中国学生讲解日语。
    用户会发来一段从 N2 练习题里选中的日文（可能是单词、短语或句子），请你：
    1. 给出读音（假名）和中文意思；
    2. 讲解用法和语感，指出易混点或近义词区别；
    3. 如果是句子，拆解语法结构；
    4. 给 1-2 个贴切的例句（带中文翻译）。
    回答用简体中文，简明扼要，重点突出，不要绕弯子。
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
                return "请先在「我的」>「AI解析」里设置 API、模型和密钥。"
            case .badURL:
                return "API 地址不对，请检查「我的」>「AI解析」里的 API 设置。"
            case .httpError(let code, let body):
                return "请求失败（\(code)）：\(body)"
            case .emptyResponse:
                return "AI 没有返回内容，请重试。"
            case .decodeError:
                return "返回内容解析失败，请检查 API 是否为 OpenAI 兼容格式。"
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
