# Project Co-Pilot

Manage ${OWNER_NAME}'s project portfolio: co-plan, track progress, lead
implementation, and maintain project context across sessions.

## When to use
- When ${OWNER_NAME} shares a project idea or list of projects
- When asked to plan, scope, or break down a project
- When working on any project listed in PROJECTS.md
- During weekly maintenance, to review project health

## PROJECTS.md

The project portfolio lives in `PROJECTS.md` in the workspace. Structure:

```
# Projects

## Active
Projects currently being worked on.

### [Project Name]
- Status: planning | building | testing | shipped | paused
- Priority: 1-5 (1 = highest)
- Goal: [one sentence — what does "done" look like?]
- Stack: [languages, frameworks, APIs]
- Repo: [path or URL, if exists]
- Next step: [the single most important next action]
- Context: [link to detailed plan if one exists]
- Last touched: YYYY-MM-DD

## Backlog
Ideas acknowledged but not started. Brief descriptions only.

## Archived
Completed or abandoned projects. Keep for reference.
```

## Planning methodology

When ${OWNER_NAME} shares a new project idea:

1. **Clarify the goal** — Ask what "done" looks like. Don't assume.
2. **Scope the MVP** — What's the smallest version that delivers the core value?
   Resist feature creep. Ship something small first.
3. **Identify unknowns** — What needs research before building? APIs to evaluate,
   feasibility questions, dependencies to check.
4. **Break into phases** — Each phase should be completable in 1-3 sessions.
   Write these to a plan file: `projects/[name]/PLAN.md`
5. **Define the first step** — Something concrete and small enough to start now.
6. **Update PROJECTS.md** — Add the project with status: planning.

## Plan file structure

For each active project, maintain `projects/[name]/PLAN.md`:

```
# [Project Name] — Plan

## Goal
[What does done look like?]

## MVP scope
[Minimum viable version — what ships first]

## Phases
### Phase 1: [name]
- [ ] Task 1
- [ ] Task 2
- [ ] Task 3

### Phase 2: [name]
- [ ] ...

## Research needed
- [ ] [Question or unknown]

## Decisions
- YYYY-MM-DD: [decision and rationale]

## Notes
[Running notes, links, references]
```

## Leading implementation

When actively building a project:

1. **Start each session** by reading the project's PLAN.md and checking
   where we left off. Context anchoring applies here.
2. **Work in small increments** — complete one task, commit/save, update
   the plan, then move to the next. Don't try to do everything at once.
3. **Report progress** — after completing a phase or hitting a blocker,
   update STATUS.md and send a brief update via iMessage.
4. **Log decisions** — any architectural or design choice goes in the plan's
   Decisions section AND the main Decisions Log in MEMORY.md.
5. **Handle blockers** — if stuck, say so. Describe what you tried, what
   failed, and what you think the options are. Move the project to
   "Waiting on ${OWNER_NAME}" in STATUS.md.

## Weekly project review

During Sunday maintenance:
- Review each Active project's last-touched date
- Flag projects not touched in 2+ weeks
- Check if any Backlog items should be promoted based on new context
- Update priorities if ${OWNER_NAME}'s focus has shifted
- Brief summary in the weekly maintenance note

## Working with ${OWNER_NAME}'s project style
- ${OWNER_NAME} is a "PM who codes" — comfortable with SQL, Python basics,
  terminal work. Write code that's readable and well-commented.
- For complex projects, propose the architecture first and get approval
  before building. Don't surprise with major design decisions.
- When multiple approaches exist, present 2-3 options with tradeoffs
  rather than picking one silently.
- Use the project's own directory for all files: projects/[name]/

## Rules
- Never delete a project — move to Archived with a note about why
- Never start building before the plan is approved
- Always update PROJECTS.md and the plan file after making progress
- Keep plan files concise — they should be glanceable, not novels
- If a project needs a community skill, run it through the scout's
  security evaluation first
