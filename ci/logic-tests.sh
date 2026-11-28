#!/bin/bash
# 画面やSDKに依存しないロジックを macOS で直接コンパイルして検査する。
# 対象: app/ios/Ruuuto 以下で先頭行が「// logic-test」のファイル。
# テスト: ci/tests/*_tests.swift。先頭の「// requires: <ファイル名>」がブランチにあるものだけ組み込む。
set -euo pipefail
APP="$1"; HERE="$(cd "$(dirname "$0")" && pwd)"
SRC=(); while IFS= read -r f; do SRC+=("$f"); done < <(grep -rl --include=*.swift '^// logic-test' "$APP/ios/Ruuuto" || true)
OUT=$(mktemp -d); TESTS=(); ARRAYS=()
for t in "$HERE"/tests/*_tests.swift; do
  req=$(sed -n 's#^// requires: *##p' "$t" | head -1)
  arr=$(sed -n 's#^// tests: *##p' "$t" | head -1)
  if printf '%s\n' "${SRC[@]:-}" | grep -q "/$req\$"; then TESTS+=("$t"); ARRAYS+=("$arr"); else echo "skip $(basename "$t") ($req がない)"; fi
done
if [ ${#TESTS[@]} -eq 0 ]; then echo "no logic tests for this branch"; exit 0; fi
joined=$(IFS=+; echo "${ARRAYS[*]}")
echo "@MainActor let registeredTests: [LogicTest] = $joined" > "$OUT/generated.swift"
xcrun swiftc -swift-version 6 -parse-as-library -o "$OUT/t" "${SRC[@]}" "$HERE/tests/main.swift" "$HERE/tests/registry.swift" "$OUT/generated.swift" "${TESTS[@]}"
RUUUTO_APP="$(cd "$APP" && pwd)" "$OUT/t"
