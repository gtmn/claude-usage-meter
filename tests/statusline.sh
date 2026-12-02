#!/bin/bash
# Feeds status-line JSON on stdin to statusline-snapshot.sh and checks what it prints and saves.
# Each check runs with its own throwaway HOME, so the real ~/.claude is never read or written.
set -uo pipefail
cd "$(dirname "$0")/.."
script=$PWD/statusline-snapshot.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unset CLAUDE_CONFIG_DIR CLAUDE_CODE_AUTO_COMPACT_WINDOW DISABLE_AUTO_COMPACT DISABLE_COMPACT \
      NO_COLOR NEXT_STATUSLINE USAGE_METER_CONTEXT_WARN
export USAGE_METER_MANAGED_SETTINGS=$work/no-managed-settings.json
failed=0 n=0
esc=$(printf '\033')

fresh() { rm -rf "$work/home" "$work/proj"; mkdir -p "$work/home/.claude" "$work/proj/.claude"; }
run() { printf '%s' "$1" | HOME=$work/home "${@:2}" "$script"; }   # run JSON [env assignments...]
check() {  # check name expected actual
  n=$((n + 1))
  if [ "$2" = "$3" ]; then echo "  ok    $1"
  else echo "  FAIL  $1"; echo "        expected: $2"; echo "        got:      $3"; failed=$((failed + 1)); fi
}
usage() {  # usage tokens [window] -> context_window JSON
  echo "{\"context_window_size\":${2:-1000000},\"current_usage\":{\"input_tokens\":0,\"output_tokens\":900,\"cache_creation_input_tokens\":1000,\"cache_read_input_tokens\":$(($1 - 1000))}}"
}
line() { echo "{\"model\":{\"display_name\":\"Opus 5.5\"},\"cwd\":\"$work/proj\",\"context_window\":$1${2:+,$2}}"; }

echo "Status line"

fresh
check "below 200k, no auto-compact window: bar of the whole window" \
  "Opus 5.5  ·  ctx 150k ▓▓░░░░░░░░ of 1M" "$(run "$(line "$(usage 150000)")" env NO_COLOR=1)"
check "output tokens don't count, small numbers stay exact" \
  "ctx 812 ░░░░░░░░░░ of 200k" "$(run '{"context_window":{"context_window_size":200000,"current_usage":{"input_tokens":12,"output_tokens":5000,"cache_read_input_tokens":800}}}' env NO_COLOR=1)"
check "plain below 200k" "Opus 5.5  ·  ctx 150k ▓▓░░░░░░░░ of 1M" "$(run "$(line "$(usage 150000)")")"
check "yellow from 200k" "Opus 5.5  ·  ${esc}[33mctx 200k ▓▓░░░░░░░░ of 1M${esc}[0m" "$(run "$(line "$(usage 200000)")")"
check "USAGE_METER_CONTEXT_WARN moves yellow" "Opus 5.5  ·  ${esc}[33mctx 150k ▓▓░░░░░░░░ of 1M${esc}[0m" \
  "$(run "$(line "$(usage 150000)")" env USAGE_METER_CONTEXT_WARN=150k)"
check "1M window shown as 1M, 1.25M rounds" "ctx 1.3M ▓▓▓▓▓▓▓▓▓▓ of 1M" \
  "$(run '{"context_window":{"context_window_size":1000000,"current_usage":1250000}}' env NO_COLOR=1)"

echo '{"autoCompactWindow":400000}' >"$work/home/.claude/settings.json"
check "user autoCompactWindow sets the bar" "Opus 5.5  ·  ${esc}[33mctx 236k ▓▓▓▓▓▓░░░░ of 400k${esc}[0m" \
  "$(run "$(line "$(usage 236000)")")"
check "red from 90% of the bar" "Opus 5.5  ·  ${esc}[31mctx 360k ▓▓▓▓▓▓▓▓▓░ of 400k${esc}[0m" \
  "$(run "$(line "$(usage 360000)")")"
check "CLAUDE_CODE_AUTO_COMPACT_WINDOW beats the settings, k suffix" "Opus 5.5  ·  ctx 150k ▓▓▓▓▓░░░░░ of 300k" \
  "$(run "$(line "$(usage 150000)")" env NO_COLOR=1 CLAUDE_CODE_AUTO_COMPACT_WINDOW=300k)"
echo '{"autoCompactWindow":250000}' >"$work/proj/.claude/settings.json"
check "project settings beat user settings" "Opus 5.5  ·  ctx 150k ▓▓▓▓▓▓░░░░ of 250k" \
  "$(run "$(line "$(usage 150000)")" env NO_COLOR=1)"
echo '{"autoCompactWindow":500000}' >"$work/managed.json"
check "managed settings beat both" "Opus 5.5  ·  ctx 150k ▓▓▓░░░░░░░ of 500k" \
  "$(run "$(line "$(usage 150000)")" env NO_COLOR=1 USAGE_METER_MANAGED_SETTINGS="$work/managed.json")"
check "auto-compact off: bar of the whole window" "Opus 5.5  ·  ctx 150k ▓▓░░░░░░░░ of 1M" \
  "$(run "$(line "$(usage 150000)")" env NO_COLOR=1 DISABLE_AUTO_COMPACT=1)"
