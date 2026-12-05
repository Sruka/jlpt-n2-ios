"""通用听力处理管线：把 YouTube transcript 视频的日文字幕（SRT）转成
PP-YYYY-MM-listening.json + 纯文本 script。

用法：python3 listening_pipeline.py <SESSION> [config.json]
SESSION 如 2019-12。配置在 configs/<SESSION>.json：
  {examDate, videoId, answers: {part: [digits...]}, printedOptions: {qid: [opts]},
   audio: {file, durationSec, sizeBytes, source}, sources: [...], problems: [...]}
流程：
 1. 读 SRT（work/transcript-<SESSION>.ja-orig.srt），拼成带时间戳的文本。
 2. 按 問題1..5 切 part（容忍表头 garbled/与 marker 粘连，如“問題21番”“問題さん”）。
 3. 每 part 内按 marker（1番/2番/.../一番/二番...）顺序切题；marker 须后跟
    场景句（問題1/2/3/5）或直接为短句（問題4）。
 4. 每题解析：問題1/2 用“问题读两遍”定位对话（script 在两次提问之间）；
    問題3/5 用“选项在问题后”定位（问题是选项前最后一个 か 句）；
    問題4 无口头问题，短句=script，3 个口头回应=options。
 5. 填入答案（帝京参考答案，非官方）与印出的选项（問題1/2、問題5 3番），
    校验后写 JSON + 纯文本 script。
规则：只填字幕/试卷中确实有的内容；没有的留空并记入 missing，不编造。
"""
import json
import re
import sys
from pathlib import Path

LISTEN = Path(__file__).resolve().parent.parent
WORK = LISTEN / "work"

PART_NAMES = {1: "課題理解", 2: "ポイント理解", 3: "概要理解", 4: "即時応答", 5: "総合理解"}
PART_OPTION_COUNTS = {1: 4, 2: 4, 3: 4, 4: 3, 5: 4}
KANJI_NUM = {"一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6,
             "七": 7, "八": 8, "九": 9, "十": 10, "十一": 11}


def parse_srt(path):
    text = Path(path).read_text(encoding="utf-8")
    pat = re.compile(
        r"(\d+)\n(\d\d:\d\d:\d\d,\d{3}) --> (\d\d:\d\d:\d\d,\d{3})\n(.*?)(?=\n\n\d+\n|\Z)",
        re.S,
    )
    entries = []
    for m in pat.finditer(text):
        idx, start, end, body = m.groups()
        entries.append((to_sec(start), to_sec(end), body.replace("\n", " ").strip()))
    return entries


def to_sec(ts):
    h, m, s = ts.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s.replace(",", "."))


def marker_num(tok):
    if tok in KANJI_NUM:
        return KANJI_NUM[tok]
    if tok.isdigit():
        return int(tok)
    return None


def _has_situation(full, pos):
    """场景句检查已废弃：场景句型太多变（話す/聞く/インタビュー/説明…），
    严格模式误杀真 marker、宽松模式放过假 marker。
    改为纯顺序状态机（见 segment_all）：只按 marker 数字顺序接受，
    假阳性靠“数字必须按顺序出现”过滤，事后按题数校验。"""
    return True


