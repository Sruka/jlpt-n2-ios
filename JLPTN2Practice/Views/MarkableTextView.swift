// MarkableTextView.swift
// 可标记文本：UITextView 原生选词（双击选词、拖动手柄扩展，日文按原生 tokenizer 分词），
// 不用自定义扩展按钮。选中后在选区上方弹出小工具栏：高亮 / 划线 / Moji辞書 / 问AI；
// 点一下已标记的文字弹出：改成划线（或改成高亮）/ 取消标记。
// 工具栏没有关闭按钮，点工具栏以外的地方即可关闭（window 上的点按手势）。
// 系统复制/粘贴菜单一律屏蔽。标记按 UTF-16 字符偏移保存，同种重叠合并，
// 高亮（黄底）与划线（红线）可叠加在同一段文字上。
// “可选中”和“可标记”是分开的：回顾模式（allowMarking = false）也能选词，
// 只是工具栏只显示「Moji辞書」「问AI」，不显示高亮/划线，复习时也能查词。
// 显示解析时，keyHighlightText 会把解析引用的关键句在文章/题干里标成淡蓝底。

import SwiftUI
import UIKit

// MARK: - SwiftUI 包装

struct MarkableTextView: UIViewRepresentable {
    let text: String
    let font: UIFont
    let marks: [TextMark]
    /// 文本颜色（默认 label；解析区用 secondary，与原来纯 Text 的灰色一致）。
    var textColor: UIColor = .label
    /// 关键句高亮文本（显示解析时用）：解析引用的关键句，在文章/题干里标淡蓝底；
    /// 为 nil 时不标。只在解析显示时由上层传入。
    var keyHighlightText: String? = nil
    /// 是否允许高亮/划线（练习模式 true；回顾模式 false，只允许选词查 Moji）。
    /// 选词本身始终可用，不受这个开关影响。
    var allowMarking: Bool = true
    /// 额外行距（pt，阅读设置里调；默认 0 不加）。
    var lineSpacing: CGFloat = 0
    var onMarksChanged: (([TextMark]) -> Void)?
    /// 点工具栏「Moji辞書」时回调选中的词（上层弹出查词卡片）；
    /// 为 nil 时直接走原来的跳转逻辑（打开 Moji App/网页）。
    var onMojiLookup: ((String) -> Void)?
    /// 点工具栏「问AI」时回调选中的文本（上层跳到问AI页，输入框预填该文本）；
    /// 为 nil 时不显示「问AI」按钮。
    var onAskAI: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MarkableTextViewInternal {
        let textView = MarkableTextViewInternal()
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        // 选词时不显示苹果 AI 书写工具按钮（只留我们自己的高亮/划线/Moji 工具栏）
        textView.writingToolsBehavior = .none
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = context.coordinator
        context.coordinator.textView = textView
        return textView
    }

    func updateUIView(_ uiView: MarkableTextViewInternal, context: Context) {
        uiView.onMarksChanged = onMarksChanged
        uiView.onMojiLookup = onMojiLookup
        uiView.onAskAI = onAskAI
        uiView.apply(text: text, font: font, marks: marks, allowMarking: allowMarking, textColor: textColor, keyHighlightText: keyHighlightText, lineSpacing: lineSpacing)
    }

    /// 关键：UITextView（isScrollEnabled = false）默认按内容固有尺寸上报宽度，
    /// 未布局时文本会按单行展开，导致整张卡片比屏幕宽、左右被裁。
    /// 这里按 SwiftUI 给定的宽度换行量高度，强制宽度等于可用宽度。
    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: MarkableTextViewInternal, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else {
            return nil
        }
        let originalWidth = uiView.frame.width
        uiView.frame.size.width = width
        uiView.layoutIfNeeded()
        let fitting = uiView.sizeThatFits(
            CGSize(width: width, height: .greatestFiniteMagnitude))
        uiView.frame.size.width = originalWidth
        return CGSize(width: width, height: max(fitting.height, 0))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        weak var textView: MarkableTextViewInternal?

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let internalView = textView as? MarkableTextViewInternal,
                  !internalView.suppressSelectionHandling
            else { return }
            let selection = textView.selectedRange
            if selection.length > 0 {
                internalView.showSelectionToolbar()
            } else if internalView.allowMarking,
                      let mark = internalView.mark(at: selection.location) {
                internalView.showMarkToolbar(for: mark)
            } else {
                internalView.hideToolbar()
            }
        }
    }
}

