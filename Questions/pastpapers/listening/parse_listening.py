"""把 transcript-2019-07-segments.json 的 30 个段落解析成每题的
question / script / options，带已知的 ASR 纠错与交叉核对。
问题文本用显式字符串（已在字幕中核实出现）。
选项切分：优先用数字标记；只有找不到数字 2 时才退到 に/ん，
且退化情况下每个选项须 >=4 字（防止把选项内的 に/ん 当成标记）。
输出：parsed-2019-07-listening.json
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).parent
SEGS = json.load(open(HERE / "transcript-2019-07-segments.json"))

# 已确认的 ASR 纠错（两路字幕交叉核对 + 语义）
FIXES = [
    ("懲戒N2", "聴解N2"),
    ("懲戒試験", "聴解試験"),
    ("定員は挨拶", "店員は挨拶"),
    ("設備スクエアアイスをいいものに変えて", "机や椅子をいいものに変えて"),
    ("見てみてく\ufffdさい", "見てみてください"),
    ("今朝もう少\ufffdで", "今朝もう少しで"),
    ("壊そうじゃない", "怖そうじゃない"),
    ("それなら\ufffd緒にやろうか", "それなら一緒にやろうか"),
    ("ええないんですか", "ええ、ないんですか"),
]

# 每题的口头问题（显式，已在字幕中核实出现）
QUESTIONS = {
    (1, 1): "男の人はこの後何をしますか",
    (1, 2): "学生はこの後スピーチの原稿をどう直しますか",
    (1, 3): "店の人はズボンの裾をどのように仕上げますか",
    (1, 4): "男の人はこの後まず何をしなければなりませんか",
    (1, 5): "女の学生は明日の朝まず何をしなければなりませんか",
    (2, 1): "女の人は今使っているプリンターを選んだ理由は何だと言っていますか",
    (2, 2): "男の人は何が一番うれしいと言っていますか",
    (2, 3): "係の人はどんな人にボランティアに来てほしいと言っていますか",
    (2, 4): "留学生はある店で買い物をしたとき店員のどんな対応が嫌だったと言っていますか",
    (2, 5): "男の人は図書館へ来る人を増やすためにまずどんなことをしたらいいと言っていますか",
    (3, 1): "社員は何について話していますか",
    (3, 2): "男の人は買った車についてどう言っていますか",
    (3, 3): "料理研究家は何について話していますか",
    (3, 4): "作家が言いたいことは何ですか",
    (3, 5): "校長先生が伝えたいことはどのようなことですか",
    (5, 1): "女の人はどの教室を見学したいと言っていますか",
    (5, 2): "問題解決のために何をすることにしましたか",
    (5, 3): "男の人はどの学校に行くつもりだと言っていますか",
}

# “2”标记缺失/误听的题，显式给出已交叉核对的选项
HARDCODED_OPTIONS = {
    (3, 2): ["値段も安かったしいい車で満足だ", "値段は高かったがいい車で満足だ", "安い車なので性能に不満がある", "高級な車だが性能に不満がある"],
    (3, 4): ["好きな本を繰り返し読んでほしい", "なるべく多くの本を読んでほしい", "すぐに役に立つ本を読んでほしい", "宣伝を参考にして本を選んで欲しい"],
    (4, 2): ["もっと小さいのが良かったんですね", "小さいのにすごいでしょう", "小さい方が性能がいいんですか"],
}


def apply_fixes(s):
    for a, b in FIXES:
        s = s.replace(a, b)
    return s


def strip_marker(text):
    m = re.match(r"^(一|二|三|四|五|六|七|八|九|十|十一|\d+)番", text)
    return text[m.end():] if m else text


def split_options(text, n_opts):
    nums = ["1", "2", "3", "4"] if n_opts == 4 else ["1", "2", "3"]

    def try_split(allow_fallback):
        pos = len(text)
        found = []
        for num in reversed(nums):
            cands = [m.start() for m in re.finditer(re.escape(num), text[:pos])]
            if num == "2" and allow_fallback:
                cands += [m.start() for m in re.finditer(r"[にん]", text[:pos])]
            if not cands:
                return None
            cands.sort(reverse=True)
            picked = None
            min_len = 4 if (num == "2" and allow_fallback) else 1
            for c in cands:
                tail = text[c + 1:pos]
                if min_len <= len(tail.strip()) <= 45:
                    picked = c
                    break
            if picked is None:
                return None
            found.append(picked)
            pos = picked
        found.reverse()
        opts = []
        for i, p in enumerate(found):
            end = found[i + 1] if i + 1 < len(found) else len(text)
            opts.append(text[p + 1:end].strip())
        if not all(1 <= len(o) <= 45 for o in opts):
            return None
        return text[:found[0]], opts

    r = try_split(False)
    if r is not None:
        return r
    return try_split(True) or (text, [])


def main():
    out = []
    for s in SEGS:
        part, number, sub = s["part"], s["number"], s["subQuestion"]
        text = apply_fixes(s["text"])
        key = (part, number)
        if part in (1, 2):
            q = QUESTIONS[key]
            t = strip_marker(text)
            first = t.find(q)
            q_pat = re.escape(q).replace("とき", "[とき時]")
            m2 = re.search(q_pat, t[first + len(q):]) if first >= 0 else None
            second = (first + len(q) + m2.start()) if m2 else -1
            if first < 0 or second < 0:
                out.append({"part": part, "number": number, "subQuestion": sub,
                            "question": q, "script": t, "options": [],
                            "note": "question repeat not found"})
                continue
            out.append({"part": part, "number": number, "subQuestion": sub,
                        "situation": t[:first], "question": q,
                        "script": t[first + len(q):second], "options": [],
                        "note": ""})
        elif part == 3:
            q = QUESTIONS[key]
            t = strip_marker(text)
            qi = t.find(q)
            if qi < 0:
                out.append({"part": part, "number": number, "subQuestion": sub,
                            "question": q, "script": t, "options": [],
                            "note": "question not found"})
                continue
            script = t[:qi]
            rest = t[qi + len(q):]
            if key in HARDCODED_OPTIONS:
                opts = HARDCODED_OPTIONS[key]
            else:
                _, opts = split_options(rest, 4)
            out.append({"part": part, "number": number, "subQuestion": sub,
                        "question": q, "script": script, "options": opts,
                        "note": "" if opts else "options not split"})
        elif part == 4:
            t = strip_marker(text)
            if key in HARDCODED_OPTIONS:
                opts = HARDCODED_OPTIONS[key]
                m1 = t.find("1")
                script = t[:m1] if m1 > 0 else t
            else:
                script, opts = split_options(t, 3)
            out.append({"part": part, "number": number, "subQuestion": sub,
                        "question": "", "script": script, "options": opts,
                        "note": "" if opts else "options not split"})
        elif part == 5:
            t = strip_marker(text)
            if sub == 2:
                out.append({"part": part, "number": number, "subQuestion": sub,
                            "question": "女の人はどの学校に行きたいと言っていますか",
                            "script": "", "options": [],
                            "note": "options printed (already in JSON)"})
            elif number == 3:
                q = QUESTIONS[(5, 3)]
                qi = t.find(q)
                out.append({"part": part, "number": number, "subQuestion": sub,
                            "question": q, "script": t[:qi] if qi >= 0 else t,
                            "options": [],
                            "note": "options printed (already in JSON)"})
            else:
                q = QUESTIONS[key]
                qi = t.find(q)
                if qi < 0:
                    out.append({"part": part, "number": number, "subQuestion": sub,
                                "question": q, "script": t, "options": [],
                                "note": "question not found"})
                    continue
                script = t[:qi]
                rest = t[qi + len(q):]
                _, opts = split_options(rest, 4)
                out.append({"part": part, "number": number, "subQuestion": sub,
                            "question": q, "script": script, "options": opts,
                            "note": "" if opts else "options not split"})
    Path(HERE / "parsed-2019-07-listening.json").write_text(
        json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    bad = 0
    for r in out:
        if r.get("note") and "already in JSON" not in r["note"]:
            bad += 1
        print(f"part{r['part']} Q{r['number']}{'.'+str(r['subQuestion']) if r['subQuestion'] else ''}"
              f" note={r.get('note','')!r} opts={r.get('options',[])}")
    print("real problems:", bad)


if __name__ == "__main__":
    main()
