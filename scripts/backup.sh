#!/bin/bash
set -e

# =============================================================================
# claw-kit backup - export personal data for migration
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

# Load config
if [ -f "$ENV_FILE" ]; then
  set -a; source "$ENV_FILE"; set +a
fi

WORKSPACE="${OPENCLAW_WORKSPACE:-$HOME/clawd}"
BACKUP_NAME="claw-kit-backup-$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/tmp/$BACKUP_NAME"
BACKUP_FILE="$SCRIPT_DIR/$BACKUP_NAME.tar.gz"

echo " claw-kit backup"
echo ""

mkdir -p "$BACKUP_DIR"

# --- Workspace files (personal content) ---
echo "  Backing up workspace files..."
for file in USER.md MEMORY.md SOUL.md AGENTS.md HEARTBEAT.md TOOLS.md IDENTITY.md STATUS.md PROJECTS.md TOPICS.md CONTACTS.md BOOTSTRAP.md activity.log heartbeat-state.json; do
  if [ -f "$WORKSPACE/$file" ]; then
    cp "$WORKSPACE/$file" "$BACKUP_DIR/"
    echo "    [ok] $file"
  fi
done

# --- Memory directory (daily logs, session transcripts) ---
if [ -d "$WORKSPACE/memory" ]; then
  echo "  Backing up memory directory..."
  cp -r "$WORKSPACE/memory" "$BACKUP_DIR/memory"
  LOG_COUNT=$(find "$BACKUP_DIR/memory" -name "*.md" | wc -l | tr -d ' ')
  echo "    [ok] $LOG_COUNT log file(s)"
fi

# --- Projects directory (plans and project files) ---
if [ -d "$WORKSPACE/projects" ]; then
  echo "  Backing up projects directory..."
  cp -r "$WORKSPACE/projects" "$BACKUP_DIR/projects"
  PROJECT_COUNT=$(find "$BACKUP_DIR/projects" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')
  echo "    [ok] $PROJECT_COUNT project(s)"
fi

# --- .env (config values, NOT committed to git) ---
if [ -f "$ENV_FILE" ]; then
  echo "  Backing up configuration..."
  cp "$ENV_FILE" "$BACKUP_DIR/.env"
  echo "    [ok] .env"
fi

# --- Session transcripts ---
if [ -d "$WORKSPACE/sessions" ]; then
  echo "  Backing up session transcripts..."
  cp -r "$WORKSPACE/sessions" "$BACKUP_DIR/sessions"
  SESSION_COUNT=$(find "$BACKUP_DIR/sessions" -name "*.md" 2>/dev/null | wc -l | tr -d ' ')
  echo "    [ok] $SESSION_COUNT session(s)"
fi

# --- Create archive ---
echo ""
echo "  Creating archive..."
tar -czf "$BACKUP_FILE" -C /tmp "$BACKUP_NAME"
rm -rf "$BACKUP_DIR"

SIZE=$(du -h "$BACKUP_FILE" | cut -f1)
echo ""
echo "  [ok] Backup complete: $BACKUP_FILE ($SIZE)"
echo ""
echo "  To restore on another machine:"
echo "    1. Clone claw-kit on the new machine"
echo "    2. Copy this file to the new machine"
echo "    3. Run: ./deploy.sh --migrate $BACKUP_FILE"
echo ""
