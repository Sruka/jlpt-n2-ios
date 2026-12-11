// JLPTN2PracticeApp.swift
// JLPT N2 每日练习：每天 10 题（5+5，约 15 分钟）的常态化练习。
// 数据全部只存本机（SwiftData）；题库在启动 / 回到前台时从远程拉取，
// 失败时静默用缓存或内置题库兜底，GitHub 连不上时弹提示。
// SwiftData 容器用 AppMigrationPlan（VersionedSchema v1）创建；
// 创建失败时降级为内存库并弹提示，引导用户导入备份恢复，绝不直接崩溃。
// 注意：下次改 SwiftData 模型（新增 / 删除 / 改名属性）之前，
// 先加 V2 + MigrationStage，不要直接改 V1。

import SwiftUI
import SwiftData

@main
struct JLPTN2PracticeApp: App {
    @StateObject private var bankStore = BankStore()
    @StateObject private var papersStore = PastPapersStore()
    @StateObject private var router = AppRouter()
    @StateObject private var aiSettings = AISettings()
    @StateObject private var askAIStore = AskAIStore()
    @StateObject private var archive = MistakeArchive()
    @StateObject private var languageStore = LanguageStore()
    @StateObject private var dictionarySettings = DictionarySettings()
    @StateObject private var readingSettings = ReadingSettings()
    @Environment(\.scenePhase) private var scenePhase

    private let container: ModelContainer
    @State private var showContainerFallbackAlert = false
    @State private var showGitHubUnreachableAlert = false

    init() {
        if let container = try? ModelContainer(
            for: AnswerRecord.self, MarkRecord.self,
            migrationPlan: AppMigrationPlan.self) {
            self.container = container
            self._showContainerFallbackAlert = State(initialValue: false)
        } else {
            // 本机数据库打不开（损坏 / 迁移失败）：降级为内存库，
            // App 能继续打开做题，只是记录不保存；弹提示引导用户恢复。
            print("[App] 数据库打不开，降级为内存库")
            let config = ModelConfiguration(isStoredInMemoryOnly: true)
            // 内存库不碰磁盘、不走迁移，创建不会失败。
            self.container = try! ModelContainer(
                for: AnswerRecord.self, MarkRecord.self, configurations: config)
            self._showContainerFallbackAlert = State(initialValue: true)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bankStore)
                .environmentObject(papersStore)
                .environmentObject(router)
                .environmentObject(aiSettings)
                .environmentObject(askAIStore)
                .environmentObject(archive)
                .environmentObject(languageStore)
                .environmentObject(dictionarySettings)
                .environmentObject(readingSettings)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task {
                            let daily = await bankStore.refreshIfStale()
                            let papers = await papersStore.refreshIfStale()
                            // 任一库确认 GitHub 连不上时弹一次提示；
                            // 其它失败（校验、缩水、一般网络）保持静默。
                            if daily == .githubUnreachable || papers == .githubUnreachable {
                                showGitHubUnreachableAlert = true
                            }
                        }
                    }
                }
                .alert(languageStore.t("本机数据库打不开"), isPresented: $showContainerFallbackAlert) {
                    Button(languageStore.t("知道了"), role: .cancel) {}
                } message: {
                    Text(languageStore.t("已临时用内存模式运行：做题记录与标记不会保存。重装 App 后，可在「我的」页导入备份恢复。"))
                }
                .alert(languageStore.t("无法连接到 GitHub"), isPresented: $showGitHubUnreachableAlert) {
                    Button(languageStore.t("知道了"), role: .cancel) {}
                } message: {
                    Text(languageStore.t("国内网络有时无法直接访问 GitHub，可以稍后再试或换个网络。题库仍用上次更新的版本。"))
                }
        }
        .modelContainer(container)
    }
}
