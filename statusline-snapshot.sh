#!/bin/bash
# Claude Code status-line command. Saves the documented `rate_limits` field to
# ~/.claude/usage-snapshot.json for the menu bar app, then prints a status line:
#
#   Opus 5.5  ·  ctx 236k ▓▓▓▓▓▓░░░░ of 400k  ·  $4.12  ·  5h 20%  ·  7d 60%
#
# settings.json:
#   "statusLine": { "type": "command", "command": "~/.claude/statusline-snapshot.sh" }
#
# ctx     Tokens in context: what the next request reads again. The bar runs up to the
#         auto-compact window (CLAUDE_CODE_AUTO_COMPACT_WINDOW, else autoCompactWindow in
#         the settings), else the whole context window. Yellow from USAGE_METER_CONTEXT_WARN
#         (default 200k), red from 90% of the bar. "ctx ~18k": the size Claude Code recorded
#         at the last /compact, until the next reply reports the real one. "ctx –": not known yet.
# $       This session's cost at list prices.
# cache cold   The prompt cache has expired: the next request writes the whole context again.
# 5h / 7d / budget   Limits used: yellow from 80%, orange from 90%, red at 100%.
#
# NO_COLOR=1 prints without colours. To keep an existing status line instead, set
# NEXT_STATUSLINE to its command; it gets the same JSON.

input=$(cat)
out="$HOME/.claude/usage-snapshot.json"
sep=$'\037'

# One pass for what the rest needs: rate limits present? project folder? transcript to read
# when Claude Code passes no current context size (before the first reply, after /compact)?
IFS=$sep read -r has_limits project transcript < <(printf '%s' "$input" | jq -r '[
    (.rate_limits | type == "object" and length > 0),
    (.workspace.project_dir // .cwd // ""),
    (if .context_window != null and .context_window.current_usage == null then .transcript_path // "" else "" end)
  ] | map(tostring) | join("\u001f")' 2>/dev/null)

if [ "$has_limits" = true ]; then
  tmp=$(mktemp "$out.XXXXXX") &&
    printf '%s' "$input" | jq -c '{captured_at: (now | floor), rate_limits}' >"$tmp" &&
    mv -f "$tmp" "$out"
fi

if [ -n "$NEXT_STATUSLINE" ]; then
  printf '%s' "$input" | eval "$NEXT_STATUSLINE"
  exit
fi

# Without a current size: the newest main-chain record in the transcript's last 4 MB. A
# compaction gives "~" and the size it left; a reply gives its input tokens.
fallback=
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  fallback=$(tail -c 4000000 "$transcript" | grep -E '"compact_boundary"|"usage"' | jq -nrR '
    reduce (inputs | fromjson? | select(type == "object" and .isSidechain != true)
      | if .type == "system" and .subtype == "compact_boundary" then
          (.compactMetadata.postTokens | numbers | "~\(.)")
        elif .type == "assistant" and (.message.usage.input_tokens | type) == "number" then
          (.message.usage | .input_tokens + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0) | tostring)
        else empty end) as $r (""; $r)' 2>/dev/null)
fi

# autoCompactWindow / autoCompactEnabled, from the first settings file that sets them
# (managed, project local, project, user).
files=()
managed=${USAGE_METER_MANAGED_SETTINGS:-"/Library/Application Support/ClaudeCode/managed-settings.json"}  # tests move it
for f in "$managed" \
         "$project/.claude/settings.local.json" "$project/.claude/settings.json" \
         "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"; do
  [ -n "$project" ] || case $f in "/.claude/"*) continue ;; esac
  [ -f "$f" ] && files+=("$f")
done
settings='{}'
if [ ${#files[@]} -gt 0 ]; then
  settings=$(jq -nc '[inputs] | {
      window: (map(.autoCompactWindow | select(. != null)) | first),
      enabled: (map(.autoCompactEnabled | select(. != null)) | first)
    }' "${files[@]}" </dev/null 2>/dev/null) || settings='{}'
  [ -n "$settings" ] || settings='{}'
fi

color=true
[ -n "$NO_COLOR" ] && color=false

printf '%s' "$input" | jq -r \
  --arg fallback "$fallback" --argjson settings "$settings" --argjson color "$color" \
  --arg envWindow "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" --arg warn "${USAGE_METER_CONTEXT_WARN:-}" \
  --arg off1 "${DISABLE_AUTO_COMPACT:-}" --arg off2 "${DISABLE_COMPACT:-}" '
  # "400k", "1M", "400_000" or 400000 -> 400000; nothing for anything else.
  def tokens($s): $s | tostring | ascii_downcase | gsub("[,_ ]"; "")
    | capture("^(?<n>[0-9]+(\\.[0-9]+)?)(?<u>[km]?)$")
    | (.n | tonumber) * (if .u == "m" then 1000000 elif .u == "k" then 1000 else 1 end) | round;
  def on($s): ($s | ascii_downcase) as $v | any(("1", "true", "yes", "on"); . == $v);
  def short($n): if $n >= 999500 then "\(($n / 100000 | round) / 10)M" | sub("\\.0M$"; "M")
    elif $n >= 1000 then "\($n / 1000 | round)k" else "\($n | round)" end;
  def rep($s; $k): if $k > 0 then $s * $k else "" end;
  def paint($code; $s): if $color then "\u001b[\($code)m\($s)\u001b[0m" else $s end;
  def used($label; $p): "\($label) \($p | floor)%"
    | if $p >= 100 then paint("31"; .) elif $p >= 90 then paint("38;5;208"; .)
      elif $p >= 80 then paint("33"; .) else . end;

  .context_window as $cw
  | ($cw.context_window_size // 200000) as $window
  | ($cw.current_usage) as $u
  | (if ($u | type) == "object" then
       {n: (($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0) + ($u.cache_read_input_tokens // 0))}
     elif ($u | type) == "number" then {n: $u}
     elif ($fallback | startswith("~")) then {n: ($fallback[1:] | tonumber), approx: true}
     elif $fallback != "" then {n: ($fallback | tonumber)}
     else null end) as $ctx
  | (if on($off1) or on($off2) or $settings.enabled == false then $window
     else (first(tokens($envWindow), tokens($settings.window // "")) // null) as $w
       | if $w == null then $window else [([$w, 100000] | max), $window] | min end
     end) as $ceiling
  | (first(tokens($warn)) // 200000) as $warnAt
  | [ .model.display_name // empty,
      (if $ctx == null then (if $cw == null then empty else "ctx –" end)
       else ([($ctx.n / $ceiling * 10 | round), 10] | min) as $f
         | "ctx \(if $ctx.approx then "~" else "" end)\(short($ctx.n)) \(rep("▓"; $f))\(rep("░"; 10 - $f)) of \(short($ceiling))"
         | if $ctx.n >= 0.9 * $ceiling then paint("31"; .) elif $ctx.n >= $warnAt then paint("33"; .) else . end
       end),
      (.cost.total_cost_usd // empty | numbers | select(. > 0) | (. * 100 | round) as $c
        | "$\($c / 100 | floor).\($c % 100 | tostring | if length < 2 then "0" + . else . end)"),
      (.prompt_cache // empty | select(.warm == false and .caching_observed != false) | paint("36"; "cache cold")),
      (.rate_limits.five_hour.used_percentage // empty | used("5h"; .)),
      (.rate_limits.seven_day.used_percentage // empty | used("7d"; .)),
      (.rate_limits.spend_limit.used_percentage // empty | used("budget"; .)) ] | join("  ·  ")' 2>/dev/null