// MARK: - 字体 / 颜色辅助

extension UIFont {
    /// 日文教科书体（Klee One，应用内嵌的免费开源字体；若字体文件缺失则回退系统字体）。
    static var japaneseRegular: UIFont {
        let base = UIFont.preferredFont(forTextStyle: .body)
        guard let custom = UIFont(name: "KleeOne-Regular", size: base.pointSize) else {
            return base
        }
        return UIFontMetrics.default.scaledFont(for: custom)
    }

    /// 日文教科书体粗体（Klee One SemiBold，用于题干）。
    static var japaneseBold: UIFont {
        let base = UIFont.preferredFont(forTextStyle: .body)
        guard let custom = UIFont(name: "KleeOne-SemiBold", size: base.pointSize) else {
            guard let descriptor = base.fontDescriptor.withSymbolicTraits(.traitBold) else {
                return base
            }
            return UIFont(descriptor: descriptor, size: 0)
        }
        return UIFontMetrics.default.scaledFont(for: custom)
    }

    /// 题干字体：教科书体粗体（跟随 Dynamic Type）。
    static var questionStem: UIFont { japaneseBold }

    /// 文章 / 通知字体：教科书体常规粗细。
    static var questionPassage: UIFont { japaneseRegular }
}

extension Font {
    /// 日文教科书体（SwiftUI 侧，用于选项等纯日文文本；缺失时自动回退系统字体）。
    static var japaneseBody: Font {
        .custom("KleeOne-Regular", size: 17, relativeTo: .body)
    }

    /// 日文教科书体（按字号缩放）：选项字号跟随阅读设置里的字号缩放，
    /// 与 .japaneseBody 同基准（17pt）。
    static func japaneseBody(scaledBy scale: Double) -> Font {
        .custom("KleeOne-Regular", size: 17 * scale, relativeTo: .body)
    }
}

extension UIColor {
    /// 高亮底色：黄色半透明。深色模式下用较低的透明度，
    /// 让黄色在深底上呈暗金色，保证白色文字的对比度；
    /// 浅色模式用 0.5，黄色更明显。
    static var markHighlight: UIColor {
        UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.systemYellow.withAlphaComponent(0.35)
                : UIColor.systemYellow.withAlphaComponent(0.5)
        }
    }

    /// 关键句底色（解析显示时高亮文章里的关键句）：淡蓝底，
    /// 与用户的高亮黄区分开；用户标记盖在上面时以用户标记为准。
    static var keyHighlight: UIColor {
        UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.systemBlue.withAlphaComponent(0.3)
                : UIColor.systemBlue.withAlphaComponent(0.18)
        }
    }
}

extension TextMark {
    /// 把新标记并入已有列表：同种重叠（含相邻）合并成一段；不同种保留叠加。
    /// 合并后范围若超出新选区，选中文本不再对应整个范围，文本锚点置空，
    /// 该标记退回按偏移渲染（否则渲染时会按旧文本搜到较小的范围，只显示一部分）。
    static func merging(_ newMark: TextMark, into marks: [TextMark]) -> [TextMark] {
        var merged = newMark
        var kept: [TextMark] = []
        for mark in marks {
            if mark.kind == newMark.kind,
               mark.start <= merged.end, mark.end >= merged.start {
                merged = TextMark(
                    start: min(mark.start, merged.start),
                    end: max(mark.end, merged.end),
                    kind: merged.kind,
                    selectedText: merged.selectedText)
                if merged.start < newMark.start || merged.end > newMark.end {
                    merged.selectedText = nil
                }
            } else {
                kept.append(mark)
            }
        }
        kept.append(merged)
        return kept.sorted { $0.start < $1.start }
    }
}

// MARK: - UITextView 子类

final class MarkableTextViewInternal: UITextView {
    var onMarksChanged: (([TextMark]) -> Void)?
    var onMojiLookup: ((String) -> Void)?
    var onAskAI: ((String) -> Void)?
    /// 是否允许高亮/划线（回顾模式 false，只允许选词查 Moji）。
    var allowMarking = true
    var suppressSelectionHandling = false

    /// Moji 查词的选词长度上限：超过这么多字，Moji 接口查不到，
    /// 只取选区里的第一个词查（见 requestMojiLookup）。
    private static let mojiMaxWordLength = 10

