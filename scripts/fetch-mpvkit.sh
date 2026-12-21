#!/bin/sh
# 下载 MPVKit LGPL 版二进制（mpvkit/MPVKit 1.1.1，mpv 0.42 / FFmpeg n9.1）到 Vendor/MPVKit/frameworks/
# 只下 LGPL product「MPVKit」那组库；GPL 版（Lib*-GPL / Libsmbclient）与仅 macOS 的 Libluajit 不下。
# URL 与 SHA-256 逐项抄自上游 Package.swift，下载后逐个校验，校验不过直接失败。
set -e
cd "$(dirname "$0")/../Vendor/MPVKit"
mkdir -p frameworks
fetch_one() {
  name="$1"; url="$2"; sum="$3"
  [ -d "frameworks/$name.xcframework" ] && { echo "已存在 $name.xcframework"; return 0; }
  echo "下载 $name …"
  if ! curl -4 -L --fail --connect-timeout 20 --retry 3 --retry-all-errors -o "frameworks/$name.zip" "$url"; then
    echo "GitHub 直连失败，改用镜像下载 $name …"
    curl -4 -L --fail --connect-timeout 20 --retry 3 --retry-all-errors -o "frameworks/$name.zip" "https://ghproxy.net/$url"
  fi
  echo "$sum  frameworks/$name.zip" | shasum -a 256 -c -
  unzip -q -o "frameworks/$name.zip" -d frameworks && rm "frameworks/$name.zip"
  [ -d "frameworks/$name.xcframework" ] || { echo "::error::解压后没有 frameworks/$name.xcframework"; exit 1; }
}
fetch_one "Libmpv" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libmpv.xcframework.zip" "260b538f948e077afc1516b44ae3a4849651ceb4ee501392c54108b748398305"
fetch_one "Libavcodec" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libavcodec.xcframework.zip" "e597b100ea857e45dacad62672009a6370b0964ce1c39d0af79863708934b985"
fetch_one "Libavdevice" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libavdevice.xcframework.zip" "dacf84b1f6f7254ed73913b7d5db6f4ee6bfae3a8f6b0c49480cd76db47749eb"
fetch_one "Libavformat" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libavformat.xcframework.zip" "1cfb7753d4b22a6e16ad25e575a3ad1d6c8198bd853d5b91e41e356bd35551f9"
fetch_one "Libavfilter" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libavfilter.xcframework.zip" "aebc37aa113344c4f153614e6f54ca605343b936f56dde4caaa4179be21a5091"
fetch_one "Libavutil" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libavutil.xcframework.zip" "116a9a04bd6b5ff806bf81bfbf9522d9574a22fe734f79b9091afc1ae3c41e36"
fetch_one "Libswresample" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libswresample.xcframework.zip" "5bce241b231e006c31abb3023082b7b7474f8201bb126dfa93fc929ddf3aaef4"
fetch_one "Libswscale" "https://github.com/mpvkit/MPVKit/releases/download/1.1.1/Libswscale.xcframework.zip" "d81d4604a1020d4748e348d5316b4ab94efa04dced90a20fdd82a31ec99cd197"
fetch_one "Libuchardet" "https://github.com/mpvkit/libuchardet-build/releases/download/0.0.8/Libuchardet.xcframework.zip" "ea4f548a230a755e059144657cc9e2ff563c1cdeae03974c38f8b6e1a40303fb"
fetch_one "Libbluray" "https://github.com/mpvkit/libbluray-build/releases/download/1.4.0/Libbluray.xcframework.zip" "bc037d34e2b0b5ab7f202fb371f5fb298136cc66fdf406c2172185d06f53f18d"
fetch_one "Libssl" "https://github.com/mpvkit/openssl-build/releases/download/3.3.5/Libssl.xcframework.zip" "ff5ffd43d015d7285fd37e4a3145b25cbd8d2842740bd629a711c299a20e226a"
fetch_one "Libcrypto" "https://github.com/mpvkit/openssl-build/releases/download/3.3.5/Libcrypto.xcframework.zip" "593283be2a90f7fd66f6e6ed331b2f099cf403e0926fe3b4ac09a7062b793965"
fetch_one "Libass" "https://github.com/mpvkit/libass-build/releases/download/0.17.5/Libass.xcframework.zip" "3f4c576d2818ceb4544aa2a20e1f55846511c5e706fd19adc3ea9fd842270498"
fetch_one "Libfreetype" "https://github.com/mpvkit/libass-build/releases/download/0.17.5/Libfreetype.xcframework.zip" "496ca62488530e14b1e4624d20ee2b237c0bd675cd70c19da578a5768302d02d"
fetch_one "Libfribidi" "https://github.com/mpvkit/libass-build/releases/download/0.17.5/Libfribidi.xcframework.zip" "bc15e097b892f2f90424e4a27ba287070cc2f98a74a4da10e6d2481d15cf5ff9"
fetch_one "Libharfbuzz" "https://github.com/mpvkit/libass-build/releases/download/0.17.5/Libharfbuzz.xcframework.zip" "aa8e0b9ca0387dac74e3e93c86e34d11982bb013b28022d0e6966a8427a35b2e"
fetch_one "MoltenVK" "https://github.com/mpvkit/moltenvk-build/releases/download/1.4.2/MoltenVK.xcframework.zip" "aee189c54ad7c62bf734a3dc51eb4cfad5685d1d63b0ec519ecd1b437c332418"
fetch_one "Libshaderc_combined" "https://github.com/mpvkit/libshaderc-build/releases/download/2025.5.0/Libshaderc_combined.xcframework.zip" "758047b615708575b580eb960a2d083f760a29dc462d6eaa360416c946ce433b"
fetch_one "lcms2" "https://github.com/mpvkit/lcms2-build/releases/download/2.17.0/lcms2.xcframework.zip" "dc0dce0606f6ab6841a8ec5a6bd4448e2f3ef00661a050460f806c9393dc6982"
fetch_one "Libplacebo" "https://github.com/mpvkit/libplacebo-build/releases/download/7.387.0/Libplacebo.xcframework.zip" "91ac15e77a4c26e69234c0f5e6c727a900c157fdcb62504eb8ec2f800dde627f"
fetch_one "Libdovi" "https://github.com/mpvkit/libdovi-build/releases/download/3.3.2/Libdovi.xcframework.zip" "e693e239808350868e79c5448ef9f02e2716bc822dd8632a41a368a1eae5ca7d"
fetch_one "Libunibreak" "https://github.com/mpvkit/libass-build/releases/download/0.17.5/Libunibreak.xcframework.zip" "940d9833cf4477d0a260d9f2b4066125bc0ff7bbc111ac3c90e774765b77a559"
fetch_one "gmp" "https://github.com/mpvkit/gnutls-build/releases/download/3.8.11/gmp.xcframework.zip" "ad33c7a08f4cdcb9924c8f0e6d9a054dad33d7794b97667bf8b6fb2b236ae585"
fetch_one "nettle" "https://github.com/mpvkit/gnutls-build/releases/download/3.8.11/nettle.xcframework.zip" "0fdf3ebf8bd7b8bc8eee837cf27261cb4c52ae520b6576a2f468656aa1691e02"
fetch_one "hogweed" "https://github.com/mpvkit/gnutls-build/releases/download/3.8.11/hogweed.xcframework.zip" "25727c9fa67287fa0a4f4722f88bb8be669b23cd7e837e2d00870eb8a25d3f27"
fetch_one "gnutls" "https://github.com/mpvkit/gnutls-build/releases/download/3.8.11/gnutls.xcframework.zip" "3dbec5809339189bf9679e218c6cff387ebf8fb72745927835afc2678f5c9f4d"
fetch_one "Libdav1d" "https://github.com/mpvkit/libdav1d-build/releases/download/1.5.3/Libdav1d.xcframework.zip" "d1a32ae6a1f0193e9f05c44c9176844af7f6d2a58cb33843f6f1b8dfd9224083"
fetch_one "Libuavs3d" "https://github.com/mpvkit/libuavs3d-build/releases/download/1.2.1-fix/Libuavs3d.xcframework.zip" "bd5256081486d16c51c868d755bf70266c424b54c895269580de44ec6707f789"
echo "✅ MPVKit（LGPL）就绪"
