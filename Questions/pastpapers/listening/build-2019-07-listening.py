#!/usr/bin/env python3
"""生成 2019-07 N2 听力试点文件 PP-2019-07-listening.json。

数据来源（全部可查，不编造）：
- 选项（問題1、問題2、問題5 質問1/2）：成都帝京日语重排版试卷
  《N2 7-2019.pdf》p26–28（learnjapaneseaz Google Drive 合集内），
  按印刷原文照录（含平假名表记）。
- 答案（30 题）：同一合集内《Đáp án N2 7-2019.pdf》（帝京参考答案，
  第三部分：問題1 43413、問題2 43322、問題3 22413、問題4 12233 11332 1、
  問題5 2421）。非官方；JEES 不公布官方答案；单一来源，未交叉核对。
- 音频：同一合集内 Nghe N2 7-2019.mp3（已拷到 audio/2019-07-listening.mp3）。
- 听力原文（script）与口头问题（question）：无可靠文字来源，未收录，
  字段留空并记入 missing；問題3/問題4/問題5 1番·2番的选项亦为口头，
  同样留空。不要凭空补写。
- 音频时间戳：ffmpeg silencedetect（-40dB）+ 题型结构估算，±10–20 秒，
  待 transcript 核对。meta.audioTimestampsEstimated=true。

结构说明（以试卷为准，与“标准 6/3”不同）：
- 問題1 課題理解 5 题、問題2 ポイント理解 5 题（试卷写明 5問）、
  問題3 概要理解 5 题、問題4 即時応答 11 题（每题 3 个选项）、
  問題5 総合理解 4 题（试卷写明 4問；3 段长对话：1番 1 问、2番 1 问、
  第 3 段 2 问=質問1/質問2；问题5 的题/话映射待 transcript 核对）。
- 問題3、問題4 试卷上无任何印刷内容；問題5 1番·2番无印刷内容，
  只有質問1/質問2 的选项印在卷上。
"""
import json
from pathlib import Path

OUT = Path(__file__).resolve().parent / "PP-2019-07-listening.json"
SET_DATE = "2019-07-07"

