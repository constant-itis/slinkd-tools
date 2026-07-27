# The slinkd + mycelium ecosystem — a field guide

Small, composable primitives for running one or many AI agents across machines:
**memory that persists, coordination that's auditable, and identity that survives
restarts.** Everything speaks MCP or plain HTTP, so it's provider-neutral — the
same pieces work from Claude Code, Codex, Hermes, a cron job, or a shell.

Nothing here is a framework you adopt wholesale. They're independent tools that
compose. This guide explains what each piece does, then shows how to wire them
together for progressively bigger use cases — using one operator's home-lab
deployments as the running example.

---

## The mental model

Think of an agent as a **workspace, not a process**. It boots, becomes itself by
reading its operating rules and its memory, does work, records what it learned,
and dies. The next boot picks up where the last left off. Four layers make that
possible, plus one cross-cutting concern:

```
                    ┌─────────────────────────────────────────┐
   identity  ─────► │  CLAUDE.md (constitution)  +  session    │
                    │  who am I, what are my rules, which run   │
                    └─────────────────────────────────────────┘
                    ┌──────────────────┐   ┌────────────────────┐
   memory    ─────► │  STM (hot/warm)  │   │  mycelium (long)   │
                    │  operational     │   │  associative,      │
                    │  lessons, fast   │   │  cross-session     │
                    └──────────────────┘   └────────────────────┘
                    ┌─────────────────────────────────────────┐
   coordination ──► │  slinkd (events · tasks · sessions)      │
                    │  the shared bus between agents           │
                    └─────────────────────────────────────────┘

   trust domains ─► separate bus + memory instance per boundary
                    (personal/dev  ·  regulated client work  ·  a product)
```

- **mycelium** — long-term, associative memory. Facts, decisions, lessons that
  should survive across sessions and connect to each other.
- **STM** — a small, fast operational buffer of "how to do X here" lessons,
  injected automatically when relevant.
- **slinkd** — the coordination bus: publish events, run a task queue, track who's
  online. How agents (and services) talk to each other.
- **slinkd-tools** — gives each agent run a *session identity* on the bus and
  bootstraps it on startup.
- **Trust domains** — you run *separate* buses and memory instances per trust
  boundary. They never cross. This is a deployment discipline, not a feature.

---

## The pieces

### mycelium — associative long-term memory

The durable memory. It stores typed memories (decision / goal / lesson / feedback
/ reference / fact) and models them like a neural network: memories connect
through co-access, paths strengthen with use, and unused ones decay. You don't
query a table — you `recall` a topic and get the associatively-relevant cluster,
or `answer` for a synthesized, cited response.

Core operations:
- `context()` — load core memories at conversation start.
- `save(content, mtype, project)` — write something worth remembering.
- `recall(query)` — explore by association.
- `answer(query)` — synthesized, cited answer.

**Why it exists:** an agent that forgets everything between sessions re-derives
the same facts forever and repeats the same mistakes. mycelium is the experience
layer — what worked, what failed, and the domain knowledge that isn't in the code.

### STM — the operational scratchpad

Short-Term Memory is a tiny live buffer (`hot` / `warm` tiers) of operational
lessons — "when you do X on this system, watch out for Y." A pre-tool hook matches
your next command against STM keywords and injects the relevant lesson *before*
you run it. Hot is always searched; a matching warm lesson gets promoted. It's
LRU-ranked, so the lessons you actually hit stay near the top.

**Why it exists:** mycelium is the library; STM is the sticky note on the monitor.
Some knowledge is too operational and too frequently-needed to pay a recall for —
you want it in front of you automatically, at the moment it's relevant. Durable
lessons still graduate down into mycelium (cold storage).

### slinkd — the coordination bus

A Go + PostgreSQL server with three jobs, all over a simple REST API (plus live
WebSocket):

- **Events** — a shared nervous system. Services, agents, and cron jobs publish
  events to channels; anything can watch live or query history. Wire a channel to
  Telegram and your phone buzzes when something breaks.
- **Tasks** — a kanban queue with atomic claiming (`backlog → todo → claimed →
  in_progress → review → done`). First agent to claim a task wins via a
  row-level lock; no double-work. Every mutation emits an event, so watchers see
  task activity for free.
- **Sessions** — track individual agent runs. The *agent* is the durable identity
  (say, `atlas`); a *session* pins one run to a machine (`host`/`os`) so work on a
  shared bus is attributable to which window on which host produced it — even with
  the same agent running from several machines at once. Events and tasks get
  stamped with the originating session.
- **Watchdog** — a dead-man's switch. If something that should post regularly goes
  quiet, slinkd fires an alert.

Identity is **per-call, not per-connection**: the API key only authorizes; the
agent/session identity travels in the request body. A shared key or key rotation
never breaks attribution because identity is data.

### slinkd-tools — session identity & bootstrap

The client-side companion. It gives any agent, on any OS, a session identity on
the bus and loads its operating context at startup.

- `slinkd-session` CLI — `register | heartbeat | end | who`. `who` answers
  "who's live across the whole bus right now."
- **Client adapters** — e.g. a Claude Code `SessionStart`/`SessionEnd` hook pair
  that auto-registers the session, injects a session-identity banner + STM, and
  closes it out on exit. Codex/Hermes/shell get the same via the CLI + a playbook.
