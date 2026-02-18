#!/bin/bash
set -e

# =============================================================================
# claw-kit auto-update - daily cron job for keeping deployments current
#
# Runs unattended. Checks GitHub for repo changes, auto-applies safe updates
# (skills + config), and notifies the user via iMessage if template changes
# need manual review.
#
# Designed to run as an OpenClaw cron job. Not interactive.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
LOG_FILE="$SCRIPT_DIR/.last-auto-update.log"

# --- Load config ---
if [ ! -f "$ENV_FILE" ]; then
  echo "No .env file found - skipping auto-update" > "$LOG_FILE"
  exit 0
fi

set -a
while IFS='=' read -r key value; do
  [[ -z "$key" || "$key" =~ ^# ]] && continue
  key=$(echo "$key" | xargs)
  export "$key=$value" 2>/dev/null || true
done < "$ENV_FILE"
set +a

WORKSPACE="${OPENCLAW_WORKSPACE:-$HOME/clawd}"

# Start log
echo "auto-update: $(date '+%Y-%m-%d %H:%M:%S')" > "$LOG_FILE"

# --- Check if repo is a git repo ---
if [ ! -d "$SCRIPT_DIR/.git" ]; then
  echo "Not a git repo - skipping" >> "$LOG_FILE"
  exit 0
fi

cd "$SCRIPT_DIR"

# --- Fetch from origin ---
git fetch origin 2>> "$LOG_FILE" || {
  echo "git fetch failed (network issue?) - skipping" >> "$LOG_FILE"
  exit 0
}

# --- Compare local to remote ---
LOCAL_HEAD=$(git rev-parse HEAD 2>/dev/null)
REMOTE_HEAD=$(git rev-parse origin/main 2>/dev/null || git rev-parse origin/master 2>/dev/null || echo "")

if [ -z "$REMOTE_HEAD" ]; then
  echo "Could not resolve remote HEAD - skipping" >> "$LOG_FILE"
  exit 0
fi

if [ "$LOCAL_HEAD" = "$REMOTE_HEAD" ]; then
  echo "Already up to date ($LOCAL_HEAD)" >> "$LOG_FILE"
  exit 0
fi

echo "Updates available: $LOCAL_HEAD -> $REMOTE_HEAD" >> "$LOG_FILE"

# --- Check what changed ---
CHANGED_FILES=$(git diff --name-only "$LOCAL_HEAD" "$REMOTE_HEAD" 2>/dev/null)

SKILLS_CHANGED=false
CONFIG_CHANGED=false
TEMPLATES_CHANGED=false
TEMPLATE_LIST=""

while IFS= read -r file; do
  case "$file" in
    skills/*)
      SKILLS_CHANGED=true
      ;;
    deploy.sh|scripts/update.sh|scripts/auto-update.sh|.env.example)
      CONFIG_CHANGED=true
      ;;
    templates/*)
      TEMPLATES_CHANGED=true
      TEMPLATE_LIST="${TEMPLATE_LIST}  - ${file}\n"
      ;;
  esac
done <<< "$CHANGED_FILES"

echo "Skills changed: $SKILLS_CHANGED" >> "$LOG_FILE"
echo "Config changed: $CONFIG_CHANGED" >> "$LOG_FILE"
echo "Templates changed: $TEMPLATES_CHANGED" >> "$LOG_FILE"

# --- Pull the changes ---
git pull --ff-only origin main 2>> "$LOG_FILE" || git pull --ff-only origin master 2>> "$LOG_FILE" || {
  echo "git pull failed (merge conflict?) - skipping auto-apply" >> "$LOG_FILE"
  # Notify about the conflict
  if command -v openclaw &> /dev/null && [ -n "$OWNER_IMESSAGE_ADDRESS" ]; then
    openclaw message send "$OWNER_IMESSAGE_ADDRESS" \
      "claw-kit auto-update: git pull failed (possible merge conflict). Run 'cd ~/claw-kit && git pull' manually to resolve." \
      2>/dev/null || true
  fi
  exit 0
}

echo "Pulled successfully to $(git rev-parse HEAD)" >> "$LOG_FILE"

# --- Auto-apply safe changes ---
APPLIED=""

if $SKILLS_CHANGED; then
  echo "Auto-applying skill updates..." >> "$LOG_FILE"
  bash "$SCRIPT_DIR/scripts/update.sh" --skills-only 2>> "$LOG_FILE" || true
  APPLIED="${APPLIED}skills, "
fi

if $CONFIG_CHANGED; then
  echo "Auto-applying config updates..." >> "$LOG_FILE"
  bash "$SCRIPT_DIR/scripts/update.sh" --config-only 2>> "$LOG_FILE" || true
  APPLIED="${APPLIED}config, "
fi

# Trim trailing comma-space
APPLIED="${APPLIED%, }"

# --- Notify about template changes ---
if $TEMPLATES_CHANGED; then
  echo "Template changes need manual review" >> "$LOG_FILE"

  # Build notification message
  MSG="claw-kit update: template changes pulled from GitHub that need your review.\n\nChanged templates:\n${TEMPLATE_LIST}\n"

  if [ -n "$APPLIED" ]; then
    MSG="${MSG}Auto-applied: ${APPLIED}.\n\n"
  fi

  MSG="${MSG}Run on this machine to review:\ncd ~/claw-kit && ./scripts/update.sh"

  # Send via iMessage through OpenClaw
  if command -v openclaw &> /dev/null && [ -n "$OWNER_IMESSAGE_ADDRESS" ]; then
    # Use printf to handle \n in the message
    FORMATTED_MSG=$(printf "$MSG")
    openclaw message send "$OWNER_IMESSAGE_ADDRESS" "$FORMATTED_MSG" 2>/dev/null || {
      echo "Failed to send iMessage notification" >> "$LOG_FILE"
    }
    echo "Sent iMessage notification about template changes" >> "$LOG_FILE"
  else
    echo "Could not notify - openclaw or OWNER_IMESSAGE_ADDRESS not available" >> "$LOG_FILE"
  fi
elif [ -n "$APPLIED" ]; then
  # Skills/config applied silently - optionally notify
  echo "Auto-applied ($APPLIED) - no notification needed" >> "$LOG_FILE"
fi

echo "auto-update complete" >> "$LOG_FILE"