    private(set) var currentMarks: [TextMark] = []
    private var currentText = ""
    private var currentFont: UIFont = .questionPassage
    private var currentTextColor: UIColor = .label
    /// 关键句高亮文本（显示解析时用），见 MarkableTextView.keyHighlightText。
    private var currentKeyHighlightText: String?
    /// 额外行距（pt）。
    private var currentLineSpacing: CGFloat = 0
    private var lastSignature = ""

    private var toolbarView: UIView?
    private var toolbarStack: UIStackView?
    /// 外层 ScrollView 的 contentOffset 观察（工具栏挂到 window 上后，
    /// 滚动时文本会移走，工具栏要跟着消失；iOS 原生选词菜单也是滚动即消失）。
    private var scrollObservation: NSKeyValueObservation?
    /// 点工具栏以外关闭工具栏的手势（挂在 window 上，工具栏显示时才加）。
    private var outsideTapRecognizer: UITapGestureRecognizer?

    deinit {
        scrollObservation?.invalidate()
        stopObservingOutsideTap()
        toolbarView?.removeFromSuperview()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 文本框离开 window（切页 / 关卡片）时，挂在 window 上的工具栏也要清掉，
        // 否则会飘在别的页面上。
        if window == nil {
            hideToolbar()
            toolbarView?.removeFromSuperview()
        }
    }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    // 字号 / 深浅色变化时强制重建属性文本。
    // 注：traitCollectionDidChange 在 iOS 17+ 已弃用（仅警告），registerForTraitChanges
    // 的 UITraitChangeHandler 类型在本工程的 SDK 下无法解析，故保留旧方法。
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        lastSignature = ""
        applyCurrentAttributes()
    }

    // 屏蔽系统复制 / 粘贴 / 查找等菜单（返回 false → 菜单无可用项，不弹出）。
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        false
    }

    // MARK: 内容应用

    func apply(text: String, font: UIFont, marks: [TextMark], allowMarking: Bool, textColor: UIColor = .label, keyHighlightText: String? = nil, lineSpacing: CGFloat = 0) {
        self.allowMarking = allowMarking
        // 选词始终可用（回顾模式也能选词查 Moji），只看 allowMarking 决定
        // 工具栏里有没有高亮/划线。
        self.isSelectable = true
        let signature = [
            text,
            marks.map { "\($0.start)-\($0.end)-\($0.kind.rawValue)" }.joined(separator: ","),
            font.fontName,
            String(format: "%.1f", font.pointSize),
            String(textColor.hashValue),
            keyHighlightText ?? "",
            String(format: "%.1f", lineSpacing),
            allowMarking ? "mark" : "lookup",
        ].joined(separator: "|")
        guard signature != lastSignature else { return }
        lastSignature = signature
        currentText = text
        currentFont = font
        currentTextColor = textColor
        currentKeyHighlightText = keyHighlightText
        currentLineSpacing = lineSpacing
        currentMarks = marks
        applyCurrentAttributes()
    }

    private func applyCurrentAttributes() {
        let previousSelection = selectedRange
        suppressSelectionHandling = true
        attributedText = buildAttributedString()
        let length = (currentText as NSString).length
        if previousSelection.location <= length {
            selectedRange = NSRange(
                location: previousSelection.location,
                length: min(previousSelection.length, length - previousSelection.location))
        }
        suppressSelectionHandling = false
    }

    private func buildAttributedString() -> NSAttributedString {
        var base: [NSAttributedString.Key: Any] = [
            .font: currentFont,
            .foregroundColor: currentTextColor,
        ]
        if currentLineSpacing > 0 {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = currentLineSpacing
            base[.paragraphStyle] = paragraph
        }
        let result = NSMutableAttributedString(string: currentText, attributes: base)
        let nsLength = (currentText as NSString).length
        // 关键句高亮（解析显示时）：先画淡蓝底，再画用户标记，
        // 重叠处以用户标记为准（用户标记后画，会盖掉关键句底色）。
        if let key = currentKeyHighlightText, !key.isEmpty {
            let nsText = currentText as NSString
            var searchRange = NSRange(location: 0, length: nsText.length)
            while searchRange.length > 0 {
                let found = nsText.range(of: key, options: [], range: searchRange)
                guard found.location != NSNotFound else { break }
                result.addAttribute(.backgroundColor, value: UIColor.keyHighlight, range: found)
                let next = found.location + found.length
                guard next < nsText.length else { break }
                searchRange = NSRange(location: next, length: nsText.length - next)
            }
        }
        for (_, mark) in resolvedMarks() {
            let range = NSRange(location: mark.start, length: mark.end - mark.start)
            guard range.location >= 0, range.length > 0, NSMaxRange(range) <= nsLength else {
                continue
            }
            switch mark.kind {
            case .highlight:
                result.addAttribute(.backgroundColor, value: UIColor.markHighlight, range: range)
            case .underline:
                result.addAttribute(
                    .underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                result.addAttribute(.underlineColor, value: UIColor.systemRed, range: range)
            }
        }
        return result
    }

    /// 渲染用标记：若标记存了 selectedText，先校验该偏移处的文字是否一致；
    /// 不一致就在全文里搜索这段文字重新定位，找不到则隐藏该标记。
    /// 旧记录（selectedText 为 nil）保持按偏移渲染。
    /// 返回 (原始标记, 渲染用标记)：点选改样式 / 取消时仍按原始标记操作，本机数据不动。
    private func resolvedMarks() -> [(original: TextMark, display: TextMark)] {
        let nsText = currentText as NSString
        return currentMarks.compactMap { mark in
            guard let selected = mark.selectedText, !selected.isEmpty else {
                return (mark, mark)
            }
            let range = NSRange(location: mark.start, length: mark.end - mark.start)
            if range.location >= 0, range.length > 0, NSMaxRange(range) <= nsText.length,
               nsText.substring(with: range) == selected {
                return (mark, mark)
            }
            let found = nsText.range(of: selected)
            guard found.location != NSNotFound else { return nil }
            let display = TextMark(
                start: found.location, end: found.location + found.length,
                kind: mark.kind, selectedText: selected)
            return (mark, display)
        }
    }

    func mark(at location: Int) -> TextMark? {
        resolvedMarks().first { location >= $0.display.start && location < $0.display.end }?.original
    }

    // MARK: - 浮动工具栏

    /// 工具栏查词按钮的标题：按当前词典选择显示。
    /// Moji → "Moji辞書"；Apple → 按当前语言的"词典"。
    /// 工具栏每次弹出时重建按钮，改词典后下次弹出即生效。
    private var dictionaryButtonTitle: String {
        DictionarySettings.currentChoice() == .apple
            ? LanguageStore.localized("词典")
            : "Moji辞書"
    }

    /// 给选词工具栏补上「问AI」按钮（上层接了 onAskAI 时才有）：
    /// 点后把选中的文本带到问AI页。点选标记的工具栏（无选区）不补。
    /// 文案按当前语言（静态方法，按 UserDefaults 里的语言查字典；工具栏每次
    /// 弹出时重建按钮，改语言后下次弹出即生效）。
    private func withAskAI(_ buttons: [(String, () -> Void)]) -> [(String, () -> Void)] {
        guard onAskAI != nil else { return buttons }
        return buttons + [(LanguageStore.localized("问AI"), { [weak self] in self?.requestAskAI() })]
    }

    func showSelectionToolbar() {
        guard let range = selectedTextRange else { return }
        let anchor = firstRect(for: range)
        // 回顾模式（不允许标记）：只提供 Moji 查词和问AI，不显示高亮/划线。
        guard allowMarking else {
            presentToolbar(buttons: withAskAI([
                (dictionaryButtonTitle, { [weak self] in self?.requestMojiLookup() }),
            ]), anchor: anchor)
            return
        }
        // 选区若落在已有标记上：长按已标记的文字也要能取消（原来只有“点一下”
        // 光标落在标记上才出现取消入口，长按选词时只有“高亮/划线”，无法取消）。
        let selection = selectedRange
        let selStart = selection.location
        let selEnd = selection.location + selection.length
        let overlapped = resolvedMarks().filter {
            $0.display.start < selEnd && $0.display.end > selStart
        }
        if overlapped.isEmpty {
            presentToolbar(buttons: withAskAI([
                (LanguageStore.localized("高亮"), { [weak self] in self?.applyMark(kind: .highlight) }),
                (LanguageStore.localized("划线"), { [weak self] in self?.applyMark(kind: .underline) }),
                (dictionaryButtonTitle, { [weak self] in self?.requestMojiLookup() }),
            ]), anchor: anchor)
            return
        }
        if overlapped.count == 1,
           let pair = overlapped.first,
           selStart >= pair.display.start, selEnd <= pair.display.end {
            // 选区完全落在单个标记内：可改样式 / 取消
            let toggleTitle = pair.original.kind == .highlight ? LanguageStore.localized("改成划线") : LanguageStore.localized("改成高亮")
            presentToolbar(buttons: withAskAI([
                (toggleTitle, { [weak self] in self?.toggleMarkKind(pair.original) }),
                (LanguageStore.localized("取消标记"), { [weak self] in self?.removeMark(pair.original) }),
                (dictionaryButtonTitle, { [weak self] in self?.requestMojiLookup() }),
            ]), anchor: anchor)
            return
        }
        // 选区横跨多个标记或只盖住标记的一部分：只提供取消（删掉所有相交的标记）
        let targets = overlapped.map(\.original)
        presentToolbar(buttons: withAskAI([
            (LanguageStore.localized("取消标记"), { [weak self] in self?.removeMarks(targets) }),
            (dictionaryButtonTitle, { [weak self] in self?.requestMojiLookup() }),
        ]), anchor: anchor)
    }

    func showMarkToolbar(for mark: TextMark) {
        let toggleTitle = mark.kind == .highlight ? LanguageStore.localized("改成划线") : LanguageStore.localized("改成高亮")
        guard let position = position(from: beginningOfDocument, offset: mark.start) else { return }
        let anchor = caretRect(for: position)
        presentToolbar(buttons: [
            (toggleTitle, { [weak self] in self?.toggleMarkKind(mark) }),
            (LanguageStore.localized("取消标记"), { [weak self] in self?.removeMark(mark) }),
        ], anchor: anchor)
    }

    func hideToolbar() {
        toolbarView?.isHidden = true
        stopObservingScroll()
        stopObservingOutsideTap()
    }

    // MARK: - 点工具栏以外关闭工具栏

    /// 工具栏没有关闭按钮，点工具栏以外的地方即可关闭。
    /// 在 window 上挂一个点按手势：点在工具栏上或文本框上时不接手
    ///（工具栏按钮自己处理；点文本框是选词，由选区变化接管工具栏，
    /// 避免把刚选的新词清掉）；点在其他地方时关闭工具栏并清掉选区。
    /// cancelsTouchesInView = false，点选项等按钮时按钮本身照常响应。
    private func startObservingOutsideTap(in window: UIWindow) {
        guard outsideTapRecognizer == nil else { return }
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleOutsideTap))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        window.addGestureRecognizer(recognizer)
        outsideTapRecognizer = recognizer
    }

    private func stopObservingOutsideTap() {
        if let recognizer = outsideTapRecognizer {
            recognizer.view?.removeGestureRecognizer(recognizer)
            outsideTapRecognizer = nil
        }
    }

    @objc private func handleOutsideTap() {
        dismissToolbarAndSelection()
    }

    /// 外层 ScrollView（SwiftUI ScrollView 的 UIScrollView）：工具栏挂到 window 上后，
    /// 滚动时文本会移走，工具栏要跟着消失。从 superview 往上找第一个 UIScrollView
    ///（UITextView 自己也是 UIScrollView，所以从 superview 开始找，跳过自己）。
    private func enclosingScrollView() -> UIScrollView? {
        var view: UIView? = superview
        while let v = view {
            if let scrollView = v as? UIScrollView {
                return scrollView
            }
            view = v.superview
        }
        return nil
    }

    private func startObservingScroll() {
        guard scrollObservation == nil, let scrollView = enclosingScrollView() else { return }
        scrollObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
            self?.hideToolbar()
        }
    }

    private func stopObservingScroll() {
        scrollObservation?.invalidate()
        scrollObservation = nil
    }

    private func presentToolbar(
        buttons: [(String, () -> Void)], anchor: CGRect
    ) {
        if toolbarView == nil {
            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
            blur.layer.cornerRadius = 12
            blur.clipsToBounds = true
            blur.layer.borderColor = UIColor.separator.cgColor
            blur.layer.borderWidth = 0.5
            let stack = UIStackView()
            stack.axis = .horizontal
            stack.distribution = .fillEqually
            stack.spacing = 2
            stack.translatesAutoresizingMaskIntoConstraints = false
            blur.contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 4),
                stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -4),
                stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 2),
                stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -2),
            ])
            toolbarStack = stack
            toolbarView = blur
            // 不在这里 addSubview：由下面的定位代码决定挂到 window 还是文本框内，
            // 避免先加到文本框再挪走（工具栏只在定位时才需要父视图）。
        }
        guard let toolbarView, let stack = toolbarStack else { return }
        for view in stack.arrangedSubviews { stack.removeArrangedSubview(view); view.removeFromSuperview() }
        for (title, action) in buttons {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.addAction(UIAction { _ in action() }, for: .touchUpInside)
            button.setContentHuggingPriority(.required, for: .horizontal)
            stack.addArrangedSubview(button)
        }
        // 位置：选区上方；上方空间不足时放下方；横向夹在窗口内。
        // 宽度按按钮数算（每个约 84pt，3 个按钮时仍是原来的 252pt），不超过文本框宽度。
        // 工具栏挂到 window 上（而不是文本框内），保证它在所有 SwiftUI 内容之上，
        // 不会被下面的选项按钮盖住——之前是文本框的子视图，选区在题干末行时
        // 工具栏超出文本框下沿，超出部分会被选项盖住、点不到。
        let width: CGFloat = min(CGFloat(buttons.count) * 84, bounds.width - 8)
        let height: CGFloat = 44
        guard let window = self.window else {
            // 还没进 window（极少见）：退回加到文本框内
            if toolbarView.superview !== self {
                toolbarView.removeFromSuperview()
                addSubview(toolbarView)
            }
            var x = anchor.midX - width / 2
            x = max(4, min(x, bounds.width - width - 4))
            var y = anchor.minY - height - 8
            if y < 4 { y = anchor.maxY + 8 }
            toolbarView.frame = CGRect(x: x, y: y, width: width, height: height)
            toolbarView.isHidden = false
            bringSubviewToFront(toolbarView)
            return
        }
        // 选区转到 window 坐标
        let anchorInWindow = convert(anchor, to: window)
        let windowBounds = window.bounds
        var x = anchorInWindow.midX - width / 2
        x = max(8, min(x, windowBounds.width - width - 8))
        var y = anchorInWindow.minY - height - 8
        if y < window.safeAreaInsets.top + 4 {
            y = anchorInWindow.maxY + 8
        }
        // 底部也别出屏（贴着安全区下沿）
        if y + height > windowBounds.height - window.safeAreaInsets.bottom - 4 {
            y = anchorInWindow.minY - height - 8
        }
        if toolbarView.superview !== window {
            toolbarView.removeFromSuperview()
            window.addSubview(toolbarView)
        }
        toolbarView.frame = CGRect(x: x, y: y, width: width, height: height)
        toolbarView.isHidden = false
        window.bringSubviewToFront(toolbarView)
        startObservingScroll()
        startObservingOutsideTap(in: window)
    }

    // MARK: - 标记操作

    private func applyMark(kind: TextMark.Kind) {
        let selection = selectedRange
        guard selection.length > 0 else { return }
        let selectedText = (currentText as NSString).substring(with: selection)
        let newMark = TextMark(
            start: selection.location,
            end: selection.location + selection.length,
            kind: kind,
            selectedText: selectedText)
        currentMarks = TextMark.merging(newMark, into: currentMarks)
        lastSignature = ""
        onMarksChanged?(currentMarks)
        applyCurrentAttributes()
        dismissToolbarAndSelection()
    }

    private func toggleMarkKind(_ mark: TextMark) {
        let others = currentMarks.filter { $0 != mark }
        let changed = TextMark(
            start: mark.start, end: mark.end,
            kind: mark.kind == .highlight ? .underline : .highlight,
            selectedText: mark.selectedText)
        currentMarks = TextMark.merging(changed, into: others)
        lastSignature = ""
        onMarksChanged?(currentMarks)
        applyCurrentAttributes()
        dismissToolbarAndSelection()
    }

    private func removeMark(_ mark: TextMark) {
        removeMarks([mark])
    }

    private func removeMarks(_ marks: [TextMark]) {
        currentMarks = currentMarks.filter { !marks.contains($0) }
        lastSignature = ""
        onMarksChanged?(currentMarks)
        applyCurrentAttributes()
        dismissToolbarAndSelection()
    }

    /// 点工具栏查词按钮：按「我的」>「词典」的选择决定查哪里。
    /// 选了 Apple 词典、且系统词典里有这个词：弹出 Apple 系统词典；
    /// 系统词典查不到时回到 Moji（Moji 覆盖日语词更全）。
    /// 选 Moji：有上层接手时弹出 App 内查词卡片；
    /// 没有接手时走原来的跳转逻辑（打开 Moji App/网页）。
    /// 查词卡片失败 / 未找到时的回落也走 openSelectedTextInMoji(word:)。
    /// 选词太长（超过 mojiMaxWordLength 个字）时 Moji 接口查不到，
    /// 只取选区里的第一个词查，查不到再由卡片提示换个短一点的词。
    private func requestMojiLookup() {
        let selection = selectedRange
        guard selection.length > 0 else { return }
        var word = (currentText as NSString).substring(with: selection)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        if word.count > Self.mojiMaxWordLength {
            word = firstWord(in: selection) ?? String(word.prefix(Self.mojiMaxWordLength))
        }
        dismissToolbarAndSelection()
        if DictionarySettings.currentChoice() == .apple,
           UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: word) {
            presentAppleDictionary(for: word)
            return
        }
        if let onMojiLookup {
            onMojiLookup(word)
        } else {
            openSelectedTextInMoji(word: word)
        }
    }

    /// 弹出 Apple 系统词典（UIReferenceLibraryViewController）。
    /// 沿响应链找一个 ViewController 来弹出；找不到则用 window 的顶层 VC。
    private func presentAppleDictionary(for word: String) {
        let dictVC = UIReferenceLibraryViewController(term: word)
        var responder: UIResponder? = self
        while let r = responder {
            if let vc = r as? UIViewController {
                vc.present(dictVC, animated: true)
                return
            }
            responder = r.next
        }
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        top?.present(dictVC, animated: true)
    }

    /// 点工具栏「问AI」：把选中的文本带到问AI页（输入框预填该文本）。
    /// 不像 Moji 那样只取第一个词，AI 可以解释整句，所以整段选中文本都传过去。
    private func requestAskAI() {
        let selection = selectedRange
        guard selection.length > 0, let onAskAI else { return }
        let text = (currentText as NSString).substring(with: selection)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dismissToolbarAndSelection()
        onAskAI(text)
    }

    /// 选区起点所在的第一个词（原生 tokenizer 按日文分词）；
    /// 拿不到时返回 nil，调用方改取选区前 10 个字。
    private func firstWord(in selection: NSRange) -> String? {
        guard let start = position(from: beginningOfDocument, offset: selection.location),
              let tokenRange = tokenizer.rangeEnclosingPosition(
                  start, with: .word, inDirection: .storage(.forward)) else { return nil }
        let startOffset = offset(from: beginningOfDocument, to: tokenRange.start)
        let endOffset = offset(from: beginningOfDocument, to: tokenRange.end)
        guard startOffset >= 0, endOffset > startOffset else { return nil }
        let word = (currentText as NSString)
            .substring(with: NSRange(location: startOffset, length: endOffset - startOffset))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return word.isEmpty ? nil : word
    }

    /// 在 Moji辞書中打开一个词：先尝试已安装的 Moji辞書 App，
    /// 未安装则用 Safari 打开 Moji 网页版搜索。选中文字去首尾空白后原样传入（Moji 可查短语）。
    private func openSelectedTextInMoji(word: String) {
        AppConfig.openWordInMoji(word)
    }

    private func dismissToolbarAndSelection() {
        hideToolbar()
        suppressSelectionHandling = true
        selectedRange = NSRange(location: selectedRange.location, length: 0)
        resignFirstResponder()
        suppressSelectionHandling = false
    }
}

// MARK: - 点工具栏以外关闭工具栏的手势代理

extension MarkableTextViewInternal: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        guard gestureRecognizer === outsideTapRecognizer,
              let window = self.window,
              let toolbarView, !toolbarView.isHidden else { return false }
        let point = touch.location(in: window)
        // 点在工具栏上：不接手，让工具栏按钮自己处理
        if toolbarView.frame.contains(point) { return false }
        // 点在文本框上：不接手，让文本框处理选词
        //（选区变化会自己接管工具栏；这里若接手，会把刚选的新词清掉）
        let textFrameInWindow = convert(bounds, to: window)
        if textFrameInWindow.contains(point) { return false }
        return true
    }
}