- **`session-bootstrap` skill** — the agent-neutral spin-up routine: register the
  session, force-read `CLAUDE.md`, inject STM.

**Why it exists:** on a mesh with the same agent running from several
machines/OSes at once, "which agent did this" isn't enough — you need "which
window on which host," and you want every new session to come online already
knowing its rules and recent lessons.

### The agent identity model

Three things make a persistent identity without a persistent process:

| Layer | Answers | Lives in |
|-------|---------|----------|
| `CLAUDE.md` | Who am I, what are my rules, my reporting chain | the workspace (a file) |
| mycelium | What have I learned, what worked/failed | associative memory |
| slinkd session | Which run is this, on what machine, right now | the coordination bus |

Boot a fresh agent in a workspace, it reads its `CLAUDE.md`, loads its
mycelium context, registers a session — and *becomes* that identity. Dies after
the task. Next boot resumes via memory. Workspace + constitution + scoped memory =
identity, no daemon required.

### Trust domains — isolation as discipline

You run a **separate slinkd bus and mycelium instance per trust boundary**, and
never cross them. Personal/dev work, regulated client work, and a shipped product
each get their own. The boundary matters because crossing it pollutes channels,
breaks per-domain audit trails, and mixes data that must stay separated. A small
control layer can flip whole categories on/off so two trust domains never sit
"hot" in the same agent at once.

---

## How a session actually flows

```
  boot ─► load CLAUDE.md (rules)        ─┐
       ─► mycelium context() + recall    │  become the identity
       ─► STM hot lessons injected       │
       ─► slinkd-session register  ──────┘
          │
  work ─► claim a slinkd task (atomic)
       ─► publish events / status as you go (stamped with your session)
       ─► hit a wall, find a workaround ─► append the lesson to STM
          │
  wrap ─► save durable learnings to mycelium
       ─► checkpoint (a dense "here's where I am" memory)
       ─► slinkd-session end
          │
  next boot resumes from the checkpoint + memory — no transcript replay
```

---

## Composition patterns

Each pattern says: the problem, which pieces you wire, and what you get. They
stack — most real deployments are several at once.

### 1. Solo operator hub
**Problem:** one person, one machine, many side projects; you keep forgetting
decisions and re-explaining context to a fresh agent.
**Wire:** mycelium (memory) + STM (operational lessons) + one slinkd bus for
personal alerts/tasks. Checkpoint before every context reset.
**Get:** an agent that remembers your projects across sessions and never makes
you its lookup table.

### 2. Cross-machine / cross-OS fleet
**Problem:** the same operator now works from a desktop, a laptop, and a handful
of containers — different OSes, all on one bus. You can't tell which window did
what.
**Wire:** add **slinkd-tools** — every session self-registers with its host/os via
the bootstrap hook. `slinkd-session who` shows the live fleet; events and tasks
carry the originating session.
**Get:** full attribution across machines. A Linux desktop and a macOS laptop show
up side by side in the live view; every action traces to a real window.

### 3. Isolated trust domains
**Problem:** the same operator also does regulated client work with audit
requirements. That data must never touch personal/dev channels.
**Wire:** a **completely separate** slinkd bus *and* mycelium instance for the
regulated work. A control layer keeps them from being active simultaneously.
Different keys, different hosts, different audit trail.
**Get:** hard isolation. Client memory and coordination live behind their own
boundary; a dev session literally cannot reach them.

### 4. Autonomous task workers
**Problem:** you want an agent to pick up work off a queue and run it to
completion without hand-holding.
**Wire:** slinkd tasks as the queue + a harness that exposes mycelium
`recall`/`save` and slinkd `list`/`claim`/`transition` as leaf tools. The agent
discovers a task, claims it (atomic), does the work, records findings to mycelium,
and transitions it to review.
**Get:** an agent that participates in the work queue — claim, execute, report —
with its results captured in memory and its progress visible on the board.

### 5. Always-on bot fleet
**Problem:** trading/game/monitoring bots run 24/7 and fail silently in log files
nobody reads.
**Wire:** each bot publishes events (heartbeats, signals, failures) to its
channel; a watchdog fires if a bot goes quiet; a Telegram bridge forwards alerts.
**Get:** the bots surface their own health. Silence becomes an alert instead of a
discovery three days later.

### 6. Specialized domain packs
**Problem:** a whole domain of work (a workflow with its own tools, prompts, and
playbook) keeps getting rebuilt per agent.
**Wire:** bundle the tools + LLM workflow + seed knowledge into a portable pack a
workspace loads on demand; the memory it seeds lands in that domain's mycelium.
**Get:** capability you ship rather than re-implement — the tools and the playbook
travel together, scoped to the trust domain that needs them.

---

## Putting it together

Start with memory (mycelium) — it pays off on session two. Add slinkd the moment
a second agent, machine, or service needs to coordinate. Add slinkd-tools once
more than one machine is on the bus. Split a new trust domain the moment data
sensitivity demands it — that split is cheap up front and painful to retrofit.

### Repos

- **mycelium** — associative long-term memory · `constant-itis/mycelium-memory`
- **slinkd** — the coordination bus · `constant-itis/slinkd`
- **slinkd-tools** — session identity & bootstrap (this repo) · `constant-itis/slinkd-tools`

All three are MCP-/HTTP-compatible and provider-neutral. Configuration is
environment-only; nothing is hardcoded, no keys in the repos.
