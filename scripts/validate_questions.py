"""校验周拆分后的题库（manifest + 各周文件）：推送前的本地检查。

用法：
    python3 scripts/validate_questions.py            # 默认校验 Questions/manifest.json
    python3 scripts/validate_questions.py Questions/manifest.json
    python3 scripts/validate_questions.py Questions/2026/11/week-2026-11-30.json
        # 只校验单个周文件（新加一套后快速检查）

退出码 0 表示通过；1 表示有错误（警告不阻断）。
规则与 App 内的 BankValidator 一致，另加：每套 10 题、日期连续、
答案位置分布警告（单套内某一位置超过 6 题时警告）。
manifest 模式还检查：每个周文件的 meta 与内容一致、manifest 按时间顺序、
id 全库唯一、日期全库连续（无缺口）。
"""
import collections
import datetime
import json
import sys
from pathlib import Path

# 已知的休息日：这些日期没有套是故意的，不算断档。
# 2026-12-06 是 JLPT 考试日（用户当天参加 N2 考试），题库文档
# docs/questions-schema.md 已注明“12-06 休息日，无题”。
KNOWN_REST_DAYS = {datetime.date(2026, 12, 6)}


def check_questions(qs, errors, warnings):
    # 1. id 唯一
    for i, c in collections.Counter(q["id"] for q in qs).items():
        if c > 1:
            errors.append(f"重复 id: {i}")

    # 2. 单题字段
    for q in qs:
        qid = q.get("id", "?")
        if q.get("group") not in list("ABCDEF"):
            errors.append(f"{qid}: group 非法")
        opts = q.get("options", [])
        if len(opts) != 4:
            errors.append(f"{qid}: 选项不是 4 个")
        elif not (0 <= q.get("correctIndex", -1) < 4):
            errors.append(f"{qid}: correctIndex 越界")
        elif opts[q["correctIndex"]].strip() != q.get("answerText", "").strip():
            errors.append(f"{qid}: answerText 与 options[correctIndex] 不一致")
        for k in ("groupName", "stem", "explanation", "answerText", "setDate"):
            if not str(q.get(k, "")).strip():
                errors.append(f"{qid}: 缺少 {k}")
        try:
            datetime.date.fromisoformat(q["setDate"])
        except Exception:
            errors.append(f"{qid}: setDate 格式错误")
        d = q.get("difficulty")
        if d is None:
            errors.append(f"{qid}: 缺少 difficulty")
        elif not isinstance(d, (int, float)) or not (1.0 <= d <= 2.0):
            errors.append(f"{qid}: difficulty 非法 ({d})，应在 1.0–2.0")

    # 3. 每套 10 题 + 日期连续（日期缺口正是这次轮换错位的根因）
    sets = collections.defaultdict(list)
    for q in qs:
        sets[q["setDate"]].append(q)
    for d, items in sets.items():
        if len(items) != 10:
            errors.append(f"{d}: 该套有 {len(items)} 题，应为 10")
    days = sorted(datetime.date.fromisoformat(d) for d in sets)
    for a, b in zip(days, days[1:]):
        if (b - a).days != 1:
            missing = [a + datetime.timedelta(days=i) for i in range(1, (b - a).days)]
            if all(d in KNOWN_REST_DAYS for d in missing):
                continue  # 已知的休息日（见下），不是断档
            errors.append(f"日期不连续: {a} → {b}")

    # 4. 答案位置分布（警告，不阻断）
    for d in sorted(sets):
        dist = collections.Counter(q["correctIndex"] for q in sets[d])
        if max(dist.values()) > 6:
            warnings.append(f"{d}: 答案位置偏斜 {dict(dist)}")
    return sets


def validate_manifest(manifest_path: Path):
    root = manifest_path.parent
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    files = manifest.get("files", [])
    errors, warnings = [], []
    if not files:
        errors.append("manifest 里没有文件")
        return errors, warnings, 0, 0
    all_qs = []
    prev_monday = None
    for rel in files:
        path = root / rel
        if not path.exists():
            errors.append(f"manifest 列出的文件不存在: {rel}")
            continue
        data = json.loads(path.read_text(encoding="utf-8"))
        qs = data["questions"]
        meta = data.get("meta", {})
        # 周文件 meta 与内容一致
        if meta.get("totalQuestions") != len(qs):
            errors.append(f"{rel}: meta.totalQuestions={meta.get('totalQuestions')}，实际 {len(qs)}")
        if meta.get("sets") != len({q["setDate"] for q in qs}):
            errors.append(f"{rel}: meta.sets={meta.get('sets')}，实际 {len({q['setDate'] for q in qs})}")
        # 文件名里的周一与该周第一套的周一一致，且 manifest 按时间顺序
        monday = datetime.date.fromisoformat(Path(rel).stem.removeprefix("week-"))
        if prev_monday is not None and monday <= prev_monday:
            errors.append(f"manifest 顺序不对: {rel} 不在 {prev_monday} 之后")
        prev_monday = monday
        first = min(datetime.date.fromisoformat(q["setDate"]) for q in qs)
        if (first - monday).days < 0 or (first - monday).days > 6:
            errors.append(f"{rel}: 文件名周一 {monday} 与内容第一套 {first} 不符")
        all_qs.extend(qs)
    sets = check_questions(all_qs, errors, warnings)
    return errors, warnings, len(all_qs), len(sets)


def main():
    arg = sys.argv[1] if len(sys.argv) > 1 else "Questions/manifest.json"
    path = Path(arg)
    if path.name == "manifest.json":
        errors, warnings, n_q, n_sets = validate_manifest(path)
        n_files = len(json.loads(path.read_text(encoding="utf-8")).get("files", []))
        label = f"{n_q} questions, {n_sets} sets, {n_files} 个周文件"
    else:
        data = json.loads(path.read_text(encoding="utf-8"))
        errors, warnings = [], []
        sets = check_questions(data["questions"], errors, warnings)
        label = f"{len(data['questions'])} questions, {len(sets)} sets（单文件）"
    for w in warnings:
        print("WARN", w)
    if errors:
        print("\n".join("ERROR " + e for e in errors))
        sys.exit(1)
    print(f"OK: {label}")


if __name__ == "__main__":
    main()
