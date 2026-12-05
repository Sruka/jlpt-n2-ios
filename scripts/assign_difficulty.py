#!/usr/bin/env python3
"""给一个周文件的每道题加难度系数 difficulty（1.0–2.0，步长 0.1）。
题库已按周拆分（见 docs/questions-schema.md），每次只对当周文件跑一遍。

规则（写死在这里，保证每次生成新题都用同一标准；见 docs/questions-schema.md）：
- 基础分（按分组题型难度）：
    A 句子排序 1.5、B 词汇 1.0、C 文法 1.2、D 短篇阅读 1.2、E 长篇阅读 1.5、F 信息检索 1.0
- B：拟声拟态词（选项含平假名叠词，如 わいわい）+0.3 —— 已知弱项，确实更难
- C：敬语题（题干/选项/解析含 敬語/尊敬/謙譲/いらっしゃ/おっしゃ/くださいます/いただ/申し上げ）+0.2
- E：按文章长度——passage >= 300 字 +0.3（全文 400–500 字的大文章），
  200–300 字 +0.2，100–200 字 +0.1，<100 字 +0.0（早期短引用格式）
- F：题干 >= 100 字（多条件叠加）+0.2，否则 +0.0
- A、D：无可靠区分信号，保持基础分
- 上限 2.0（目前最高 1.8）

用法：
    python3 scripts/assign_difficulty.py Questions/2026/11/week-2026-11-30.json
幂等：已有的 difficulty 会被同一规则重算覆盖。
"""

import json
import re
import sys

BASE = {"A": 1.5, "B": 1.0, "C": 1.2, "D": 1.2, "E": 1.5, "F": 1.0}

KEIGO_MARKERS = ["敬語", "尊敬", "謙譲", "いらっしゃ", "おっしゃ",
                 "くださいます", "いただ", "申し上げ"]
HIRA_REDUP = re.compile(r"([\u3041-\u3096])\1|([\u3041-\u3096]{2})\2")


def difficulty(q):
    g = q["group"]
    d = BASE.get(g, 1.0)
    if g == "B":
        if HIRA_REDUP.search(" ".join(q.get("options", []))):
            d += 0.3
    elif g == "C":
        text = q.get("stem", "") + " " + " ".join(q.get("options", [])) + " " + q.get("explanation", "")
        if any(k in text for k in KEIGO_MARKERS):
            d += 0.2
    elif g == "E":
        n = len(q.get("passage", "") or "")
        if n >= 300:
            d += 0.3
        elif n >= 200:
            d += 0.2
        elif n >= 100:
            d += 0.1
    elif g == "F":
        if len(q.get("stem", "")) >= 100:
            d += 0.2
    return round(min(d, 2.0), 1)


def main(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    for q in data["questions"]:
        q["difficulty"] = difficulty(q)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    from collections import Counter
    dist = Counter(q["difficulty"] for q in data["questions"])
    print(f"OK: {len(data['questions'])} questions, difficulty distribution: {dict(sorted(dist.items()))}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("用法：python3 scripts/assign_difficulty.py Questions/<年>/<月>/week-<周一>.json")
        sys.exit(2)
    main(sys.argv[1])
