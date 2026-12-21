// swift-tools-version:5.9
import PackageDescription

// MPVKit LGPL 版（mpvkit/MPVKit，1.1.1 二进制：mpv 0.42 / FFmpeg n9.1，iOS 15+）。
// 只取上游 LGPL product「MPVKit」的那组库，不含 GPL 版（Lib*-GPL / Libsmbclient）与仅 macOS 的 Libluajit。
// 二进制不进 git：首次编译前跑 `./scripts/fetch-mpvkit.sh` 下载到 frameworks/（照 VLCKit 的 Vendor+fetch+CI cache 方式）。
// 上游 Package.swift 用远程 binaryTarget；这里改成本地 path，链接设置与上游 _MPVKit / _FFmpeg 一致。
let package = Package(
    name: "MPVKit",
    platforms: [.iOS(.v15)],
    products: [.library(name: "MPVKit", targets: ["_MPVKit"])],
    targets: [
        .target(
            name: "_MPVKit",
            dependencies: ["Libmpv", "_FFmpeg", "Libuchardet", "Libbluray"],
            path: "Sources/_MPVKit",
            linkerSettings: [.linkedFramework("AVFoundation"), .linkedFramework("CoreAudio")]
        ),
        .target(
            name: "_FFmpeg",
            dependencies: ["Libavcodec", "Libavdevice", "Libavfilter", "Libavformat", "Libavutil", "Libswresample", "Libswscale", "Libssl", "Libcrypto", "Libass", "Libfreetype", "Libfribidi", "Libharfbuzz", "MoltenVK", "Libshaderc_combined", "lcms2", "Libplacebo", "Libdovi", "Libunibreak", "gmp", "nettle", "hogweed", "gnutls", "Libdav1d", "Libuavs3d"],
            path: "Sources/_FFmpeg",
            linkerSettings: [
                .linkedFramework("AudioToolbox"), .linkedFramework("CoreVideo"),
                .linkedFramework("CoreFoundation"), .linkedFramework("CoreMedia"),
                .linkedFramework("Metal"), .linkedFramework("VideoToolbox"),
                .linkedLibrary("bz2"), .linkedLibrary("iconv"), .linkedLibrary("expat"),
                .linkedLibrary("resolv"), .linkedLibrary("xml2"), .linkedLibrary("z"),
                .linkedLibrary("c++"),
            ]
        ),
        .binaryTarget(name: "Libmpv", path: "frameworks/Libmpv.xcframework"),
        .binaryTarget(name: "Libavcodec", path: "frameworks/Libavcodec.xcframework"),
        .binaryTarget(name: "Libavdevice", path: "frameworks/Libavdevice.xcframework"),
        .binaryTarget(name: "Libavformat", path: "frameworks/Libavformat.xcframework"),
        .binaryTarget(name: "Libavfilter", path: "frameworks/Libavfilter.xcframework"),
        .binaryTarget(name: "Libavutil", path: "frameworks/Libavutil.xcframework"),
        .binaryTarget(name: "Libswresample", path: "frameworks/Libswresample.xcframework"),
        .binaryTarget(name: "Libswscale", path: "frameworks/Libswscale.xcframework"),
        .binaryTarget(name: "Libuchardet", path: "frameworks/Libuchardet.xcframework"),
        .binaryTarget(name: "Libbluray", path: "frameworks/Libbluray.xcframework"),
        .binaryTarget(name: "Libssl", path: "frameworks/Libssl.xcframework"),
        .binaryTarget(name: "Libcrypto", path: "frameworks/Libcrypto.xcframework"),
        .binaryTarget(name: "Libass", path: "frameworks/Libass.xcframework"),
        .binaryTarget(name: "Libfreetype", path: "frameworks/Libfreetype.xcframework"),
        .binaryTarget(name: "Libfribidi", path: "frameworks/Libfribidi.xcframework"),
        .binaryTarget(name: "Libharfbuzz", path: "frameworks/Libharfbuzz.xcframework"),
        .binaryTarget(name: "MoltenVK", path: "frameworks/MoltenVK.xcframework"),
        .binaryTarget(name: "Libshaderc_combined", path: "frameworks/Libshaderc_combined.xcframework"),
        .binaryTarget(name: "lcms2", path: "frameworks/lcms2.xcframework"),
        .binaryTarget(name: "Libplacebo", path: "frameworks/Libplacebo.xcframework"),
        .binaryTarget(name: "Libdovi", path: "frameworks/Libdovi.xcframework"),
        .binaryTarget(name: "Libunibreak", path: "frameworks/Libunibreak.xcframework"),
        .binaryTarget(name: "gmp", path: "frameworks/gmp.xcframework"),
        .binaryTarget(name: "nettle", path: "frameworks/nettle.xcframework"),
        .binaryTarget(name: "hogweed", path: "frameworks/hogweed.xcframework"),
        .binaryTarget(name: "gnutls", path: "frameworks/gnutls.xcframework"),
        .binaryTarget(name: "Libdav1d", path: "frameworks/Libdav1d.xcframework"),
        .binaryTarget(name: "Libuavs3d", path: "frameworks/Libuavs3d.xcframework"),
    ]
)
