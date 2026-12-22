# Anime4K 着色器（构建时下载，不进 git）

本目录的 `.glsl` 文件由 `scripts/fetch-anime4k.sh` 在编译前从
[bloc97/Anime4K](https://github.com/bloc97/Anime4K) v4.0.1 下载（MIT 许可，
上游 LICENSE 随下载存为 `LICENSE.txt` 并打进 App 包）。

效率 / 画质两条链（官方 Mode A 结构，手机档位缩放）见
`dou-liangxia/DDMPVPlayer.swift` 的 `DDAnime4KMode.shaderFiles`。
本地没有这些文件时 mpv 兜底照常播，只是不挂着色器。
