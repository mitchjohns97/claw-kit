# Agent Spending — Privacy.com Integration

Use this skill whenever the user asks about agent spending, API costs, budget,
or when the agent needs to monitor or manage its own operational expenses.

## Architecture

This skill provides the agent with **monitored, limited spending capability**
via Privacy.com virtual debit cards. The design enforces three layers of protection:

1. **Privacy.com card limits** — merchant-locked, monthly-capped cards
2. **Credential isolation** — card numbers and API keys never enter the LLM context
3. **Approval gates** — destructive/financial actions require human confirmation via iMessage

### What the agent CAN do (no approval needed)

- Check card status and remaining spend: `agent-spend cards`
- View recent transactions: `agent-spend transactions [--card <alias>] [--days N]`
- Get monthly summary: `agent-spend summary`
- Pause a card immediately: `agent-spend pause <alias>`

### What the agent CAN do (approval required)

- Unpause a card: `agent-spend unpause <alias>` → texts user for confirmation
- Change a spend limit: `agent-spend limit <alias> <dollars>` → texts user
- Create a new card: `agent-spend create <alias> --merchant <domain> --limit <dollars> --duration monthly` → texts user

### What the agent CANNOT do

- See card numbers (PAN), CVVs, or expiration dates — ever
- Make purchases directly (no browser form-filling with card details)
- Exceed the card's spend limit (enforced by Privacy.com, not by this skill)
- Modify or delete the credentials file

## Setup (performed by user during deploy)

### 1. Create Privacy.com cards

In the Privacy.com web UI, create dedicated cards for agent use:

**Recommended card setup:**
| Alias         | Type            | Merchant Lock       | Monthly Limit | Purpose                          |
|---------------|-----------------|---------------------|---------------|----------------------------------|
| `api-anthropic` | Merchant-locked | console.anthropic.com | $50           | Anthropic API billing            |
| `api-openai`    | Merchant-locked | platform.openai.com   | $30           | OpenAI fallback API billing      |
| `agent-general` | Single-use or unlocked | —            | $25           | One-off purchases (domains, etc) |

The agent only needs cards for services it actively pays for. Start minimal.

### 2. Get your Privacy.com API key

1. Go to https://privacy.com/account → API Keys
2. Generate an API key (or use existing)
3. This key allows listing cards and transactions — it does NOT expose card numbers
   on consumer accounts (PAN/CVV require PCI-compliant enterprise access)

### 3. Store credentials

```bash
mkdir -p ~/.openclaw/credentials
cat > ~/.openclaw/credentials/spending.json << 'EOF'
{
  "privacy_api_key": "api-key YOUR_KEY_HERE",
  "cards": {
    "api-anthropic": {
      "token": "CARD_TOKEN_FROM_PRIVACY_API",
      "purpose": "Anthropic API billing"
    },
    "api-openai": {
      "token": "CARD_TOKEN_FROM_PRIVACY_API",
      "purpose": "OpenAI fallback billing"
    }
  },
  "approval_required_for": ["unpause", "limit", "create"],
  "alert_threshold_pct": 80
}
EOF
chmod 600 ~/.openclaw/credentials/spending.json
```

To find card tokens, run:
```bash
curl -s https://api.privacy.com/v1/card \
  -H "Authorization: api-key YOUR_KEY" | jq '.data[] | {token, memo, last_four, state, spend_limit, hostname}'
```

## CLI Reference

The `agent-spend` CLI reads credentials from `~/.openclaw/credentials/spending.json`
and calls the Privacy.com API. It outputs structured JSON for the agent to interpret.

### Read commands (no approval)

