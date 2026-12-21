#!/usr/bin/env python3
from pathlib import Path
s=(Path(__file__).parent.parent/"dou-yixia/DDHomeLayouts.swift").read_text()
thumb=s.split("private func thumbCell")[1].split("private func previewCard")[0]
prev=s.split("private func previewCard")[1].split("private func previewStat")[0]
checks=[
 ("thumb no cell clip",".clipped()" not in thumb),
 ("thumb title inset+wrap",".padding(.horizontal, 2)" in thumb and ".fixedSize(horizontal: false, vertical: true)" in thumb),
 ("thumb two lines","lineLimit(2, reservesSpace: true)" in thumb),
 ("preview title inset+wrap",".padding(.horizontal, 2)" in prev and ".fixedSize(horizontal: false, vertical: true)" in prev),
 ("preview three lines",".lineLimit(3)" in prev),
]
for n,ok in checks: print(("PASS " if ok else "FAIL ")+n)
raise SystemExit(0 if all(x[1] for x in checks) else 1)
