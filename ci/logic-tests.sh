#!/bin/bash
# 画面やSDKに依存しないロジックを macOS で直接コンパイルして検査する。
# app/ios/Ruuuto 以下で「// logic-test」を先頭行に持つファイルと、ci/tests/*.swift をまとめて実行する。
set -euo pipefail
APP="$1"; HERE="$(cd "$(dirname "$0")" && pwd)"
mapfile -t SRC < <(grep -rl --include=*.swift -m1 '^// logic-test' "$APP/ios/Ruuuto" || true)
if [ ${#SRC[@]} -eq 0 ]; then echo "no logic-test sources"; exit 0; fi
OUT=$(mktemp -d)
# main.swift にテストの呼び出しを置く
xcrun swiftc -swift-version 6 -parse-as-library -o "$OUT/t" "${SRC[@]}" "$HERE"/tests/*.swift
"$OUT/t"
