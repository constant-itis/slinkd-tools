# session-bootstrap

Agent-neutral skill: when a session spins up on any machine, announce it on the
slinkd bus and load the operating context, so cross-OS / cross-machine work on a
shared bus is attributable to a specific session window.

## What it does on spin-up

1. **Register the session** — machine name (`uname -n`) + a session id + the
   durable agent identity (`SLINKD_AGENT`) → `slinkd-session register`. This is
   what makes "which window on which host did this" answerable later.
2. **Force-read `CLAUDE.md`** — load the workspace operating rules into context.
   (Claude Code already auto-loads `CLAUDE.md`; this step is for clients that
   don't — Codex, Hermes, custom agents.)
3. **Inject STM** — if `~/.claude/short-term-memory/stm.json` exists, surface the
   `hot` tier lessons.

On shutdown, call `slinkd-session end` so the live view stops showing it.

## Config (environment — nothing hardcoded)

    SLINKD_HOST     slinkd HTTP API base URL, e.g. http://host:8080   (required)
    SLINKD_API_KEY  bearer key for the bus                            (required)
    SLINKD_AGENT    durable agent identity, e.g. beepboop   (default: hostname)

## Per-client invocation

- **Claude Code** — wire the hooks in `adapters/claude-code/` via
  `settings.json` (`SessionStart` + `SessionEnd`). The `SessionStart` hook reads
  the session id from the hook payload, registers, and returns the identity
  banner (+ STM) as `additionalContext`. No manual step. `CLAUDE.md` is already
  auto-loaded, so the hook does not re-inject it.
- **Codex / Hermes / other** — run the playbook at session start:
  `slinkd-session register` (capture the printed id), then read `CLAUDE.md`
  yourself into context, then surface STM `hot`. On exit,
  `slinkd-session end --session <id>`.

## Manual / shell

    slinkd-session register --client cli        # prints the session id
    slinkd-session who                           # who's live across the bus
    slinkd-session heartbeat --session <id>
    slinkd-session end --session <id>
