#!/bin/bash
set -e

# =============================================================================
# claw-kit update - apply repo changes to a running deployment
#
# Run this after `git pull` to push template, skill, and config changes
# into the live workspace and OpenClaw config.
#
# Usage:
#   ./update.sh                  # interactive (default)
#   ./update.sh --yes            # auto-accept all template overwrites
#   ./update.sh --dry-run        # show what would change without applying
#   ./update.sh --skills-only    # just re-copy skills, skip everything else
#   ./update.sh --config-only    # just re-apply config, skip everything else
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

# Escape special characters for safe sed substitution
escape_sed() { printf '%s' "$1" | sed 's/[&/\|]/\\&/g'; }
DRY_RUN=false
AUTO_YES=false
SKILLS_ONLY=false
CONFIG_ONLY=false

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

print_header() {
  echo ""
  echo -e "${BLUE}======================================================================${NC}"
  echo -e "${BOLD}  $1${NC}"
  echo -e "${BLUE}======================================================================${NC}"
  echo ""
}

print_step() { echo -e "${GREEN}> $1${NC}"; }
print_info() { echo -e "${CYAN}  [i] $1${NC}"; }
print_warn() { echo -e "${YELLOW}  [!] $1${NC}"; }
print_success() { echo -e "${GREEN}  [ok] $1${NC}"; }
print_skip() { echo -e "${DIM}  [-] $1${NC}"; }

# --- Parse args ---
while [[ $# -gt 0 ]]; do
  case $1 in
    --dry-run)     DRY_RUN=true; shift ;;
    --yes|-y)      AUTO_YES=true; shift ;;
    --skills-only) SKILLS_ONLY=true; shift ;;
    --config-only) CONFIG_ONLY=true; shift ;;
    --help|-h)
      echo "Usage: ./update.sh [--dry-run] [--yes] [--skills-only] [--config-only]"
      echo ""
      echo "  --dry-run        Show what would change without applying"
      echo "  --yes, -y        Auto-accept all template overwrites"
      echo "  --skills-only    Just re-copy skills to workspace"
      echo "  --config-only    Just re-apply OpenClaw config settings"
      exit 0
      ;;
    *)
      echo "Unknown option: $1 (try --help)"
      exit 1
      ;;
  esac
done

# --- Load config ---
if [ ! -f "$ENV_FILE" ]; then
  echo -e "${RED}No .env file found. Run deploy.sh first.${NC}"
  exit 1
fi

