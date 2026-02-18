#!/bin/bash
set -e

# =============================================================================
# claw-kit restore - import personal data from backup
# Called by deploy.sh --migrate, or can be run standalone.
# =============================================================================

ARCHIVE="$1"
WORKSPACE="$2"

if [ -z "$ARCHIVE" ] || [ -z "$WORKSPACE" ]; then
  echo "Usage: ./scripts/restore.sh <backup.tar.gz> <workspace_path>"
  echo "Example: ./scripts/restore.sh claw-kit-backup-20260216.tar.gz ~/clawd"
  exit 1
fi

if [ ! -f "$ARCHIVE" ]; then
  echo "[!!] Archive not found: $ARCHIVE"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEMP_DIR="/tmp/claw-kit-restore-$$"

echo " claw-kit restore"
echo "  Archive: $ARCHIVE"
echo "  Workspace: $WORKSPACE"
echo ""

# Extract to temp
mkdir -p "$TEMP_DIR"
tar -xzf "$ARCHIVE" -C "$TEMP_DIR"

# Find the backup directory inside the archive (handles the nested dir)
BACKUP_DIR=$(find "$TEMP_DIR" -maxdepth 1 -type d -name "claw-kit-backup-*" | head -1)
if [ -z "$BACKUP_DIR" ]; then
  BACKUP_DIR="$TEMP_DIR"
fi

mkdir -p "$WORKSPACE"
mkdir -p "$WORKSPACE/memory"

# --- Restore workspace files ---
for file in USER.md MEMORY.md SOUL.md AGENTS.md HEARTBEAT.md TOOLS.md IDENTITY.md; do
  if [ -f "$BACKUP_DIR/$file" ]; then
    cp "$BACKUP_DIR/$file" "$WORKSPACE/$file"
    echo "  [ok] Restored $file"
  fi
done

# --- Restore memory directory ---
if [ -d "$BACKUP_DIR/memory" ]; then
  cp -r "$BACKUP_DIR/memory/"* "$WORKSPACE/memory/" 2>/dev/null || true
  LOG_COUNT=$(find "$WORKSPACE/memory" -name "*.md" | wc -l | tr -d ' ')
  echo "  [ok] Restored memory directory ($LOG_COUNT log files)"
fi

# --- Restore session transcripts ---
if [ -d "$BACKUP_DIR/sessions" ]; then
  mkdir -p "$WORKSPACE/sessions"
  cp -r "$BACKUP_DIR/sessions/"* "$WORKSPACE/sessions/" 2>/dev/null || true
  SESSION_COUNT=$(find "$WORKSPACE/sessions" -name "*.md" 2>/dev/null | wc -l | tr -d ' ')
  echo "  [ok] Restored sessions ($SESSION_COUNT transcripts)"
fi

# --- Restore .env (don't overwrite if it already exists) ---
if [ -f "$BACKUP_DIR/.env" ]; then
  if [ -f "$SCRIPT_DIR/.env" ]; then
    echo "  [!] .env already exists - backup saved as .env.restored"
    cp "$BACKUP_DIR/.env" "$SCRIPT_DIR/.env.restored"
  else
    cp "$BACKUP_DIR/.env" "$SCRIPT_DIR/.env"
    echo "  [ok] Restored .env"
  fi
fi

# Cleanup
rm -rf "$TEMP_DIR"

echo ""
echo "  [ok] Restore complete."
echo "  Note: You'll still need to re-authenticate services on this machine"
echo "  (Apple ID sign-in, BlueBubbles setup, Google OAuth, GitHub CLI)."
echo ""