def segment_all(full):
    """不用 part 表头（字幕里常 garbled/缺失），直接用 marker 序列的状态机切分。
    结构：part1 1-5, part2 1-5/6, part3 1-5, part4 1-11, part5 1-3。
    状态机：按顺序接受 marker；part 1/2/3/5 的 marker 须后跟场景句
    （60 字内出现 ています/話します/話す/話して），part 4 不检查；
    看到“1番”且当前 part 已达最少题数时转入下一 part。
    返回 [(part, number, marker_pos)]。"""
    # 全部候选 marker（位置，数字，所属 part 或 None）
    # 两类：(a) 普通 marker N番，但不在“問題N番”里（那是表头+裸番，见下）；
    # (b) 表头粘连的 Q1：“問題N番”= 問題N 表头 + 被吞掉数字的 1番 → part N 的 Q1。
    cands = []
    for m in re.finditer(r"(?<!問題)(一|二|三|四|五|六|七|八|九|十|十一|\d+)番", full):
        num = marker_num(m.group(1))
        if num:
            cands.append((m.start(), num, None))
    for m in re.finditer(r"問題([一二三四五12345])番", full):
        part_n = marker_num(m.group(1))
        if part_n:
            # 位置取 番 的位置（marker 的起点）
            cands.append((m.start() + len(m.group(0)) - 1, 1, part_n))
    cands.sort(key=lambda x: x[0])
    # 去重：同一位置只留一个（表头粘连的 Q1 与普通 marker 重叠时以后者为准）
    seen_pos = set()
    dedup = []
    for pos, num, part_hint in cands:
        if pos in seen_pos:
            continue
        seen_pos.add(pos)
        dedup.append((pos, num, part_hint))
    cands = dedup
    MIN_Q = {1: 5, 2: 5, 3: 5, 4: 11, 5: 3}
    MAX_Q = {1: 5, 2: 6, 3: 5, 4: 11, 5: 3}
    segments = []
    part = 1
    expect = 1
    for pos, num, part_hint in cands:
        if part > 5:
            break
        # 表头粘连的 Q1：直接定为该 part 的 Q1（若当前 part 正好是它，即接受；
        # 若当前 part 已过它，说明该 part 的 Q1 早被别的 marker 占了，跳过）
        if part_hint is not None:
            if part_hint == part and expect == 1:
                if not _has_situation(full, pos):
                    continue
                segments.append((part, 1, pos))
                expect = 2
            continue
        if num == expect:
            # 场景句检查（part 4 除外）
            if part != 4 and not _has_situation(full, pos):
                continue
            segments.append((part, num, pos))
            expect += 1
            if expect > MAX_Q[part]:
                part += 1
                expect = 1
        elif num == 1 and part < 5 and len([s for s in segments if s[0] == part]) >= MIN_Q[part]:
            # 转入下一 part：当前 part 已达最少题数，且新 marker 通过场景句检查
            if part + 1 != 4 and not _has_situation(full, pos):
                continue
            part += 1
            expect = 1
            segments.append((part, 1, pos))
            expect = 2
        # 否则：假阳性或已越过，跳过
    return segments


def split_questions(full, part_start, part_end, part, max_q=12):
    """在 part 区间内按 marker 顺序切题。返回 [(number, marker_pos, marker_end)]。
    marker 须后跟场景句（part 1/2/3/5：60 字内出现 話しています/話して います/
    話します/話す）或为 part 4（无场景句，直接短句）。
    假阳性（如对话里的“一番興味がある”）会被场景句检查挡掉：它后面不是场景句。"""
    markers = []
    expect = 1
    search_from = part_start
    while expect <= max_q:
        found = None
        for m in re.finditer(r"(一|二|三|四|五|六|七|八|九|十|十一|\d+)番", full[search_from:part_end]):
            num = marker_num(m.group(1))
            if num != expect:
                continue
            pos = search_from + m.start()
            window = full[pos:pos + 120]
            if part == 4:
                found = pos
                break
            # 场景句：marker 后 120 字内出现场景动词。场景句多为“Xで…が〜しています”
            # （話す/インタビュー/説明/紹介/講演…），故放宽到“しています”；
            # 假阳性（对话里的“一番…”）后 120 字内通常不是场景句。
            if re.search(r"しています|話します|話す|話して", window):
                found = pos
                break
            # marker 后无场景句：可能是对话里的假阳性，继续找下一个同号 marker
        if found is None:
            break
        markers.append((expect, found, found + len(str(expect)) + 1))
        # 下一题从该 marker 之后找（只跳过 marker 本身）；假阳性由场景句检查挡掉，
        # part 4 的题很短（约 75 字），跳 100 字会越过下一 marker
        search_from = found + 10
        expect += 1
    return markers