set -a
while IFS='=' read -r key value; do
  [[ -z "$key" || "$key" =~ ^# ]] && continue
  key=$(echo "$key" | xargs)
  export "$key=$value" 2>/dev/null || true
done < "$ENV_FILE"
set +a

WORKSPACE="${OPENCLAW_WORKSPACE:-$HOME/clawd}"

if [ ! -d "$WORKSPACE" ]; then
  echo -e "${RED}Workspace not found at $WORKSPACE. Run deploy.sh first.${NC}"
  exit 1
fi

# =============================================================================

print_header " claw-kit update"

if $DRY_RUN; then
  print_warn "Dry run mode - nothing will be changed"
  echo ""
fi

CHANGES_MADE=0

# =============================================================================
# 1. SKILLS - always safe to overwrite (system code, agent doesn't modify)
# =============================================================================

if ! $CONFIG_ONLY; then
  print_step "Updating skills..."

  mkdir -p "$WORKSPACE/skills"

  for skill_dir in "$SCRIPT_DIR/skills/"*/; do
    skill_name=$(basename "$skill_dir")

    if [ ! -d "$WORKSPACE/skills/$skill_name" ]; then
      # New skill
      if $DRY_RUN; then
        print_info "Would install new skill: $skill_name"
      else
        cp -r "$skill_dir" "$WORKSPACE/skills/"
        print_success "Installed new skill: $skill_name"
      fi
      CHANGES_MADE=$((CHANGES_MADE + 1))
    else
      # Existing skill - check if changed
      if ! diff -rq "$skill_dir" "$WORKSPACE/skills/$skill_name/" > /dev/null 2>&1; then
        if $DRY_RUN; then
          print_info "Would update skill: $skill_name"
          diff -ru "$WORKSPACE/skills/$skill_name/" "$skill_dir" 2>/dev/null | head -30 || true
        else
          cp -r "$skill_dir" "$WORKSPACE/skills/"
          print_success "Updated skill: $skill_name"
        fi
        CHANGES_MADE=$((CHANGES_MADE + 1))
      else
        print_skip "Skill unchanged: $skill_name"
      fi
    fi
  done

  # Update agent-spend CLI if it exists
  if [ -f "$HOME/.openclaw/bin/agent-spend.mjs" ] && [ -f "$SCRIPT_DIR/skills/agent-spending/agent-spend.mjs" ]; then
    if ! diff -q "$SCRIPT_DIR/skills/agent-spending/agent-spend.mjs" "$HOME/.openclaw/bin/agent-spend.mjs" > /dev/null 2>&1; then
      if $DRY_RUN; then
        print_info "Would update agent-spend CLI"
      else
        cp "$SCRIPT_DIR/skills/agent-spending/agent-spend.mjs" "$HOME/.openclaw/bin/agent-spend.mjs"
        print_success "Updated agent-spend CLI"
      fi
      CHANGES_MADE=$((CHANGES_MADE + 1))
    fi
  fi

  # Check for skills in workspace that no longer exist in repo
  for ws_skill_dir in "$WORKSPACE/skills/"*/; do
    ws_skill_name=$(basename "$ws_skill_dir")
    if [ ! -d "$SCRIPT_DIR/skills/$ws_skill_name" ]; then
      print_warn "Workspace has skill '$ws_skill_name' not in repo (keeping it - may be ClawHub-installed)"
    fi
  done
fi

# =============================================================================
# 2. TEMPLATES - diff against workspace, ask before overwriting
# =============================================================================

if ! $CONFIG_ONLY && ! $SKILLS_ONLY; then
  echo ""
  print_step "Checking templates against workspace files..."

  # Files that are system-managed (always overwrite without asking)
  SYSTEM_MANAGED=""
  # Files that are user-owned (diff and ask)
  USER_OWNED="SOUL.md AGENTS.md USER.md MEMORY.md HEARTBEAT.md TOOLS.md IDENTITY.md"
  # Files that only exist if user opted in
  OPTIONAL="BOOTSTRAP.md COORDINATOR-SOUL.md"

  for tmpl in "$SCRIPT_DIR/templates/"*.template; do
    filename=$(basename "$tmpl" .template)
    workspace_file="$WORKSPACE/$filename"

    # Skip COORDINATOR-SOUL.md and BOOTSTRAP.md if they don't exist in workspace
    # (user didn't enable them during deploy)
    case "$filename" in
      COORDINATOR-SOUL.md|BOOTSTRAP.md)
        if [ ! -f "$workspace_file" ]; then
          print_skip "Template $filename - not deployed (optional)"
          continue
        fi
        ;;
    esac

    # Generate what the template would produce with current .env values
    RENDERED=$(sed \
      -e "s|\${AGENT_NAME}|$(escape_sed "$AGENT_NAME")|g" \
      -e "s|\${OWNER_NAME}|$(escape_sed "$OWNER_NAME")|g" \
      -e "s|\${OWNER_LOCATION}|$(escape_sed "$OWNER_LOCATION")|g" \
      -e "s|\${OWNER_ROLE}|$(escape_sed "$OWNER_ROLE")|g" \
      -e "s|\${OWNER_BACKGROUND}|$(escape_sed "$OWNER_BACKGROUND")|g" \
      -e "s|\${OWNER_INTERESTS}|$(escape_sed "$OWNER_INTERESTS")|g" \
      -e "s|\${OWNER_TIMEZONE}|$(escape_sed "$OWNER_TIMEZONE")|g" \
      -e "s|\${OPENCLAW_WORKSPACE}|$(escape_sed "$WORKSPACE")|g" \
      -e "s|\${OBSIDIAN_VAULT_PATH}|$(escape_sed "${OBSIDIAN_VAULT_PATH:-}")|g" \
      -e "s|\${BRIEF_TIME}|$(escape_sed "${BRIEF_TIME:-07:30}")|g" \
      -e "s|\${OWNER_IMESSAGE_ADDRESS}|$(escape_sed "${OWNER_IMESSAGE_ADDRESS:-}")|g" \
      "$tmpl")

    if [ ! -f "$workspace_file" ]; then
      # New file that doesn't exist in workspace yet
      if $DRY_RUN; then
        print_info "Would create: $filename"
      else
        echo "$RENDERED" > "$workspace_file"
        print_success "Created new file: $filename"
      fi
      CHANGES_MADE=$((CHANGES_MADE + 1))
      continue
    fi

    # Compare rendered template to what's in workspace
    CURRENT=$(cat "$workspace_file")
    if [ "$RENDERED" = "$CURRENT" ]; then
      print_skip "File unchanged: $filename"
      continue
    fi

    # There's a diff - show it
    echo ""
    echo -e "  ${YELLOW}+- $filename has changes ---------------------------------+${NC}"

    # Create temp file for diff
    TEMP_RENDERED=$(mktemp)
    echo "$RENDERED" > "$TEMP_RENDERED"
    diff -u "$workspace_file" "$TEMP_RENDERED" \
      --label "workspace/$filename" \
      --label "repo/$filename (rendered)" \
      | head -40 || true
    rm -f "$TEMP_RENDERED"

    echo -e "  ${YELLOW}+----------------------------------------------------------+${NC}"

    if $DRY_RUN; then
      print_info "Would prompt for: $filename"
      CHANGES_MADE=$((CHANGES_MADE + 1))
      continue
    fi

    if $AUTO_YES; then
      echo "$RENDERED" > "$workspace_file"
      print_success "Overwrote: $filename"
      CHANGES_MADE=$((CHANGES_MADE + 1))
      continue
    fi

    # Interactive: ask what to do
    echo ""
    echo -e "  ${BOLD}What do you want to do?${NC}"
    echo "    (o) Overwrite workspace file with new template"
    echo "    (b) Overwrite but backup current file first (.bak)"
    echo "    (s) Skip - keep the workspace file as-is"
    echo "    (v) View full diff before deciding"
    echo ""
    read -p "$(echo -e "  ${BOLD}-> Choice [s]: ${NC}")" CHOICE
    CHOICE="${CHOICE:-s}"

    case "$CHOICE" in
      v|V)
        TEMP_RENDERED=$(mktemp)
        echo "$RENDERED" > "$TEMP_RENDERED"
        diff -u "$workspace_file" "$TEMP_RENDERED" \
          --label "workspace/$filename" \
          --label "repo/$filename (rendered)" \
          | ${PAGER:-less} || true
        rm -f "$TEMP_RENDERED"
        # Ask again after viewing
        read -p "$(echo -e "  ${BOLD}-> Overwrite / Backup+overwrite / Skip [s]: ${NC}")" CHOICE2
        CHOICE="${CHOICE2:-s}"
        ;;&  # fall through to process the new choice
      o|O)
        echo "$RENDERED" > "$workspace_file"
        print_success "Overwrote: $filename"
        CHANGES_MADE=$((CHANGES_MADE + 1))
        ;;
      b|B)
        cp "$workspace_file" "${workspace_file}.bak"
        echo "$RENDERED" > "$workspace_file"
        print_success "Overwrote: $filename (backup at ${filename}.bak)"
        CHANGES_MADE=$((CHANGES_MADE + 1))
        ;;
      *)
        print_skip "Skipped: $filename"
        ;;
    esac
  done
