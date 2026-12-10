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
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var languageStore: LanguageStore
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

    // 空题库状态下的就地同步
    @State private var isSyncingBank = false
    @State private var todaySyncMessage: String?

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
        // 统计含真题成绩：每日题库 + 真题合并后算。
        PracticeStats.compute(
            answers: allAnswers,
            bank: QuestionBank.merged([bankStore.bank, papersStore.bank]))
    }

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
                    MonthCalendarView(
                        sets: bank.sets,
                        answersByID: byID
                    ) { date in
                        // 没做完的点开直接补做，做完的点开看只读回顾。
                        if let set = bank.sets.first(where: { $0.setDate == date }) {
                            let answered = set.questions.filter { byID[$0.id] != nil }.count
                            path.append(answered < set.questions.count ? HomeRoute.practice(set.setDate)
                                                                       : HomeRoute.history(set.setDate))
                        }
                    }
                    bankSourceFootnote
                }
                .padding()
            }
            .navigationTitle(languageStore.t("今日"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(languageStore.t("导出备份")) { exportBackup() }
                        Button(languageStore.t("导入备份")) { showImporter = true }
                    } label: {
                        Label(languageStore.t("备份"), systemImage: "square.and.arrow.down")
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
                    backupErrorMessage = languageStore.tf("backup.exportFailed", error.localizedDescription)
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
            .alert(languageStore.t("备份"), isPresented: $showBackupAlert) {
                Button(languageStore.t("好"), role: .cancel) {}
            } message: {
                Text(backupErrorMessage ?? languageStore.t("备份失败。"))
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
            Text(languageStore.displayDateString(from: Date()))
                .font(.title3)
                .bold()
            if let set = todaySet {
                let answered = set.questions.filter { byID[$0.id] != nil }.count
                Text(languageStore.tf("today.count", set.questions.count))
                    .font(.headline)
                Text(categoryLine(for: set))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(answered), total: Double(max(set.questions.count, 1)))
                Text(languageStore.tf("answered.count", answered, set.questions.count))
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
                Text(languageStore.tf("home.noNewToday", shortMonthDay(latest)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(languageStore.t("去复习错题")) { selectedTab = 1 }
                    .buttonStyle(.bordered)
            } else {
                Text(languageStore.t("题库暂无题目，请稍后再试。"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await syncBankForToday() }
                } label: {
                    HStack {
                        Text(languageStore.t("立即同步"))
                        if isSyncingBank {
                            ProgressView()
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isSyncingBank)
                if let todaySyncMessage {
                    Text(todaySyncMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func buttonTitle(answered: Int, total: Int) -> String {
        if answered == 0 { return languageStore.t("开始练习") }
        if answered < total { return languageStore.t("继续练习") }
        return languageStore.t("查看结果与错题")
    }

    private func categoryLine(for set: DailySet) -> String {
        set.groups
            .map { letter in
                "\(letter) \(languageStore.categoryName(for: letter))"
            }
            .joined(separator: " · ")
    }

    // MARK: - 统计

    private var statsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statCell(value: "\(stats.streakDays)", label: languageStore.t("连续练习（天）"))
                Divider().padding(.horizontal, 8)
                statCell(value: "\(stats.answeredDays)", label: languageStore.t("累计练习（天）"))
                Divider().padding(.horizontal, 8)
                statCell(value: "\(Int(stats.accuracy * 100))%", label: languageStore.t("总正确率"))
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
                Text(languageStore.categoryName(for: info.letter))
                    .font(.subheadline)
                ProgressView(value: accuracy)
                    .tint(accuracy >= 0.8 ? .green : accuracy >= 0.5 ? .orange : .red)
            }
            Spacer()
            Text(answered == 0 ? languageStore.t("未练") : languageStore.tf("home.categoryAccuracy", Int(accuracy * 100), answered))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func shortMonthDay(_ setDate: String) -> String {
        if let date = AppConfig.setDateFormatter.date(from: setDate) {
            return languageStore.monthDayString(from: date)
        }
        return setDate
    }

    /// 空题库状态下的就地同步（不用跑去「我的」页）。
    private func syncBankForToday() async {
        isSyncingBank = true
        todaySyncMessage = nil
        let result = await bankStore.refreshFromRemote()
        isSyncingBank = false
        todaySyncMessage = result.message
    }

    private var bankSourceFootnote: some View {
        Text(languageStore.tf("home.bankFootnote", bank.sets.count, bank.questions.count, bankStore.source.label))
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
            backupErrorMessage = languageStore.tf("backup.selectFailed", error.localizedDescription)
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
                backupErrorMessage = languageStore.tf("backup.importFailed", error.localizedDescription)
                showBackupAlert = true
            }
        }
    }
}
