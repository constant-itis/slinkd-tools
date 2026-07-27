#!/usr/bin/env bash
# Claude Code SessionEnd hook adapter — marks this session ended on the bus so
# `slinkd-session who` and the live view stop showing it. Best-effort; never fails.
set -uo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CLI="$TOOLS_DIR/cli/slinkd-session"

INPUT="$(cat)"
SID="$(printf '%s' "$INPUT" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("session_id",""))' 2>/dev/null)"
[ -z "$SID" ] && SID="${CLAUDE_SESSION_ID:-}"

if [ -n "$SID" ] && [ -n "${SLINKD_HOST:-}" ]; then
  "$CLI" end --session "$SID" >/dev/null 2>&1 || true
fi
exit 0
