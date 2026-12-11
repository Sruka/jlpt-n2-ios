// PracticeView.swift
// 练习页：一次一题。进入时跳到第一道未答题；离开自动保存进度。
// 顶部只有「已答 x/y + 进度条」和题号跳转、字号按钮；底部导航：上一题 / 下一题，
// 全部答完时无论在哪一题都显示「看结果」，最后一题没答完时显示「还剩 N 题」
// （点了跳到第一道未答题）。左右滑动可切题。
// 题号面板按大题（A–F 类别）分段，放在可滚动、可拉到全屏的弹层里，
// 70 多题的真题也能点到后面的题。
// 长文章（>200 字）的题用分栏布局：文章在主滚动区，题干和选项放在
// 可拉起的底部面板里，不用来回滚动。
// 首次进入练习时弹一次提示：双击选词可以高亮、划线或查词。

import SwiftUI
import SwiftData

struct PracticeView: View {
    let set: DailySet
    @Binding var path: NavigationPath
    /// 结果页标题：每日练习默认“练习结果”，真题页传入“真题结果”。
    /// 传的是中文原文，到 ResultsView 显示时再按当前语言翻译（两者都是字典 key）。
    var resultsTitle: String = "练习结果"
    /// 标题覆盖：专项练习 / 错题复习等合成套卷用（setDate 不是日期时用它显示标题）。
    var titleOverride: String? = nil
    /// 重做模式：本轮作答不沿用旧记录（选项不锁定），答完覆盖旧记录。
    /// 用于错题复习、专项练习（已答题补齐的部分）、结果页重做错题。
    var redoMode: Bool = false

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var languageStore: LanguageStore
    @EnvironmentObject private var readingSettings: ReadingSettings
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    @State private var currentIndex: Int = 0
    @State private var showResults = false
    @State private var showQuestionGrid = false
    @State private var showReadingSettings = false
    @State private var showSelectHint = false
    /// 本轮已作答的题（重做模式下用它判断该题是否已答，不用全局记录）。
    @State private var sessionAnsweredIDs: Set<String> = []
    /// 是否已做过首次进入的跳题（onAppear 每次都会触发，只跳第一次，
    /// 切 Tab 回来、从结果页返回时不再重置浏览位置）。
    @State private var didInitialJump = false

    /// 选词提示只给一次（存在 UserDefaults）。
    private static let selectHintKey = "practice.selectHintShown"

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    /// 本轮有效的答案：重做模式下，只认本轮答过的题（没答过的传 nil，
    /// 选项可点）；普通模式直接用全局记录。
    private func effectiveAnswer(for question: Question) -> AnswerRecord? {
        if redoMode {
            return sessionAnsweredIDs.contains(question.id) ? answersByID[question.id] : nil
        }
        return answersByID[question.id]
    }

    private var answeredCount: Int {
        if redoMode {
            return set.questions.filter { sessionAnsweredIDs.contains($0.id) }.count
        }
        return set.questions.filter { answersByID[$0.id] != nil }.count
    }

    private var unansweredCount: Int {
        return set.questions.count - answeredCount
    }

    private var allAnswered: Bool { answeredCount == set.questions.count }

    private var firstUnansweredIndex: Int {
        if redoMode {
            return set.questions.firstIndex { !sessionAnsweredIDs.contains($0.id) } ?? 0
        }
        return set.questions.firstIndex { answersByID[$0.id] == nil } ?? 0
    }

    /// 作答：保存答案（覆盖旧记录）；重做模式下记入本轮已答。
    /// saveAnswer 是同步保存，@Query 随即刷新，所以本轮答案不会读到旧记录。
    private func handleAnswer(question: Question, selected: Int) {
        PracticeData.saveAnswer(
            context: modelContext, question: question, selectedIndex: selected)
        if redoMode {
            sessionAnsweredIDs.insert(question.id)
        }
    }

    private var currentQuestion: Question? {
        guard !set.questions.isEmpty,
              currentIndex >= 0, currentIndex < set.questions.count else { return nil }
        return set.questions[currentIndex]
    }

    /// 长文章：文章超过 200 字时用分栏布局（文章在主滚动区，答题在底部面板）。
    private var isLongPassage: Bool {
        guard let passage = currentQuestion?.passage else { return false }
        return passage.count > 200
    }

