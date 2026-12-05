"""把解析出的听力原文/问题/选项写回 PP-2019-07-listening.json，
并生成纯文本版 PP-2019-07-listening-script.txt。
规则：只填字幕中确实有的内容；問題5 質問2 与質問1 共用同一段长对话，
script 复制質問1 的对话；不编造任何内容。
用法：python3 update_json.py
"""
import json
from pathlib import Path

HERE = Path(__file__).parent
LISTEN = Path("/home/hatch/workspace/jlpt-n2-ios/Questions/pastpapers/listening")
PARSED = json.load(open(HERE / "parsed-2019-07-listening.json"))
OLD = json.load(open(LISTEN / "PP-2019-07-listening.json"))

def qid(part, number, sub):
    if part == 5 and number == 3:
        return "L-2019-07-5-3" if sub == 1 else "L-2019-07-5-4"
    return "L-2019-07-%d-%d" % (part, number)

pmap = {}
for r in PARSED:
    pmap[qid(r["part"], r["number"], r.get("subQuestion"))] = r

# 問題5 3番的質問2 共用質問1 的对话
pmap["L-2019-07-5-4"]["script"] = pmap["L-2019-07-5-3"]["script"]

PART_NAMES = {1: "課題理解", 2: "ポイント理解", 3: "概要理解", 4: "即時応答", 5: "総合理解"}

n_filled_script = 0
n_filled_q = 0
n_filled_opts = 0
for q in OLD["questions"]:
    r = pmap.get(q["id"])
    if r is None:
        print("WARN no parsed for", q["id"])
        continue
    if r.get("script"):
        q["script"] = r["script"]
        n_filled_script += 1
    if r.get("question"):
        q["question"] = r["question"]
        n_filled_q += 1
    if not q.get("options") and r.get("options"):
        q["options"] = r["options"]
        q["optionCount"] = len(r["options"])
        n_filled_opts += 1
    if not q.get("answerText") and q.get("options"):
        q["answerText"] = q["options"][q["correctIndex"]]
    if r.get("situation"):
        q["situation"] = r["situation"]
    missing = []
    if not q.get("script"):
        missing.append("script（听力原文，无可靠文字来源）")
    if not q.get("question") and q["part"] != 4:
        missing.append("question（口头问题，无文字来源）")
    if not q.get("options"):
        missing.append("options（口头，无文字来源）")
    q["missing"] = missing
    q["source"] = "原文/问题/选项：YouTube transcript 视频 V7EsU9eOV2c 日文字幕（自动生成），与 cGTXWthqSrE 字幕交叉核对；答案：帝京参考答案"

ids = [q["id"] for q in OLD["questions"]]
assert len(ids) == len(set(ids)), "duplicate id"
for q in OLD["questions"]:
    opts = q.get("options", [])
    if opts:
        assert 0 <= q["correctIndex"] < len(opts), q["id"]
        assert opts[q["correctIndex"]].strip() == q.get("answerText", "").strip(), q["id"]
    assert 1.0 <= q["difficulty"] <= 2.0, q["id"]
times = [(q["audioStartSec"], q["audioEndSec"]) for q in OLD["questions"]]
assert all(a < b for a, b in times), "bad time range"
assert all(times[i][1] <= times[i + 1][0] for i in range(len(times) - 1)), "timestamps not monotonic"

