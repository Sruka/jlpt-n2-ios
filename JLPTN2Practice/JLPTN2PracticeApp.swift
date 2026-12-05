// JLPTN2PracticeApp.swift
// JLPT N2 每日练习：每天 10 题（5+5，约 15 分钟）的常态化练习。
// 数据全部只存本机（SwiftData）；题库在启动 / 回到前台时从远程拉取，
// 失败时静默用缓存或内置题库兜底。
// 注意：下次改 SwiftData 模型（新增 / 删除 / 改名属性）之前，
// 先加 VersionedSchema + SchemaMigrationPlan；容器创建失败时不要直接崩，
// 应降级为内存库并提示用户（目前 .modelContainer(for:) 失败会直接崩溃）。

import SwiftUI
import SwiftData

@main
struct JLPTN2PracticeApp: App {
    @StateObject private var bankStore = BankStore()
    @StateObject private var papersStore = PastPapersStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bankStore)
                .environmentObject(papersStore)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task {
                            await bankStore.refreshIfStale()
                            await papersStore.refreshIfStale()
                        }
                    }
                }
        }
        .modelContainer(for: [AnswerRecord.self, MarkRecord.self])
    }
}
