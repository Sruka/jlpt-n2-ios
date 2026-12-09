"""把各场真题 PP 文件合并成 Questions/pastpapers.json（App 的真题 tab 读取它）。

用法：python3 scripts/merge_pastpapers.py
输入：Questions/pastpapers.json（已有场次，如 2019-07）+
      PastPapers/PP-YYYY-MM.json（各场，已完成）
输出：Questions/pastpapers.json（全部场次合并）
注意：分场源文件不在 Questions/ 里（2026-12-09 移到 PastPapers/），
以免 Xcode 把它们打进 App 包；合并脚本只读 PastPapers/，写 Questions/pastpapers.json。
规则：explanation 为空是正常的（真题无官方解析，不编造），不按每日题库的
      BankValidator 校验；只校验 id 唯一、4 选项、answerText 一致、
      difficulty 1.0–2.0、每场题数与 meta 一致。
2025-12 无 PP 文件（无可靠题干），不参与合并。
"""
import collections
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PP_DIR = ROOT / "PastPapers"
OUT = ROOT / "Questions" / "pastpapers.json"


def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def main():
    base = load(OUT)
    all_qs = list(base["questions"])
    problems = list(base["meta"].get("problems", []))
    sources = [base["meta"].get("source", "")]
    per_set = dict(base["meta"].get("perSet", {}))
    seen_dates = {q["setDate"] for q in all_qs}
    files = sorted(PP_DIR.glob("PP-*.json"))
    for f in files:
        data = load(f)
        qs = data["questions"]
        meta = data.get("meta", {})
        # 该场若已在 base 里，用 PP 文件的版本替换（保证 PP 文件的修正能进来）
        dates = {q["setDate"] for q in qs}
        if dates <= seen_dates:
            all_qs = [q for q in all_qs if q["setDate"] not in dates]
            seen_dates -= dates
            print(f"替换 {f.name}（已有旧版）")
        if meta.get("totalQuestions") != len(qs):
            print(f"WARN {f.name}: meta.totalQuestions={meta.get('totalQuestions')}，实际 {len(qs)}")
        all_qs.extend(qs)
        seen_dates |= dates
        for p in meta.get("problems", []):
            problems.append(f"[{f.stem}] {p}")
        if meta.get("source"):
            sources.append(meta["source"])
        for d, info in meta.get("perSet", {}).items():
            per_set[d] = info
        print(f"合并 {f.name}：{len(qs)} 题（{sorted(dates)}）")

    # 校验（真题专用规则：explanation 允许为空）
    errors = []
    for i, c in collections.Counter(q["id"] for q in all_qs).items():
        if c > 1:
            errors.append(f"重复 id: {i}")
    for q in all_qs:
        qid = q.get("id", "?")
        opts = q.get("options", [])
        if len(opts) != 4:
            errors.append(f"{qid}: 选项不是 4 个")
        elif not (0 <= q.get("correctIndex", -1) < 4):
            errors.append(f"{qid}: correctIndex 越界")
        elif opts[q["correctIndex"]].strip() != q.get("answerText", "").strip():
            errors.append(f"{qid}: answerText 与 options[correctIndex] 不一致")
        for k in ("group", "groupName", "stem", "answerText", "setDate"):
            if not str(q.get(k, "")).strip():
                errors.append(f"{qid}: 缺少 {k}")
        d = q.get("difficulty")
        if d is None:
            errors.append(f"{qid}: 缺少 difficulty")
        elif isinstance(d, bool) or not isinstance(d, (int, float)) or not (1.0 <= d <= 2.0):
            errors.append(f"{qid}: difficulty 非法 {d}")
        if q.get("explanation") not in (None, ""):
            errors.append(f"{qid}: 真题 explanation 应为空")
    if errors:
        print("\n".join("ERROR " + e for e in errors))
        raise SystemExit(1)

    by_group = dict(collections.Counter(q["group"] for q in all_qs))
    # 按考试日期排序，题目按场次、题号排
    all_qs.sort(key=lambda q: (q["setDate"], q["id"]))
    meta = {
        "title": "JLPT N2 历年真题",
        "source": "；".join(s for s in sources if s),
        "sets": len({q["setDate"] for q in all_qs}),
        "totalQuestions": len(all_qs),
        "byGroup": by_group,
        "perSet": per_set,
        "problems": problems,
    }
    OUT.write_text(
        json.dumps({"meta": meta, "questions": all_qs}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(f"OK: {len(all_qs)} 题，{meta['sets']} 场，byGroup={by_group}")


if __name__ == "__main__":
    main()
