#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -sm)" == "Darwin arm64" ]] || { echo "Requiere macOS Apple Silicon"; exit 1; }
app=build/Prisma.app/Contents
mkdir -p "$app"/{MacOS,Helpers,Resources}
curl -fsSL --retry 3 https://files.pythonhosted.org/packages/40/5c/f3d8a657d362cc93b81aab8feda487317da5b5d31c0e1fdfd5e986e55d17/imageio_ffmpeg-0.6.0-py3-none-macosx_11_0_arm64.whl -o build/mac.zip
echo 'b1ae3173414b5fc5f538a726c4e48ea97edc0d2cdc11f103afee655c463fa742  build/mac.zip' | shasum -a 256 -c -
unzip -p build/mac.zip '*/binaries/ffmpeg-macos-aarch64-v7.1' > "$app/Helpers/ffmpeg"
unzip -p build/mac.zip '*/LICENSE' > "$app/Resources/imageio-LICENSE.txt"
chmod +x "$app/Helpers/ffmpeg"
codesign --force --sign - "$app/Helpers/ffmpeg"
"$app/Helpers/ffmpeg" -L > "$app/Resources/FFmpeg.txt"

fetch() {
  curl -fsSL --retry 3 "$1" -o "$2"
  echo "$3  $2" | shasum -a 256 -c -
}
yt=https://github.com/yt-dlp/yt-dlp/releases/download/2026.12.12
licenses=https://raw.githubusercontent.com/yt-dlp/yt-dlp/2026.12.12
fetch "$yt/yt-dlp_macos" "$app/Helpers/yt-dlp" 1f5896e8d8f6a29c97ce1b9831923284cbe852d086a52b9d7286065e5bbed619
fetch "$licenses/LICENSE" "$app/Resources/yt-dlp-LICENSE.txt" 7e12e5df4bae12cb21581ba157ced20e1986a0508dd10d0e8a4ab9a4cf94e85c
fetch "$licenses/THIRD_PARTY_LICENSES.txt" "$app/Resources/yt-dlp-THIRD-PARTY.txt" 510233b06ab5222b087d3384ac82ee3f369fde9991fb71e08175d88b72383584
fetch https://github.com/denoland/deno/releases/download/v2.9.9/deno-aarch64-apple-darwin.zip build/deno.zip 09a92f9c78ae8f6215631156dd5585f038aa81f9e20d185d6f8a7dcfe925e17f
fetch https://raw.githubusercontent.com/denoland/deno/v2.9.9/LICENSE.md "$app/Resources/deno-LICENSE.txt" f62497fffecc0852960c8d3e6934b9db86d16396e9b604072e923892cae3a588
unzip -p build/deno.zip deno > "$app/Helpers/deno"
for tool in "$app/Helpers/yt-dlp" "$app/Helpers/deno"; do
  chmod +x "$tool"
  # Keep upstream signatures and entitlements where present.
  if ! codesign -d "$tool" 2>/dev/null; then codesign --sign - "$tool"; fi
  codesign --verify --strict "$tool"
  "$tool" --version
done
cp Info.plist "$app/"
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 Engine.swift SourceAudio.swift Download.swift Studio.swift Prisma.swift -o "$app/MacOS/Prisma"
codesign --force --sign - build/Prisma.app
codesign --verify --deep --strict build/Prisma.app
