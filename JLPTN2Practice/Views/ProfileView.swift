// ProfileView.swift
// 我的页：账号登入后期再做，目前先放版本信息、手动同步题库与 AI 解析设置。
// 手动同步：一次点按同时同步每日题库和真题（不受 6 小时自动刷新节流限制），
// 并分别显示本次同步的结果。
// AI 解析：用户自己填 OpenAI 兼容的 API、模型和密钥，
// 密钥存在钥匙串（Keychain），API 地址和模型存在 UserDefaults；
// 配好后在题目里选词点工具栏「问AI」即可提问。

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var archive: MistakeArchive
    @State private var isSyncing = false
    @State private var syncMessage: String?

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("账号") {
                    HStack {
                        Label("登录账号", systemImage: "person.crop.circle")
                        Spacer()
                        Text("即将上线")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("错题") {
                    NavigationLink {
                        ArchivedMistakesView()
                    } label: {
                        HStack {
                            Label("以往错题", systemImage: "archivebox")
                            Spacer()
                            Text("\(archive.archivedIDs.count) 道")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("AI解析") {
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(aiSettings.isConfigured ? "已配置" : "未配置")
                            .foregroundStyle(aiSettings.isConfigured ? .green : .secondary)
                    }
                    HStack {
                        Text("API")
                        TextField("https://api.openai.com/v1", text: $aiSettings.baseURL)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                    }
                    HStack {
                        Text("模型")
                        TextField("gpt-4o-mini", text: $aiSettings.model)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    HStack {
                        Text("密钥")
                        SecureField("API Key", text: $aiSettings.apiKey)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Text("API 须为 OpenAI 兼容格式（/chat/completions）。密钥只存在本机钥匙串，不会上传到题库或任何服务器。配好后，在题目里选中日文点工具栏「问AI」即可提问。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("题库同步") {
                    HStack {
                        Text("每日题库")
                        Spacer()
                        Text("共 \(bankStore.bank.sets.count) 套 · \(bankStore.bank.questions.count) 题")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("真题")
                        Spacer()
                        Text("共 \(papersStore.bank.sets.count) 套 · \(papersStore.bank.questions.count) 题")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("来源")
                        Spacer()
                        Text(bankStore.source.label)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await syncNow() }
                    } label: {
                        HStack {
                            Label("立即同步", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if isSyncing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncing)
                    if let syncMessage {
                        Text(syncMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("题库")
                        Spacer()
                        Text("GitHub 远程同步")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("我的")
        }
    }

    private func syncNow() async {
        isSyncing = true
        syncMessage = nil
        async let daily = bankStore.refreshFromRemote()
        async let papers = papersStore.refreshFromRemote()
        let (dailyResult, papersResult) = await (daily, papers)
        isSyncing = false
        syncMessage = "每日题库：\(dailyResult.message)\n真题：\(papersResult.message)"
    }
}
