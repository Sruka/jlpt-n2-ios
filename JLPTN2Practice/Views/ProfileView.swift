// ProfileView.swift
// 我的页：账号登入后期再做，目前先放版本信息、手动同步题库与 AI 解析设置。
// 手动同步：一次点按同时同步每日题库和真题（不受 6 小时自动刷新节流限制），
// 并分别显示本次同步的结果。
// 备份入口（导出 / 导入 JSON，见 BackupIO）原来在今日页右上角，现移到这里，
// 和题库来源说明放在一起。
// AI 解析：用户自己填 OpenAI 兼容的 API、模型和密钥，
// 密钥存在钥匙串（Keychain），API 地址和模型存在 UserDefaults；
// 配好后在题目里选词点工具栏「问AI」即可提问。

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject private var bankStore: BankStore
    @EnvironmentObject private var papersStore: PastPapersStore
    @EnvironmentObject private var aiSettings: AISettings
    @EnvironmentObject private var archive: MistakeArchive
    @EnvironmentObject private var languageStore: LanguageStore
    @EnvironmentObject private var dictionarySettings: DictionarySettings
    @Environment(\.modelContext) private var modelContext
    @Query private var allAnswers: [AnswerRecord]
    @Query private var allMarks: [MarkRecord]
    @State private var isSyncing = false
    @State private var syncMessage: String?

    // 备份导出 / 导入（从今日页移过来）
    @State private var backupDocument: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var backupErrorMessage: String?
    @State private var showBackupAlert = false

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section(languageStore.t("账号")) {
                    HStack {
                        Label(languageStore.t("登录账号"), systemImage: "person.crop.circle")
                        Spacer()
                        Text(languageStore.t("即将上线"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(languageStore.t("错题")) {
                    NavigationLink {
                        ArchivedMistakesView()
                    } label: {
                        HStack {
                            Label(languageStore.t("以往错题"), systemImage: "archivebox")
                            Spacer()
                            Text(languageStore.tf("archived.count", archive.archivedIDs.count))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section(languageStore.t("AI解析")) {
                    HStack {
                        Text(languageStore.t("状态"))
                        Spacer()
                        Text(aiSettings.isConfigured ? languageStore.t("已配置") : languageStore.t("未配置"))
                            .foregroundStyle(aiSettings.isConfigured ? .green : .secondary)
                    }
                    HStack {
                        Text(languageStore.t("API"))
                        TextField("https://api.openai.com/v1", text: $aiSettings.baseURL)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                    }
                    HStack {
                        Text(languageStore.t("模型"))
                        TextField("gpt-4o-mini", text: $aiSettings.model)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    HStack {
                        Text(languageStore.t("密钥"))
                        SecureField("API Key", text: $aiSettings.apiKey)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Text(languageStore.t("API 须为 OpenAI 兼容格式（/chat/completions）。密钥只存在本机钥匙串，不会上传到题库或任何服务器。配好后，在题目里选中日文点工具栏「问AI」即可提问。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(languageStore.t("语言")) {
                    Picker(languageStore.t("语言"), selection: $languageStore.selected) {
                        ForEach(AppLanguage.allCases, id: \.self) { lang in
                            Text(lang.nativeName).tag(lang)
                        }
                    }
                }
                Section(languageStore.t("词典")) {
                    Picker(languageStore.t("词典"), selection: $dictionarySettings.choice) {
                        ForEach(DictionaryChoice.allCases, id: \.self) { choice in
                            Text(choice.displayName).tag(choice)
                        }
                    }
                    Text(languageStore.t("选词查词时用的词典。Moji 辞书适合查日语；Apple 词典用系统自带词典，查不到时会回到 Moji。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(languageStore.t("题库同步")) {
                    HStack {
                        Text(languageStore.t("每日题库"))
                        Spacer()
                        Text(languageStore.tf("bank.counts", bankStore.bank.sets.count, bankStore.bank.questions.count))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(languageStore.t("真题"))
                        Spacer()
                        Text(languageStore.tf("bank.counts", papersStore.bank.sets.count, papersStore.bank.questions.count))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(languageStore.t("来源"))
                        Spacer()
                        Text(bankStore.source.label)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await syncNow() }
                    } label: {
                        HStack {
                            Label(languageStore.t("立即同步"), systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if isSyncing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncing)
                    if let syncMessage {
                        Text(syncMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(languageStore.t("备份")) {
                    Button(languageStore.t("导出备份")) { exportBackup() }
                    Button(languageStore.t("导入备份")) { showImporter = true }
                    Text(languageStore.t("备份包含答题记录和标记，换手机或重装后导入可以恢复。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section(languageStore.t("关于")) {
                    HStack {
                        Text(languageStore.t("版本"))
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(languageStore.t("题库"))
                        Spacer()
                        Text(languageStore.t("GitHub 远程同步"))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(languageStore.t("我的"))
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
        }
    }

    private func syncNow() async {
        isSyncing = true
        syncMessage = nil
        async let daily = bankStore.refreshFromRemote()
        async let papers = papersStore.refreshFromRemote()
        let (dailyResult, papersResult) = await (daily, papers)
        isSyncing = false
        syncMessage = languageStore.tf("profile.syncResult", dailyResult.message, papersResult.message)
    }

    // MARK: - 备份导出 / 导入（从今日页移过来）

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