def sentence_end(text, start):
    """从 start 起找第一个 か/か？/か。 句末，返回句末位置（不含标点）与句子。"""
    m = re.search(r"か[？。\? ]", text[start:])
    if not m:
        return None, None
    end = start + m.start() + 1
    return end, text[start:end].strip()


def split_options(text, n_opts):
    """把口头选项切出来：数字 1..n 标记；'2' 丢失时退到 に/ん（须 >=4 字）。"""
    nums = [str(i) for i in range(1, n_opts + 1)]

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
                if min_len <= len(tail.strip()) <= 60:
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
        if not all(1 <= len(o) <= 60 for o in opts):
            return None
        return text[:found[0]], opts

    r = try_split(False)
    if r is not None:
        return r
    return try_split(True) or (text, [])


def parse_segment(seg_text, part, number, cue_map=None, base_offset=0):
    """解析一段题目的文本，返回 dict(question, script, options, situation, note)。
    cue_map: 可选，(char_cue, cue_spans)，full 文本坐标 —— 用于 part3/5 按 cue
    边界找问题句（字幕无标点，问题句通常自成一个 cue）。
    base_offset: seg_text 去掉开头 marker 后 t[0] 在 full 中的字符偏移。
    """
    # 去掉开头的 marker（N番）
    t = re.sub(r"^(一|二|三|四|五|六|七|八|九|十|十一|\d+)番", "", seg_text, count=1)
    if part in (1, 2):
        # 场景句：到第一个 “話しています” 为止
        m = re.search(r"話しています|話して\s*います", t)
        if not m:
            return {"question": "", "script": t, "options": [], "situation": "",
                    "note": "no situation sentence"}
        situation = t[:m.end()].strip()
        rest = t[m.end():]
        # 字幕无标点，问题句末的 か 后直接跟对话。问题读两遍：找“重复出现”的
        # か 句。注意 か 可能出现在词中（如 これから），前缀也会随整句重复，
        # 故取“前缀在后文再次出现”的最长者，即为完整问题句。
        cands = []
        for km in re.finditer(r"か", rest):
            cand = rest[:km.start() + 1]
            if len(cand) < 6:
                continue
            if rest.find(cand, km.start() + 1) >= 0:
                cands.append((len(cand), cand, km.start() + 1))
        if not cands:
            return {"question": "", "script": rest, "options": [], "situation": situation,
                    "note": "question not found"}
        _, q, q_end = max(cands)
        second = rest.find(q, q_end)
        if second < 0:
            return {"question": q, "script": rest[q_end:], "options": [],
                    "situation": situation, "note": "question repeat not found"}
        return {"question": q, "script": rest[q_end:second].strip(), "options": [],
                "situation": situation, "note": ""}
    if part in (3, 5):
        # 场景/对话在前，问题在选项前最后一个 か 句；选项是口头数字标记
        # 先找选项：从后往前找 1..4 的数字序列
        # 用 split_options 从尾部切：先定位最后一个 “4” 选项的起点很难；
        # 改为：找“1”标记，问题在它之前
        m1 = list(re.finditer(r"(?<![0-9])1(?![0-9])", t))
        if not m1:
            return {"question": "", "script": t, "options": [], "situation": "",
                    "note": "no option 1 marker"}
        # 取最后一个可能为选项起点的 1（选项 1 在问题之后）
        # 问题是选项前最后一个 か 句：从每个候选 1 往前找
        for cand in reversed(m1):
            before = t[:cand.start()]
            # 找 before 里最后一个 か（问句末）。字幕无标点，不能要求 か 后跟标点。
            km = list(re.finditer(r"か", before))
            if not km:
                continue
            last = km[-1]
            # 问句起点：若有 cue_map，取包含该 か 的 cue 的起点（问句通常自成一个 cue）；
            # 否则回退到该 か 之前 35 字内（问句一般 8–35 字）。
            qstart = None
            if cue_map is not None:
                char_cue, cue_spans = cue_map
                full_pos = base_offset + last.start()
                ci = char_cue[full_pos] if full_pos < len(char_cue) else None
                if ci is not None and ci < len(cue_spans):
                    qstart = cue_spans[ci][0] - base_offset
                    if qstart < 0:
                        qstart = 0
                    qtext = before[qstart:last.start() + 1]
                    if len(qtext) > 40:
                        for kw in ("男の人", "女の人", "男の学生", "女の学生", "話", "この", "その"):
                            p = qtext.rfind(kw)
                            if p > 0 and len(qtext) - p <= 40:
                                qstart = qstart + p
                                break
            if qstart is None:
                qstart = max(0, last.start() - 35)
            question = before[qstart:last.start() + 1].strip()
            if len(question) < 4:
                continue
            script = before[:qstart].strip()
            rest = t[cand.start():]
            _, opts = split_options(rest, 4)
            if opts:
                return {"question": question, "script": script, "options": opts,
                        "situation": "", "note": ""}
        return {"question": "", "script": t, "options": [], "situation": "",
                "note": "options not split"}
    # part 4：短句 + 3 个口头回应
    script, opts = split_options(t, 3)
    return {"question": "", "script": script, "options": opts, "situation": "",
            "note": "" if opts else "options not split"}


