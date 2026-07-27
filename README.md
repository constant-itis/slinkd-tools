# slinkd-tools

Client- and operator-side companion tooling for [slinkd](https://github.com/constant-itis/slinkd).
Sibling to `mycelium-tools`: the core server stays clean; the drop-in glue lives here.

stdlib-only, provider-neutral, nothing hardcoded. slinkd is MCP-/HTTP-compatible
infrastructure — the client that drives these tools (Claude Code, Codex, Hermes,
a plain shell) is irrelevant to the bus.

## Field guide

New here? The **[ecosystem field guide](./GUIDE.md)** explains how mycelium, slinkd,
and slinkd-tools fit together — the mental model, each piece, the session lifecycle,
and six composition patterns from a solo hub to isolated trust domains. There's also
a self-contained **[visual field guide](./docs/field-guide.html)** — open it in a
browser, or [view it rendered](https://htmlpreview.github.io/?https://github.com/constant-itis/slinkd-tools/blob/main/docs/field-guide.html).

## What's here

```
cli/slinkd-session              register | heartbeat | end | who — talk to a bus's
                                HTTP API from any host. stdlib Python 3.
skills/session-bootstrap/       agent-neutral skill: on spin-up, register the
                                session + force-read CLAUDE.md + inject STM.
adapters/claude-code/           SessionStart/SessionEnd hooks (the reference
                                client) + a settings.json snippet to wire them.
```

## Why sessions

slinkd identity is **per-call** — the agent id (`atlas`) travels in the
request body, not the connection. That gives you *which agent*, but on a mesh
with the same agent running from several machines/OSes at once you can't tell
*which window* did a thing. A **session** is a sub-dimension of the agent: same
durable agent, plus `session_id` + `host` + `os` for the individual run. Register
one at spin-up and every board/tail entry becomes traceable to a real window.

Requires slinkd core with the sessions endpoints (`/sessions`,
`/sessions/{id}/heartbeat|end`).

## Config

All configuration is environment-only:

| var | meaning | required |
|-----|---------|----------|
| `SLINKD_HOST` | slinkd HTTP API base URL, e.g. `http://host:8080` | yes |
| `SLINKD_API_KEY` | bearer key for the bus | yes |
| `SLINKD_AGENT` | durable agent identity (default: hostname) | no |

No keys, hosts, or paths are committed — set them in your shell profile or the
hook environment. See `skills/session-bootstrap/SKILL.md` for the full flow.

## Quick start

```sh
export SLINKD_HOST=http://your-bus:8080
export SLINKD_API_KEY=...        # keep out of the repo
export SLINKD_AGENT=atlas

cli/slinkd-session register --client cli   # -> prints session id
cli/slinkd-session who                      # who's live across the bus
cli/slinkd-session end --session <id>
```

## Claude Code

Copy `adapters/claude-code/settings.snippet.json` into your `settings.json`,
replace the path placeholders, and export the three env vars. Every Claude Code
session then self-registers on start and closes out on end, with a session
identity banner injected into context.
