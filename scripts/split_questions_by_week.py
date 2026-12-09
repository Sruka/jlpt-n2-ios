#!/usr/bin/env python3
"""把 Questions/questions.json 按周拆成一周一个文件（一次性迁移脚本，已完成）。

迁移已完成（2026-12-05），源文件 Questions/questions.json 已于 2026-12-09
从仓库删除，本脚本仅作记录，不再运行。
"""

规则（与 docs/questions-schema.md 一致）：
- 周 = 周一至周日（ISO 周）。文件名 week-<周一日期>.json，如 week-2026-11-09.json。
- 文件夹 = 周一的年份/月份，如 Questions/2026/11/week-2026-11-09.json。
- 每周文件与原 questions.json 同结构：{meta, questions}，meta 里写该周的
  sets / totalQuestions / byGroup / perSet（只含本周的套）。
- 同时生成 Questions/manifest.json：{version: 1, files: [相对路径（按时间顺序）]}，
  App 先拉 manifest，再并行拉各周文件合并。

用法：
    python3 scripts/split_questions_by_week.py Questions/questions.json
拆完后请跑 python3 scripts/validate_questions.py 核对，再删旧文件。
"""
import collections
import datetime
import json
import sys
from pathlib import Path


def monday_of(d: datetime.date) -> datetime.date:
    return d - datetime.timedelta(days=d.weekday())


def main(src: str) -> None:
    src_path = Path(src)
    root = src_path.parent
    data = json.loads(src_path.read_text(encoding="utf-8"))
    questions = data["questions"]
    old_meta = data.get("meta", {})

    by_week: dict[datetime.date, list] = collections.defaultdict(list)
    for q in questions:
        d = datetime.date.fromisoformat(q["setDate"])
        by_week[monday_of(d)].append(q)

    files: list[str] = []
    for monday in sorted(by_week):
        week_qs = sorted(by_week[monday], key=lambda q: (q["setDate"], q["id"]))
        dates = sorted({q["setDate"] for q in week_qs})
        sets = len(dates)
        per_set = {
            d: old_meta.get("perSet", {}).get(d, {})
            for d in dates
            if d in old_meta.get("perSet", {})
        }
        meta = {
            "title": old_meta.get("title", "JLPT N2 每日练习题库"),
            "week": monday.isoformat(),
            "weekStart": dates[0],
            "weekEnd": dates[-1],
            "sets": sets,
            "totalQuestions": len(week_qs),
            "byGroup": dict(sorted(collections.Counter(q["group"] for q in week_qs).items())),
        }
        if per_set:
            meta["perSet"] = per_set
        rel = f"{monday.year}/{monday.month:02d}/week-{monday.isoformat()}.json"
        out = root / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(
            json.dumps({"meta": meta, "questions": week_qs}, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        files.append(rel)
        print(f"{rel}: {sets} 套 · {len(week_qs)} 题（{dates[0]} ~ {dates[-1]}）")

    manifest = {"version": 1, "files": files}
    (root / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    total_sets = len({q["setDate"] for q in questions})
    print(f"manifest.json: {len(files)} 个周文件 · {total_sets} 套 · {len(questions)} 题")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "Questions/questions.json")