def main():
    sess = sys.argv[1]
    cfg = {}
    if len(sys.argv) > 2:
        cfg = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
    elif (WORK / f"config-{sess}.json").exists():
        cfg = json.loads((WORK / f"config-{sess}.json").read_text(encoding="utf-8"))
    entries = parse_srt(WORK / f"transcript-{sess}.ja-orig.srt")
    # 预处理：問題3 的 三 被听成 さん（2025-07），还原为 問題3（按 cue 体替换，
    # 保持字符跨度与 cue 映射一致）
    entries = [(s, e, b.replace("問題さん", "問題3")) for (s, e, b) in entries]
    full = "".join(e[2] for e in entries)
    # 每字符对应的 cue 起始秒（用于 audioStartSec）：按 cue 顺序映射
    char_time = []
    # cue 的字符跨度（full 坐标）与每字符所属 cue，用于 part3/5 按 cue 找问句
    cue_spans = []
    char_cue = []
    _pos = 0
    for _ci, (start, end, body) in enumerate(entries):
        cue_spans.append((_pos, _pos + len(body)))
        char_cue.extend([_ci] * len(body))
        char_time.extend([start] * len(body))
        _pos += len(body)
    cue_map = (char_cue, cue_spans)
    bounds = None
    seg_marks = segment_all(full)
    print(f"{sess}: {len(seg_marks)} markers: " +
          ", ".join(f"p{p}Q{n}" for p, n, _ in seg_marks))
    segments = []
    for i, (part, num, mpos) in enumerate(seg_marks):
        end = seg_marks[i + 1][2] if i + 1 < len(seg_marks) else len(full)
        seg_text = full[mpos:end]
        start_sec = char_time[mpos] if mpos < len(char_time) else entries[-1][1]
        end_sec = char_time[min(end - 1, len(char_time) - 1)] if end > 0 else start_sec
        segments.append({
            "part": part, "number": num, "text": seg_text,
            "audioStartSec": round(start_sec), "audioEndSec": round(end_sec),
            "_mpos": mpos,
        })
    # 解析每段
    parsed = []
    for s in segments:
        # t[0] 在 full 中的偏移 = 段首 + 开头 marker 长度
        _mm = re.match(r"(一|二|三|四|五|六|七|八|九|十|十一|\d+)番", s["text"])
        base_offset = s.get("_mpos", 0) + (len(_mm.group(0)) if _mm else 0)
        r = parse_segment(s["text"], s["part"], s["number"], cue_map=cue_map, base_offset=base_offset)
        parsed.append({**s, **r})
        print(f"  part{s['part']} Q{s['number']}: note={r.get('note','')!r} "
              f"q={r.get('question','')[:24]!r} opts={len(r.get('options',[]))} "
              f"script_chars={len(r.get('script',''))}")
    out_path = WORK / f"parsed-{sess}.json"
    out_path.write_text(json.dumps(parsed, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"wrote {out_path} ({len(parsed)} segments)")


if __name__ == "__main__":
    main()
