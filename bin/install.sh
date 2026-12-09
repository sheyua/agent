#!/usr/bin/env bash
# Run from a project dir: link this repo's bin, settings.json and inject/ into ./.claude, then sync
# the inject vector DB from the text tree. Safe to rerun. --rebuild drops and re-encodes the DB.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env="${AGENT_ENV:-$HOME/env/estee}"

link() {  # link <target> <link path>: create once, never replace something else
  if [ -L "$2" ]; then
    [ "$(readlink -f "$2")" = "$(readlink -f "$1")" ] && return
    echo "install.sh: $2 already links to $(readlink "$2"), not $1" >&2; exit 1
  elif [ -e "$2" ]; then
    echo "install.sh: $2 exists and is not a link; move it away first" >&2; exit 1
  fi
  ln -s "$1" "$2"
}

mkdir -p "$PWD/.claude"
link "$src/bin"           "$PWD/.claude/bin"
link "$src/settings.json" "$PWD/.claude/settings.json"
link "$src/inject"        "$PWD/.claude/inject"

"$env/bin/python" "$src/bin/inject-sync.py" "$@" "$PWD/.claude/inject"
