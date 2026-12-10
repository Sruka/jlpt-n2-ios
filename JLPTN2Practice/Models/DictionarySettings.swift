// DictionarySettings.swift
// 选词查词用的词典选择（「我的」>「词典」）：Moji 辞书 或 Apple 自带词典。
// 首次启动时的默认值：系统语言不是简体中文 → Apple 词典；
// 是简体中文 → Moji 辞书（Moji 是中日词典，对中文用户查日语最顺手）。
// 选择存在 UserDefaults（dictionary.choice），改完立即生效。
// UIKit 侧（MarkableTextView 工具栏）不走 EnvironmentObject，
// 用静态方法 currentChoice() 直接读 UserDefaults。

import Foundation
import SwiftUI

enum DictionaryChoice: String, CaseIterable {
    case moji   // Moji 辞书
    case apple  // Apple 自带词典（UIReferenceLibraryViewController）

    /// 选择器里显示的名字（走多语言字典）。
    var displayName: String {
        switch self {
        case .moji: return LanguageStore.localized("Moji 辞书")
        case .apple: return LanguageStore.localized("Apple 词典")
        }
    }
}

final class DictionarySettings: ObservableObject {
    static let storageKey = "dictionary.choice"

    /// 当前选择的词典；改动后写入 UserDefaults 并触发重绘。
    @Published var choice: DictionaryChoice {
        didSet {
            UserDefaults.standard.set(choice.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.storageKey),
           let saved = DictionaryChoice(rawValue: raw) {
            choice = saved
        } else {
            // 首次启动：按系统语言定默认值，并存下来（以后不再自动改）。
            choice = Self.defaultChoice()
            UserDefaults.standard.set(choice.rawValue, forKey: Self.storageKey)
        }
    }

    /// 首次启动的默认值：系统语言不是简体中文 → Apple 词典；是简体中文 → Moji。
    static func defaultChoice() -> DictionaryChoice {
        systemIsSimplifiedChinese ? .moji : .apple
    }

    /// 系统语言是不是简体中文（zh-Hans / zh-CN / zh-SG）。
    static var systemIsSimplifiedChinese: Bool {
        guard let first = Locale.preferredLanguages.first else { return false }
        return first.hasPrefix("zh-Hans") || first == "zh-CN" || first == "zh-SG"
    }

    /// UIKit 侧（MarkableTextView）用的当前选择：直接读 UserDefaults，
    /// 没存过时按首次启动默认值算并存下来，与 ObservableObject 保持一致。
    static func currentChoice() -> DictionaryChoice {
        if let raw = UserDefaults.standard.string(forKey: storageKey),
           let saved = DictionaryChoice(rawValue: raw) {
            return saved
        }
        let def = defaultChoice()
        UserDefaults.standard.set(def.rawValue, forKey: storageKey)
        return def
    }
}
