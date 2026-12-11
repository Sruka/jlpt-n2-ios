// AskAIStore.swift
// 问 AI 的共享对话状态：弹层（题目里工具栏「问AI」打开）和 Tab（「问AI」页）
// 共用同一份对话。之前对话存在 AskAIView 的 @State 里，每实例一份，
// 弹层每次打开都是新实例，问完关掉对话就丢了，Tab 里也看不到。
// 现在对话和发送状态都放在这里（App 级 @EnvironmentObject），
// 关弹层不丢，弹层和 Tab 互通。只保留在本次打开期间，不存盘。

import Foundation
import SwiftUI

/// 一轮问答（用户提问 / AI 回答）。
struct AskAITurn: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
}

@MainActor
final class AskAIStore: ObservableObject {
    @Published var turns: [AskAITurn] = []
    @Published var isSending = false

    /// 发送一问：把用户提问和 AI 回答都记进共享对话。
    /// settings 和 languageStore 由调用方传（报错文案要按当前语言翻译）。
    func send(question: String, settings: AISettings, languageStore: LanguageStore) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        turns.append(AskAITurn(isUser: true, text: trimmed))
        isSending = true
        Task {
            do {
                let answer = try await AIService.ask(question: trimmed, settings: settings)
                turns.append(AskAITurn(isUser: false, text: answer))
            } catch {
                turns.append(AskAITurn(isUser: false, text: languageStore.tf("askai.error", error.localizedDescription)))
            }
            isSending = false
        }
    }
}
