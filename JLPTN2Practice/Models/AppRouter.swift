// AppRouter.swift
// 全局导航状态：Tab 切换 + 问AI预填文本。
// 工具栏「问AI」要从题目卡片里跳到问AI页并预填选中文本，
// Tab 的选中态在 ContentView，所以用一个 EnvironmentObject 在中间传。

import SwiftUI
import Combine

final class AppRouter: ObservableObject {
    /// 当前选中的 Tab（与 ContentView 的 TabView tag 对应）：
    /// 0 今日、1 错题、2 真题、3 问AI、4 我的。
    @Published var selectedTab = 0
    /// 问AI页输入框的预填文本；AskAIView 消费后清掉，避免重复填入。
    @Published var askAIPrefill: String?

    /// 从选词工具栏跳到问AI页，输入框预填选中的文本。
    func askAI(with text: String) {
        askAIPrefill = text
        selectedTab = 3
    }
}
