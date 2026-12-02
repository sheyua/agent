#!/usr/bin/env bash
# Print JSON {status: none|knowledge|unsure, knowledge?: [...], question?: "..."} for the input text.
# Usage: extract-facts.sh "text"   |   echo "text" | extract-facts.sh
#        extract-facts.sh --hook   (UserPromptSubmit hook: JSON in on stdin, hook JSON out)
# Isolated Haiku call: custom system prompt, no tools, skills, MCP, settings, hooks or session saved.
set -euo pipefail

hook=0
if [ "${1:-}" = "--hook" ]; then hook=1; text=$(jq -r .prompt); else text="${*:-$(cat)}"; fi
[ -n "$text" ] || exit 0

sys='Check one user message for durable knowledge: anything meant to hold beyond this message for later reuse, e.g. facts about the user, environment, projects, conventions, procedures, or the world. One-off requests, questions and passing remarks do not count. Set status to "knowledge" with each item as a self-contained statement, "none" if there is none, or "unsure" if you cannot tell. In the case of "unsure", put your best guess of the knowledge items in "knowledge" and set "question" to one short yes/no question asking the user to confirm them.'

schema='{"type":"object","properties":{"status":{"enum":["none","knowledge","unsure"]},"knowledge":{"type":"array","items":{"type":"string"}},"question":{"type":"string"}},"required":["status"],"additionalProperties":false}'

cd "$(mktemp -d)"
out=$(claude -p --model haiku --effort low \
  --system-prompt "$sys" --json-schema "$schema" --output-format json \
  --tools "" --disable-slash-commands --setting-sources "" \
  --strict-mcp-config --no-session-persistence \
  <<<"$text" | jq -c .structured_output)

if [ "$hook" = 0 ]; then echo "$out"; exit 0; fi

# Hook mode: show knowledge to the user; on "unsure", let the prompt through and have Claude
# ask the user to confirm its best-guess knowledge in a Yes/No AskUserQuestion dialog first.
jq -c 'if .status == "knowledge" then {systemMessage: ("Knowledge:\n" + (.knowledge | map("- " + .) | join("\n")))}
       elif .status == "unsure" then {hookSpecificOutput: {hookEventName: "UserPromptSubmit",
         additionalContext: ("The extract-facts hook could not tell whether this message contains durable knowledge. Its best guess:\n" + ((.knowledge // []) | map("- " + .) | join("\n")) + "\nBefore anything else, ask the user with AskUserQuestion (header \"Knowledge\", options \"Yes\" and \"No\"), putting the best guess in the question text: " + .question + " Then continue with the user'"'"'s message as normal.")}}
       else empty end' <<<"$out"