    var body: some View {
        VStack(spacing: 0) {
            progressHeader
            questionArea
        }
        .navigationTitle(setTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomNav }
        .onAppear {
            // 只在首次进入该套卷时跳到第一道未答题；切 Tab 回来、
            // 从结果页返回时不再重置，保留浏览位置。
            if !didInitialJump {
                didInitialJump = true
                currentIndex = firstUnansweredIndex
            }
            if !UserDefaults.standard.bool(forKey: Self.selectHintKey) {
                UserDefaults.standard.set(true, forKey: Self.selectHintKey)
                showSelectHint = true
            }
        }
        .sheet(isPresented: $showQuestionGrid) {
            questionGridSheet
        }
        .sheet(isPresented: $showReadingSettings) {
            readingSettingsSheet
        }
        .alert(languageStore.t("小提示"), isPresented: $showSelectHint) {
            Button(languageStore.t("知道了"), role: .cancel) {}
        } message: {
            Text(languageStore.t("practice.selectHint"))
        }
        .navigationDestination(isPresented: $showResults) {
            ResultsView(set: set, path: $path, title: resultsTitle)
        }
    }

    private var setTitle: String {
        if let titleOverride {
            return languageStore.t(titleOverride)
        }
        let date = AppConfig.setDateFormatter.date(from: set.setDate)
        if let date {
            return languageStore.displayDateString(from: date)
        }
        return set.setDate
    }

    // MARK: - 做题区

    private var questionArea: some View {
        Group {
            if isLongPassage, let question = currentQuestion {
                LongPassageLayout(
                    question: question,
                    index: currentIndex + 1,
                    total: set.questions.count,
                    answer: effectiveAnswer(for: question),
                    allMarks: allMarks,
                    onAnswer: { selected in
                        handleAnswer(question: question, selected: selected)
                    }
                )
                .simultaneousGesture(swipeGesture)
            } else if let question = currentQuestion {
                ScrollView {
                    QuestionCardView(
                        question: question,
                        index: currentIndex + 1,
                        total: set.questions.count,
                        answer: effectiveAnswer(for: question),
                        allMarks: allMarks,
                        interactive: true,
                        onAnswer: { selected in
                            handleAnswer(question: question, selected: selected)
                        }
                    )
                    .padding(.horizontal)
                    .padding(.top, 12)
                    .padding(.bottom, 96)
                    .id(question.id)
                }
                .simultaneousGesture(swipeGesture)
            }
        }
    }