echo '{"autoCompactEnabled":false}' >"$work/proj/.claude/settings.local.json"
check "autoCompactEnabled false: whole window" "Opus 5.5  ·  ctx 150k ▓▓░░░░░░░░ of 1M" \
  "$(run "$(line "$(usage 150000)")" env NO_COLOR=1)"
fresh
echo '{"autoCompactWindow":50000}' >"$work/home/.claude/settings.json"
check "window below 100k is raised to 100k, as Claude Code does" "ctx 60k ▓▓▓▓▓▓░░░░ of 100k" \
  "$(run "{\"context_window\":$(usage 60000)}" env NO_COLOR=1)"
check "window above the model's is capped" "ctx 60k ▓▓▓░░░░░░░ of 200k" \
  "$(run "{\"context_window\":$(usage 60000 200000)}" env NO_COLOR=1 CLAUDE_CODE_AUTO_COMPACT_WINDOW=1M)"
echo '{not json' >"$work/home/.claude/settings.json"
check "broken settings file is ignored" "ctx 60k ▓░░░░░░░░░ of 1M" "$(run "{\"context_window\":$(usage 60000)}" env NO_COLOR=1)"

fresh
t=$work/transcript.jsonl
nousage() { echo "{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"$t\",\"context_window\":{\"context_window_size\":1000000,\"current_usage\":null,\"used_percentage\":null}}"; }
reply() { echo "{\"type\":\"assistant\",\"isSidechain\":${2:-false},\"message\":{\"usage\":{\"input_tokens\":10,\"cache_creation_input_tokens\":0,\"cache_read_input_tokens\":$(($1 - 10)),\"output_tokens\":400}}}"; }
boundary() { echo "{\"type\":\"system\",\"subtype\":\"compact_boundary\",\"isSidechain\":${2:-false},\"compactMetadata\":{\"trigger\":\"manual\",\"preTokens\":246639,\"postTokens\":$1}}"; }
{ reply 246000; echo '{"type":"user","message":{"content":"/compact"}}'; boundary 18270; } >"$t"
check "after /compact: the size the compaction left, marked ~" "Opus 5.5  ·  ctx ~18k ░░░░░░░░░░ of 1M" "$(run "$(nousage)" env NO_COLOR=1)"
{ reply 246000; boundary 18270; reply 31000; } >"$t"
check "resumed session: the last reply's size" "Opus 5.5  ·  ctx 31k ░░░░░░░░░░ of 1M" "$(run "$(nousage)" env NO_COLOR=1)"
{ reply 246000; boundary 18270; reply 90000 true; boundary 5000 true; } >"$t"
check "subagent records are skipped" "Opus 5.5  ·  ctx ~18k ░░░░░░░░░░ of 1M" "$(run "$(nousage)" env NO_COLOR=1)"
rm -f "$t"
check "no size and no transcript yet: ctx –" "Opus 5.5  ·  ctx –" "$(run "$(nousage)" env NO_COLOR=1)"
check "no context_window at all: no ctx" "Opus 5.5" "$(run '{"model":{"display_name":"Opus 5.5"}}' env NO_COLOR=1)"

fresh
check "cost, cold cache" "\$4.10  ·  ${esc}[36mcache cold${esc}[0m" \
  "$(run '{"cost":{"total_cost_usd":4.1},"prompt_cache":{"warm":false,"caching_observed":true,"ttl":"5m"}}')"
check "cost rounds to cents, warm cache says nothing" "\$0.05" "$(run '{"cost":{"total_cost_usd":0.049},"prompt_cache":{"warm":true}}')"
check "no cost before the first reply, no cold without caching" "" \
  "$(run '{"cost":{"total_cost_usd":0},"prompt_cache":{"warm":false,"caching_observed":false}}')"
check "limits: plain, yellow, orange, red" \
  "5h 79%  ·  ${esc}[33m7d 80%${esc}[0m  ·  ${esc}[38;5;208mbudget 95%${esc}[0m" \
  "$(run '{"rate_limits":{"five_hour":{"used_percentage":79.9},"seven_day":{"used_percentage":80},"spend_limit":{"used_percentage":95.2}}}')"
check "limit reached is red" "${esc}[31m5h 100%${esc}[0m" "$(run '{"rate_limits":{"five_hour":{"used_percentage":100}}}')"

fresh
run '{"rate_limits":{"five_hour":{"used_percentage":20,"resets_at":1796130000}}}' >/dev/null
check "rate limits saved for the app" '{"five_hour":{"used_percentage":20,"resets_at":1796130000}}' \
  "$(jq -c '.rate_limits' "$work/home/.claude/usage-snapshot.json" 2>&1)"
check "snapshot has its capture time" "number" "$(jq -r '.captured_at | type' "$work/home/.claude/usage-snapshot.json" 2>&1)"
fresh
run '{"context_window":{"current_usage":null}}' >/dev/null
check "no rate limits: no snapshot written" "absent" "$([ -e "$work/home/.claude/usage-snapshot.json" ] && echo present || echo absent)"
check "NEXT_STATUSLINE gets the same JSON instead" "Opus 5.5" \
  "$(run '{"model":{"display_name":"Opus 5.5"}}' env NEXT_STATUSLINE='jq -r .model.display_name')"
check "not JSON: prints nothing" "" "$(run 'oops' 2>&1)"

echo
if [ "$failed" -gt 0 ]; then echo "$failed of $n status-line checks failed"; exit 1; fi
echo "All $n status-line checks passed"
