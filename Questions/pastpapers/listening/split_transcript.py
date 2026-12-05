"""把 YouTube transcript 视频（V7EsU9eOV2c）的日文字幕拼成干净文本，
按题切分，输出每题的原始段落，供人工校对后填入 JSON。
用法：python3 split_transcript.py
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).parent
SRT = HERE / "subs-V7EsU9eOV2c.ja-orig.srt"
OUT_TXT = HERE / "transcript-2019-07-clean.txt"
OUT_SEG = HERE / "transcript-2019-07-segments.json"

# 29 个真题目标记（字符偏移量以 naive concat 为准，先定位再切分）
# 顺序：問題1 Q1-5, 問題2 Q1-5, 問題3 Q1-5, 問題4 Q1-11, 問題5 Q1-3段
MARKERS = [
    # (part, number, sub, marker_text, context_hint)
    (1, 1, None, "一番", "冷蔵庫"),
    (1, 2, None, "2番", "スピーチ"),
    (1, 3, None, "3番", "ズボン"),
    (1, 4, None, "4番", "イベント"),
    (1, 5, None, "5番", "自転車置き場"),
    (2, 1, None, "1番", "プリンター"),
    (2, 2, None, "2番", "新商品"),
    (2, 3, None, "3番", "ボランティア"),
    (2, 4, None, "4番", "スニーカー"),
    (2, 5, None, "5番", "図書館"),
    (3, 1, None, "1番", "航空会社"),
    (3, 2, None, "2番", "車"),
    (3, 3, None, "3番", "料理研究家"),
    (3, 4, None, "4番", "作家"),
    (3, 5, None, "5番", "校長先生"),
    (4, 1, None, "1番", "会議の資料"),
    (4, 2, None, "2番", "カメラ"),
    (4, 3, None, "3番", "レポート"),
    (4, 4, None, "4番", "椅子"),
    (4, 5, None, "5番", "イベントの準備"),
    (4, 6, None, "6番", "愚痴"),
    (4, 7, None, "7番", "電車"),
    (4, 8, None, "8番", "会議の準備"),
    (4, 9, None, "9番", "スピーチの練習"),
    (4, 10, None, "10番", "サークル"),
    (4, 11, None, "11番", "企画書"),
    (5, 1, None, "1番", "体育館"),
    (5, 2, None, "2番", "大学祭"),
    (5, 3, 1, "3番", "学校の校舎"),  # 3番含質問1
    (5, 3, 2, "質問に女の人はどの学校に行きたい", "学校に行きたい"),  # ASR 把“質問2”听成“質問に”
]


def parse_srt(path):
    text = Path(path).read_text(encoding="utf-8")
    pat = re.compile(
        r"(\d+)\n(\d\d:\d\d:\d\d,\d{3}) --> (\d\d:\d\d:\d\d,\d{3})\n(.*?)(?=\n\n\d+\n|\Z)",
        re.S,
    )
    entries = []
    for m in pat.finditer(text):
        idx, start, end, body = m.groups()
        body = body.replace("\n", " ").strip()
        entries.append((idx, start, end, body))
    return entries


def to_sec(ts):
    h, m, s = ts.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s.replace(",", "."))


def main():
    entries = parse_srt(SRT)
    # naive concat（字幕本身是顺序片段，直接拼接；重复的提问是考试本身读两遍，不是去重对象）
    full = "".join(e[3] for e in entries)
    OUT_TXT.write_text(full, encoding="utf-8")
    print("clean text chars:", len(full))

    # 按 marker + context 顺序定位
    positions = []
    search_from = 0
    for part, number, sub, marker, hint in MARKERS:
        # 找 marker，要求其后 60 字内出现 hint
        found = None
        for m in re.finditer(re.escape(marker), full[search_from:]):
            pos = search_from + m.start()
            window = full[pos : pos + 220]
            if hint in window:
                found = pos
                break
        if found is None:
            print(f"WARN: marker not found part={part} n={number} sub={sub} hint={hint}")
            continue
        positions.append((found, part, number, sub, marker))
        search_from = found + len(marker)
    print("markers located:", len(positions), "of", len(MARKERS))

    # 切分：每段 = 从该 marker 到下一 marker
    segments = []
    for i, (pos, part, number, sub, marker) in enumerate(positions):
        end = positions[i + 1][0] if i + 1 < len(positions) else len(full)
        seg = full[pos:end]
        segments.append(
            {
                "part": part,
                "number": number,
                "subQuestion": sub,
                "markerPos": pos,
                "text": seg,
                "chars": len(seg),
            }
        )
    # 問題5 3番的質問2：从 3番段内按“質問2”切
    # 3番段包含質問1和質問2；上面已用“質問2”作 marker 定位到質問2 的位置，
    # 但切分时質問2 的起点应为“質問2”出现处；3番質問1 的段到質問2 处结束。
    OUT_SEG.write_text(
        json.dumps(segments, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    for s in segments:
        print(
            f"part{s['part']} Q{s['number']}"
            + (f".{s['subQuestion']}" if s["subQuestion"] else "")
            + f"  chars={s['chars']}  {s['text'][:60]!r}"
        )


if __name__ == "__main__":
    main()
