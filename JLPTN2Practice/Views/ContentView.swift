// ContentView.swift
// 根视图：TabView（今日 / 错题 / 真题 / 问AI / 我的）。历史记录在今日页内。
// selectedTab 由 HomeView 的“去复习错题”按钮共用，放在 AppRouter 里
// （EnvironmentObject），子视图都能切 Tab；题目卡片的「问AI」
// 不再切 Tab，改开底部弹层（见 QuestionCardView）。
// 「错题」Tab 有错题数角标（每日练习 + 真题都算），有错题时才显示。

import SwiftUI
import SwiftData

struct ContentView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @Query private var allAnswers: [AnswerRecord]

    /// 错题数（每日题库 + 真题都算，已移出的不算），用于错题 Tab 角标。
    private var wrongCount: Int {
        let byID = QuestionBank.merged([bankStore.bank, papersStore.bank]).questionByID
        return PracticeStats.wrongAnswers(
            answers: allAnswers, questionByID: byID,
            excluding: archive.archivedIDs).count
    }

    var body: some View {
        TabView(selection: $router.selectedTab) {
            HomeView(selectedTab: $router.selectedTab)
                .tabItem {
                    Label(languageStore.t("今日"), systemImage: "sun.max.fill")
                }
                .tag(0)
            mistakesTab
            PastPapersView()
                .tabItem {
                    Label(languageStore.t("真题"), systemImage: "doc.text.fill")
                }
                .tag(2)
            AskAIView()
                .tabItem {
                    Label(languageStore.t("问AI"), systemImage: "sparkles")
                }
                .tag(3)
            ProfileView()
                .tabItem {
                    Label(languageStore.t("我的"), systemImage: "person.fill")
                }
                .tag(4)
        }
    }

    @ViewBuilder
    private var mistakesTab: some View {
        if wrongCount > 0 {
            MistakesView()
                .tabItem {
                    Label(languageStore.t("错题"), systemImage: "xmark.circle.fill")
                }
                .tag(1)
                .badge(wrongCount)
        } else {
            MistakesView()
                .tabItem {
                    Label(languageStore.t("错题"), systemImage: "xmark.circle.fill")
                }
                .tag(1)
        }
    }
}
