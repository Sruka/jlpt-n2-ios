// ContentView.swift
// 根视图：TabView（今日 / 错题）。历史记录在今日页内。

import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem {
                    Label("今日", systemImage: "sun.max.fill")
                }
            MistakesView()
                .tabItem {
                    Label("错题", systemImage: "xmark.circle.fill")
                }
        }
    }
}
