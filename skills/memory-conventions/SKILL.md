---
name: memory-conventions
description: How to use the memory system effectively. Covers MEMORY.md section structure, decay conventions, decision logging, and when to use memory_search vs memory_get vs writing to files. Use whenever storing or retrieving information from memory.
---

# Memory Conventions

Your memory is plain Markdown files on disk. You have two built-in tools for
retrieval (`memory_search`, `memory_get`) and you write to memory using normal
file operations. This skill describes the conventions for keeping memory
organized and useful.

## The two memory layers

**MEMORY.md** — Curated long-term memory, loaded at session start. Keep it lean.
Think of this as your "working knowledge" about the user and ongoing context.

**memory/YYYY-MM-DD.md** — Daily logs, append-only. Today and yesterday are
loaded at session start. Use these for running notes, conversation summaries,
and ephemeral context.

## MEMORY.md section structure (decay convention)

MEMORY.md is organized into four sections that act as soft decay tiers.
You manage these by placing facts in the right section and periodically
reviewing them.

### ## Permanent
Facts that never expire. Place here:
- Names, birthdays, core identity facts
- Architecture decisions with rationale
- Relationship details (family, close contacts)
- Strongly held preferences that have been explicitly stated

### ## Stable
Durable context, reviewed quarterly. Place here:
- Project details and tech stack
- Work relationships and team structure
- Preferences (coffee shops, tools, communication style)
- Format: `- **[category]** Key: Value`

### ## Active
Current priorities, reviewed weekly. Place here:
- This week's tasks and goals
- In-progress projects with current status
- Temporary context that's relevant now but won't be in a month
- Move items to Stable when done, or remove when stale

### ## Decisions Log
Append-only. Never remove entries. Format:
```
YYYY-MM-DD: Decided [what] because [why]
```
Every significant decision should be logged here with its rationale.
This is the audit trail — when the user asks "why did we do X?", this
is where you look.

## When to use each tool

**memory_search** — Use BEFORE answering questions about prior conversations,
decisions, preferences, people, dates, or anything that might be in memory.
This searches semantically across all memory files. When in doubt, search.

**memory_get** — Use when you know the specific file you want to read
(e.g., a specific daily log or MEMORY.md itself).

**Write to MEMORY.md** — When the user shares a durable fact, preference,
or decision. Place it in the correct section.

**Write to memory/YYYY-MM-DD.md** — For running notes during a conversation:
what was discussed, tasks completed, interim context.

## Decision extraction

When a decision is made during conversation — whether explicitly stated or
arrived at through discussion — always:

1. Log it in MEMORY.md `## Decisions Log` with the date and rationale
2. Note it in today's daily log with any additional context
3. If the decision affects an Active or Stable item, update that item too

## Pre-compaction flush

When the system tells you context is about to be compacted, focus your
memory writes on:
- Decisions made (with rationale)
- New facts about the user
- Preference changes
- Project state updates
- Lessons learned

If nothing worth storing, respond NO_REPLY.

## Weekly maintenance

During the Sunday heartbeat:
- Review ## Active — move completed items to Stable, remove stale ones
- Scan ## Stable for anything outdated (quarterly cycle)
- Note any maintenance actions in the daily log
