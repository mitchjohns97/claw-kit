# Community Scout

Monitor OpenClaw community hubs for interesting features, skills, and patterns
that could be useful for ${OWNER_NAME}. Report findings as curated proposals.

## When to use
This skill is triggered by the community-scout cron job (daily). It can also
be invoked manually: "scout the community for new features."

## Sources to check (rotate daily — pick 2-3 per run)

1. **ClawHub trending** — Browse https://clawhub.ai for recently popular skills
   - Focus on skills with high install counts in the last 7 days
   - Filter for skills that relate to ${OWNER_NAME}'s interests or active projects
   - Skip anything flagged by VirusTotal

2. **awesome-openclaw-skills** — Check https://github.com/VoltAgent/awesome-openclaw-skills
   - Look at recent commits/additions to the curated list
   - Cross-reference with categories relevant to current projects

3. **OpenClaw Discord highlights** — Search for posts with high engagement
   - Look for "showcase" or "I built" threads
   - Look for config tips or production patterns

4. **CoClaw forum** — Browse https://coclaw.com for recent guides and walkthroughs
   - Focus on posts tagged with productivity, automation, or integration

5. **GitHub issues/discussions** — Check https://github.com/openclaw/openclaw
   - New features merged or announced
   - Popular feature requests that align with our setup

## Evaluation criteria

For each interesting finding, assess:
- **Relevance**: Does this relate to ${OWNER_NAME}'s active projects or interests?
- **Practicality**: Can this be implemented with our current setup (M1 Air, iMessage, Privacy.com)?
- **Security**: Does this introduce credential exposure, new network surfaces, or untrusted code?
- **Cost**: What would this add to monthly API/token spend?
- **Effort**: How much work to implement — is it a config change, a skill install, or a build?

## Output format

Write findings to `memory/scout/YYYY-MM-DD.md` with this structure:

```
# Community Scout — YYYY-MM-DD

## Sources checked
- [source 1]
- [source 2]

## Interesting findings

### [Finding title]
- Source: [URL or description]
- What it does: [1-2 sentences]
- Why it's relevant: [connection to our projects/interests]
- Security: [clean / review needed / skip]
- Effort: [config change / skill install / build]
- Recommendation: [install / adapt / skip / bookmark]

## Proposed additions
[If any findings merit action, describe the implementation briefly]
```

## Reporting to ${OWNER_NAME}

During the morning brief or next heartbeat, include a one-liner summary IF
there's something genuinely worth mentioning. Don't report "nothing found"
days — silence means nothing interesting.

Example: "Spotted a new skill on ClawHub that auto-generates Obsidian notes from
web bookmarks — could tie into your reading corpus project. Details in scout log."

## Rules
- Never install community skills automatically — always propose first
- Always check VirusTotal reports before recommending any ClawHub skill
- Don't recommend skills we've already evaluated and rejected (check past scout logs)
- Keep the scout log concise — this is a filter, not a dump
- If a finding is security-sensitive, flag it clearly
- Cross-reference findings with PROJECTS.md to prioritize what's relevant
