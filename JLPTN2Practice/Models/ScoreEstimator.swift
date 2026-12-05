// ScoreEstimator.swift
// 每日练习完成后的百分制估分。
//
// 参考 JLPT 的评分思路：官方用的是尺度得点（按题目难度与区分度换算，
// 换算表不公开），答对难题比答对易题得分高。这里用一个透明的近似：
// 每道题在题库里自带一个难度系数 difficulty（1.0–2.0，
// 由 scripts/assign_difficulty.py 按分组 + 题面特征定），
// 估分 = 答对题目的难度系数之和 / 全部题目的难度系数之和 × 100，四舍五入。
//
// 难度系数规则（见 scripts/assign_difficulty.py）：
//   基础分：A 句子排序 1.5、B 词汇 1.0、C 文法 1.2、D 短篇阅读 1.2、
//          E 长篇阅读 1.5、F 信息检索 1.0
//   B 拟声拟态词 +0.3；C 敬语题 +0.2；E 按文章长度 +0.0–0.3；
//   F 多条件（题干 >= 100 字）+0.2；上限 2.0。
//   2026-12-05 的分布：1.0: 38、1.2: 122、1.3: 20、1.4: 10、
//   1.5: 69、1.6: 1、1.7: 4、1.8: 16（共 280 题）。
//
// 注意：这只是估算，不是 JLPT 官方分数。每日 10 题样本小，
// 估分波动大，仅供参考。

import Foundation

enum ScoreEstimator {
    /// 某分组题目的分值权重（题库里没有 difficulty 字段时兜底用，
    /// 兼容旧缓存；新题库每道题都有 difficulty）。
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

    /// 一道题的有效难度系数：优先用题库里的 difficulty，缺失时按分组兜底。
    static func difficulty(of question: Question) -> Double {
        question.difficulty ?? weight(forGroup: question.group)
    }

    /// 百分制估分（0–100）。correctIDs 为答对题目的 id 集合。
    static func estimatedScore(questions: [Question], correctIDs: Set<String>) -> Int {
        let total = questions.reduce(0.0) { $0 + difficulty(of: $1) }
        guard total > 0 else { return 0 }
        let earned = questions
            .filter { correctIDs.contains($0.id) }
            .reduce(0.0) { $0 + difficulty(of: $1) }
        return Int((earned / total * 100).rounded())
    }
}
