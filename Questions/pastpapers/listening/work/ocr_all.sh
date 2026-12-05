#!/bin/bash
# Render each page with mutool (pdftoppm chokes on malformed JPX) and OCR with tesseract jpn.
SRC=~/workspace/goals/jlpt-n2-preparation/hidden_files/sources
OUT=~/workspace/jlpt-n2-ios/Questions/pastpapers/listening/work/ocr
mkdir -p "$OUT"
for pdf in "2021-07-答案解析+听力原文-1.pdf" "2021-07-答案解析+听力原文-3.pdf" "2021-12-答案解析+听力原文-1.pdf" "2021-12-答案解析+听力原文-2.pdf" "2022-07-答案解析+听力原文-1.pdf" "2022-07-答案解析+听力原文+译文-3.pdf"; do
  base="${pdf%.pdf}"
  npages=$(pdfinfo "$SRC/$pdf" | awk '/^Pages:/{print $2}')
  for p in $(seq 1 $npages); do
    out="$OUT/${base}-p${p}"
    if [ -s "${out}.txt" ]; then echo "skip $out"; continue; fi
    mutool draw -r 200 -o "${out}.png" "$SRC/$pdf" $p >/dev/null 2>&1
    tesseract "${out}.png" "$out" -l jpn+chi_sim --psm 6 >/dev/null 2>&1
    rm -f "${out}.png"
    echo "done $out"
  done
done
echo ALL_DONE