    /// 左右滑动切题：横向为主（幅度 >100 且横向大于竖向 1.5 倍）才切题，
    /// 竖向滚动不受影响。
    /// 另外加一道速度门槛：只有快速滑动才切题。用预测终点与实际终点的
    /// 差值估算松手速度——双击拖拽选词是慢速拖动，松手时速度接近 0，
    /// 预测终点≈实际终点；快速滑动切题时松手速度大，预测终点会远超
    /// 实际终点。没有这道门槛时，长文章行上的选词拖拽很容易超过 100pt
    /// 而误切题、丢选区。
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 100, abs(dx) > abs(dy) * 1.5 else { return }
                let overshoot = abs(value.predictedEndTranslation.width - dx)
                guard overshoot > 100 else { return }
                if dx < 0 {
                    if currentIndex < set.questions.count - 1 { currentIndex += 1 }
                } else {
                    if currentIndex > 0 { currentIndex -= 1 }
                }
            }
    }

    // MARK: - 顶部进度（已答 x/y + 进度条）

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // 顶栏只显示「已答 x/y + 进度条」：“已答”前缀用来和卡片里
                // 的“第 X 题 / 共 Y 题”（当前题号）区分开。
                Text("\(languageStore.t("已答")) \(answeredCount)/\(set.questions.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button {
                    showReadingSettings = true
                } label: {
                    Image(systemName: "textformat.size")
                        .font(.subheadline)
                }
                .accessibilityLabel(languageStore.t("字号"))
                Button {
                    showQuestionGrid = true
                } label: {
                    Image(systemName: "square.grid.3x3")
                        .font(.subheadline)
                }
                .accessibilityLabel(languageStore.t("题号跳转"))
            }
            ProgressView(value: Double(answeredCount), total: Double(max(set.questions.count, 1)))
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - 字号 / 行距设置

    private var readingSettingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text(languageStore.t("字号"))
                        Spacer()
                        Text("\(Int(readingSettings.fontScale * 100))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $readingSettings.fontScale, in: 0.85...1.30, step: 0.05) {
                        Text(languageStore.t("字号"))
                    }
                    Text("日本語の文章です。字号と行距を調整すると、ここにすぐ反映されます。")
                        .font(.custom("KleeOne-Regular", size: 17 * readingSettings.fontScale, relativeTo: .body))
                        .lineSpacing(readingSettings.lineSpacing)
                } header: {
                    Text(languageStore.t("字号"))
                }
                Section {
                    HStack {
                        Text(languageStore.t("行距"))
                        Spacer()
                        Text("\(Int(readingSettings.lineSpacing)) pt")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $readingSettings.lineSpacing, in: 0...12, step: 1) {
                        Text(languageStore.t("行距"))
                    }
                } header: {
                    Text(languageStore.t("行距"))
                }
            }
            .navigationTitle(languageStore.t("字号与行距"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(languageStore.t("关闭")) { showReadingSettings = false }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    // MARK: - 题号跳转（按大题分段，可滚动，可拉到全屏）

    /// 题号按类别（A–F）分段，段内按原顺序；段的顺序按首次出现。
    private struct GridSection: Identifiable {
        let letter: String
        let items: [(offset: Int, question: Question)]
        var id: String { letter }
    }

    private var gridSections: [GridSection] {
        var order: [String] = []
        var map: [String: [(offset: Int, question: Question)]] = [:]
        for (offset, question) in set.questions.enumerated() {
            if map[question.group] == nil {
                order.append(question.group)
                map[question.group] = []
            }
            map[question.group]?.append((offset, question))
        }
        return order.map { GridSection(letter: $0, items: map[$0] ?? []) }
    }

    private var questionGridSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !allAnswered {
                        Button {
                            currentIndex = firstUnansweredIndex
                            showQuestionGrid = false
                        } label: {
                            Label(languageStore.t("跳到下一道未答题"), systemImage: "arrow.right.circle")
                        }
                        .buttonStyle(.bordered)
                    }
                    ForEach(gridSections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(section.letter) \(languageStore.categoryName(for: section.letter))")
                                .font(.headline)
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5),
                                spacing: 10
                            ) {
                                ForEach(section.items, id: \.offset) { item in
                                    let status = questionStatus(item.question)
                                    Button {
                                        currentIndex = item.offset
                                        showQuestionGrid = false
                                    } label: {
                                        Text("\(item.offset + 1)")
                                            .font(.headline)
                                            .monospacedDigit()
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 44)
                                            .background(status.background)
                                            .foregroundStyle(status.foreground)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10)
                                                    .stroke(item.offset == currentIndex ? Color.accentColor : Color.clear, lineWidth: 2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(languageStore.tf("question.numberAccessibility", item.offset + 1, languageStore.t(status.label)))
                                }
                            }
                        }
                    }
                    HStack(spacing: 16) {
                        legendDot(.green)
                        Text(languageStore.t("答对"))
                        legendDot(.red)
                        Text(languageStore.t("答错"))
                        legendDot(Color(.systemGray5))
                        Text(languageStore.t("未答"))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle(languageStore.t("题号跳转"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(languageStore.t("关闭")) { showQuestionGrid = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private enum QuestionStatus {
        case unanswered, correct, wrong

        var background: Color {
            switch self {
            case .unanswered: return Color(.systemGray5)
            case .correct: return Color.green.opacity(0.18)
            case .wrong: return Color.red.opacity(0.15)
            }
        }

        var foreground: Color {
            switch self {
            case .unanswered: return .primary
            case .correct: return .green
            case .wrong: return .red
            }
        }

        var label: String {
            switch self {
            case .unanswered: return "未答"
            case .correct: return "答对"
            case .wrong: return "答错"
            }
        }
    }

    private func questionStatus(_ question: Question) -> QuestionStatus {
        // 重做模式下按本轮作答算：本轮没答过的显示“未答”，不沿用旧记录。
        guard let answer = effectiveAnswer(for: question) else { return .unanswered }
        return answer.isCorrect ? .correct : .wrong
    }

    private func legendDot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }

    // MARK: - 底部导航（Liquid Glass）

    private var bottomNav: some View {
        HStack(spacing: 12) {
            Button {
                if currentIndex > 0 { currentIndex -= 1 }
            } label: {
                Label(languageStore.t("上一题"), systemImage: "chevron.left")
            }
            .disabled(currentIndex == 0)

            Spacer()

            // 全部答完时，无论在哪一题都显示「看结果」。
            if allAnswered {
                Button(languageStore.t("看结果")) { showResults = true }
                    .buttonStyle(.borderedProminent)
            }
            if currentIndex == set.questions.count - 1 {
                if !allAnswered {
                    // 最后一题还没答完：不灰着，直接显示还剩几题，
                    // 点了跳到第一道未答题。
                    // 仅剩当前这道未答时（已在该题上），点按不会移动，
                    // 此时禁用，避免看起来像坏了。
                    Button(languageStore.tf("remaining.unanswered", unansweredCount)) {
                        currentIndex = firstUnansweredIndex
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(firstUnansweredIndex == currentIndex)
                }
            } else {
                Button {
                    if currentIndex < set.questions.count - 1 { currentIndex += 1 }
                } label: {
                    Label(languageStore.t("下一题"), systemImage: "chevron.right")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

// MARK: - 长阅读分栏布局

/// 长阅读分栏布局：文章在主滚动区，题干 + 选项 + 反馈 + 解析放在
/// 可拉起的底部面板里。面板可拖拽手柄在收起（露题干）和展开（70% 屏高）
/// 两档之间切换；收起时主滚动区能看到完整文章，展开时在面板内滚动答题。
/// 换题时面板回到收起状态，先读文章再答题。
private struct LongPassageLayout: View {
    let question: Question
    let index: Int
    let total: Int
    let answer: AnswerRecord?
    let allMarks: [MarkRecord]
    var onAnswer: ((Int) -> Void)?

    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var languageStore: LanguageStore

    @State private var activeSheet: QuestionSheet?
    /// 面板当前高度。
    @State private var panelHeight: CGFloat = 220
    /// 本次拖拽开始时的面板高度（拖拽中用来算新高度）。
    @State private var dragStartHeight: CGFloat = 0

    private var keyHighlight: String? {
        keySentence(for: question, answer: answer)
    }

    private var mojiLookup: (String) -> Void {
        { word in activeSheet = .moji(word: word) }
    }

    private var askAILookup: (String) -> Void {
        { text in
            router.askAIPrefill = text
            activeSheet = .askAI
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let maxHeight = proxy.size.height * 0.72
            let minHeight: CGFloat = min(220, maxHeight)
            // 面板是否展开（吸附后只会是收起/展开两档，取中点判断）。
            let isExpanded = panelHeight > (minHeight + maxHeight) / 2
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        QuestionHeaderContent(question: question, index: index, total: total)
                        QuestionPassageContent(
                            question: question,
                            allMarks: allMarks,
                            interactive: true,
                            keyHighlightText: keyHighlight,
                            onMojiLookup: mojiLookup,
                            onAskAI: askAILookup
                        )
                    }
                    .padding(.horizontal)
                    .padding(.top, 12)
                    // 底部留白跟随面板高度：面板展开时文章末尾也能滑到，
                    // 不用先收起面板。
                    .padding(.bottom, panelHeight + 16)
                }
                // 底部答题面板
                VStack(spacing: 0) {
                    // 拖拽手柄区（只有这里能拖面板高度，面板内的滚动不受影响）。
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.5))
                            .frame(width: 40, height: 5)
                        HStack {
                            Text(languageStore.t(isExpanded ? "下拉收起" : "上拉答题"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                    .gesture(panelDragGesture(maxHeight: maxHeight, minHeight: minHeight))
                    // VoiceOver 用户无法拖拽：手柄可点按切换展开/收起。
                    .accessibilityLabel(languageStore.t("答题面板"))
                    .accessibilityHint(languageStore.t("点按可展开或收起答题面板"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            panelHeight = isExpanded ? minHeight : maxHeight
                        }
                    }
                    ScrollView {
                        QuestionAnswerContent(
                            question: question,
                            index: index,
                            total: total,
                            answer: answer,
                            allMarks: allMarks,
                            interactive: true,
                            keyHighlightText: keyHighlight,
                            onAnswer: onAnswer,
                            onMojiLookup: mojiLookup,
                            onAskAI: askAILookup
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
                .frame(height: panelHeight)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.12), radius: 8, y: -2)
            }
            .onChange(of: question.id) { _, _ in
                // 换题时面板回到收起高度；收起高度已按 72% 上限夹过，
                // 横屏/小屏上不会超高。
                panelHeight = minHeight
            }
        }
        .questionSheet($activeSheet)
    }

    /// 面板高度拖拽：按手柄上下拖动调整，松手后吸附到最近的一档（收起 / 展开）。
    private func panelDragGesture(maxHeight: CGFloat, minHeight: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if dragStartHeight == 0 { dragStartHeight = panelHeight }
                let newHeight = dragStartHeight - value.translation.height
                panelHeight = min(max(newHeight, minHeight), maxHeight)
            }
            .onEnded { _ in
                dragStartHeight = 0
                let mid = (minHeight + maxHeight) / 2
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    panelHeight = panelHeight < mid ? minHeight : maxHeight
                }
            }
    }
}
