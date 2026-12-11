// AskAIView.swift
// 问AI页（Tab，放在「真题」和「我的」之间）：
// 在题目里选词点工具栏「问AI」，跳到这里，输入框预填选中的文本；
// 也可以直接在这里输入日文提问。AI 按内置的 N2 老师提示词回答。
// API、模型和密钥由用户在「我的」>「AI解析」里设置，没配好时会提示去设置。
// 对话只保留在本次打开期间，不存盘。

import SwiftUI

struct AskAIView: View {
    /// 弹层模式时传关闭回调：显示「关闭」按钮，点后关掉弹层；
    /// Tab 模式不传（nil），不显示关闭按钮。
    var onClose: (() -> Void)? = nil

    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var languageStore: LanguageStore

    @State private var inputText = ""
    @State private var turns: [AskAITurn] = []
    @State private var isSending = false
    @FocusState private var isInputFocused: Bool

    private struct AskAITurn: Identifiable {
        let id = UUID()
        let isUser: Bool
        let text: String
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !aiSettings.isConfigured {
                    notConfiguredBanner
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if turns.isEmpty {
                                emptyHint
                            }
                            ForEach(turns) { turn in
                                turnBubble(turn)
                                    .id(turn.id)
                            }
                            if isSending {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(languageStore.t("AI 思考中…"))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(Color(.systemGray6))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(16)
                    }
                    .onChange(of: turns.count) { _, _ in
                        if let last = turns.last {
                            withAnimation {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
                inputBar
            }
            .navigationTitle(languageStore.t("问AI"))
            .toolbar {
                // 弹层模式：右上角「关闭」，关掉回到原题；Tab 模式不显示。
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(languageStore.t("关闭")) { onClose() }
                    }
                }
            }
            .onAppear { consumePrefill() }
            .onChange(of: router.askAIPrefill) { _, _ in consumePrefill() }
        }
    }

    // MARK: - 未配置提示

    private var notConfiguredBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(languageStore.t("还没设置 AI：请先在「我的」>「AI解析」里填 API、模型和密钥。"))
                .font(.subheadline)
            Spacer()
            Button(languageStore.t("去设置")) {
                // 弹层模式：先关弹层再切到「我的」页，避免弹层盖在设置页上面。
                onClose?()
                router.selectedTab = 4
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
    }

    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(languageStore.t("askai.hintSheet"))
            Text(languageStore.t("也可以直接在这里输入要问的单词、短语或句子，AI 会按 N2 老师的方式讲解：读音、意思、用法、易混点和例句。"))
            Text(languageStore.t("AI 回答仅供参考，关键结论请以官方解析和词典为准。"))
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(12)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 消息气泡

    private func turnBubble(_ turn: AskAITurn) -> some View {
        HStack {
            if turn.isUser { Spacer(minLength: 40) }
            Text(turn.text)
                .font(.body)
                .padding(12)
                .background(turn.isUser ? Color.accentColor : Color(.systemGray6))
                .foregroundStyle(turn.isUser ? Color.white : Color.primary)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            if !turn.isUser { Spacer(minLength: 40) }
        }
    }

    // MARK: - 输入栏

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(languageStore.t("输入要问的日文或问题…"), text: $inputText, axis: .vertical)
                .lineLimit(1...5)
                .padding(10)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit { send() }
            Button(languageStore.t("发送")) { send() }
                .buttonStyle(.borderedProminent)
                .disabled(
                    inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || isSending)
        }
        .padding(12)
        .background(Color(.systemBackground))
    }

    // MARK: - 预填与发送

    /// 消费工具栏带过来的预填文本：填进输入框并聚焦，消费后清掉避免重复填入。
    private func consumePrefill() {
        guard let prefill = router.askAIPrefill, !prefill.isEmpty else { return }
        inputText = prefill
        router.askAIPrefill = nil
        isInputFocused = true
    }

    private func send() {
        let question = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isSending else { return }
        turns.append(AskAITurn(isUser: true, text: question))
        inputText = ""
        isInputFocused = false
        isSending = true
        Task {
            do {
                let answer = try await AIService.ask(question: question, settings: aiSettings)
                turns.append(AskAITurn(isUser: false, text: answer))
            } catch {
                turns.append(AskAITurn(isUser: false, text: languageStore.tf("askai.error", error.localizedDescription)))
            }
            isSending = false
        }
    }
}