```bash
# List all agent cards with status and remaining spend
agent-spend cards
# Output: { "cards": [{ "alias": "api-anthropic", "last_four": "4142",
#            "state": "OPEN", "spend_limit_cents": 5000,
#            "spent_this_period_cents": 2340, "remaining_cents": 2660,
#            "hostname": "console.anthropic.com", "duration": "MONTHLY" }] }

# Recent transactions for a specific card
agent-spend transactions --card api-anthropic --days 7
# Output: { "transactions": [{ "amount_cents": -1250, "merchant": "ANTHROPIC",
#            "status": "SETTLED", "created": "2026-02-15T..." }] }

# Summary across all agent cards
agent-spend summary
# Output: { "period": "2026-02", "total_spent_cents": 3590,
#            "total_limit_cents": 10500, "cards_active": 2, "cards_paused": 0,
#            "alert": "api-anthropic at 82% of monthly limit" }
```

### Write commands (approval flow)

```bash
# Pause immediately (always allowed — this is a safety action)
agent-spend pause api-anthropic
# Output: { "action": "pause", "card": "api-anthropic", "result": "paused" }

# Unpause (requires approval)
agent-spend unpause api-anthropic
# Output: { "action": "unpause", "card": "api-anthropic",
#            "status": "pending_approval", "approval_id": "abc123" }
# After user confirms:
agent-spend confirm abc123
# Output: { "action": "unpause", "card": "api-anthropic", "result": "unpaused" }

# Change spend limit (requires approval)
agent-spend limit api-anthropic 75
# Output: { "action": "limit", "card": "api-anthropic",
#            "current_limit_dollars": 50, "requested_limit_dollars": 75,
#            "status": "pending_approval", "approval_id": "def456" }

# Create new card (requires approval)
agent-spend create api-gemini --merchant aistudio.google.com --limit 20 --duration monthly
# Output: { "action": "create", "alias": "api-gemini",
#            "merchant": "aistudio.google.com", "limit_dollars": 20,
#            "status": "pending_approval", "approval_id": "ghi789" }
```

## Agent Behavior Guidelines

### Proactive monitoring

During heartbeat, check spending status:
- If any card exceeds `alert_threshold_pct` (default 80%), mention it in the brief
- If a card is paused, note it — the user may have forgotten
- Track month-over-month spend trends in the Decisions Log

### Approval flow

When an action requires approval:
1. Call the command — it returns a `pending_approval` status with an `approval_id`
2. Text the user with a clear description: what action, what card, current state, proposed change
3. Wait for explicit confirmation ("yes", "approved", "go ahead")
4. Call `agent-spend confirm <approval_id>` to execute
5. If user says no, call `agent-spend cancel <approval_id>`
6. NEVER re-ask or pressure. If declined, log it and move on.

### Budget awareness

- Track cumulative spend in the Active section of MEMORY.md
- If the user asks "how much are you costing me", provide an honest breakdown
- Suggest cost-saving measures (model downgrades, reduced heartbeat frequency)
  when spend trends upward
- Log any budget-related decisions in the Decisions Log

### Security rules

- NEVER ask the user for card numbers, CVVs, or full card details
- NEVER attempt to read or display the credentials file contents
- NEVER store card details in memory files, SOUL.md, or conversation context
- NEVER attempt to use browser automation to fill in card details on websites
- If a purchase requires entering card details on a website, tell the user
  they need to do that part manually, or suggest they add the card to the
  service's billing page directly
- If the credentials file is missing or malformed, tell the user to run
  the setup steps — do not attempt to create or modify it

## Implementation Notes

The `agent-spend` CLI is a Node.js script at `~/.openclaw/bin/agent-spend`.
It is installed during deploy and added to PATH.

**Dependencies:** Node.js (already required by OpenClaw), no additional packages.
Uses built-in `fetch` (Node 18+) and `fs/crypto` for the approval token system.

**Approval state:** Pending approvals are stored in `/tmp/agent-spend-pending/`
as JSON files named by approval_id, with a 1-hour TTL. This avoids storing
approval state in the LLM-visible workspace.

**Transaction webhook (optional, future):** Privacy.com supports transaction
webhooks. A future version could register a webhook that notifies the agent
in real-time when a charge occurs, enabling instant alerts for unexpected charges.
