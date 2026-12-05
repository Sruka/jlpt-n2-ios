"""校验 Questions/questions.json：题库推送前的本地检查。
用法：python3 scripts/validate_questions.py Questions/questions.json
退出码 0 表示通过；1 表示有错误（警告不阻断）。
规则与 App 内的 BankValidator 一致，另加：每套 10 题、日期连续、
答案位置分布警告（单套内某一位置超过 6 题时警告）。
"""
import collections
import datetime
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
qs = data["questions"]
errors, warnings = [], []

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
        errors.append(f"日期不连续: {a} → {b}")

# 4. 答案位置分布（警告，不阻断）
for d in sorted(sets):
    dist = collections.Counter(q["correctIndex"] for q in sets[d])
    if max(dist.values()) > 6:
        warnings.append(f"{d}: 答案位置偏斜 {dict(dist)}")

for w in warnings:
    print("WARN", w)
if errors:
    print("\n".join("ERROR " + e for e in errors))
    sys.exit(1)
print(f"OK: {len(qs)} questions, {len(sets)} sets")
