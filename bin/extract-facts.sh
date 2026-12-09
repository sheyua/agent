#!/usr/bin/env bash
# Print JSON {status: none|inject, inject?: [{category, subtopic, text}]} for the input text.
# Usage: extract-facts.sh "text"
#        extract-facts.sh --hook   (UserPromptSubmit hook: JSON in on stdin, hook JSON out; items are appended to <project>/.claude/inject/<category>/<subtopic>.md)
set -euo pipefail


hook=0
if [ "${1:-}" = "--hook" ]; then hook=1; text=$(jq -r .prompt); else text="${*:-$(cat)}"; fi
[ -n "$text" ] || exit 0


export CLAUDE_PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$PWD}"
INJECT_DIR="$CLAUDE_PROJECT_DIR/.claude/inject"
topics=$( [ -d "$INJECT_DIR" ] && cd -P "$INJECT_DIR" && find . -name '*.md' -not -path './.*' | sed 's|^\./||; s|\.md$||' | sort || true)


sys='Check the user message for durable knowledge to inject, which is anything meant to hold beyond this message
for later reuse. One-off requests, questions and passing remarks do not count.

Set status to:
- "none" if there is no such knowledge, or none of the categories below fits.
- "inject" otherwise, with each item in "inject" as a self-contained statement.

Give each item a category, exactly one of the following.
- preference: design principles and judgment, what is good or bad to do and why, independent of any repo or tool.
- codebase: rules and requirements for code in a specific repo, including structure, naming, style, patterns, etc.
- pipeline: elemental how-to procedures and the reason behind each convention.
- data: what each dataset means, including field definitions, coverage, vendor quirks, known biases, and how to fetch them.
- environ: facts about machines and setup, including OS, environments, paths, permissions and deployment.
- economics: economic ideas and intuition related to quantitative investment, including why an investment idea worked during a
  specific period for a specific region, and methods for estimating non-alpha measures like spread and volatility.

Give each item a subtopic that organizes it within its category, as a lowercase path of [a-z0-9-] segments joined by "/".
Reuse one of the following existing paths if it fits: '"${topics:-(none yet)}."
schema='{
  "type": "object",
  "properties": {
    "status": {"enum": ["none", "inject"]},
    "inject": {"type": "array", "items": {
      "type": "object",
      "properties": {
        "category": {"enum": ["preference", "codebase", "pipeline", "data", "environ", "economics"]},
        "subtopic": {"type": "string"},
        "text":     {"type": "string"}
      },
      "required": ["category", "subtopic", "text"],
      "additionalProperties": false
    }}
  },
  "required": ["status"],
  "additionalProperties": false
}'


# --safe-mode drops CLAUDE.md, auto-memory, skills, plugins, hooks, MCP servers and custom commands.
out=$(claude -p --safe-mode --model haiku --effort low \
  --system-prompt "$sys" --json-schema "$schema" --output-format json \
  --tools "" --no-session-persistence \
  <<<"$text" | jq -c .structured_output)


if [ "$hook" = 0 ]; then echo "$out"; exit 0; fi
# Hook mode: append each item as "- <text>" to <INJECT_DIR>/<category>/<subtopic>.md (skipping exact duplicates),
# sync the vector DB in the background, and show the items to the user.
[ "$(jq -r .status <<<"$out")" = inject ] && [ -d "$INJECT_DIR" ] || exit 0
msg="Inject:"
while read -r topic && read -r text; do
  [[ $topic =~ ^[a-z]+(/[a-z0-9-]+)+$ ]] || continue  # also keeps the path inside the tree
  f="$INJECT_DIR/$topic.md"
  mkdir -p "${f%/*}"
  grep -qxF -- "- $text" "$f" 2>/dev/null || echo "- $text" >>"$f"
  msg+=$'\n'"- [$topic] $text"
done < <(jq -r '.inject[] | (.category + "/" + .subtopic), (.text | gsub("\\s+"; " ") | gsub("^ | $"; ""))' <<<"$out")

mkdir -p "$INJECT_DIR/.db"
setsid nohup "${AGENT_ENV:-$HOME/env/estee}/bin/python" "$CLAUDE_PROJECT_DIR/.claude/bin/inject-sync.py" "$INJECT_DIR" >>"$INJECT_DIR/.db/sync.log" 2>&1 </dev/null &
jq -nc --arg msg "$msg" '{systemMessage: $msg}'
