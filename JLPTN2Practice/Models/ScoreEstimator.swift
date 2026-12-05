// ScoreEstimator.swift
// 每日练习完成后的百分制估分。
//
// 参考 JLPT 的评分思路：官方用的是尺度得点（按题目难度与区分度换算，
// 换算表不公开），答对难题比答对易题得分高。这里用一个透明的近似：
// 每道题按所属分组给一个难度权重，估分 = 答对题目的权重之和 / 全部题目
// 的权重之和 × 100，四舍五入。
//
// 权重表（按题型难度定）：
//   A 文法·句子排序（★）：1.5 —— 四项排序，难度最高
//   E 长篇阅读·作者观点：1.5 —— 长文推理，难度最高
//   C 文法·敬语授受接续：1.2
//   D 短篇阅读：1.2
//   B 词汇·用法与近义：1.0
//   F 信息检索：1.0
//
// 注意：这只是估算，不是 JLPT 官方分数。每日 10 题样本小，
// 估分波动大，仅供参考。

import Foundation

enum ScoreEstimator {
    /// 某分组题目的分值权重。
    static func weight(forGroup group: String) -> Double {
        switch group {
        case "A", "E":
            return 1.5
        case "C", "D":
            return 1.2
        default:
            return 1.0
        }
    }

    /// 百分制估分（0–100）。correctIDs 为答对题目的 id 集合。
    static func estimatedScore(questions: [Question], correctIDs: Set<String>) -> Int {
        let total = questions.reduce(0.0) { $0 + weight(forGroup: $1.group) }
        guard total > 0 else { return 0 }
        let earned = questions
            .filter { correctIDs.contains($0.id) }
            .reduce(0.0) { $0 + weight(forGroup: $1.group) }
        return Int((earned / total * 100).rounded())
    }
}
