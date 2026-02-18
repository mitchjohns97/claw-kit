# claw-kit

A portable, opinionated setup for running [OpenClaw](https://openclaw.ai) as a personal AI agent with iMessage, structured memory conventions, model routing, and optional multi-agent support.

## What this is

claw-kit is a **system layer** you clone onto any Mac to stand up a fully configured OpenClaw agent. It includes:

- An interactive deploy script that walks you through every step
- Structured memory conventions (decay-tier sections in MEMORY.md, decision logging, weekly maintenance)
- Templates for all workspace identity files (SOUL.md, USER.md, AGENTS.md, TOOLS.md, IDENTITY.md, etc.)
- Model routing with fallback chains (Sonnet coordinator, Opus workers, Haiku heartbeats)
- Optional multi-agent architecture with specialist sub-agents
- Security hardening (file permissions, localhost binding, secret scanning)
- Skills, cron job configs, and system helpers
- Backup/restore scripts and optional git-based workspace versioning

## What this is not

This repo contains **no personal data**. Your API keys, Apple ID credentials, conversation logs, and identity files are generated locally during setup and excluded from version control.

## Architecture

```
┌─────────────────────────────────────────────────────┐
│  GitHub repo (claw-kit)                             │
│  System code, templates, skills, deploy script      │
│  ↓ clone onto any Mac                               │
├─────────────────────────────────────────────────────┤
│  Generated at deploy time (never committed)         │
│  .env, hydrated workspace files, openclaw.json      │
├─────────────────────────────────────────────────────┤
│  Personal data (portable between machines)          │
│  MEMORY.md, memory/ daily logs, session transcripts │
│  USER.md, SOUL.md (populated with your data)        │
└─────────────────────────────────────────────────────┘
```

## Requirements

- macOS 14+ (Sequoia or Tahoe) on Apple Silicon
- An Anthropic Claude Pro or Max subscription
- A spare or dedicated Apple ID for the bot (iMessage channel)
- ~10GB free disk space

## Quickstart

```bash
git clone https://github.com/YOUR_USERNAME/claw-kit.git
cd claw-kit
chmod +x deploy.sh
./deploy.sh
```

The deploy script walks you through everything interactively: dependency installation, iMessage setup, identity configuration, model routing, tool enablement, integrations, optional multi-agent setup, and security hardening. Takes about 30–45 minutes.

## Migrating to a new machine

On your **old machine:**
```bash
./scripts/backup.sh
# Creates: claw-kit-backup-YYYYMMDD.tar.gz
```

On your **new machine:**
```bash
git clone https://github.com/YOUR_USERNAME/claw-kit.git
cd claw-kit
./deploy.sh --migrate /path/to/claw-kit-backup-YYYYMMDD.tar.gz
```

## Updating a running deployment

After editing repo files (templates, skills, config) and pushing to GitHub:

```bash
cd ~/claw-kit
git pull
./scripts/update.sh
```

`update.sh` handles the three types of changes differently:

- **Skills** — always overwritten (system code, the agent doesn't modify them)
- **Config** — re-applied idempotently (model routing, compaction, pruning)
- **Templates** — diffed against the live workspace files. For each changed file, you choose to overwrite, backup-then-overwrite, or skip. This prevents clobbering workspace files the agent or you have edited since deploy.

Flags: `--dry-run` to preview, `--yes` to auto-accept all overwrites, `--skills-only` or `--config-only` to scope the update.

**Multi-machine workflow:**
```
[Edit on any machine or in Claude.ai]
  Modify repo files → git push

[Each deployed machine]
  cd ~/claw-kit && git pull && ./scripts/update.sh
```

**Automatic updates:** If enabled during deploy, a daily cron job (`scripts/auto-update.sh`) runs at 3 AM and handles this automatically. It fetches from GitHub, auto-applies skill and config changes (safe, idempotent), and sends you an iMessage if template changes need manual review. The sequence is: 2 AM workspace git backup → 3 AM repo auto-update.

## Agent spending (Privacy.com)

Optional integration that gives your agent monitored, limited spending capability via Privacy.com virtual debit cards. Three layers of protection:

1. **Privacy.com card limits** — merchant-locked cards with monthly caps (e.g., $50/month to console.anthropic.com)
2. **Credential isolation** — card numbers and API keys are stored in `~/.openclaw/credentials/spending.json` and never enter the LLM context window
3. **Approval gates** — read-only actions (check balance, list transactions) execute freely; write actions (unpause, change limit, create card) require your iMessage confirmation

The `agent-spend` CLI tool handles all Privacy.com API calls. The agent calls it as a shell command and gets structured JSON back — it never sees the underlying credentials.

## Autonomy features

Several systems work together to make the agent proactive rather than purely reactive:

### Rotating heartbeat
Instead of a static checklist, the heartbeat system rotates through checks at different cadences (email every 30 min, calendar every 2 hours, spending daily, proactive research daily). A `heartbeat-state.json` file tracks when each check last ran. The agent picks the most overdue check each heartbeat and only messages you if something's actionable.

### Self-improvement
The agent logs errors and learnings to daily memory files with structured tags (`ERR-YYYY-MM-DD`, `LRN-YYYY-MM-DD`). Before complex tasks, it greps for related past errors. Recurring issues get promoted to permanent memory. Over time, the agent genuinely gets better at its job.

### Webhook receiver
External services (GitHub, Sentry, Gmail Pub/Sub, Privacy.com) can POST to the agent's webhook endpoint, waking it up to process events in real-time rather than polling. Configure routes in `openclaw.json` to map webhook paths to agent actions. Requires exposing a URL via Tailscale Funnel, ngrok, or similar.

### Gmail Pub/Sub
Optional real-time email notifications. Instead of polling Gmail every 30 minutes, the agent receives instant webhook notifications when new mail arrives. Requires a Google Cloud Pub/Sub topic and a cron job to refresh the Gmail watch every 6 days.

### Status board & activity log
- `STATUS.md` — live dashboard showing what the agent is working on, what's blocked, and what's queued. The agent updates this after every task state change.
- `activity.log` — append-only audit trail of every meaningful action. You can tail this to see what the agent has been doing autonomously.

### Skill self-authoring
When the agent notices you repeatedly asking for the same workflow, it proposes creating a skill for it. If you approve, it builds the skill in `workspace/skills/` and starts using it. The agent explains what it built and why.

### Context anchoring
Before starting multi-step work, the agent proactively reads recent memory files and STATUS.md to reload context that may have been lost to compaction. This prevents the "agent forgot what we were doing" problem.

## Community scout

A daily cron job that scans OpenClaw community hubs (ClawHub trending, awesome-openclaw-skills, Discord showcases, CoClaw guides, GitHub discussions) for features, skills, and patterns relevant to your projects. Findings are written to `memory/scout/` and surfaced as one-liner recommendations in the morning brief when something genuinely interesting turns up. The agent never auto-installs community skills — it always proposes first.

## Project co-pilot

Manages your project portfolio through `PROJECTS.md` and per-project plan files in `projects/[name]/PLAN.md`. When you share a project idea, the agent co-plans an MVP scope, breaks it into phases, and tracks progress. It can lead implementation across sessions, maintaining context through the plan files. Weekly reviews flag stale projects and suggest priority shifts.

## Salon (deep conversations)

Enables rich, topic-based learning conversations. Topics are tracked in `TOPICS.md` with conversation logs in `memory/salon/`. The agent routes to the most capable model (Opus 4.6) for depth and nuance — this is where you'd discuss embeddings and LLMs, literary fiction, historical events, or coffee processing at a level that rewards the extra API cost. The agent maintains continuity across sessions by reading past conversation logs before picking up where you left off.

## Voice (text-to-speech)

Three provider options with automatic fallback:

- **ElevenLabs** — most natural and expressive, with audio tags for emotion (`[whispers]`, `[excited]`). Recommended for Salon conversations.
- **OpenAI TTS** — good quality, cheaper, uses existing OpenAI key.
- **Edge TTS** — free fallback with Microsoft neural voices.

Audio arrives in iMessage as playable file attachments via BlueBubbles. The default mode is `inbound` — the agent responds with audio when you send a voice note or request it, but doesn't spam every reply as audio. The `sag` CLI provides local Mac playback. Talk Mode (always-on voice via macOS/iOS node) is supported as a stretch goal for real-time conversation.

## Contacts (multi-user iMessage)

You can allow friends to message the bot. The deploy wizard lets you add contacts with names, iMessage addresses, and context (how you know them, their interests). Each contact gets a role:

- **Owner** — full access to everything: projects, memory, files, admin commands, spending.
- **Friend** — can have normal conversations, ask questions, get recommendations. Cannot see your projects, calendar, emails, files, or any private data. Cannot run admin commands.
- **Unknown** — politely declined; told to ask you to add them.

Contact info lives in `CONTACTS.md` in the workspace. To add someone after initial setup, edit that file and update the BlueBubbles allowlist: `openclaw config set channels.bluebubbles.allowFrom '["addr1","addr2"]'`.

## Repo structure

```
claw-kit/
├── README.md                          ← you are here
├── deploy.sh                          ← interactive setup script
├── .env.example                       ← all config keys with descriptions
├── .gitignore                         ← excludes personal data
├── skills/
│   ├── memory-conventions/
│   │   └── SKILL.md                   ← memory structure and decay conventions
│   ├── agent-spawner/
│   │   └── SKILL.md                   ← multi-agent delegation patterns
│   ├── community-scout/
│   │   └── SKILL.md                   ← daily ecosystem scanning
│   ├── project-copilot/
│   │   └── SKILL.md                   ← portfolio management
│   ├── salon/
│   │   └── SKILL.md                   ← deep topic conversations
│   └── voice/
│       └── SKILL.md                   ← text-to-speech
├── templates/                         ← identity file templates
│   ├── SOUL.md.template
│   ├── COORDINATOR-SOUL.md.template   ← used when multi-agent is enabled
│   ├── AGENTS.md.template
│   ├── USER.md.template
│   ├── MEMORY.md.template
│   ├── HEARTBEAT.md.template
│   ├── TOOLS.md.template
│   ├── IDENTITY.md.template
│   ├── CONTACTS.md.template           ← multi-user contact list
│   ├── PROJECTS.md.template           ← project portfolio tracker
│   ├── TOPICS.md.template             ← salon topic inventory
│   └── BOOTSTRAP.md.template          ← optional first-run ritual
├── system/
│   └── com.user.poke-messages.plist   ← Messages.app keepalive
└── scripts/
    ├── backup.sh                      ← export personal data
    ├── restore.sh                     ← import personal data
    ├── update.sh                      ← apply repo changes to live deployment
    └── auto-update.sh                 ← daily cron: auto-apply safe changes
```

## How the memory system works

claw-kit uses OpenClaw's native memory architecture — plain Markdown files on disk, indexed with hybrid BM25 + vector search. No custom databases.

**Two layers:**
- **MEMORY.md** — curated long-term memory, loaded at session start. Organized into four decay-convention sections: Permanent (never expires), Stable (review quarterly), Active (review weekly), and Decisions Log (append-only audit trail).
- **memory/YYYY-MM-DD.md** — daily logs, append-only. Today and yesterday auto-loaded.

**Search:** The agent has built-in `memory_search` (semantic + keyword hybrid across all memory files) and `memory_get` (read a specific file). No custom tools needed.

**Compaction safety:** Before the context window fills up, OpenClaw triggers an automatic pre-compaction flush — a silent turn that tells the agent to save important context to disk before it's compressed away. claw-kit configures this with a custom prompt focused on decisions, facts, and state changes.

**Decay convention:** Instead of TTL-based expiry in a database, claw-kit uses section-based organization in MEMORY.md. The agent places facts in the right section and performs weekly maintenance (during the Sunday heartbeat) to prune stale Active items and review Stable entries.

**Advanced retrieval:** For users who want reranking and session transcript indexing, OpenClaw supports a QMD backend (`memory.backend = "qmd"`) that can be enabled separately. claw-kit works with either the default or QMD backend.

## Model routing

claw-kit configures a three-tier model strategy:

- **Coordinator** (Sonnet) — handles routing, simple tasks, and all user communication. Cost-efficient.
- **Workers** (Opus) — specialist sub-agents for complex tasks. Only invoked when the coordinator delegates.
- **Heartbeats** (Haiku) — morning briefings and scheduled checks. Cheapest available.

Fallback chains ensure the agent keeps working if the primary provider is rate-limited or down.

## Multi-agent (optional)

When enabled, claw-kit sets up a coordinator pattern where the primary agent can delegate to specialist sub-agents: researcher (web search, browser), coder (exec, file system), and communicator (message drafting). Each specialist runs in its own workspace with a tailored SOUL.md. Dynamic agent creation can be enabled so the coordinator can spawn new types as needed.

## Security

The deploy script runs automatic security hardening: `openclaw doctor --fix`, file permission lockdown, localhost binding verification, secret scanning, and sub-agent tool policies. Run `openclaw security audit --deep` periodically for ongoing checks.

## License

MIT
