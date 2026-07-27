#!/usr/bin/env bash
# Claude Code SessionStart hook adapter for slinkd-tools.
#
# Registers this Claude Code session on the slinkd bus (machine + session id ->
# agent identity) and injects a session-identity banner (+ STM hot tier if
# present) as additionalContext. CLAUDE.md is NOT re-injected here — Claude Code
# already auto-loads it; the force-read step is for clients that don't (see the
# session-bootstrap skill).
#
# Wire it via .claude/settings.json — see settings.snippet.json in this folder.
# Requires SLINKD_HOST, SLINKD_API_KEY, and (optionally) SLINKD_AGENT in the env.
set -uo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CLI="$TOOLS_DIR/cli/slinkd-session"

# Claude Code delivers hook input as JSON on stdin (includes session_id).
INPUT="$(cat)"
SID="$(printf '%s' "$INPUT" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("session_id",""))' 2>/dev/null)"
[ -z "$SID" ] && SID="${CLAUDE_SESSION_ID:-}"

HOST="$(uname -n)"
OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
AGENT="${SLINKD_AGENT:-$HOST}"

# Best-effort register — must never block session startup.
if [ -n "$SID" ] && [ -n "${SLINKD_HOST:-}" ]; then
  "$CLI" register --session "$SID" --host "$HOST" --os "$OS" --client claude-code >/dev/null 2>&1 || true
fi

BANNER="slinkd session: agent=$AGENT host=$HOST os=$OS session=${SID:-unknown}"

STM=""
STM_FILE="$HOME/.claude/short-term-memory/stm.json"
if [ -f "$STM_FILE" ]; then
  STM="$(python3 - "$STM_FILE" <<'PY' 2>/dev/null
import json, os, sys
# Cap the injection so a large hot tier doesn't flood context every session.
# Override with SLINKD_STM_LIMIT (max lessons) / SLINKD_STM_MAXLEN (chars each);
# set SLINKD_STM_LIMIT=0 to disable STM injection entirely.
try:
    d = json.load(open(sys.argv[1]))
    hot = d.get("hot", [])
    limit = int(os.environ.get("SLINKD_STM_LIMIT", "6"))
    maxlen = int(os.environ.get("SLINKD_STM_MAXLEN", "200"))
    if hot and limit > 0:
        out = ["STM (hot lessons):"]
        for h in hot[:limit]:
            lesson = h.get("lesson", "")
            if len(lesson) > maxlen:
                lesson = lesson[:maxlen].rstrip() + "…"
            out.append(f"- [{h.get('domain','')}] {lesson}")
        print("\n".join(out))
except Exception:
    pass
PY
)"
fi

CONTEXT="$BANNER"
[ -n "$STM" ] && CONTEXT="$CONTEXT

$STM"

python3 - "$CONTEXT" <<'PY'
import json, sys
print(json.dumps({"hookSpecificOutput": {
    "hookEventName": "SessionStart",
    "additionalContext": sys.argv[1],
}}))
PY
