import pathlib
root=pathlib.Path(__file__).resolve().parent.parent
def read(p): return (root/p).read_text()
theme=read("maodou/Theme.swift"); home=read("maodou/DDHomeLayouts.swift")
settings=read("maodou/DYSettingsScreen.swift"); readme=read("README.md")
checks=[
 ("DDDeferredPage defined", "struct DDDeferredPage" in theme),
 ("DDStableContent defined", "struct DDStableContent" in theme),
 ("LiLite attribution in code", "liuliuya2333/LiLite" in theme),
 ("all settings links deferred", settings.count("DDDeferredPage {")>=8),
 ("youtube card isolated", "DDStableContent" in home and "DDYouTubeCard" in home),
 ("bilibili card isolated", home.count("DDStableContent")>=2),
 ("equatable applied", home.count(".equatable()")>=2),
 ("fan static no hero", "hero: false" in theme and "hero: expanded" not in theme),
 ("only capsule hero", theme.count("hero: true")==1),
 ("thanks readme", "liuliuya2333/LiLite" in readme),
 ("thanks in app", "liuliuya2333/LiLite" in settings),
]
for name,ok in checks: print(("PASS " if ok else "FAIL ")+name)
assert all(ok for _,ok in checks), "failed"
print(f"{len(checks)}/{len(checks)}")
