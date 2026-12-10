// MistakeArchive.swift
// 移出错题：用户在错题详情里点「移出错题」，该题不再显示在错题页，
// 但可以在「我的」>「以往错题」里看到，也能移回来。
// 只存题号集合（UserDefaults，JSON 数组），不碰 SwiftData 模型，
// 所以不用改数据库版本。重做一道题时会自动取消移出（见 MistakeDetailView），
// 这样重做后答错了会重新回到错题页。

import Foundation
import SwiftUI

final class MistakeArchive: ObservableObject {
    private static let storageKey = "mistakes.archivedIDs"

    /// 已移出（归档）的题号集合。
    @Published private(set) var archivedIDs: Set<String> = [] {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            archivedIDs = Set(ids)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(Array(archivedIDs)) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func isArchived(_ questionID: String) -> Bool {
        archivedIDs.contains(questionID)
    }

    /// 移出错题（归档）。
    func archive(_ questionID: String) {
        archivedIDs.insert(questionID)
    }

    /// 移回错题（取消归档）。
    func unarchive(_ questionID: String) {
        archivedIDs.remove(questionID)
    }
}
