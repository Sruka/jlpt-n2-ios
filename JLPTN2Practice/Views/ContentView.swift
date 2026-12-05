// ContentView.swift
// 根视图：TabView（今日 / 错题 / 真题 / 我的）。历史记录在今日页内。
// selectedTab 由 HomeView 的“去复习错题”按钮用来切到错题页。

import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("今日", systemImage: "sun.max.fill")
                }
                .tag(0)
            MistakesView()
                .tabItem {
                    Label("错题", systemImage: "xmark.circle.fill")
                }
                .tag(1)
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
}