# (part, number, subQuestion, options, answer(1-based), difficulty, audioStart, audioEnd)
RAW = [
    # 問題1 課題理解（选项印在卷上 p26）
    (1, 1, None, ["れいぞうこを友達にあげる", "れいぞうこをそだいゴミとして出す",
                  "市役所で手続きをする", "ひっこし会社に問い合わせる"], 4, 1.0, 95, 177),
    (1, 2, None, ["じこしょうかいをいれる", "難しい言葉に説明を加える",
                  "文をつなぐ言葉を追加する", "全体的に短くする"], 3, 1.0, 177, 252),
    (1, 3, None, ["内側に折り、ボタンで留める", "内側に折り、糸で留める",
                  "外側に折り、ボタンで留める", "外側に折り、糸で留める"], 4, 1.0, 252, 343),
    (1, 4, None, ["社長の予定をかくにんする", "イベントのこうほびをだす",
                  "会場を予約する", "しょうたいする人のめいぼを作る"], 1, 1.0, 343, 425),
    (1, 5, None, ["ペンキぬりを手伝う", "自転車置き場のそうじをする",
                  "自分の自転車を駐車場に運ぶ", "自転車のかぎを預ける"], 3, 1.0, 425, 532),
    # 問題2 ポイント理解（选项印在卷上 p27；每题先有约 20 秒读选项时间）
    (2, 1, None, ["写真がきれいにいんさつできるから", "インクの容量が大きいから",
                  "いんさつのスピードが速いから", "紙の書籍を電子データにできるから"], 4, 1.2, 585, 685),
    (2, 2, None, ["きかくした商品の売り上げが1位になったこと",
                  "じょうしが自由に仕事をさせてくれたこと",
                  "きかくした商品を知人がほめてくれたこと",
                  "次のきかくへの期待が高いこと"], 3, 1.2, 698, 785),
    (2, 3, None, ["この教室でボランティアをしたことがある人",
                  "遊びを教えるのが上手な人", "子どもの話を聞いてあげられる人",
                  "勉強を教えるのが上手な人"], 3, 1.2, 802, 914),
    (2, 4, None, ["店に入るとすぐ話しかけてきたこと", "買い物の間ずっとそばにいたこと",
                  "言葉遣いが難しかったこと", "高い商品をすすめてきたこと"], 2, 1.2, 934, 1021),
    (2, 5, None, ["こどものためのきかくを増やす", "大人向けのイベントを夜も行う",
                  "学習スペースのせつびをよくする", "図書館のせんでんのしかたを工夫する"], 2, 1.2, 1038, 1143),
    # 問題3 概要理解（选项为口头，无文字来源）
    (3, 1, None, [], 2, 1.3, 1143, 1322),
    (3, 2, None, [], 2, 1.3, 1322, 1420),
    (3, 3, None, [], 4, 1.3, 1420, 1509),
    (3, 4, None, [], 1, 1.3, 1509, 1621),
    (3, 5, None, [], 3, 1.3, 1621, 1714),
    # 問題4 即時応答（原话+3 个回应选项均为口头）
    (4, 1, None, [], 1, 1.0, 1765, 1782),
    (4, 2, None, [], 2, 1.0, 1782, 1818),
    (4, 3, None, [], 2, 1.0, 1818, 1852),
    (4, 4, None, [], 3, 1.0, 1852, 1886),
    (4, 5, None, [], 3, 1.0, 1886, 1917),
    (4, 6, None, [], 1, 1.0, 1917, 1950),
    (4, 7, None, [], 1, 1.0, 1950, 1985),
    (4, 8, None, [], 3, 1.0, 1985, 2021),
    (4, 9, None, [], 3, 1.0, 2021, 2059),
    (4, 10, None, [], 2, 1.0, 2059, 2095),
    (4, 11, None, [], 1, 1.0, 2095, 2132),
    # 問題5 総合理解（1番·2番选项为口头；質問1/質問2 选项印在卷上 p28）
    (5, 1, None, [], 2, 1.5, 2190, 2345),
    (5, 2, None, [], 4, 1.5, 2345, 2485),
    (5, 3, "質問1", ["東小学校", "西小学校", "南小学校", "北小学校"], 2, 1.5, 2485, 2651),
    (5, 4, "質問2", ["東小学校", "西小学校", "南小学校", "北小学校"], 1, 1.5, 2651, 2740),
]

PART_NAMES = {1: "課題理解", 2: "ポイント理解", 3: "概要理解", 4: "即時応答", 5: "総合理解"}
PART_OPTION_COUNTS = {1: 4, 2: 4, 3: 4, 4: 3, 5: 4}


