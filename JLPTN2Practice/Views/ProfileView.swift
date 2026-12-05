// ProfileView.swift
// 我的页：暂时留空，后期可能做账号登入。
// 目前只放版本信息，登入入口先以“即将上线”占位。

import SwiftUI

struct ProfileView: View {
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
}