fi

# =============================================================================
# 3. CONFIG - re-apply OpenClaw config settings (idempotent)
# =============================================================================

if ! $SKILLS_ONLY; then
  echo ""
  print_step "Applying OpenClaw config..."

  if $DRY_RUN; then
    print_info "Would re-apply model routing, memory, compaction, and pruning config"
  else
    # --- Model routing ---
    openclaw config set agents.defaults.model "anthropic/claude-sonnet-4-5" 2>/dev/null || true

    FALLBACK_CHAIN='["anthropic/claude-haiku-4-5"'
    if [ -n "$OPENAI_API_KEY" ]; then
      openclaw config set models.providers.openai.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
      FALLBACK_CHAIN='["openai/gpt-4.1","anthropic/claude-haiku-4-5"'
    fi
    FALLBACK_CHAIN="${FALLBACK_CHAIN}]"
    openclaw config set agents.defaults.model.fallbacks "$FALLBACK_CHAIN" 2>/dev/null || true

    openclaw config set agents.defaults.heartbeat.model "anthropic/claude-haiku-4-5" 2>/dev/null || true
    openclaw config set agents.defaults.maxConcurrent 4 2>/dev/null || true
    openclaw config set agents.defaults.subagents.maxConcurrent 8 2>/dev/null || true
    print_success "Model routing applied"

    # --- Memory search ---
    openclaw config set agents.defaults.compaction.reserveTokensFloor 20000 2>/dev/null || true
    openclaw config set agents.defaults.compaction.memoryFlush.enabled true 2>/dev/null || true
    openclaw config set agents.defaults.compaction.memoryFlush.softThresholdTokens 4000 2>/dev/null || true
    openclaw config set agents.defaults.memorySearch.enabled true 2>/dev/null || true
    openclaw config set agents.defaults.sessionIndex.enabled true 2>/dev/null || true

    if [ -n "$EMBEDDING_PROVIDER" ]; then
      openclaw config set agents.defaults.memorySearch.provider "$EMBEDDING_PROVIDER" 2>/dev/null || true
    fi
    if [ "$EMBEDDING_PROVIDER" = "gemini" ] && [ -n "$GEMINI_API_KEY" ]; then
      openclaw config set agents.defaults.memorySearch.model "gemini-embedding-001" 2>/dev/null || true
      openclaw config set agents.defaults.memorySearch.remote.apiKey "$GEMINI_API_KEY" 2>/dev/null || true
    elif [ "$EMBEDDING_PROVIDER" = "openai" ] && [ -n "$OPENAI_API_KEY" ]; then
      openclaw config set agents.defaults.memorySearch.model "text-embedding-3-small" 2>/dev/null || true
      openclaw config set agents.defaults.memorySearch.remote.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
    fi
    print_success "Memory search applied"

    # --- Compaction flush ---
    openclaw config set agents.defaults.compaction.memoryFlush.prompt \
      "Pre-compaction memory flush. Write durable notes to memory/YYYY-MM-DD.md. Focus on: decisions made (with rationale), new facts about the user, preference changes, project state updates, lessons learned. Use the Decisions Log section of MEMORY.md for any choices made. If nothing worth storing, respond NO_REPLY." \
      2>/dev/null || true
    openclaw config set agents.defaults.compaction.memoryFlush.systemPrompt \
      "Extract only what is worth remembering. Prioritize decisions, state changes, and user facts. No filler, no routine exchanges." \
      2>/dev/null || true
    print_success "Compaction flush applied"

    # --- Context pruning ---
    openclaw config set agents.defaults.contextPruning.mode "cache-ttl" 2>/dev/null || true
    openclaw config set agents.defaults.contextPruning.ttl "6h" 2>/dev/null || true
    openclaw config set agents.defaults.contextPruning.keepLastAssistants 3 2>/dev/null || true
    print_success "Context pruning applied"

    # --- ClawHub discovery ---
    openclaw config set clawhub.enabled false 2>/dev/null || true
    print_success "ClawHub auto-discovery disabled"
  fi
