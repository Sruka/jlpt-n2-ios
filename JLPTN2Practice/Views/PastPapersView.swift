// PastPapersView.swift
// 真题页：历年真题的入口。内容（套卷）由用户发来后拆分导入，
// 数据与每日题库一样放在 GitHub 仓库的 JSON 里、由应用远程拉取，
// 结构与 Question 相同（另加套卷标识，如 2024-07）。
// 目前还没有任何真题，先显示空状态。

import SwiftUI

struct PastPapersView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("还没有真题", systemImage: "doc.text")
            } description: {
                Text("把真题发给我，我拆分题目后导入这里，\n就能按套卷刷了。")
            }
            .navigationTitle("真题")
        }
    }
}