def build():
    questions = []
    for part, num, sub, options, ans, diff, a0, a1 in RAW:
        qid = f"L-2019-07-{part}-{num}"
        missing = []
        if not options:
            missing.append("options（口头，无文字来源）")
        missing.append("script（听力原文，无可靠文字来源）")
        missing.append("question（口头问题，无文字来源）")
        questions.append({
            "id": qid,
            "part": part,
            "partName": PART_NAMES[part],
            "number": num,
            "subQuestion": sub,
            "setDate": SET_DATE,
            "question": "",
            "script": "",
            "options": options,
            "optionCount": PART_OPTION_COUNTS[part],
            "correctIndex": ans - 1,
            "answerText": options[ans - 1] if options else "",
            "difficulty": diff,
            "audioStartSec": a0,
            "audioEndSec": a1,
            "missing": missing,
            "source": "选项：帝京重排版试卷；答案：帝京参考答案（第三部分）" if options
                      else "答案：帝京参考答案（第三部分）；选项/原文/问题：口头，待转录",
        })
    meta = {
        "title": "JLPT N2 2019年7月 听力真题（试点）",
        "examDate": SET_DATE,
        "setDate": SET_DATE,
        "totalQuestions": len(questions),
        "byPart": {"1": 5, "2": 5, "3": 5, "4": 11, "5": 4},
        "audio": {
            "file": "audio/2019-07-listening.mp3",
            "format": "mp3",
            "codec": "mp3",
            "sampleRate": 44100,
            "channels": 2,
            "bitRate": 128000,
            "durationSec": 2786.8,
            "sizeBytes": 44590019,
            "source": "Google Drive 合集 N2 7-2019.zip（learnjapaneseaz 转载，内含试卷+答案+原录音 MP3）",
            "verified": "ffprobe + 全文件解码无错误；4 处抽查音量正常（语音，非静音/音乐）",
        },
        "audioTimestampsEstimated": True,
        "audioTimestampsMethod": "ffmpeg silencedetect（-40dB）找长停顿 + 题型结构推算；±10–20 秒，待 transcript 核对",
        "answersNote": "答案为成都帝京日语参考答案（非官方；JEES 不公布官方答案）；单一来源，未交叉核对。",
        "sources": [
            "试卷与选项：成都帝京日语《N2 7-2019.pdf》（28 页重排版，learnjapaneseaz Google Drive 合集）p26–28",
            "答案：同一合集《Đáp án N2 7-2019.pdf》（帝京参考答案，第三部分）",
            "音频：同一合集 Nghe N2 7-2019.mp3",
            "结构交叉核对：YouTube 播放列表“Nghe hiểu N2”（Ánh sensei）含 7/2019 问答与 transcript 两个视频，确认场次存在；无文字版原文。",
        ],
        "problems": [
            "听力原文（script）无可靠文字来源：Scribd《n2 2019年7月真题+答案+详解+听力原文》只给首页面板文本（扫描件，取不到全文）；YouTube transcript 视频（V7EsU9eOV2c）只有画面文字，无字幕/描述文本；沪江历年答案汇总只有答案链接，无原文；本地无法跑 ASR（可用内存约 400MB，faster-whisper 未装）。原文与口头问题、口头选项需转录音频补齐，未编造。",
            "問題2 为 5 题（非标准 6 题）、問題5 为 4 题（非标准 3 题）：以试卷 p27（5問）、p28（4問）为准；答案位数（問題2 5 位、問題5 4 位）与之吻合。",
            "問題5 的 4 道题与 3 段长对话的对应关系未完全确定：试卷只标 1番·2番（无印刷内容）与第 3 段的質問1/質問2；本文件按“1番 1 问、2番 1 问、第 3 段 2 问”排列，答案按顺序取 2421（質問1=2、質問2=1），待 transcript 核对。",
            "問題3、問題4 试卷上无任何印刷内容，选项与问题均为口头；問題5 1番·2番亦然。本文件这些题的 options/question/script 留空。",
            "difficulty 为估值（1.0–1.5）：問題1 1.0、問題2 1.2、問題3 1.3、問題4 1.0、問題5 1.5；与笔试 assign_difficulty.py 的规则不同，听力暂无按题型自动打分规则。",
            "音频时间戳为估算：按停顿规律切分，問題2 每题含约 20 秒读选项时间；問題5 末尾含结束语（约 2740–2786 秒）。",
        ],
    }
    return {"meta": meta, "questions": questions}


def validate(data):
    errs = []
    qs = data["questions"]
    assert len(qs) == 30, len(qs)
    ids = [q["id"] for q in qs]
    assert len(set(ids)) == len(ids), "重复 id"
    for q in qs:
        if q["options"]:
            assert len(q["options"]) == q["optionCount"], q["id"]
            assert 0 <= q["correctIndex"] < len(q["options"]), q["id"]
            assert q["options"][q["correctIndex"]] == q["answerText"], q["id"]
        else:
            assert q["answerText"] == "", q["id"]
            assert 0 <= q["correctIndex"] < q["optionCount"], q["id"]
        assert 1.0 <= q["difficulty"] <= 2.0, q["id"]
        assert q["audioStartSec"] < q["audioEndSec"], q["id"]
    # 时间戳单调递增
    seq = [(q["audioStartSec"], q["audioEndSec"]) for q in qs]
    assert all(seq[i][1] <= seq[i + 1][0] for i in range(len(seq) - 1)), "时间戳不单调"
    print("validate OK: 30 题，id 唯一，选项/答案一致，时间戳单调")


if __name__ == "__main__":
    data = build()
    validate(data)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")
    have_opts = sum(1 for q in data["questions"] if q["options"])
    print(f"有选项：{have_opts}/30；有原文：0/30；有答案：30/30")
