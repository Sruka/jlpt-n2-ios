// MojiLookupCardView.swift
// Moji辞書弹窗卡片：在 App 内显示查词结果，不跳出去。
// 词、假名读音、声调 + 发音喇叭；词性 + 中文短释；分义项；例句；底部「在 Moji 打开」。
// 搜索到多个候选（如 かける）时顶部显示候选列表，点一下切换详情。
// 状态：加载中 / 查到 / 未找到 / 失败。接口失败时自动跳转到 Moji App/网页
// （用户决定）；只有跳转本身打不开时，才在卡片里显示错误 + 重试。
// 发音：只有拿到真实的 Moji 音频地址时才显示喇叭按钮；
// 拿不到或播放失败就藏起来，绝不用语音合成冒充 Moji 发音。

import SwiftUI
import AVFoundation

struct MojiLookupCardView: View {
    let word: String

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var languageStore: LanguageStore
    @StateObject private var audioPlayer = MojiPronunciationPlayer()

    private enum LookupState {
        case loading
        case found(MojiEntry)
        case notFound
        case failed
    }
    @State private var lookupState: LookupState = .loading
    /// 搜索候选（多于 1 条时卡片顶部显示，可切换）；当前选中的词条 id。
    @State private var candidates: [MojiCandidate] = []
    @State private var selectedTargetId: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if candidates.count > 1 {
                    candidateBar
                }
                content
            }
            .navigationTitle("Moji辞書")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(languageStore.t("关闭")) { dismiss() }
                }
            }
        }
        .task { await lookup() }
        .onDisappear { audioPlayer.stop() }
    }

    @ViewBuilder
    private var content: some View {
        switch lookupState {
        case .loading:
            VStack(spacing: 16) {
                ProgressView()
                Text(languageStore.tf("moji.searching", word))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .found(let entry):
            foundView(entry)
        case .notFound:
            notFoundView
        case .failed:
            failedView
        }
    }

    // MARK: - 候选切换

    /// 多个候选时的横向列表（只显示词本身，点一下切换详情）。
    private var candidateBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(candidates, id: \.targetId) { candidate in
                    let isSelected = candidate.targetId == selectedTargetId
                    Button {
                        Task { await selectCandidate(candidate) }
                    } label: {
                        Text(candidateTitle(candidate))
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(isSelected ? Color.accentColor : Color(.systemGray5))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    /// 候选标题是“词 | 假名 音调”格式，列表里只显示词本身。
    private func candidateTitle(_ candidate: MojiCandidate) -> String {
        candidate.title.split(separator: "|").first
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            ?? candidate.title
    }

    /// 切换候选：拉该候选的详情 + 发音；失败时保持当前词条，不跳出去。
    private func selectCandidate(_ candidate: MojiCandidate) async {
        guard candidate.targetId != selectedTargetId else { return }
        guard case .found(let current) = lookupState else { return }
        let previousTargetId = selectedTargetId
        selectedTargetId = candidate.targetId
        lookupState = .loading
        do {
            async let audioURL = MojiAPIService.fetchAudioURL(targetId: candidate.targetId)
            guard var entry = try await MojiAPIService.fetchWord(targetId: candidate.targetId) else {
                lookupState = .found(current)
                selectedTargetId = previousTargetId
                return
            }
            entry.audioURL = await audioURL
            lookupState = .found(entry)
        } catch {
            lookupState = .found(current)
            selectedTargetId = previousTargetId
        }
    }

    // MARK: - 查词

    private func lookup() async {
        lookupState = .loading
        switch await MojiAPIService.lookup(word: word) {
        case .found(let entry, let foundCandidates):
            candidates = foundCandidates
            selectedTargetId = entry.targetId
            lookupState = .found(entry)
        case .notFound:
            candidates = []
            selectedTargetId = nil
            lookupState = .notFound
        case .failed:
            // 用户决定：查词失败时自动跳转到 Moji辞書（App/网页）。
            // 只有跳转本身打不开时，才在卡片里显示错误。
            if AppConfig.openWordInMoji(word) {
                dismiss()
            } else {
                lookupState = .failed
            }
        }
    }

    // MARK: - 查到

    private func foundView(_ entry: MojiEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 词头：大字 + 假名 + 声调 + 发音喇叭
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(entry.spell)
                            .font(.custom("KleeOne-SemiBold", size: 30, relativeTo: .title))
                        if let pron = entry.pron, !pron.isEmpty {
                            Text(pron)
                                .font(.custom("KleeOne-Regular", size: 17, relativeTo: .body))
                                .foregroundStyle(.secondary)
                        }
                        if let accent = entry.accent, !accent.isEmpty {
                            Text(accent)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        // 发音：只有拿到真实音频地址、且未播放失败时才显示。
                        if let audioURL = entry.audioURL, !audioPlayer.audioFailed {
                            Button {
                                audioPlayer.toggle(url: audioURL)
                            } label: {
                                Image(systemName: audioPlayer.isPlaying
                                      ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                                    .font(.title3)
                                    .foregroundStyle(
                                        audioPlayer.isPlaying ? Color.accentColor : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                audioPlayer.isPlaying ? languageStore.t("正在播放发音") : languageStore.t("播放发音"))
                        }
                    }
                    if let romaji = entry.romaji, !romaji.isEmpty {
                        Text(romaji)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                // 词性 + 中文短释
                if !entry.excerpt.isEmpty {
                    Text(entry.excerpt)
                        .font(.body)
                }

                // 分义项
                if !entry.subMeanings.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(entry.subMeanings.enumerated()), id: \.offset) { index, meaning in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(index + 1).")
                                    .foregroundStyle(.secondary)
                                Text(meaning)
                            }
                            .font(.body)
                        }
                    }
                }

                // 例句（最多 3 条）
                if !entry.examples.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(languageStore.t("例句"))
                            .font(.headline)
                        ForEach(Array(entry.examples.enumerated()), id: \.offset) { _, example in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(example.japanese)
                                    .font(.japaneseBody)
                                if let chinese = example.chinese, !chinese.isEmpty {
                                    Text(chinese)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                // 底部：在 Moji 打开（走原来的跳转逻辑：先 App，未安装则网页）
                Button {
                    AppConfig.openWordInMoji(word)
                    dismiss()
                } label: {
                    Label(languageStore.t("在 Moji 打开"), systemImage: "arrow.up.forward.app")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 未找到

    private var notFoundView: some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(languageStore.tf("moji.notFound", word))
                .font(.headline)
            Text(word.count > 10
                 ? languageStore.t("选词太长了，换个短一点的词试试。")
                 : languageStore.t("Moji辞書里没有这个词，换个词试试，或去 Moji 网页搜索。"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(languageStore.t("在 Moji 中搜索")) {
                AppConfig.openWordInMoji(word)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 失败（自动跳转打不开时才显示）

    private var failedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(languageStore.t("查词失败"))
                .font(.headline)
            Text(languageStore.t("没能打开 Moji辞書，请检查网络后重试。"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(languageStore.t("重试")) {
                Task { await lookup() }
            }
            .buttonStyle(.borderedProminent)
            Button(languageStore.t("在 Moji 中搜索")) {
                if AppConfig.openWordInMoji(word) {
                    dismiss()
                }
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 发音播放器：持有一个 AVPlayer 播 Moji 的发音音频。
/// 播完自动恢复按钮状态；播放失败时标记不可用，卡片把喇叭按钮藏起来。
final class MojiPronunciationPlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    /// 音频播不出来（地址无效 / 网络失败）：卡片据此隐藏喇叭按钮。
    @Published private(set) var audioFailed = false

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?

    /// 点按喇叭：播 / 停切换。播放中再点一次就停下。
    func toggle(url: URL) {
        if isPlaying {
            stop()
            return
        }
        stop()
        audioFailed = false
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            self?.stop()
        }
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async { self?.markFailed() }
        }
        newPlayer.play()
        isPlaying = true
    }

    func stop() {
        player?.pause()
        player = nil
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
            endObserver = nil
        }
        statusObserver?.invalidate()
        statusObserver = nil
        isPlaying = false
    }

    private func markFailed() {
        stop()
        audioFailed = true
    }

    deinit {
        player?.pause()
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        statusObserver?.invalidate()
    }
}
