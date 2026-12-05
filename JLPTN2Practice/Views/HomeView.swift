// HomeView.swift
// 今日页：今日卡片（日期、题数、类别、进度、开始/继续/查看结果按钮）、
// 统计条（连续/累计天数、总正确率、各类别正确率）、历史记录（最新在前）。
// 右上角菜单：导出 / 导入备份（JSON，见 BackupIO）。

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum HomeRoute: Hashable {
    case practice(String)   // setDate
    case results(String)    // setDate
    case history(String)    // setDate
}

struct HomeView: View {
    @EnvironmentObject private var bankStore: BankStore
    @Environment(\.modelContext) private var modelContext
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]

    @Binding var selectedTab: Int

    @State private var path = NavigationPath()

    // 备份导出 / 导入
    @State private var backupDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupErrorMessage: String?
    @State private var showBackupAlert = false

    private var bank: QuestionBank { bankStore.bank }

    /// 今日题集：按日期选（优先当天，其次补做最早未完成的一套）。
    private var todaySet: DailySet? {
        TodayPicker.pick(
            sets: bank.sets,
            answeredIDs: Set(allAnswers.map(\.questionID)),
            todayKey: AppConfig.setDateFormatter.string(from: Date()))
    }

    private var answersByID: [String: AnswerRecord] {
        Dictionary(allAnswers.map { ($0.questionID, $0) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var stats: PracticeStats {
        PracticeStats.compute(answers: allAnswers, bank: bank)
    }

    /// 历史记录：题库里日期不晚于今天的各套，最新在前。
    private var historySets: [DailySet] {
        let today = AppConfig.setDateFormatter.string(from: Date())
        return bank.sets.filter { $0.setDate <= today }.reversed()
    }

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 20) {
                    // answersByID 在 body 里取一次，再传给各区块，避免每行都重建字典。
                    let byID = answersByID
                    todayCard(byID: byID)
                    if stats.totalAnswered > 0 {
                        statsBlock
                    }
                    historyBlock(byID: byID)
                    bankSourceFootnote
                }
                .padding()
            }
            .navigationTitle("今日")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("导出备份") { exportBackup() }
                        Button("导入备份") { showImporter = true }
                    } label: {
                        Label("备份", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .fileExporter(
                isPresented: $showExporter,
                document: backupDocument,
                contentType: .json,
                defaultFilename: defaultBackupFilename()
            ) { result in
                if case .failure(let error) = result {
                    backupErrorMessage = "导出失败：\(error.localizedDescription)"
                    showBackupAlert = true
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                importBackup(result: result)
            }
            .alert("备份", isPresented: $showBackupAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(backupErrorMessage ?? "备份失败。")
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .practice(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        PracticeView(set: set, path: $path)
                    }
                case .results(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        ResultsView(set: set, path: $path)
                    }
                case .history(let date):
                    if let set = bank.sets.first(where: { $0.setDate == date }) {
                        HistoryDetailView(set: set)
                    }
                }
            }
            .task {
                // 断路器：撑过 3 秒没崩就算“健康”，清除远程应用标记。
                try? await Task.sleep(for: .seconds(3))
                bankStore.markHealthy()
            }
        }
    }

    // MARK: - 今日卡片

    private func todayCard(byID: [String: AnswerRecord]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppConfig.displayDateFormatter.string(from: Date()))
                .font(.title3)
                .bold()
            if let set = todaySet {
                let answered = set.questions.filter { byID[$0.id] != nil }.count
                Text("今天共 \(set.questions.count) 题")
                    .font(.headline)
                Text(categoryLine(for: set))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(answered), total: Double(max(set.questions.count, 1)))
                Text("已答 \(answered) / \(set.questions.count) 题")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button {
                    if answered == 0 {
                        path.append(HomeRoute.practice(set.setDate))
                    } else if answered < set.questions.count {
                        path.append(HomeRoute.practice(set.setDate))
                    } else {
                        path.append(HomeRoute.results(set.setDate))
                    }
                } label: {
                    Text(buttonTitle(answered: answered, total: set.questions.count))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else if !bank.sets.isEmpty {
                let latest = bank.sets.last?.setDate ?? ""
                Text("今天没有新题（题库更新到 \(shortMonthDay(latest))）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("去复习错题") { selectedTab = 1 }
                    .buttonStyle(.bordered)
            } else {
                Text("题库暂无题目，请稍后再试。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func buttonTitle(answered: Int, total: Int) -> String {
        if answered == 0 { return "开始练习" }
        if answered < total { return "继续练习" }
        return "查看结果与错题"
    }

    private func categoryLine(for set: DailySet) -> String {
        set.groups
            .map { letter in
                let info = CategoryInfo.forGroup(letter)
                return "\(letter) \(info.chineseName)"
            }
            .joined(separator: " · ")
    }

    // MARK: - 统计

    private var statsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statCell(value: "\(stats.streakDays)", label: "连续练习（天）")
                Divider().padding(.horizontal, 8)
                statCell(value: "\(stats.answeredDays)", label: "累计练习（天）")
                Divider().padding(.horizontal, 8)
                statCell(value: "\(Int(stats.accuracy * 100))%", label: "总正确率")
            }
            Divider()
            ForEach(CategoryInfo.all, id: \.letter) { info in
                categoryRow(info)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2)
                .bold()
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func categoryRow(_ info: CategoryInfo) -> some View {
        let stat = stats.perCategory[info.letter]
        let answered = stat?.answered ?? 0
        let correct = stat?.correct ?? 0
        let accuracy = answered == 0 ? 0 : Double(correct) / Double(answered)
        return HStack(spacing: 10) {
            Text(info.letter)
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color(.systemGray5)))
            VStack(alignment: .leading, spacing: 2) {
                Text(info.chineseName)
                    .font(.subheadline)
                ProgressView(value: accuracy)
                    .tint(accuracy >= 0.8 ? .green : accuracy >= 0.5 ? .orange : .red)
            }
            Spacer()
            Text(answered == 0 ? "未练" : "\(Int(accuracy * 100))% · \(answered)题")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    // MARK: - 历史记录

    private func historyBlock(byID: [String: AnswerRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("历史记录")
                .font(.title3)
                .bold()
            ForEach(historySets) { set in
                Button {
                    // 没做完的套点开直接补做，做完的点开看只读回顾。
                    let answered = set.questions.filter { byID[$0.id] != nil }.count
                    path.append(answered < set.questions.count ? HomeRoute.practice(set.setDate)
                                                               : HomeRoute.history(set.setDate))
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(formattedSetDate(set.setDate))
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(categoryLine(for: set))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(historyStatus(for: set, byID: byID))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func historyStatus(for set: DailySet, byID: [String: AnswerRecord]) -> String {
        let answered = set.questions.filter { byID[$0.id] != nil }.count
        if answered == 0 { return "未作答" }
        let correct = set.questions.filter { byID[$0.id]?.isCorrect == true }.count
        let percent = Int(Double(correct) / Double(max(answered, 1)) * 100)
        if answered < set.questions.count {
            return "答了 \(answered)/\(set.questions.count) 题"
        }
        return "\(answered)/\(set.questions.count) 题 · \(percent)%"
    }

    private func formattedSetDate(_ setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return AppConfig.displayDateFormatter.string(from: date)
        }
        return setDate
    }

    private func shortMonthDay(_ setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return Self.monthDayFormatter.string(from: date)
        }
        return setDate
    }

    private var bankSourceFootnote: some View {
        Text("题库共 \(bank.sets.count) 套 · \(bank.questions.count) 题 · 来源：\(bankStore.source.label)")
            .font(.footnote)
            .foregroundStyle(.tertiary)
    }

    // MARK: - 备份导出 / 导入

    private func defaultBackupFilename() -> String {
        let key = AppConfig.setDateFormatter.string(from: Date())
        return "JLPT-N2-备份-\(key).json"
    }

    private func exportBackup() {
        let file = BackupIO.exportFile(answers: allAnswers, marks: allMarks)
        backupDocument = BackupDocument(file: file)
        showExporter = true
    }

    private func importBackup(result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            backupErrorMessage = "选择文件失败：\(error.localizedDescription)"
            showBackupAlert = true
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let file = try decoder.decode(BackupFile.self, from: data)
                try BackupIO.merge(file, into: modelContext)
            } catch {
                backupErrorMessage = "导入失败：\(error.localizedDescription)"
                showBackupAlert = true
            }
        }
    }
}
