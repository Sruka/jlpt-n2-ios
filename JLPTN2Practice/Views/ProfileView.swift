// ProfileView.swift
// 我的页：账号登入后期再做，目前先放版本信息与手动同步题库。
// 手动同步：立即从 GitHub 拉取最新题库（不受 6 小时自动刷新节流限制），
// 并显示本次同步的结果。

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var bankStore: BankStore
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
                        Text("当前题库")
                        Spacer()
                        Text("共 \(bankStore.bank.sets.count) 套 · \(bankStore.bank.questions.count) 题")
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
        let result = await bankStore.refreshFromRemote()
        isSyncing = false
        switch result {
        case .updated(let sets, let questions):
            syncMessage = "已更新到 \(sets) 套 · \(questions) 题。"
        case .unchanged:
            syncMessage = "已是最新，无需更新。"
        case .failed:
            syncMessage = "同步失败，请检查网络后重试。"
        }
    }
}
