// ReadingSettings.swift
// 阅读字号与行距：做题页文章 / 题干 / 解析的显示设置。
// 字号是相对缩放（0.85–1.30，默认 1.0），行距是额外行间距（0–12pt，默认 2）。
// 存在 UserDefaults（reading.fontScale / reading.lineSpacing），改完立即生效。
// 做题页右上角「字号」按钮打开设置面板；教科书体本身已跟随 Dynamic Type，
// 这里的缩放是在此基础上的相对调整。

import Foundation
import SwiftUI

final class ReadingSettings: ObservableObject {
    static let fontScaleKey = "reading.fontScale"
    static let lineSpacingKey = "reading.lineSpacing"

    /// 字号缩放（相对标准字号），范围 0.85–1.30。
    @Published var fontScale: Double {
        didSet {
            UserDefaults.standard.set(fontScale, forKey: Self.fontScaleKey)
        }
    }

    /// 额外行距（pt），范围 0–12。
    @Published var lineSpacing: Double {
        didSet {
            UserDefaults.standard.set(lineSpacing, forKey: Self.lineSpacingKey)
        }
    }

    init() {
        let scale = UserDefaults.standard.object(forKey: Self.fontScaleKey) as? Double ?? 1.0
        self.fontScale = min(max(scale, 0.85), 1.30)
        let spacing = UserDefaults.standard.object(forKey: Self.lineSpacingKey) as? Double ?? 2
        self.lineSpacing = min(max(spacing, 0), 12)
    }

    /// 按当前字号缩放后的字体（传入的教科书体已含 Dynamic Type 缩放，
    /// 这里只做相对缩放）。
    func scaledFont(_ base: UIFont) -> UIFont {
        base.withSize(base.pointSize * fontScale)
    }

    /// 当前行距（CGFloat，MarkableTextView 用）。
    var lineSpacingValue: CGFloat { CGFloat(lineSpacing) }
}
