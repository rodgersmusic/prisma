#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
mkdir -p build/Test/{MacOS,Helpers}
for helper in ffmpeg deno yt-dlp; do
  if [[ $(uname -s) == Darwin ]]; then
    source_path="$PWD/build/Prisma.app/Contents/Helpers/$helper"
  else
    source_path=$(command -v "$helper")
  fi
  test -x "$source_path"
  ln -sf "$source_path" "build/Test/Helpers/$helper"
done
tool=build/Test/Helpers/ffmpeg
"$tool" -loglevel error -f lavfi -i testsrc2=size=128x128:rate=25 -f lavfi -i sine=frequency=440 -t 1 -c:v libx264 -c:a aac "$folder/sample.mp4"
"$tool" -loglevel error -i "$folder/sample.mp4" -frames:v 1 "$folder/sample.png"
swiftc -frontend -parse -swift-version 5 Engine.swift SourceAudio.swift Download.swift Studio.swift Prisma.swift
swiftc -swift-version 5 -module-cache-path build/cache Engine.swift Check.swift -o build/Test/MacOS/Check
swiftc -swift-version 5 -module-cache-path build/cache Engine.swift SourceAudio.swift Download.swift DownloadCheck.swift -o build/Test/MacOS/DownloadCheck
build/Test/MacOS/Check "$folder"
for f in "$folder"/*; do
  if [[ $f == *.heic ]]; then sips -g pixelWidth "$f"
  else "$tool" -v error -xerror -i "$f" -f null -
  fi
done
python3 test_download.py "$folder/sample.mp4"
