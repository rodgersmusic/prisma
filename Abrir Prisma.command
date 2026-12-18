#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -sm)" != "Darwin arm64" ]]; then
  echo "Prisma requiere un Mac con Apple Silicon y macOS 13 o posterior."
  exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Instala Xcode y ábrelo una vez antes de compilar Prisma."
  exit 1
fi
if [[ ! -x Prisma/build/Prisma.app/Contents/MacOS/Prisma ]]; then
  echo "Preparando Prisma para el primer uso…"
  bash Prisma/build.sh
fi
codesign --verify --deep --strict Prisma/build/Prisma.app
open Prisma/build/Prisma.app
