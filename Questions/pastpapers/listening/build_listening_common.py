#!/usr/bin/env python3
"""Shared builder for old-session (2013-2015) listening JSON + txt.
Same schema as PP-2019-07-listening.json; situation only for parts 1-2,
part 3/5 scene sentence prepended to script; part 4 question empty.
"""
import json, os

BASE = os.path.expanduser("~/workspace/jlpt-n2-ios/Questions/pastpapers/listening")
PART_NAMES = {1: "課題理解", 2: "ポイント理解", 3: "概要理解", 4: "即時応答", 5: "総合理解"}


def build(sess, date, title, Q, answers_note, sources, problems, script_note):
    by_part = {}
    questions = []
    for (part, number, sub, situation, question, script, options, ci, diff) in Q:
        by_part[str(part)] = by_part.get(str(part), 0) + 1
        q = {
            "id": f"L-{sess}-{part}-{number}",
            "part": part,
            "partName": PART_NAMES[part],
            "number": number,
            "subQuestion": sub,
            "setDate": date,
            "question": question,
            "script": script,
            "options": options,
            "optionCount": len(options),
            "correctIndex": ci,
            "answerText": options[ci],
            "difficulty": diff,
            "audioStartSec": None,
            "audioEndSec": None,
            "missing": [],
            "source": sources[0],
        }
        if situation is not None:
            q2 = {}
            for k, v in q.items():
                q2[k] = v
                if k == "source":
                    q2["situation"] = situation
            q = q2
        questions.append(q)

    data = {
        "meta": {
            "title": title,
            "examDate": date,
            "setDate": date,
            "totalQuestions": len(questions),
            "byPart": by_part,
            "audio": None,
            "audioTimestampsEstimated": False,
            "audioTimestampsMethod": None,
            "answersNote": answers_note,
            "sources": sources,
            "problems": problems,
            "scriptNote": script_note,
        },
        "questions": questions,
    }

    out_json = os.path.join(BASE, f"PP-{sess}-listening.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")

    ids = [q["id"] for q in questions]
    assert len(ids) == len(set(ids)), "duplicate ids"
    assert len(questions) == data["meta"]["totalQuestions"]
    for q in questions:
        assert q["answerText"] == q["options"][q["correctIndex"]], q["id"]
        assert q["optionCount"] == len(q["options"])
        assert q["script"], q["id"]
    print(f"{sess}: {len(questions)} questions, byPart={by_part}, OK -> {out_json}")

    lines = []
    lines.append("JLPT N2 " + title.split(" ", 2)[2] + " 听力原文（聴解スクリプト）")
    lines.append("来源：" + sources[0])
    lines.append("注意：出版物听力原文（带标点）；答案为真题 PDF 末尾《参考答案》（非官方）；本场无音频")
    lines.append("")
    for q in questions:
        lines.append(f"--- 問題{q['part']}（{q['partName']}）第{q['number']}問 ---")
        if q.get("situation"):
            lines.append(f"【场景】{q['situation']}")
        if q["question"]:
            lines.append(f"【问题】{q['question']}")
        lines.append(f"【原文】{q['script']}")
        opts = " / ".join(f"{i+1}. {o}" for i, o in enumerate(q["options"]))
        lines.append(f"【选项】{opts}")
        lines.append(f"【答案】{q['correctIndex']+1}. {q['answerText']}")
        lines.append("")
    out_txt = os.path.join(BASE, f"PP-{sess}-listening-script.txt")
    with open(out_txt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    print(f"txt -> {out_txt}")
    return data