OLD["meta"]["sources"] = [
    "试卷与选项：成都帝京日语《N2 7-2019.pdf》（28 页重排版，learnjapaneseaz Google Drive 合集）p26–28",
    "答案：同一合集《Đáp án N2 7-2019.pdf》（帝京参考答案，第三部分）",
    "音频：同一合集 Nghe N2 7-2019.mp3",
    "听力原文/口头问题/口头选项：YouTube transcript 视频（Ánh sensei 播放列表第 28 项，V7EsU9eOV2c）日文字幕（YouTube 自动生成），与同场讲解视频 cGTXWthqSrE 的日文字幕交叉核对；同音词/表记按语义与另一路字幕裁决，疑点记入 problems",
]
OLD["meta"]["scriptNote"] = (
    "script 为 YouTube 自动生成字幕整理（非官方聴解スクリプト）；"
    "字幕无标点，原文按字幕原样整理，仅修正两路字幕交叉核对确认的误听；"
    "問題5 3番的質問1/質問2 共用同一段长对话。"
)
OLD["meta"]["problems"] = [
    p for p in OLD["meta"].get("problems", [])
    if "听力原文" not in p and "口头问题" not in p and "选项" not in p
] + [
    "script 来源为 YouTube 自动生成字幕（非官方聴解スクリプト），已与另一视频的字幕交叉核对并修正确认的误听（如 聴解/懲戒、店員/定員、机や椅子、怖そう/壊そう）；仍可能残留同音误听，疑点：問題4 Q1 选项1 首字（ええ、ないんですか——两路字幕分别为 ええ/ちえ，取 ええ）；問題3 Q4 作家名 山田一（读 はじめ）。",
    "字幕无标点，script 按字幕原样、无标点整理。",
    "問題2 为 5 题（非标准 6 题）、問題5 为 4 题（非标准 3 题）：以试卷 p27（5問）、p28（4問）为准；答案位数（問題2 5 位、問題5 4 位）与之吻合。",
    "問題5 的 4 道题与 3 段长对话的对应关系：1番 1 问、2番 1 问、3番 2 问（質問1/質問2），与试卷标注一致；答案按顺序取 2421（質問1=2、質問2=1）。",
    "音频时间戳为估算：按停顿规律切分，問題2 每题含约 20 秒读选项时间；問題5 末尾含结束语（约 2740–2786 秒）。",
]

json.dump(OLD, open(LISTEN / "PP-2019-07-listening.json", "w", encoding="utf-8"),
          ensure_ascii=False, indent=2)
print("filled script=%d question=%d options=%d" % (n_filled_script, n_filled_q, n_filled_opts))
print("total questions:", len(OLD["questions"]))
print("with script:", sum(1 for q in OLD["questions"] if q.get("script")))
print("with question:", sum(1 for q in OLD["questions"] if q.get("question")))
print("with options:", sum(1 for q in OLD["questions"] if q.get("options")))
print("with answerText:", sum(1 for q in OLD["questions"] if q.get("answerText")))

lines = []
lines.append("JLPT N2 2019年7月 听力原文（聴解スクリプト）")
lines.append("来源：YouTube transcript 视频 V7EsU9eOV2c 日文字幕（自动生成），与 cGTXWthqSrE 字幕交叉核对")
lines.append("注意：非官方聴解スクリプト；字幕无标点，原文按字幕原样整理；答案为帝京参考答案（非官方）")
lines.append("")

def sort_key(q):
    sub = 0
    if q.get("subQuestion"):
        sub = 1 if q["subQuestion"] == "質問1" else 2
    return (q["part"], q["number"], sub)

for q in sorted(OLD["questions"], key=sort_key):
    head = "--- 問題%d（%s）第%d問" % (q["part"], PART_NAMES[q["part"]], q["number"])
    if q.get("subQuestion"):
        head += " " + q["subQuestion"]
    head += " ---"
    lines.append(head)
    if q.get("situation"):
        lines.append("【场景】" + q["situation"])
    if q.get("question"):
        lines.append("【问题】" + q["question"])
    if q.get("script"):
        lines.append("【原文】" + q["script"])
    if q.get("options"):
        opts = " / ".join("%d. %s" % (i + 1, o) for i, o in enumerate(q["options"]))
        lines.append("【选项】" + opts)
    if q.get("answerText"):
        lines.append("【答案】%d. %s" % (q["correctIndex"] + 1, q["answerText"]))
    lines.append("")
Path(LISTEN / "PP-2019-07-listening-script.txt").write_text(
    "\n".join(lines), encoding="utf-8")
print("wrote PP-2019-07-listening-script.txt")
