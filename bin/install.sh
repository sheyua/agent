#!/usr/bin/env bash
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

mkdir -p "$PWD/.claude"
ln -sf "$src/bin" "$PWD/.claude/bin"
ln -s  "$src/settings.json" "$PWD/.claude/settings.json"