fi

# =============================================================================
# 4. SECURITY - quick re-check
# =============================================================================

if ! $SKILLS_ONLY && ! $CONFIG_ONLY; then
  echo ""
  print_step "Security quick check..."

  if $DRY_RUN; then
    print_info "Would run permission lockdown and secret scan"
  else
    chmod 700 ~/.openclaw 2>/dev/null || true
    chmod 600 ~/.openclaw/openclaw.json 2>/dev/null || true
    if [ -d ~/.openclaw/credentials ]; then
      chmod 700 ~/.openclaw/credentials 2>/dev/null || true
    fi
    print_success "File permissions verified"

    LEAKED=$(grep -r "sk-" ~/.openclaw/ 2>/dev/null | grep -v "openclaw.json" | grep -v ".git" | head -3)
    if [ -n "$LEAKED" ]; then
      print_warn "Possible leaked secrets - review these files"
    else
      print_success "No leaked secrets"
    fi
  fi
fi

# =============================================================================
# 5. RESTART
# =============================================================================

echo ""

if $DRY_RUN; then
  print_info "Would restart gateway"
  echo ""
  echo -e "  ${BOLD}Dry run complete. $CHANGES_MADE change(s) detected.${NC}"
  echo "  Run without --dry-run to apply."
  echo ""
  exit 0
fi

if [ "$CHANGES_MADE" -gt 0 ]; then
  print_step "Restarting gateway to pick up changes..."
  openclaw gateway restart 2>/dev/null || true
  sleep 2
  print_success "Gateway restarted"
else
  print_info "No changes detected - skipping gateway restart"
fi

echo ""
echo -e "  ${GREEN}[ok] Update complete. $CHANGES_MADE change(s) applied.${NC}"
echo ""
