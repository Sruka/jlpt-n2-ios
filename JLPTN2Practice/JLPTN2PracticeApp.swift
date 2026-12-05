// JLPTN2PracticeApp.swift
// JLPT N2 每日练习：每天 10 题（5+5，约 15 分钟）的常态化练习。
// 数据全部只存本机（SwiftData）；题库启动时从远程拉取，失败时静默用缓存或内置题库兜底。

import SwiftUI
import SwiftData

@main
struct JLPTN2PracticeApp: App {
    @StateObject private var bankStore = BankStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bankStore)
        }
        .modelContainer(for: [AnswerRecord.self, MarkRecord.self])
    }
}
