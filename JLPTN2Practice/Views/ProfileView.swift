// ProfileView.swift
// 我的页：账号登入后期再做，目前先放版本信息与手动同步题库。
// 手动同步：一次点按同时同步每日题库和真题（不受 6 小时自动刷新节流限制），
// 并分别显示本次同步的结果。

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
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
