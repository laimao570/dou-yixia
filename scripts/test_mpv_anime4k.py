"""双内核试点静态检查：MPVKit LGPL 引入、兜底分发、设置两行、Anime4K 链、第三方声明。

只查源码/脚本一致性，不编译（本地无 Swift 工具链，真机/CI 验证另行）。
"""
import pathlib, re
root = pathlib.Path(__file__).resolve().parent.parent
def read(rel): return (root / rel).read_text()

# --- Vendor/MPVKit：只 LGPL，无 GPL 组件 ---
pkg = read("Vendor/MPVKit/Package.swift")
fetch = read("scripts/fetch-mpvkit.sh")
assert 'name: "MPVKit"' in pkg and ".iOS(.v15)" in pkg
for bad in ["Libmpv-GPL", "Libavcodec-GPL", "Libsmbclient", "Libluajit", "MPVKit-GPL"]:
    assert f'"{bad}"' not in pkg, f"Package.swift 不应含 {bad}"
pairs = re.findall(r'fetch_one "([^"]+)" "(https://[^"]+)" "([0-9a-f]{64})"', fetch)
assert len(pairs) == 28, f"LGPL 库应为 28 个，实际 {len(pairs)}"
for name, url, _ in pairs:
    assert f'.binaryTarget(name: "{name}", path: "frameworks/{name}.xcframework")' in pkg, name
    assert "GPL" not in name and "smbclient" not in name and "luajit" not in name
    assert url.startswith("https://github.com/mpvkit/"), url
assert "shasum -a 256 -c" in fetch, "fetch 必须校验 SHA-256"

# --- Anime4K：fetch 清单与代码链一致 ---
afetch = read("scripts/fetch-anime4k.sh")
mpv = read("dou-yixia/DDMPVPlayer.swift")
assert "bloc97/Anime4K" in afetch and "v4.0.1" in afetch and "LICENSE" in afetch
chain_files = set(re.findall(r'"(Anime4K_[A-Za-z0-9_]+)"', mpv))
assert len(chain_files) == 8, chain_files
for name in chain_files:
    assert f"{name}.glsl" in afetch, f"fetch 缺 {name}.glsl"
# 两条链各 6 个、链内不重复（上游要求同一文件只用一次）
for mode in ["efficient", "quality"]:
    m = re.search(rf"case \.{mode}:\s*\n\s*return \[(.*?)\]", mpv, re.S)
    assert m, mode
    files = re.findall(r'"(Anime4K_[^"]+)"', m.group(1))
    assert len(files) == 6 and len(set(files)) == 6, (mode, files)
    assert files[0] == "Anime4K_Clamp_Highlights"

# --- 设置默认值：兜底 VLC、Anime4K 关闭 ---
assert "?? .vlc" in mpv and "?? .off" in mpv
settings = read("dou-yixia/DYSettingsScreen.swift")
assert 'title: "兜底内核"' in settings and 'id: "settings.fallbackKernel"' in settings
assert 'title: "Anime4K 超分"' in settings and 'id: "settings.anime4k"' in settings
assert "defaultValue: DDFallbackKernel.vlc.rawValue" in settings
assert "defaultValue: DDAnime4KMode.off.rawValue" in settings
# 主页不新增按钮：设置行只在 DYSettingsScreen 出现
assert "settings.fallbackKernel" not in read("dou-yixia/ShortVideoPlayer.swift")

# --- 兜底分发：唯一入口、失败回退、直播不动 ---
svp = read("dou-yixia/ShortVideoPlayer.swift")
assert "private func startVLC(resumeAt: Double? = nil, allowMPV: Bool = true)" in svp
assert "if allowMPV, DDFallbackKernel.current == .mpv" in svp
assert "startVLC(resumeAt: m.current > 0.3 ? m.current : nil, allowMPV: false)" in svp
assert "MPVPlayerSurface(controller: mpv" in svp
live = read("dou-yixia/DouyinLiveRoom.swift")
assert "MPVPlayerController" not in live and "DDFallbackKernel" not in live, "直播间本轮不动"

# --- mpv 封装关键选项 ---
for opt in ['"vo", "gpu-next"', '"gpu-context", "moltenvk"', '"hwdec", "videotoolbox"',
            '"glsl-shaders"', '"keep-open", "yes"', "video-params/sig-peak", "import Libmpv"]:
    assert opt in mpv, opt

# --- 工程 / CI / gitignore ---
proj = read("project.yml")
assert "path: Vendor/MPVKit" in proj and "- package: MPVKit" in proj
ci = read(".github/workflows/build-unsigned.yml")
for s in ["fetch-mpvkit.sh", "mpvkit-1.1.1-lgpl", "fetch-anime4k.sh", "anime4k-v4.0.1"]:
    assert s in ci, s
gi = read(".gitignore")
assert "Vendor/MPVKit/frameworks/" in gi and "dou-yixia/Anime4K/*.glsl" in gi

# --- 第三方声明与致谢口径 ---
readme = read("README.md")
assert "第三方库声明" in readme and "LGPL-3.0" in readme and "Anime4K" in readme and "MIT" in readme
assert "dou一下基于 DouDuo 修改，其余开源项目为参考" in readme
assert 'title: "第三方声明"' in settings and "MPVKit / mpv / FFmpeg" in settings
assert 'subtitle: "基于此修改 / 二次开发"' in settings  # DouDuo 致谢口径不变
assert 'title: "liuliuya2333/LiLite（轻哩）"' in settings
assert "流畅度优化借鉴 / 移植" not in settings and "借鉴 / 移植" not in readme  # 轻哩只标「参考」

print("ok mpv anime4k")
