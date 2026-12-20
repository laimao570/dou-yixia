#!/usr/bin/env python3
from pathlib import Path
s=(Path(__file__).parent.parent/"dou-yixia/DDHomeLayouts.swift").read_text()
checks=[
 ("thumb title two lines","lineLimit(2, reservesSpace: true)" in s),
 ("no thumb marquee truncation","active: false)" not in s.split("private func thumbCell")[1].split("private func previewCard")[0]),
 ("preview title wraps",".lineLimit(3)" in s),
 ("preview layer fit","videoGravity = .resizeAspect\n" in s),
 ("no preview fill","resizeAspectFill" not in s),
 ("cover fit foreground","scaledToFit()" in s and "completeFrame" in s),
 ("blurred backdrop","blur(radius: 18)" in s),
 ("netflix complete covers",s.count("aspect: 3 / 4, completeFrame: true")==2),
 ("bili yt complete covers",s.count("aspect: 16 / 9, completeFrame: true")==2),
]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
raise SystemExit(0 if all(x[1] for x in checks) else 1)
