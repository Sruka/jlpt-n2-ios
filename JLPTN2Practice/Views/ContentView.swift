// ContentView.swift
// 根视图：TabView（今日 / 错题 / 真题 / 我的）。历史记录在今日页内。
// selectedTab 由 HomeView 的“去复习错题”按钮用来切到错题页。
// 「错题」Tab 有错题数角标（每日练习 + 真题都算），有错题时才显示。

import SwiftUI
import SwiftData

struct ContentView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @Query private var allAnswers: [AnswerRecord]

    @State private var selectedTab = 0

    /// 错题数（每日题库 + 真题都算），用于错题 Tab 角标。
    private var wrongCount: Int {
        let byID = QuestionBank.merged([bankStore.bank, papersStore.bank]).questionByID
        return PracticeStats.wrongAnswers(answers: allAnswers, questionByID: byID).count
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("今日", systemImage: "sun.max.fill")
                }
                .tag(0)
            mistakesTab
            PastPapersView()
                .tabItem {
                    Label("真题", systemImage: "doc.text.fill")
                }
                .tag(2)
            ProfileView()
                .tabItem {
                    Label("我的", systemImage: "person.fill")
                }
                .tag(3)
        }
    }

    @ViewBuilder
    private var mistakesTab: some View {
        if wrongCount > 0 {
            MistakesView()
                .tabItem {
                    Label("错题", systemImage: "xmark.circle.fill")
                }
                .tag(1)
                .badge(wrongCount)
        } else {
            MistakesView()
                .tabItem {
                    Label("错题", systemImage: "xmark.circle.fill")
                }
                .tag(1)
        }
    }
}
