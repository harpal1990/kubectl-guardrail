#!/usr/bin/env bash
# PreToolUse hook: block any Bash command that combines kubectl with delete/destroy,
# regardless of flag order, quoting, pipes, or wrappers (bash -c, xargs, etc.).
cmd=$(jq -r '.tool_input.command // empty')
if grep -qiE '(^|[^[:alnum:]_-])kubectl([^[:alnum:]_-]|$)' <<<"$cmd" &&
   grep -qiE '(^|[^[:alnum:]_-])(delete|destroy)([^[:alnum:]_-]|$)' <<<"$cmd"; then
  jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"Blocked by ~/.claude/hooks/block-kubectl-delete.sh: kubectl delete/destroy is not allowed. Ask the user to run it themselves."}}'
fi
exit 0
