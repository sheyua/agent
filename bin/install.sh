#!/usr/bin/env bash
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/settings.json"

mkdir -p "$PWD/.claude"
ln -s "$src" "$PWD/.claude/settings.json"
