#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

mkdir -p .build

SOURCES=()
for file in Sources/Glim/*.swift; do
  if [[ "$(basename "$file")" == "main.swift" ]]; then
    continue
  fi
  SOURCES+=("$file")
done

OUT=".build/smart-controls-tests"
swiftc -parse-as-library "${SOURCES[@]}" Tests/SmartControls/main.swift -o "$OUT"
"$OUT"
