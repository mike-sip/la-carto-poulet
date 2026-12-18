#!/bin/bash
# Stop hook: run `make check-fast` when code changed; on failure, exit 2 so Claude keeps working on the fix.
input=$(cat)
cd "$CLAUDE_PROJECT_DIR" || exit 0

# Pure conversation turns or doc edits: nothing to check.
git status --porcelain | grep -qE '\.(swift|py|sql|yml)"?$' || exit 0

# Give up after 3 blocked stops in a row, so an unfixable failure cannot loop forever.
counter="${TMPDIR:-/tmp}/carto-check-$(echo "$input" | jq -r '.session_id // "x"')"
if [ "$(echo "$input" | jq -r '.stop_hook_active')" != true ]; then rm -f "$counter"; fi
tries=$(cat "$counter" 2>/dev/null || echo 0)
[ "$tries" -ge 3 ] && { rm -f "$counter"; exit 0; }

if out=$(make check-fast 2>&1); then
  rm -f "$counter"
  exit 0
fi
echo $((tries + 1)) > "$counter"
{ echo "make check-fast failed. Fix it before finishing (attempt $((tries + 1))/3):"; echo "$out" | tail -40; } >&2
exit 2
