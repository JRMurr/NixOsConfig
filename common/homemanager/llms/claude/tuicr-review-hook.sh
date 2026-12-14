# Claude Code PostToolUse hook: after the agent's first edit in a repo, open a
# live `tuicr -w` review beside the agent's Rex pane. One pane per agent pane
# and repo; it reopens on the next edit once closed. Never fails the tool call.

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/tuicr-review-hook"
SPLIT_RATIO=45

[[ -n "${REX_BLOCK:-}" ]] || exit 0

input=$(cat)

# Subagent edits: the orchestrator opens the review when they finish.
jq -e '.agent_id' <<<"$input" >/dev/null && exit 0

file=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
[[ -n "$file" ]] || exit 0

dir=$(dirname "$file")
[[ -d "$dir" ]] || exit 0

# jj first: in a colocated repo tuicr reviews through jj.
root=$(cd "$dir" && { jj root --ignore-working-copy 2>/dev/null || git rev-parse --show-toplevel 2>/dev/null; }) || exit 0

mkdir -p "$STATE_DIR"
key=$(printf '%s\n%s' "$REX_BLOCK" "$root" | sha256sum | cut -c1-16)
state="$STATE_DIR/$key"

if [[ -f "$state" ]]; then
  pane=$(<"$state")
  # A pane closed from the UI drops out of `block ls` too.
  if rex block ls --json | jq -e --arg b "$pane" '.blocks | any(.block_id == $b)' >/dev/null; then
    exit 0
  fi
fi

pane=$(rex split -b "$REX_BLOCK" --split=right --ratio "$SPLIT_RATIO" \
  --label tuicr --focus=false -c "$root" --json -- tuicr -w |
  jq -r '.block_ids[0]') || exit 0

printf '%s' "$pane" >"$state"
