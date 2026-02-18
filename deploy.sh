#!/bin/bash
# Do NOT use set -e - we handle errors explicitly where they matter.
# set -e causes cascading crashes from non-critical openclaw config commands.

# =============================================================================
# claw-kit deploy script
# Interactive, hand-holding setup for OpenClaw on macOS
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MIGRATE_ARCHIVE=""
ENV_FILE="$SCRIPT_DIR/.env"

# Colors for readability
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# --- Helpers ---

print_header() {
  echo ""
  echo -e "${BLUE}======================================================================${NC}"
  echo -e "${BOLD}  $1${NC}"
  echo -e "${BLUE}======================================================================${NC}"
  echo ""
}

print_step() {
  echo -e "${GREEN}> $1${NC}"
}

print_info() {
  echo -e "${CYAN}  [i] $1${NC}"
}

print_warn() {
  echo -e "${YELLOW}  [!] $1${NC}"
}

print_error() {
  echo -e "${RED}  [!!] $1${NC}"
}

print_success() {
  echo -e "${GREEN}  [ok] $1${NC}"
}

ask() {
  local prompt="$1"
  local var_name="$2"
  local default="$3"
  local secret="$4"

  if [ -n "$default" ]; then
    prompt="$prompt [${default}]"
  fi

  echo ""
  if [ "$secret" = "true" ]; then
    read -s -p "$(echo -e "${BOLD}  -> ${prompt}: ${NC}")" _ask_value
    echo ""
  else
    read -p "$(echo -e "${BOLD}  -> ${prompt}: ${NC}")" _ask_value
  fi

  _ask_value="${_ask_value:-$default}"
  # Use read to safely assign without eval (works on bash 3.2+)
  IFS= read -r "$var_name" <<< "$_ask_value"
}

wait_for_user() {
  echo ""
  read -p "$(echo -e "${YELLOW}  Press Enter when ready to continue...${NC}")" _
}

# Escape special characters for safe sed substitution
escape_sed() { printf '%s' "$1" | sed 's/[&/\|]/\\&/g'; }

save_env() {
  local key="$1"
  local value="$2"

  # Escape special characters for sed
  local escaped_value
  escaped_value=$(printf '%s' "$value" | sed 's/[&/\]/\\&/g; s/|/\\|/g')

  if grep -q "^${key}=" "$ENV_FILE" 2>/dev/null; then
    # Update existing key - use temp file approach for safety
    local tmpfile
    tmpfile=$(mktemp)
    grep -v "^${key}=" "$ENV_FILE" > "$tmpfile"
    echo "${key}=${value}" >> "$tmpfile"
    mv "$tmpfile" "$ENV_FILE"
  else
    echo "${key}=${value}" >> "$ENV_FILE"
  fi
}

load_env() {
  if [ -f "$ENV_FILE" ]; then
    # Read .env safely - only export KEY=VALUE lines, skip comments and blanks
    while IFS='=' read -r key value; do
      # Skip empty lines and comments
      [[ -z "$key" || "$key" =~ ^# ]] && continue
      # Remove leading/trailing whitespace from key
      key=$(echo "$key" | xargs)
      # Export the variable
      export "$key=$value" 2>/dev/null || true
    done < "$ENV_FILE"
  fi
}

# --- Parse args ---

while [[ $# -gt 0 ]]; do
  case $1 in
    --migrate)
      MIGRATE_ARCHIVE="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      echo "Usage: ./deploy.sh [--migrate /path/to/backup.tar.gz]"
      exit 1
      ;;
  esac
done

# =============================================================================
# WELCOME
# =============================================================================

clear
print_header " claw-kit - OpenClaw Agent Setup"

echo "  This script will walk you through setting up a personal AI agent"
echo "  powered by OpenClaw on this Mac. It will:"
echo ""
echo "    1. Install dependencies (Homebrew, Node.js, OpenClaw)"
echo "    2. Set up iMessage via BlueBubbles"
echo "    3. Configure the agent's identity, memory, and model routing"
echo "    4. Enable tools (web search, browser, cron, file access)"
echo "    5. Connect integrations (Gmail, Calendar, GitHub, Obsidian)"
echo "    6. Optional: multi-agent specialist setup"
echo "    7. Security hardening"
echo ""
echo "  The whole process takes about 30-45 minutes."
echo "  Some steps require you to do things in a browser - the script"
echo "  will tell you exactly what to do and wait for you."
echo ""

if [ -n "$MIGRATE_ARCHIVE" ]; then
  echo -e "${CYAN}  Migration mode: will restore personal data from:${NC}"
  echo -e "  ${MIGRATE_ARCHIVE}"
  echo ""
  if [ ! -f "$MIGRATE_ARCHIVE" ]; then
    print_error "Backup file not found: $MIGRATE_ARCHIVE"
    exit 1
  fi
fi

wait_for_user

# --- Initialize .env if it doesn't exist ---
if [ ! -f "$ENV_FILE" ]; then
  cp "$SCRIPT_DIR/.env.example" "$ENV_FILE"
  print_info "Created .env file from template"
fi

load_env

# =============================================================================
# PHASE 0 - Machine Prep & Base Install
# =============================================================================

print_header "Phase 0 - Machine Prep & Base Install"

# --- Check architecture ---
print_step "Checking machine compatibility..."
ARCH=$(uname -m)
if [ "$ARCH" != "arm64" ]; then
  print_error "This script requires Apple Silicon (arm64). Detected: $ARCH"
  exit 1
fi
print_success "Apple Silicon confirmed ($ARCH)"

OS_VERSION=$(sw_vers -productVersion)
print_success "macOS $OS_VERSION"

# --- Check disk space ---
FREE_SPACE=$(df -g / | awk 'NR==2 {print $4}')
if [ "$FREE_SPACE" -lt 10 ]; then
  print_warn "Low disk space: ${FREE_SPACE}GB free. Recommend at least 10GB."
else
  print_success "${FREE_SPACE}GB free disk space"
fi

# --- Homebrew ---
print_step "Checking for Homebrew..."
if ! command -v brew &> /dev/null; then
  print_info "Homebrew not found. Installing..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  # Add to PATH for Apple Silicon
  if [ -f /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
  fi
  print_success "Homebrew installed"
else
  print_success "Homebrew found: $(brew --version | head -1)"
fi

# --- Node.js ---
print_step "Checking for Node.js 22+..."
if command -v node &> /dev/null; then
  NODE_VERSION=$(node --version | sed 's/v//' | cut -d. -f1)
  if [ "$NODE_VERSION" -ge 22 ]; then
    print_success "Node.js $(node --version) found"
  else
    print_info "Node.js $(node --version) is too old. Installing v22..."
    brew install node@22
  fi
else
  print_info "Node.js not found. Installing v22..."
  brew install node@22
fi

# --- Fix npm global prefix (common macOS issue) ---
NPM_PREFIX=$(npm config get prefix 2>/dev/null || echo "")
if [ "$NPM_PREFIX" = "/usr/local" ] || [ "$NPM_PREFIX" = "/usr" ]; then
  print_info "Fixing npm global prefix to avoid permission issues..."
  mkdir -p "$HOME/.npm-global"
  npm config set prefix "$HOME/.npm-global"
  export PATH="$HOME/.npm-global/bin:$PATH"
  # Persist in shell profile
  if ! grep -q '.npm-global' "$HOME/.zprofile" 2>/dev/null; then
    echo 'export PATH="$HOME/.npm-global/bin:$PATH"' >> "$HOME/.zprofile"
  fi
  print_success "npm global prefix set to ~/.npm-global"
fi

# Verify Node is actually working
if ! command -v node &> /dev/null || ! command -v npm &> /dev/null; then
  print_error "Node.js or npm not found after installation."
  print_info "Try closing and reopening your terminal, then run ./deploy.sh again."
  exit 1
fi

# --- Git ---
if ! command -v git &> /dev/null; then
  brew install git
fi

# --- OpenClaw ---
print_step "Installing OpenClaw..."
if command -v openclaw &> /dev/null; then
  print_success "OpenClaw already installed: $(openclaw --version 2>/dev/null || echo 'version unknown')"
  echo ""
  echo "  Would you like to update to the latest version?"
  ask "Update OpenClaw? (y/n)" UPDATE_OPENCLAW "n"
  if [ "$UPDATE_OPENCLAW" = "y" ]; then
    npm install -g openclaw@latest || {
      print_warn "npm install failed. Trying with --force..."
      npm install -g openclaw@latest --force || {
        print_error "OpenClaw update failed. Try manually: npm install -g openclaw@latest"
        print_info "If you see EACCES errors, run: npm config set prefix ~/.npm-global"
        exit 1
      }
    }
    print_success "OpenClaw updated"
  fi
else
  npm install -g openclaw@latest || {
    print_warn "npm install failed. Trying with --force..."
    npm install -g openclaw@latest --force || {
      print_error "OpenClaw install failed. Try manually: npm install -g openclaw@latest"
      print_info "If you see EACCES errors, run: npm config set prefix ~/.npm-global"
      exit 1
    }
  }
  print_success "OpenClaw installed: $(openclaw --version 2>/dev/null || echo 'done')"
fi

# --- Agent name ---
print_step "Let's name your agent."
echo ""
echo "  This is the name your agent will use in conversations and its identity"
echo "  files. Pick something you'd want to text - it's the name that shows"
echo "  up in your iMessage thread."
echo ""
ask "Agent name" AGENT_NAME "${AGENT_NAME}"
save_env "AGENT_NAME" "$AGENT_NAME"

# --- Claude auth ---
print_step "Setting up Claude authentication..."
echo ""
echo "  OpenClaw needs to authenticate with Anthropic to use Claude as its brain."
echo "  Since you have a Claude Pro/Max subscription, we'll use a setup-token"
echo "  so you don't need a separate API key."
echo ""
echo "  To generate a setup-token:"
echo "    1. Open a terminal (can be on this machine or any other)"
echo "    2. Make sure Claude Code CLI is installed (https://docs.anthropic.com/en/docs/claude-code)"
echo "    3. Run: ${BOLD}claude setup-token${NC}"
echo "    4. Copy the token it outputs"
echo ""

ask "Paste your Claude setup-token" CLAUDE_SETUP_TOKEN "${CLAUDE_SETUP_TOKEN}" "true"
save_env "CLAUDE_SETUP_TOKEN" "$CLAUDE_SETUP_TOKEN"

# --- Run OpenClaw onboarding ---
print_step "Running OpenClaw onboarding wizard..."
echo ""
echo "  ${BOLD}IMPORTANT - READ THIS BEFORE PRESSING ENTER${NC}"
echo ""
echo "  The OpenClaw generic setup wizard is about to start. This is just the"
echo "  base platform install. Our custom setup (identity, memory, iMessage,"
echo "  skills, etc.) happens AFTER this wizard finishes."
echo ""
echo "  ${BOLD}Follow these steps exactly:${NC}"
echo ""
echo "    ${BOLD}1. QuickStart vs Advanced${NC} -> Choose ${CYAN}QuickStart${NC}"
echo ""
echo "    ${BOLD}2. Model/Auth${NC} -> Choose ${CYAN}Anthropic token (paste setup-token)${NC}"
echo "       Paste the token you just provided above."
echo "       If it asks for a model, pick ${CYAN}anthropic/claude-sonnet-4-5${NC}"
echo ""
echo "       [!] There is a known bug where the wizard sometimes SKIPS this"
echo "       step entirely. If it jumps straight to 'hatch your bot' without"
echo "       asking for auth, that's OK - we'll fix it after the wizard."
echo ""
echo "    ${BOLD}3. Channels${NC} -> ${CYAN}Skip ALL channels${NC}"
echo "       Don't set up WhatsApp, Telegram, Discord, or anything else."
echo "       We handle iMessage setup ourselves in the next phase."
echo ""
echo "    ${BOLD}4. Skills${NC} -> Say ${CYAN}Yes${NC} to configure skills"
echo "       Choose ${CYAN}npm${NC} as the node manager"
echo "       Then select ${CYAN}Skip for now${NC} (we install our own skills later)"
echo ""
echo "    ${BOLD}5. API keys${NC} -> Say ${CYAN}No to ALL${NC}"
echo "       (Brave Search, etc. - we configure these ourselves)"
echo ""
echo "    ${BOLD}6. Hooks${NC} -> ${CYAN}Skip${NC}"
echo ""
echo "    ${BOLD}7. Daemon${NC} -> ${CYAN}Yes${NC}, install the background service"
echo ""
echo "    ${BOLD}8. Hatch${NC} -> Let it finish. It may open a browser or TUI."
echo "       Answer whatever personality questions it asks - we'll"
echo "       overwrite these with our own identity files anyway."
echo "       Once it shows a summary or 'setup complete', you're done."
echo ""
echo "  ${BOLD}When the wizard exits and you're back at this script's prompt,${NC}"
echo "  ${BOLD}press Enter to continue.${NC}"
echo ""

wait_for_user

# Run the wizard - failure is non-fatal (known bugs, user may ctrl-c hatch step)
openclaw onboard --install-daemon || {
  print_warn "OpenClaw wizard exited with an error - this may be OK."
  print_info "Common causes: wizard was cancelled, or auth was skipped (known bug)."
  print_info "We'll verify and fix the config in the next step."
}

# --- Verify and fix auth ---
print_step "Verifying OpenClaw configuration..."
sleep 2

# Check if the gateway is running
if openclaw status 2>/dev/null | grep -qi "running"; then
  print_success "OpenClaw gateway is running"
else
  print_warn "Gateway is not running. Starting it..."
  openclaw gateway start 2>/dev/null || true
  sleep 3
  if openclaw status 2>/dev/null | grep -qi "running"; then
    print_success "Gateway started"
  else
    print_warn "Gateway didn't start cleanly. Continuing anyway - we'll restart later."
  fi
fi

# Check if auth is configured (known bug: wizard can skip this)
AUTH_CHECK=$(openclaw config get models.providers.anthropic 2>/dev/null || echo "")
if [ -z "$AUTH_CHECK" ] || echo "$AUTH_CHECK" | grep -q "undefined"; then
  print_warn "Auth was not configured by the wizard (known bug #16134)."
  print_info "Fixing now with your setup-token..."
  if [ -n "$CLAUDE_SETUP_TOKEN" ]; then
    openclaw config set models.providers.anthropic.authToken "$CLAUDE_SETUP_TOKEN" 2>/dev/null || true
    openclaw config set agents.defaults.model "anthropic/claude-sonnet-4-5" 2>/dev/null || true
    print_success "Auth configured manually"
  else
    print_error "No setup-token available. Run: openclaw configure --section models"
  fi
fi

# --- Set workspace path ---
WORKSPACE=$(openclaw config get agents.defaults.workspace 2>/dev/null || echo "$HOME/clawd")
WORKSPACE="${WORKSPACE:-$HOME/clawd}"
save_env "OPENCLAW_WORKSPACE" "$WORKSPACE"
print_info "Workspace directory: $WORKSPACE"

echo ""
print_success "Phase 0 complete - OpenClaw is installed and running."

# --- Model routing ---
print_step "Configuring model routing..."
echo ""
echo "  By default, your agent uses a cost-efficient model (Sonnet) for everyday"
echo "  tasks and can delegate complex work to a more capable model (Opus)."
echo "  Adding backup API keys ensures the agent keeps working if one provider"
echo "  is rate-limited."
echo ""

# OpenAI fallback
ask "Do you have an OpenAI API key for backup? (y/n)" HAS_OPENAI_KEY "n"
if [ "$HAS_OPENAI_KEY" = "y" ]; then
  ask "OpenAI API key" OPENAI_API_KEY "${OPENAI_API_KEY}" "true"
  save_env "OPENAI_API_KEY" "$OPENAI_API_KEY"
  openclaw config set models.providers.openai.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
  print_success "OpenAI fallback configured"
fi

# Direct Anthropic API key (separate from setup-token)
ask "Do you have a separate Anthropic API key for emergency fallback? (y/n)" HAS_ANTHROPIC_KEY "n"
if [ "$HAS_ANTHROPIC_KEY" = "y" ]; then
  ask "Anthropic API key" ANTHROPIC_API_KEY "${ANTHROPIC_API_KEY}" "true"
  save_env "ANTHROPIC_API_KEY" "$ANTHROPIC_API_KEY"
fi

# Configure model tiers
print_step "Setting model tiers..."

# Coordinator: Sonnet (capable, cost-efficient for routing and simple tasks)
openclaw config set agents.defaults.model "anthropic/claude-sonnet-4-5" 2>/dev/null || true

# Build fallback chain
FALLBACK_CHAIN='["anthropic/claude-haiku-4-5"'
if [ -n "$OPENAI_API_KEY" ]; then
  FALLBACK_CHAIN='["openai/gpt-4.1","anthropic/claude-haiku-4-5"'
fi
FALLBACK_CHAIN="${FALLBACK_CHAIN}]"
openclaw config set agents.defaults.model.fallbacks "$FALLBACK_CHAIN" 2>/dev/null || true

# Heartbeat: cheapest model
openclaw config set agents.defaults.heartbeat.model "anthropic/claude-haiku-4-5" 2>/dev/null || true

# Concurrency limits
openclaw config set agents.defaults.maxConcurrent 4 2>/dev/null || true
openclaw config set agents.defaults.subagents.maxConcurrent 8 2>/dev/null || true

print_success "Model routing configured (Sonnet primary, Haiku heartbeats, fallback chain set)"

# =============================================================================
# PHASE 1 - iMessage Channel via BlueBubbles
# =============================================================================

print_header "Phase 1 - iMessage via BlueBubbles"

echo "  To use iMessage, your agent needs its own Apple ID signed into"
echo "  Messages.app on this Mac. BlueBubbles then bridges between"
echo "  Messages.app and OpenClaw."
echo ""

# --- Apple ID ---
print_step "Step 1: Create a dedicated Apple ID for the bot"
echo ""
echo "  You need a separate Apple ID so the agent has its own iMessage"
echo "  address. This keeps it distinct from your personal account."
echo ""
echo "  ${BOLD}Do this now in your browser:${NC}"
echo "    1. Go to ${CYAN}https://appleid.apple.com/account${NC}"
echo "    2. Create a new account with a fresh email"
echo "       (e.g., yourname+${AGENT_NAME}@gmail.com or a dedicated address)"
echo "    3. For the verification phone number, you can use your own -"
echo "       Apple allows one phone number on multiple Apple IDs for 2FA"
echo "    4. Complete the verification steps"
echo ""
echo "  ${BOLD}Then sign into Messages.app on this Mac:${NC}"
echo "    1. Open Messages.app"
echo "    2. Go to Messages -> Settings -> iMessage"
echo "    3. Sign in with the ${BOLD}bot's Apple ID${NC} (not your personal one)"
echo "    4. Your Mac's system-level iCloud can stay as your personal account"
echo "    5. Send a test iMessage from your phone to the bot's email address"
echo "       to confirm it arrives in Messages.app on this Mac"
echo ""

wait_for_user

# --- BlueBubbles ---
print_step "Step 2: Install and configure BlueBubbles"
echo ""
echo "  BlueBubbles is a macOS app that exposes iMessage as a REST API."
echo "  OpenClaw talks to it over localhost."
echo ""
echo "  ${BOLD}Do this now:${NC}"
echo "    1. Download BlueBubbles from ${CYAN}https://bluebubbles.app${NC}"
echo "    2. Install the .dmg and move it to Applications"
echo "    3. Launch BlueBubbles"
echo "    4. During setup:"
echo "       - It should detect your bot's Apple ID in Messages.app"
echo "       - Enable the ${BOLD}Web/REST API${NC}"
echo "       - Set a strong API password (you'll paste it here next)"
echo "       - Server URL can stay as the default (http://localhost:1234)"
echo "    5. Grant any macOS permissions it requests:"
echo "       - Full Disk Access (to read the Messages database)"
echo "       - Automation (to control Messages.app)"
echo "       These are in System Settings -> Privacy & Security"
echo ""

wait_for_user

ask "BlueBubbles API password" BLUEBUBBLES_PASSWORD "${BLUEBUBBLES_PASSWORD}" "true"
save_env "BLUEBUBBLES_PASSWORD" "$BLUEBUBBLES_PASSWORD"

ask "Your personal iMessage address (email or phone, for the allowlist)" OWNER_IMESSAGE_ADDRESS "${OWNER_IMESSAGE_ADDRESS}"
save_env "OWNER_IMESSAGE_ADDRESS" "$OWNER_IMESSAGE_ADDRESS"

# --- Configure OpenClaw channel ---
print_step "Configuring OpenClaw to use BlueBubbles..."

# Write channel config
openclaw config set channels.bluebubbles.enabled true 2>/dev/null || true
openclaw config set channels.bluebubbles.serverUrl "http://localhost:1234" 2>/dev/null || true
openclaw config set channels.bluebubbles.password "$BLUEBUBBLES_PASSWORD" 2>/dev/null || true
openclaw config set channels.bluebubbles.webhookPath "/bluebubbles-webhook" 2>/dev/null || true
openclaw config set channels.bluebubbles.sendReadReceipts true 2>/dev/null || true
openclaw config set channels.bluebubbles.allowFrom "[\"$OWNER_IMESSAGE_ADDRESS\"]" 2>/dev/null || true

print_success "BlueBubbles channel configured"

# --- Messages.app keepalive ---
print_step "Installing Messages.app keepalive..."
echo ""
echo "  iMessage on always-on Macs can go idle and stop receiving messages."
echo "  This installs a small background task that pokes Messages.app"
echo "  every 5 minutes to keep it responsive."
echo ""

mkdir -p ~/Library/LaunchAgents
cp "$SCRIPT_DIR/system/com.user.poke-messages.plist" ~/Library/LaunchAgents/
launchctl unload ~/Library/LaunchAgents/com.user.poke-messages.plist 2>/dev/null || true
launchctl load ~/Library/LaunchAgents/com.user.poke-messages.plist 2>/dev/null || \
  launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.user.poke-messages.plist 2>/dev/null || \
  print_warn "Couldn't auto-start Messages keepalive - it will start on next login"
print_success "Messages keepalive installed"

# --- Restart and test ---
print_step "Restarting gateway to pick up BlueBubbles config..."
openclaw gateway restart 2>/dev/null || openclaw gateway start 2>/dev/null || true
sleep 5

echo ""
echo "  ${BOLD}Test it now:${NC}"
echo "  Send an iMessage from your phone to your bot's Apple ID email."
echo "  You should get a response within 10-30 seconds."
echo ""

ask "Did you get a response? (y/n)" IMESSAGE_TEST "y"

if [ "$IMESSAGE_TEST" != "y" ]; then
  echo ""
  echo "  ${BOLD}Troubleshooting:${NC}"
  echo ""
  echo "  ${BOLD}1. Check BlueBubbles is running${NC}"
  echo "     - Open BlueBubbles.app - is the server status green?"
  echo "     - Is the REST API enabled and showing port 1234?"
  echo ""
  echo "  ${BOLD}2. Check Messages.app${NC}"
  echo "     - Open Messages -> Settings -> iMessage"
  echo "     - Is the bot's Apple ID signed in and showing as active?"
  echo "     - Did the test message arrive in Messages.app on this Mac?"
  echo "     - If the message didn't arrive: the Apple ID may need to be"
  echo "       verified, or iMessage may need to be toggled off and on."
  echo ""
  echo "  ${BOLD}3. Check macOS permissions${NC}"
  echo "     - System Settings -> Privacy & Security -> Full Disk Access"
  echo "       -> BlueBubbles must be listed and enabled"
  echo "     - System Settings -> Privacy & Security -> Automation"
  echo "       -> BlueBubbles must have access to Messages"
  echo ""
  echo "  ${BOLD}4. Check OpenClaw channel config${NC}"
  echo "     - Run: ${CYAN}openclaw config get channels.bluebubbles${NC}"
  echo "     - Verify password matches what BlueBubbles shows"
  echo "     - Verify serverUrl is http://localhost:1234"
  echo ""
  echo "  ${BOLD}5. Check gateway logs${NC}"
  echo "     - Run: ${CYAN}openclaw logs --tail 20${NC}"
  echo "     - Look for errors mentioning 'bluebubbles' or 'channel'"
  echo ""
  echo "  ${BOLD}6. Restart everything${NC}"
  echo "     - Quit and relaunch BlueBubbles"
  echo "     - Run: ${CYAN}openclaw gateway restart${NC}"
  echo "     - Try sending another test message"
  echo ""
  echo "  You can fix this now or continue setup and come back to it."
  echo "  The rest of the setup doesn't depend on iMessage working yet."
  echo ""
  ask "Continue with setup? (y/n)" CONTINUE_ANYWAY "y"
  if [ "$CONTINUE_ANYWAY" != "y" ]; then
    echo ""
    print_info "Setup paused. Fix iMessage and run ./deploy.sh again."
    print_info "Your progress is saved in .env - the script will skip completed steps."
    exit 0
  fi
fi

print_success "Phase 1 complete - iMessage channel configured."

# --- Contacts ---
echo ""
print_step "Contact list"
echo ""
echo "  By default, only you can message the bot. You can also allow"
echo "  friends to chat with it. They'll get a conversational version"
echo "  of the agent - smart and helpful, but without access to your"
echo "  projects, files, calendar, or private information."
echo ""

# Build allowlist starting with owner
ALLOW_LIST="\"$OWNER_IMESSAGE_ADDRESS\""
CONTACTS_EXTRA=""
CONTACT_COUNT=0

ask "Add friends to the contact list? (y/n)" ADD_FRIENDS "n"

if [ "$ADD_FRIENDS" = "y" ]; then
  FRIEND_NUM=1
  ADD_ANOTHER="y"

  while [ "$ADD_ANOTHER" = "y" ]; do
    echo ""
    echo "  ${BOLD}Friend #${FRIEND_NUM}${NC}"
    ask "Name" FRIEND_NAME ""
    ask "iMessage address (email or phone)" FRIEND_ADDRESS ""
    ask "How do you know them? (brief context)" FRIEND_CONTEXT ""
    ask "Their interests (optional, helps conversation)" FRIEND_INTERESTS ""

    if [ -n "$FRIEND_NAME" ] && [ -n "$FRIEND_ADDRESS" ]; then
      ALLOW_LIST="${ALLOW_LIST},\"${FRIEND_ADDRESS}\""

      # Build CONTACTS.md entry
      CONTACTS_EXTRA="${CONTACTS_EXTRA}
## ${FRIEND_NAME}
- Address: ${FRIEND_ADDRESS}
- Role: friend
- Access: conversation only
- Context: ${FRIEND_CONTEXT}
- Notes: ${FRIEND_INTERESTS}
"
      save_env "FRIEND_${FRIEND_NUM}_NAME" "$FRIEND_NAME"
      save_env "FRIEND_${FRIEND_NUM}_ADDRESS" "$FRIEND_ADDRESS"

      print_success "Added ${FRIEND_NAME} (${FRIEND_ADDRESS})"
      CONTACT_COUNT=$((CONTACT_COUNT + 1))
      FRIEND_NUM=$((FRIEND_NUM + 1))
    fi

    ask "Add another friend? (y/n)" ADD_ANOTHER "n"
  done
fi

save_env "CONTACT_COUNT" "${CONTACT_COUNT}"

# Update allowFrom with full contact list
openclaw config set channels.bluebubbles.allowFrom "[${ALLOW_LIST}]" 2>/dev/null || true

if [ "$CONTACT_COUNT" -gt 0 ]; then
  print_success "Allow list: you + ${CONTACT_COUNT} friend(s)"
else
  print_success "Allow list: owner only"
  print_info "You can add friends later by editing CONTACTS.md and running:"
  print_info "  openclaw config set channels.bluebubbles.allowFrom '[\"addr1\",\"addr2\"]'"
fi

# =============================================================================
# PHASE 2 - Identity & Memory Foundation
# =============================================================================

print_header "Phase 2 - Identity & Memory Foundation"

echo "  Now we'll set up who your agent is and how it remembers things."
echo "  We need some info about you to personalize the workspace files."
echo ""

# --- Collect personal info ---
ask "Your name" OWNER_NAME "${OWNER_NAME}"
save_env "OWNER_NAME" "$OWNER_NAME"

ask "Your location (city, neighborhood)" OWNER_LOCATION "${OWNER_LOCATION}"
save_env "OWNER_LOCATION" "$OWNER_LOCATION"

ask "Your current role / what you do" OWNER_ROLE "${OWNER_ROLE}"
save_env "OWNER_ROLE" "$OWNER_ROLE"

ask "Brief background (education, career, etc.)" OWNER_BACKGROUND "${OWNER_BACKGROUND}"
save_env "OWNER_BACKGROUND" "$OWNER_BACKGROUND"

ask "Key interests (comma-separated)" OWNER_INTERESTS "${OWNER_INTERESTS}"
save_env "OWNER_INTERESTS" "$OWNER_INTERESTS"

ask "Your timezone" OWNER_TIMEZONE "${OWNER_TIMEZONE:-America/New_York}"
save_env "OWNER_TIMEZONE" "$OWNER_TIMEZONE"

# --- Bootstrap ritual choice ---
echo ""
print_step "First-run experience"
echo ""
echo "  When your agent first starts, it can either:"
echo "    ${BOLD}1${NC} - Use the pre-configured identity (SOUL.md + IDENTITY.md as-is)"
echo "    ${BOLD}2${NC} - Run a collaborative bootstrap ritual where you and the agent"
echo "        co-discover the right dynamic through conversation"
echo ""
ask "Choice (1 or 2)" BOOTSTRAP_CHOICE "1"
save_env "BOOTSTRAP_CHOICE" "$BOOTSTRAP_CHOICE"

# --- Hydrate templates ---
print_step "Generating workspace files from templates..."

mkdir -p "$WORKSPACE"
mkdir -p "$WORKSPACE/memory"
mkdir -p "$WORKSPACE/memory/scout"
mkdir -p "$WORKSPACE/memory/salon"
mkdir -p "$WORKSPACE/skills"
mkdir -p "$WORKSPACE/projects"

if [ -n "$MIGRATE_ARCHIVE" ]; then
  print_info "Restoring personal data from backup..."
  bash "$SCRIPT_DIR/scripts/restore.sh" "$MIGRATE_ARCHIVE" "$WORKSPACE"
  print_success "Personal data restored"
else
  # Hydrate each template
  for tmpl in "$SCRIPT_DIR/templates/"*.template; do
    filename=$(basename "$tmpl" .template)

    # Skip BOOTSTRAP.md if user chose pre-configured identity
    if [ "$filename" = "BOOTSTRAP.md" ] && [ "$BOOTSTRAP_CHOICE" != "2" ]; then
      continue
    fi

    # Skip COORDINATOR-SOUL.md - only used if multi-agent is enabled later
    if [ "$filename" = "COORDINATOR-SOUL.md" ]; then
      continue
    fi

    output="$WORKSPACE/$filename"

    if [ -f "$output" ]; then
      print_warn "$filename already exists - skipping (won't overwrite)"
      continue
    fi

    # Escape user input values for safe sed substitution
    e_agent=$(escape_sed "$AGENT_NAME")
    e_owner=$(escape_sed "$OWNER_NAME")
    e_loc=$(escape_sed "$OWNER_LOCATION")
    e_role=$(escape_sed "$OWNER_ROLE")
    e_bg=$(escape_sed "$OWNER_BACKGROUND")
    e_int=$(escape_sed "$OWNER_INTERESTS")
    e_tz=$(escape_sed "$OWNER_TIMEZONE")
    e_ws=$(escape_sed "$WORKSPACE")
    e_obs=$(escape_sed "${OBSIDIAN_VAULT_PATH:-}")
    e_brief=$(escape_sed "${BRIEF_TIME:-07:30}")
    e_imsg=$(escape_sed "${OWNER_IMESSAGE_ADDRESS:-}")

    sed \
      -e "s|\${AGENT_NAME}|${e_agent}|g" \
      -e "s|\${OWNER_NAME}|${e_owner}|g" \
      -e "s|\${OWNER_LOCATION}|${e_loc}|g" \
      -e "s|\${OWNER_ROLE}|${e_role}|g" \
      -e "s|\${OWNER_BACKGROUND}|${e_bg}|g" \
      -e "s|\${OWNER_INTERESTS}|${e_int}|g" \
      -e "s|\${OWNER_TIMEZONE}|${e_tz}|g" \
      -e "s|\${OPENCLAW_WORKSPACE}|${e_ws}|g" \
      -e "s|\${OBSIDIAN_VAULT_PATH}|${e_obs}|g" \
      -e "s|\${BRIEF_TIME}|${e_brief}|g" \
      -e "s|\${OWNER_IMESSAGE_ADDRESS}|${e_imsg}|g" \
      "$tmpl" > "$output"

    print_success "Created $filename"
  done

  # Create operational files (not templates - just empty bootstraps)
  if [ ! -f "$WORKSPACE/activity.log" ]; then
    echo "# Activity Log - $(date +%Y-%m-%d)" > "$WORKSPACE/activity.log"
    print_success "Created activity.log"
  fi

  if [ ! -f "$WORKSPACE/heartbeat-state.json" ]; then
    echo '{}' > "$WORKSPACE/heartbeat-state.json"
    print_success "Created heartbeat-state.json"
  fi

  # Append friend contacts if any were added during setup
  if [ -n "$CONTACTS_EXTRA" ] && [ -f "$WORKSPACE/CONTACTS.md" ]; then
    echo "$CONTACTS_EXTRA" >> "$WORKSPACE/CONTACTS.md"
    print_success "Added friend contacts to CONTACTS.md"
  fi
fi

# --- Memory search config ---
print_step "Configuring memory system..."

echo ""
echo "  Memory search needs an embedding provider to find related notes"
echo "  even when the exact words don't match."
echo ""
echo "  Options:"
echo "    ${BOLD}local${NC}  - No API key needed, runs on-device. Slower first indexing."
echo "    ${BOLD}gemini${NC} - Free, fast. Requires a Google AI Studio key."
echo "    ${BOLD}openai${NC} - Paid (very cheap). Requires an OpenAI key."
echo ""

ask "Embedding provider (local/gemini/openai)" EMBEDDING_PROVIDER "${EMBEDDING_PROVIDER:-local}"
save_env "EMBEDDING_PROVIDER" "$EMBEDDING_PROVIDER"

if [ "$EMBEDDING_PROVIDER" = "gemini" ]; then
  echo ""
  echo "  Get a free Gemini API key:"
  echo "    1. Go to ${CYAN}https://aistudio.google.com/app/apikey${NC}"
  echo "    2. Click 'Create API key'"
  echo "    3. Copy the key"
  echo ""
  ask "Gemini API key" GEMINI_API_KEY "${GEMINI_API_KEY}" "true"
  save_env "GEMINI_API_KEY" "$GEMINI_API_KEY"
elif [ "$EMBEDDING_PROVIDER" = "openai" ]; then
  echo ""
  echo "  Get an OpenAI API key:"
  echo "    1. Go to ${CYAN}https://platform.openai.com/api-keys${NC}"
  echo "    2. Create a new key"
  echo "    3. Copy the key"
  echo "  (Embedding costs are negligible - ~$0.02 per million tokens)"
  echo ""
  ask "OpenAI API key" OPENAI_API_KEY "${OPENAI_API_KEY}" "true"
  save_env "OPENAI_API_KEY" "$OPENAI_API_KEY"
fi

# Apply memory config
openclaw config set agents.defaults.compaction.reserveTokensFloor 20000 2>/dev/null || true
openclaw config set agents.defaults.compaction.memoryFlush.enabled true 2>/dev/null || true
openclaw config set agents.defaults.compaction.memoryFlush.softThresholdTokens 4000 2>/dev/null || true
openclaw config set agents.defaults.memorySearch.enabled true 2>/dev/null || true
openclaw config set agents.defaults.memorySearch.provider "$EMBEDDING_PROVIDER" 2>/dev/null || true
openclaw config set agents.defaults.sessionIndex.enabled true 2>/dev/null || true

if [ "$EMBEDDING_PROVIDER" = "gemini" ] && [ -n "$GEMINI_API_KEY" ]; then
  openclaw config set agents.defaults.memorySearch.model "gemini-embedding-001" 2>/dev/null || true
  openclaw config set agents.defaults.memorySearch.remote.apiKey "$GEMINI_API_KEY" 2>/dev/null || true
elif [ "$EMBEDDING_PROVIDER" = "openai" ] && [ -n "$OPENAI_API_KEY" ]; then
  openclaw config set agents.defaults.memorySearch.model "text-embedding-3-small" 2>/dev/null || true
  openclaw config set agents.defaults.memorySearch.remote.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
fi

print_success "Memory system configured"

# --- Compaction flush ---
print_step "Configuring pre-compaction memory flush..."
openclaw config set agents.defaults.compaction.memoryFlush.prompt \
  "Pre-compaction memory flush. Write durable notes to memory/YYYY-MM-DD.md. Focus on: decisions made (with rationale), new facts about the user, preference changes, project state updates, lessons learned. Use the Decisions Log section of MEMORY.md for any choices made. If nothing worth storing, respond NO_REPLY." \
  2>/dev/null || true
openclaw config set agents.defaults.compaction.memoryFlush.systemPrompt \
  "Extract only what is worth remembering. Prioritize decisions, state changes, and user facts. No filler, no routine exchanges." \
  2>/dev/null || true
print_success "Compaction flush configured"

# --- Context pruning ---
print_step "Configuring context pruning..."
openclaw config set agents.defaults.contextPruning.mode "cache-ttl" 2>/dev/null || true
openclaw config set agents.defaults.contextPruning.ttl "6h" 2>/dev/null || true
openclaw config set agents.defaults.contextPruning.keepLastAssistants 3 2>/dev/null || true
print_success "Context pruning configured (6h TTL, keep last 3 assistant messages)"

# --- Install memory-conventions skill ---
print_step "Installing memory-conventions skill..."
cp -r "$SCRIPT_DIR/skills/memory-conventions" "$WORKSPACE/skills/" 2>/dev/null || true
print_success "Memory conventions skill installed"

# --- Git workspace backup ---
echo ""
print_step "Workspace versioning"
echo ""
echo "  Git backup version-controls your workspace (memory files, identity,"
echo "  daily logs) so you have full history and automatic cloud backup."
echo ""

ask "Set up git versioning for workspace? (y/n)" SETUP_GIT_BACKUP "n"

if [ "$SETUP_GIT_BACKUP" = "y" ]; then
  cd "$WORKSPACE"
  if [ ! -d ".git" ]; then
    git init -q
    cat > .gitignore << 'GITEOF'
*.db
*.db-wal
*.db-shm
.env
credentials*
sessions/
GITEOF
    git add -A
    git commit -q -m "Initial workspace"
    print_success "Git repo initialized in workspace"
  else
    print_info "Git repo already exists in workspace"
  fi

  echo ""
  ask "Private GitHub repo URL for cloud backup (Enter to skip)" GIT_REMOTE_URL ""
  if [ -n "$GIT_REMOTE_URL" ]; then
    git remote remove origin 2>/dev/null || true
    git remote add origin "$GIT_REMOTE_URL"
    git push -u origin main 2>/dev/null || git push -u origin master 2>/dev/null || print_warn "Push failed - you may need to set up SSH keys"
    save_env "GIT_REMOTE_URL" "$GIT_REMOTE_URL"

    # Add nightly cron for auto-backup
    openclaw cron add --name "workspace-git-backup" \
      --schedule "0 2 * * *" \
      --timezone "$OWNER_TIMEZONE" \
      --action "exec cd $WORKSPACE && git add -A && git diff-index --quiet HEAD || git commit -m 'auto-backup \$(date +%Y-%m-%d)' && git push 2>/dev/null || true" \
      2>/dev/null || true
    print_success "Nightly git backup cron registered (2:00 AM)"
  fi
  cd "$SCRIPT_DIR"
fi

# --- Auto-update cron ---
echo ""
print_step "Automatic repo updates"
echo ""
echo "  claw-kit can check GitHub daily for repo changes and auto-apply"
echo "  safe updates (skills and config). If templates changed, it sends"
echo "  you an iMessage to review them manually."
echo ""
echo "  This only works if claw-kit is a git repo with a remote."
echo ""

ask "Enable daily auto-update check? (y/n)" SETUP_AUTO_UPDATE "y"
save_env "SETUP_AUTO_UPDATE" "$SETUP_AUTO_UPDATE"

if [ "$SETUP_AUTO_UPDATE" = "y" ]; then
  chmod +x "$SCRIPT_DIR/scripts/auto-update.sh"
  openclaw cron add --name "claw-kit-auto-update" \
    --schedule "0 3 * * *" \
    --timezone "$OWNER_TIMEZONE" \
    --action "exec bash $SCRIPT_DIR/scripts/auto-update.sh" \
    2>/dev/null || true
  print_success "Auto-update cron registered (3:00 AM daily)"
  print_info "Skills + config applied automatically; template changes notify via iMessage"
fi

echo ""
print_success "Phase 2 complete - agent identity and memory configured."

# =============================================================================
# PHASE 3 - Core Tools
# =============================================================================

print_header "Phase 3 - Core Tools"

# --- Web search ---
print_step "Setting up web search..."
echo ""
echo "  Web search lets your agent look things up online."
echo "  It uses the Brave Search API, which has a free tier."
echo ""
echo "  Get a free API key:"
echo "    1. Go to ${CYAN}https://brave.com/search/api/${NC}"
echo "    2. Sign up and create an API key"
echo "    3. The free tier gives you 2,000 queries/month"
echo ""

ask "Brave Search API key (or press Enter to skip)" BRAVE_SEARCH_API_KEY "${BRAVE_SEARCH_API_KEY}" "true"
save_env "BRAVE_SEARCH_API_KEY" "$BRAVE_SEARCH_API_KEY"

if [ -n "$BRAVE_SEARCH_API_KEY" ]; then
  openclaw config set tools.web.search.provider "brave" 2>/dev/null || true
  openclaw config set tools.web.search.apiKey "$BRAVE_SEARCH_API_KEY" 2>/dev/null || true
  print_success "Web search enabled"
else
  print_warn "Web search skipped - you can add it later in .env"
fi

# --- Browser ---
print_step "Setting up browser control..."
echo ""
echo "  This gives your agent its own Chrome/Chromium instance for"
echo "  browsing, screenshots, and web interaction."
echo ""

if ! command -v chromium &> /dev/null && ! [ -d "/Applications/Chromium.app" ]; then
  echo "  Installing Chromium..."
  brew install --cask chromium 2>/dev/null || print_warn "Chromium install failed - you can install it manually later"
fi

openclaw config set tools.browser.enabled true 2>/dev/null || true
print_success "Browser control enabled"

# --- Exec / file system ---
print_step "Enabling shell and file system access..."
openclaw config set tools.exec.enabled true 2>/dev/null || true
print_success "Shell and file access enabled"

# --- Cron + morning briefing ---
print_step "Setting up cron jobs..."
openclaw config set tools.cron.enabled true 2>/dev/null || true
openclaw config set tools.message.enabled true 2>/dev/null || true

echo ""
echo "  Setting up your morning briefing. This sends you a daily iMessage"
echo "  with weather, calendar, and anything else your HEARTBEAT.md defines."
echo ""

ask "What time should the morning brief arrive? (HH:MM, 24hr)" BRIEF_TIME "07:30"

BRIEF_HOUR=$(echo "$BRIEF_TIME" | cut -d: -f1)
BRIEF_MIN=$(echo "$BRIEF_TIME" | cut -d: -f2)

openclaw cron add --name "morning-brief" --schedule "${BRIEF_MIN} ${BRIEF_HOUR} * * *" --timezone "$OWNER_TIMEZONE" --action heartbeat 2>/dev/null || true
print_success "Morning briefing scheduled for $BRIEF_TIME $OWNER_TIMEZONE"

echo ""
print_success "Phase 3 complete - core tools are ready."

# =============================================================================
# PHASE 4 - Integrations
# =============================================================================

print_header "Phase 4 - Integrations"

echo "  These are optional but powerful. Skip any you don't need right now."
echo ""

# --- Gmail + GCal ---
print_step "Google Workspace (Gmail + Calendar)"
echo ""
echo "  This connects your Gmail and Google Calendar to the agent."
echo "  It requires creating a Google Cloud project with OAuth credentials."
echo ""
echo "  This is the most involved setup step. Want to do it now?"
echo ""

ask "Set up Gmail + Calendar? (y/n)" SETUP_GOOGLE "y"

if [ "$SETUP_GOOGLE" = "y" ]; then
  echo ""
  echo "  ${BOLD}Do this in your browser:${NC}"
  echo ""
  echo "    1. Go to ${CYAN}https://console.cloud.google.com${NC}"
  echo "    2. Create a new project (e.g., 'OpenClaw Agent')"
  echo "    3. In the project, go to 'APIs & Services' -> 'Enable APIs'"
  echo "    4. Search for and enable each of these:"
  echo "       - Gmail API"
  echo "       - Google Calendar API"
  echo "       - Google Drive API (optional, for future use)"
  echo "    5. Go to 'APIs & Services' -> 'Credentials'"
  echo "    6. Click 'Create Credentials' -> 'OAuth client ID'"
  echo "    7. Application type: ${BOLD}Desktop app${NC}"
  echo "    8. Download the credentials JSON file"
  echo "    9. Save it somewhere safe (e.g., ~/.config/openclaw/credentials.json)"
  echo ""

  wait_for_user

  ask "Path to your credentials.json file" GOOGLE_CREDENTIALS_PATH "${GOOGLE_CREDENTIALS_PATH}"
  save_env "GOOGLE_CREDENTIALS_PATH" "$GOOGLE_CREDENTIALS_PATH"

  if [ -f "$GOOGLE_CREDENTIALS_PATH" ]; then
    # Install gog CLI
    print_step "Installing gog (Google Workspace CLI)..."

    if ! command -v go &> /dev/null; then
      brew install go
    fi

    if ! command -v gog &> /dev/null; then
      git clone https://github.com/steipete/gogcli.git /tmp/gog-build 2>/dev/null || true
      cd /tmp/gog-build && make build 2>/dev/null && sudo cp bin/gog /usr/local/bin/ || print_warn "gog build failed - you may need to install manually"
      cd "$SCRIPT_DIR"
    fi

    if command -v gog &> /dev/null; then
      echo ""
      echo "  Now we need to authenticate with Google."
      echo "  This will open a browser window for you to sign in with"
      echo "  the Google account you want the agent to access."
      echo ""
      wait_for_user
      gog auth login --credentials-file "$GOOGLE_CREDENTIALS_PATH" || print_warn "Auth failed - you can retry later with: gog auth login"

      # Install skill
      clawhub install gog 2>/dev/null || print_warn "Couldn't install gog skill from ClawHub - you can install manually"
      print_success "Google Workspace connected"

      # Gmail Pub/Sub for real-time notifications
      echo ""
      echo "  ${BOLD}Gmail Pub/Sub (real-time notifications)${NC}"
      echo ""
      echo "  Instead of polling for new emails, the agent can receive"
      echo "  instant notifications when important mail arrives."
      echo "  This requires a Google Cloud Pub/Sub topic and subscription."
      echo ""
      ask "Set up Gmail Pub/Sub for real-time email notifications? (y/n)" SETUP_GMAIL_PUBSUB "n"

      if [ "$SETUP_GMAIL_PUBSUB" = "y" ]; then
        echo ""
        echo "  ${BOLD}Quick setup:${NC}"
        echo ""
        echo "    1. In Google Cloud Console -> Pub/Sub -> Create Topic"
        echo "       Topic name: openclaw-gmail"
        echo ""
        echo "    2. Add the Gmail service account as a publisher:"
        echo "       gmail-api-push@system.gserviceaccount.com"
        echo "       Role: Pub/Sub Publisher"
        echo ""
        echo "    3. Create a Push Subscription pointing to your webhook URL:"
        echo "       If using Tailscale Funnel: https://your-machine.ts.net/hooks/gmail"
        echo "       If local only, you'll need a tunnel (ngrok, Cloudflare, etc.)"
        echo ""
        echo "    4. In your code or via gcloud CLI, call:"
        echo "       users.watch({ userId: 'me', topicName: 'projects/YOUR_PROJECT/topics/openclaw-gmail' })"
        echo "       This must be refreshed every 7 days (we'll add a cron for this)."
        echo ""
        wait_for_user

        ask "Google Cloud project ID" GCP_PROJECT_ID ""
        if [ -n "$GCP_PROJECT_ID" ]; then
          save_env "GCP_PROJECT_ID" "$GCP_PROJECT_ID"

          # Configure the webhook endpoint
          openclaw config set hooks.enabled true 2>/dev/null || true
          openclaw config set hooks.routes.gmail.match.path "/hooks/gmail" 2>/dev/null || true
          openclaw config set hooks.routes.gmail.action "agent" 2>/dev/null || true
          openclaw config set hooks.routes.gmail.template.message \
            "Gmail notification received. Check for new important emails and summarize anything urgent." \
            2>/dev/null || true
          openclaw config set hooks.routes.gmail.template.channel "imessage" 2>/dev/null || true

          # Add cron to refresh Gmail watch (every 6 days)
          openclaw cron add --json "{
            \"name\": \"gmail-watch-refresh\",
            \"schedule\": \"0 4 */6 * *\",
            \"enabled\": true,
            \"sessionTarget\": \"isolated\",
            \"payload\": {
              \"kind\": \"agentTurn\",
              \"deliver\": false,
              \"message\": \"Refresh Gmail push notification watch. Run: gog gmail watch --project $GCP_PROJECT_ID --topic openclaw-gmail\"
            }
          }" 2>/dev/null || print_warn "Couldn't create Gmail watch refresh cron - add manually"

          print_success "Gmail Pub/Sub configured"
          print_info "You'll need to expose /hooks/gmail via Tailscale Funnel or a tunnel"
        else
          print_warn "No project ID - skipping Gmail Pub/Sub"
        fi
      fi
    fi
  else
    print_warn "credentials.json not found at $GOOGLE_CREDENTIALS_PATH - skipping"
  fi
else
  print_info "Google Workspace skipped - run the deploy script again or set up manually later"
fi

# --- GitHub ---
echo ""
print_step "GitHub integration"
echo ""

ask "Set up GitHub? (y/n)" SETUP_GITHUB "y"

if [ "$SETUP_GITHUB" = "y" ]; then
  if ! command -v gh &> /dev/null; then
    brew install gh
  fi

  echo ""
  echo "  This will open a browser to authenticate with GitHub."
  echo "  Choose HTTPS when prompted."
  echo ""
  wait_for_user

  gh auth login || print_warn "GitHub auth failed - retry with: gh auth login"

  clawhub install github-integration 2>/dev/null || print_warn "Couldn't install GitHub skill from ClawHub"

  if gh auth status &> /dev/null; then
    print_success "GitHub connected"
  fi
else
  print_info "GitHub skipped"
fi

# --- Obsidian ---
echo ""
print_step "Obsidian / notes vault"
echo ""
echo "  If you have an Obsidian vault (or any folder of markdown notes),"
echo "  the agent can search it semantically alongside its own memory."
echo ""

ask "Path to your notes vault (or press Enter to skip)" OBSIDIAN_VAULT_PATH "${OBSIDIAN_VAULT_PATH}"
save_env "OBSIDIAN_VAULT_PATH" "$OBSIDIAN_VAULT_PATH"

if [ -n "$OBSIDIAN_VAULT_PATH" ] && [ -d "$OBSIDIAN_VAULT_PATH" ]; then
  openclaw config set agents.defaults.memorySearch.extraPaths "[\"$OBSIDIAN_VAULT_PATH\"]" 2>/dev/null || true
  print_success "Notes vault indexed: $OBSIDIAN_VAULT_PATH"
elif [ -n "$OBSIDIAN_VAULT_PATH" ]; then
  print_warn "Directory not found: $OBSIDIAN_VAULT_PATH - skipping"
fi

echo ""
print_success "Phase 4 complete - integrations configured."

# --- Webhook receiver ---
echo ""
print_step "Webhook receiver"
echo ""
echo "  Webhooks let external services (GitHub, Sentry, Gmail, Privacy.com)"
echo "  wake up your agent when events happen - no polling needed."
echo "  Requires exposing a webhook URL (Tailscale Funnel, ngrok, or similar)."
echo ""

ask "Enable webhook receiver? (y/n)" SETUP_WEBHOOKS "n"

if [ "$SETUP_WEBHOOKS" = "y" ]; then
  # Generate a secure webhook token
  WEBHOOK_TOKEN=$(openssl rand -hex 32 2>/dev/null || head -c 64 /dev/urandom | od -An -tx1 | tr -d ' \n')
  save_env "WEBHOOK_TOKEN" "$WEBHOOK_TOKEN"

  openclaw config set hooks.enabled true 2>/dev/null || true
  openclaw config set hooks.token "$WEBHOOK_TOKEN" 2>/dev/null || true
  openclaw config set hooks.path "/hooks" 2>/dev/null || true

  # Default route: catch-all that writes to webhook-inbox.jsonl for heartbeat processing
  openclaw config set hooks.routes.default.match.path "/hooks/event" 2>/dev/null || true
  openclaw config set hooks.routes.default.action "agent" 2>/dev/null || true
  openclaw config set hooks.routes.default.wakeMode "next-heartbeat" 2>/dev/null || true
  openclaw config set hooks.routes.default.template.message \
    "New webhook event received. Check webhook-inbox.jsonl and process." \
    2>/dev/null || true
  openclaw config set hooks.routes.default.template.channel "imessage" 2>/dev/null || true

  # GitHub webhook route (if GitHub is set up)
  if [ "$SETUP_GITHUB" = "y" ]; then
    openclaw config set hooks.routes.github.match.path "/hooks/github" 2>/dev/null || true
    openclaw config set hooks.routes.github.action "agent" 2>/dev/null || true
    openclaw config set hooks.routes.github.name "GitHub" 2>/dev/null || true
    openclaw config set hooks.routes.github.template.message \
      "GitHub event: {{body.action}} on {{body.repository.full_name}}. Review and summarize for ${OWNER_NAME} if important." \
      2>/dev/null || true
    openclaw config set hooks.routes.github.template.channel "imessage" 2>/dev/null || true
    print_info "GitHub webhook route added - point your repo webhooks to /hooks/github"
  fi

  print_success "Webhook receiver enabled"
  echo ""
  echo "  ${BOLD}Webhook token:${NC} saved to .env (use as Bearer token or query param)"
  echo "  ${BOLD}Base path:${NC} /hooks"
  echo ""
  echo "  ${BOLD}To expose webhooks:${NC}"
  echo "    Tailscale Funnel: tailscale funnel --bg https+insecure://localhost:18789"
  echo "    Then webhook URL is: https://your-machine.ts.net/hooks/github"
  echo ""
  echo "  ${BOLD}Configured routes:${NC}"
  echo "    /hooks/event   - catch-all (processed during heartbeat)"
  [ "$SETUP_GITHUB" = "y" ] && echo "    /hooks/github  - GitHub events (immediate)"
  [ "$SETUP_GMAIL_PUBSUB" = "y" ] && echo "    /hooks/gmail   - Gmail Pub/Sub (immediate)"
  echo ""
else
  print_info "Webhooks skipped - enable later in openclaw.json"
fi

# --- Community Scout cron ---
echo ""
print_step "Community Scout (daily ecosystem scanning)"
echo ""
echo "  The agent can scan OpenClaw community hubs daily for interesting"
echo "  features, skills, and patterns relevant to your projects."
echo "  It writes findings to memory/scout/ and mentions highlights in the morning brief."
echo ""

ask "Enable daily community scout? (y/n)" SETUP_COMMUNITY_SCOUT "y"
save_env "SETUP_COMMUNITY_SCOUT" "$SETUP_COMMUNITY_SCOUT"

if [ "$SETUP_COMMUNITY_SCOUT" = "y" ]; then
  # Copy skill to workspace
  cp -r "$SCRIPT_DIR/skills/community-scout" "$WORKSPACE/skills/" 2>/dev/null || true

  # Add cron - run once daily at 11 AM (off-peak for the user, good for background work)
  openclaw cron add --json "{
    \"name\": \"community-scout\",
    \"schedule\": \"0 11 * * *\",
    \"timezone\": \"$OWNER_TIMEZONE\",
    \"enabled\": true,
    \"sessionTarget\": \"isolated\",
    \"payload\": {
      \"kind\": \"agentTurn\",
      \"deliver\": false,
      \"message\": \"Run the community scout. Check 2-3 sources from the rotation in skills/community-scout/SKILL.md. Write findings to memory/scout/$(date +%Y-%m-%d).md. If anything is genuinely interesting, include a one-liner in the next message to the user.\"
    }
  }" 2>/dev/null || print_warn "Couldn't create community scout cron - add manually"
  print_success "Community scout scheduled (daily at 11:00 AM)"
else
  print_info "Community scout skipped"
fi

# --- Project Co-Pilot ---
echo ""
print_step "Project Co-Pilot"
echo ""
echo "  Manages your project portfolio - co-plans, tracks progress, leads"
echo "  implementation. Uses PROJECTS.md and per-project plan files."
echo ""

# Always copy the skill - it's passive until PROJECTS.md has entries
cp -r "$SCRIPT_DIR/skills/project-copilot" "$WORKSPACE/skills/" 2>/dev/null || true
print_success "Project co-pilot skill installed"
print_info "Add projects to $WORKSPACE/PROJECTS.md to get started"

# --- Salon (Deep Conversation) ---
echo ""
print_step "Salon - Deep Conversations"
echo ""
echo "  Enables rich, intellectually substantive topic-based conversations."
echo "  Uses the most capable model (Opus) for depth and nuance."
echo "  Topics tracked in TOPICS.md with conversation logs in memory/salon/."
echo ""

# Always copy the skill
cp -r "$SCRIPT_DIR/skills/salon" "$WORKSPACE/skills/" 2>/dev/null || true

# Configure Opus model alias for Salon use
openclaw config set agents.defaults.model.aliases.salon.provider "anthropic" 2>/dev/null || true
openclaw config set agents.defaults.model.aliases.salon.model "claude-opus-4-6" 2>/dev/null || true
print_success "Salon skill installed (uses Opus for deep conversations)"
print_info "Add topics to $WORKSPACE/TOPICS.md to get started"

# --- Text-to-Speech ---
echo ""
print_step "Text-to-Speech (Voice)"
echo ""
echo "  The agent can send audio messages - useful for listening to"
echo "  briefings, Salon conversations, or long-form content."
echo ""
echo "  Providers (choose one):"
echo "    ${BOLD}elevenlabs${NC} - Most natural voices, expressive. ~\$0.30/1K chars."
echo "    ${BOLD}openai${NC}     - Good quality, uses existing key. ~\$0.015/1K chars."
echo "    ${BOLD}edge${NC}       - Free, Microsoft neural voices. Less expressive."
echo "    ${BOLD}skip${NC}       - Don't set up TTS now."
echo ""

ask "TTS provider (elevenlabs/openai/edge/skip)" TTS_PROVIDER "${TTS_PROVIDER:-skip}"
save_env "TTS_PROVIDER" "$TTS_PROVIDER"

if [ "$TTS_PROVIDER" != "skip" ]; then
  # Copy voice skill
  cp -r "$SCRIPT_DIR/skills/voice" "$WORKSPACE/skills/" 2>/dev/null || true

  openclaw config set messages.tts.auto "inbound" 2>/dev/null || true
  openclaw config set messages.tts.provider "$TTS_PROVIDER" 2>/dev/null || true
  openclaw config set messages.tts.maxTextLength 4000 2>/dev/null || true
  openclaw config set messages.tts.timeoutMs 30000 2>/dev/null || true

  if [ "$TTS_PROVIDER" = "elevenlabs" ]; then
    echo ""
    echo "  Get your ElevenLabs API key:"
    echo "    1. Go to ${CYAN}https://elevenlabs.io/app/settings/api-keys${NC}"
    echo "    2. Create or copy your API key"
    echo ""
    ask "ElevenLabs API key" ELEVENLABS_API_KEY "${ELEVENLABS_API_KEY}" "true"
    save_env "ELEVENLABS_API_KEY" "$ELEVENLABS_API_KEY"

    if [ -n "$ELEVENLABS_API_KEY" ]; then
      openclaw config set messages.tts.elevenlabs.apiKey "$ELEVENLABS_API_KEY" 2>/dev/null || true
      openclaw config set messages.tts.elevenlabs.modelId "eleven_v3" 2>/dev/null || true
      openclaw config set messages.tts.elevenlabs.voiceSettings.stability 0.5 2>/dev/null || true
      openclaw config set messages.tts.elevenlabs.voiceSettings.similarityBoost 0.75 2>/dev/null || true
      openclaw config set messages.tts.elevenlabs.voiceSettings.speed 1.0 2>/dev/null || true

      echo ""
      echo "  Voice selection - you can browse voices at https://elevenlabs.io/voice-library"
      echo "  Popular options: Roger, Rachel, Adam, Bella, Antoni"
      echo "  (You can change this later with /tts voice [name])"
      echo ""
      ask "ElevenLabs voice ID (or press Enter for default)" ELEVENLABS_VOICE_ID "${ELEVENLABS_VOICE_ID}"
      if [ -n "$ELEVENLABS_VOICE_ID" ]; then
        openclaw config set messages.tts.elevenlabs.voiceId "$ELEVENLABS_VOICE_ID" 2>/dev/null || true
        save_env "ELEVENLABS_VOICE_ID" "$ELEVENLABS_VOICE_ID"
      fi
    fi

    # Install sag CLI for local playback
    echo ""
    echo "  Installing sag (local TTS CLI)..."
    brew install steipete/tap/sag 2>/dev/null || print_warn "sag install failed - optional, install later with: brew install steipete/tap/sag"

    print_success "ElevenLabs TTS configured"

  elif [ "$TTS_PROVIDER" = "openai" ]; then
    # OpenAI key should already be set from earlier
    if [ -n "$OPENAI_API_KEY" ]; then
      openclaw config set messages.tts.openai.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
    else
      echo ""
      ask "OpenAI API key (for TTS)" OPENAI_API_KEY "${OPENAI_API_KEY}" "true"
      save_env "OPENAI_API_KEY" "$OPENAI_API_KEY"
      openclaw config set messages.tts.openai.apiKey "$OPENAI_API_KEY" 2>/dev/null || true
    fi
    openclaw config set messages.tts.openai.model "gpt-4o-mini-tts" 2>/dev/null || true
    openclaw config set messages.tts.openai.voice "nova" 2>/dev/null || true
    print_success "OpenAI TTS configured"

  elif [ "$TTS_PROVIDER" = "edge" ]; then
    openclaw config set messages.tts.edge.enabled true 2>/dev/null || true
    openclaw config set messages.tts.edge.voice "en-US-MichelleNeural" 2>/dev/null || true
    print_success "Edge TTS configured (free, no API key)"
  fi

  # Enable audio transcription for incoming voice notes
  openclaw config set tools.media.audio.enabled true 2>/dev/null || true
  print_success "Incoming voice note transcription enabled"
else
  print_info "TTS skipped - enable later in openclaw.json or run deploy again"
fi

# =============================================================================
# PHASE 4.5 - Curated Skills
# =============================================================================

print_step "Curated skill installation"
echo ""
echo "  OpenClaw has a skill marketplace (ClawHub) with 5,700+ community skills."
echo "  Most are safe, but ~15% have been flagged as potentially unsafe."
echo "  We'll install a curated set and leave auto-discovery off by default."
echo ""

# Disable auto-discovery for safety
openclaw config set clawhub.enabled false 2>/dev/null || true

echo "  Select skills to install (already installed ones will be skipped):"
echo ""

ask "Install security-audit skill? (y/n)" INSTALL_SECURITY_SKILL "y"
if [ "$INSTALL_SECURITY_SKILL" = "y" ]; then
  clawhub install security-audit 2>/dev/null || print_warn "Couldn't install security-audit skill"
fi

echo ""
ask "Set up agent spending with Privacy.com? (y/n)" SETUP_AGENT_SPENDING "n"

if [ "$SETUP_AGENT_SPENDING" = "y" ]; then
  echo ""
  echo "  This lets your agent monitor API costs and manage spending via Privacy.com"
  echo "  virtual cards. Card numbers never enter the LLM context."
  echo ""
  echo "  ${BOLD}Prerequisites:${NC}"
  echo "    1. A Privacy.com account with API key (https://privacy.com/account)"
  echo "    2. One or more virtual cards created for agent use"
  echo "       (recommended: merchant-locked to console.anthropic.com, \$50/month cap)"
  echo ""

  ask "Privacy.com API key" PRIVACY_API_KEY "" "true"

  if [ -n "$PRIVACY_API_KEY" ]; then
    # Fetch cards to let user pick which ones the agent manages
    echo ""
    print_step "Fetching your Privacy.com cards..."
    CARDS_JSON=$(curl -s "https://api.privacy.com/v1/card?page_size=50" \
      -H "Authorization: api-key $PRIVACY_API_KEY" \
      -H "Accept: application/json" 2>/dev/null)

    if echo "$CARDS_JSON" | grep -q '"data"'; then
      echo ""
      echo "$CARDS_JSON" | node -e "
        const data = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
        (data.data || []).forEach((c, i) => {
          const lock = c.hostname ? ' [locked: ' + c.hostname + ']' : ' [unlocked]';
          const limit = c.spend_limit ? ' \$' + (c.spend_limit/100).toFixed(0) + '/' + (c.spend_limit_duration||'').toLowerCase() : '';
          console.log('    ' + (i+1) + '. ****' + c.last_four + ' - ' + (c.memo || 'unnamed') + lock + limit + ' [' + c.state + ']');
        });
      " 2>/dev/null || echo "    (Could not parse card list - you'll set up manually)"

      echo ""
      echo "  Enter card aliases as: alias=token (comma-separated)"
      echo "  Example: api-anthropic=7ef7d65c-...,api-openai=3ab2f..."
      echo "  Or press Enter to configure manually later."
      echo ""
      ask "Card mappings (or Enter to skip)" CARD_MAPPINGS ""
    fi

    # Create credentials file
    mkdir -p "$HOME/.openclaw/credentials"

    CARDS_OBJ="{}"
    if [ -n "$CARD_MAPPINGS" ]; then
      CARDS_OBJ=$(echo "$CARD_MAPPINGS" | node -e "
        const input = require('fs').readFileSync('/dev/stdin','utf8').trim();
        const cards = {};
        input.split(',').forEach(pair => {
          const [alias, token] = pair.trim().split('=');
          if (alias && token) cards[alias.trim()] = { token: token.trim(), purpose: alias.trim() };
        });
        console.log(JSON.stringify(cards));
      " 2>/dev/null || echo "{}")
    fi

    cat > "$HOME/.openclaw/credentials/spending.json" << CREDEOF
{
  "privacy_api_key": "api-key $PRIVACY_API_KEY",
  "cards": $CARDS_OBJ,
  "approval_required_for": ["unpause", "limit", "create"],
  "alert_threshold_pct": 80
}
CREDEOF
    chmod 600 "$HOME/.openclaw/credentials/spending.json"
    print_success "Spending credentials saved"

    # Install CLI tool
    mkdir -p "$HOME/.openclaw/bin"
    cp "$SCRIPT_DIR/skills/agent-spending/agent-spend.mjs" "$HOME/.openclaw/bin/agent-spend.mjs"
    chmod +x "$HOME/.openclaw/bin/agent-spend.mjs"

    # Create wrapper script
    cat > "$HOME/.openclaw/bin/agent-spend" << 'BINEOF'
#!/bin/bash
exec node "$HOME/.openclaw/bin/agent-spend.mjs" "$@"
BINEOF
    chmod +x "$HOME/.openclaw/bin/agent-spend"

    # Add to PATH if not already there
    if ! echo "$PATH" | grep -q "$HOME/.openclaw/bin"; then
      echo 'export PATH="$HOME/.openclaw/bin:$PATH"' >> "$HOME/.bashrc" 2>/dev/null || true
      echo 'export PATH="$HOME/.openclaw/bin:$PATH"' >> "$HOME/.zshrc" 2>/dev/null || true
      export PATH="$HOME/.openclaw/bin:$PATH"
    fi

    # Install skill to workspace
    cp -r "$SCRIPT_DIR/skills/agent-spending" "$WORKSPACE/skills/" 2>/dev/null || true
    print_success "Agent-spending skill and CLI installed"

    save_env "SETUP_AGENT_SPENDING" "y"
  else
    print_warn "Skipped - no API key provided"
  fi
fi

echo ""
ask "Enable ClawHub auto-discovery? (agent can find/install new skills mid-conversation) (y/n)" ENABLE_CLAWHUB_DISCOVERY "n"
if [ "$ENABLE_CLAWHUB_DISCOVERY" = "y" ]; then
  openclaw config set clawhub.enabled true 2>/dev/null || true
  print_warn "Auto-discovery enabled - review any skills the agent installs"
else
  print_info "Auto-discovery disabled - you can install skills manually with: clawhub install <name>"
fi

# =============================================================================
# PHASE 5 - Multi-Agent Setup (Optional)
# =============================================================================

print_header "Phase 5 - Multi-Agent Setup (Optional)"

echo "  You can set up specialist agents that your primary agent delegates to."
echo "  The coordinator (${AGENT_NAME}) handles routing and simple tasks on a"
echo "  cost-efficient model, while specialists use a more capable model for"
echo "  complex work."
echo ""

ask "Set up specialist agents? (y/n)" SETUP_MULTI_AGENT "n"

if [ "$SETUP_MULTI_AGENT" = "y" ]; then
  echo ""
  echo "  Which specialties? (answer y/n for each)"
  echo ""

  ask "Research agent (web search, browser, document analysis)? (y/n)" AGENT_RESEARCHER "y"
  ask "Coding agent (code generation, debugging, file operations)? (y/n)" AGENT_CODER "y"
  ask "Communications agent (email drafts, message prep, scheduling)? (y/n)" AGENT_COMMS "n"
  ask "Allow dynamic agent creation (coordinator can spawn new types)? (y/n)" AGENT_DYNAMIC "n"

  # Swap coordinator to use COORDINATOR-SOUL.md
  print_step "Configuring coordinator agent..."
  if [ -f "$WORKSPACE/SOUL.md" ]; then
    cp "$WORKSPACE/SOUL.md" "$WORKSPACE/SOUL.md.pre-coordinator"
  fi

  sed \
    -e "s|\${AGENT_NAME}|${AGENT_NAME}|g" \
    -e "s|\${OWNER_NAME}|${OWNER_NAME}|g" \
    "$SCRIPT_DIR/templates/COORDINATOR-SOUL.md.template" > "$WORKSPACE/SOUL.md"

  print_success "Coordinator SOUL.md installed (original backed up as SOUL.md.pre-coordinator)"

  # Install agent-spawner skill
  cp -r "$SCRIPT_DIR/skills/agent-spawner" "$WORKSPACE/skills/" 2>/dev/null || true
  print_success "Agent-spawner skill installed"

  # Sub-agent model (Opus for complex work)
  SUB_AGENT_MODEL="anthropic/claude-opus-4-6"

  AGENTS_LIST="["

  if [ "$AGENT_RESEARCHER" = "y" ]; then
    print_step "Creating researcher agent..."
    RESEARCHER_WORKSPACE="$HOME/.openclaw/workspace-researcher"
    mkdir -p "$RESEARCHER_WORKSPACE"
    cat > "$RESEARCHER_WORKSPACE/SOUL.md" << RESEOF
# Researcher Agent

You are a research specialist. Your job is to gather, analyze, and synthesize
information from the web, documents, and files.

## How you work
- You receive self-contained task briefs from the coordinator
- Execute the research using web search, browser, and file tools
- Return clear, structured findings with sources
- You have no memory of prior conversations - everything you need is in the task brief

## Output format
- Lead with key findings (the answer, not the process)
- Include sources for all claims
- Flag any conflicting information or low-confidence findings
- Keep it concise - the coordinator will relay your findings to the user
RESEOF
    openclaw config set agents.researcher.workspace "$RESEARCHER_WORKSPACE" 2>/dev/null || true
    openclaw config set agents.researcher.model "$SUB_AGENT_MODEL" 2>/dev/null || true
    AGENTS_LIST="${AGENTS_LIST}\"researcher\","
    print_success "Researcher agent configured"
  fi

  if [ "$AGENT_CODER" = "y" ]; then
    print_step "Creating coding agent..."
    CODER_WORKSPACE="$HOME/.openclaw/workspace-coder"
    mkdir -p "$CODER_WORKSPACE"
    cat > "$CODER_WORKSPACE/SOUL.md" << CODEEOF
# Coder Agent

You are a coding specialist. Your job is to write, debug, refactor, and
analyze code.

## How you work
- You receive self-contained task briefs from the coordinator
- Write clean, well-documented code
- Test your work when possible (run scripts, check output)
- Return the code or results along with any relevant notes

## Output format
- Include the complete working code (not snippets)
- Note any assumptions or dependencies
- If you encountered issues, explain what happened and how you resolved them
- Flag anything that needs the user's decision
CODEEOF
    openclaw config set agents.coder.workspace "$CODER_WORKSPACE" 2>/dev/null || true
    openclaw config set agents.coder.model "$SUB_AGENT_MODEL" 2>/dev/null || true
    AGENTS_LIST="${AGENTS_LIST}\"coder\","
    print_success "Coding agent configured"
  fi

  if [ "$AGENT_COMMS" = "y" ]; then
    print_step "Creating communications agent..."
    COMMS_WORKSPACE="$HOME/.openclaw/workspace-comms"
    mkdir -p "$COMMS_WORKSPACE"
    cat > "$COMMS_WORKSPACE/SOUL.md" << COMMSEOF
# Communications Agent

You are a communications specialist. Your job is to draft messages, emails,
and other written communications.

## How you work
- You receive self-contained task briefs from the coordinator
- Draft communications matching the user's voice and intent
- Provide multiple options when tone or approach matters
- Never send anything - return drafts for the user to review

## Output format
- Include a clear subject line for emails
- Note the intended recipient and channel
- If the brief is ambiguous about tone, provide two variants (formal / casual)
- Flag anything sensitive that the user should double-check
COMMSEOF
    openclaw config set agents.comms.workspace "$COMMS_WORKSPACE" 2>/dev/null || true
    openclaw config set agents.comms.model "$SUB_AGENT_MODEL" 2>/dev/null || true
    AGENTS_LIST="${AGENTS_LIST}\"comms\","
    print_success "Communications agent configured"
  fi

  # Close agents list
  AGENTS_LIST="${AGENTS_LIST%,}]"
  openclaw config set agents.defaults.subagents.allowAgents "$AGENTS_LIST" 2>/dev/null || true

  if [ "$AGENT_DYNAMIC" = "y" ]; then
    openclaw config set agents.defaults.subagents.allowAgents '["*"]' 2>/dev/null || true
    print_info "Dynamic agent creation enabled - coordinator can spawn new agent types"
  fi

  print_success "Multi-agent system configured"
else
  print_info "Multi-agent skipped - running as a single agent"
fi

echo ""
print_success "Phase 5 complete."

# =============================================================================
# PHASE 6 - Security Hardening
# =============================================================================

print_header "Phase 6 - Security Hardening"

echo "  Running security checks and applying hardening measures..."
echo ""

# Run openclaw doctor
print_step "Running openclaw doctor..."
openclaw doctor --fix 2>/dev/null || print_warn "openclaw doctor encountered issues - run manually: openclaw doctor"

# File permissions
print_step "Locking down file permissions..."
chmod 700 ~/.openclaw 2>/dev/null || true
chmod 600 ~/.openclaw/openclaw.json 2>/dev/null || true
if [ -d ~/.openclaw/credentials ]; then
  chmod 700 ~/.openclaw/credentials 2>/dev/null || true
fi
print_success "File permissions secured"

# Check gateway binding
print_step "Checking gateway binding..."
GATEWAY_HOST=$(openclaw config get gateway.host 2>/dev/null || echo "")
if [ "$GATEWAY_HOST" = "0.0.0.0" ]; then
  print_warn "Gateway is bound to 0.0.0.0 (all interfaces) - binding to localhost"
  openclaw config set gateway.host "127.0.0.1" 2>/dev/null || true
else
  print_success "Gateway bound to localhost"
fi

# Scan for leaked secrets
print_step "Scanning for leaked secrets..."
LEAKED=$(grep -r "sk-" ~/.openclaw/ 2>/dev/null | grep -v "openclaw.json" | grep -v ".git" | head -5)
if [ -n "$LEAKED" ]; then
  print_warn "Possible leaked secrets found - review these files:"
  echo "$LEAKED" | head -5
else
  print_success "No leaked secrets detected"
fi

# Tool policies for sub-agents
if [ "$SETUP_MULTI_AGENT" = "y" ]; then
  print_step "Configuring sub-agent tool policies..."
  # Sub-agents don't get exec by default - coordinator delegates with specific permissions
  openclaw config set agents.defaults.subagents.tools.exec.requireApproval true 2>/dev/null || true
  print_success "Sub-agent exec requires approval"
fi

echo ""
print_success "Phase 6 complete - security hardened."
print_info "Run 'openclaw security audit --deep' periodically for ongoing checks."

# =============================================================================
# FINAL RESTART & SUMMARY
# =============================================================================

print_header " Setup Complete!"

# Final restart
openclaw gateway restart 2>/dev/null || true
sleep 3

echo "  Your agent ${BOLD}${AGENT_NAME}${NC} is now running on this Mac."
echo ""
echo "  ${BOLD}What's configured:${NC}"
echo "    - iMessage via BlueBubbles (text the bot's Apple ID to chat)"
[ "$CONTACT_COUNT" -gt 0 ] && echo "    - Contacts: you + ${CONTACT_COUNT} friend(s) (see CONTACTS.md)"
echo "    - Memory: native Markdown + hybrid BM25/vector search with decay conventions"
echo "    - Model routing: Sonnet (coordinator), Haiku (heartbeats), with fallback chain"
[ -n "$BRAVE_SEARCH_API_KEY" ] && echo "    - Web search via Brave"
echo "    - Browser control (Chromium)"
echo "    - Shell and file system access"
echo "    - Morning briefing at $BRIEF_TIME"
[ "$SETUP_MULTI_AGENT" = "y" ] && echo "    - Multi-agent: coordinator + specialist sub-agents (Opus)"
[ -n "$SETUP_GOOGLE" ] && [ "$SETUP_GOOGLE" = "y" ] && echo "    - Gmail + Google Calendar"
[ "$SETUP_GMAIL_PUBSUB" = "y" ] && echo "    - Gmail Pub/Sub (real-time email notifications)"
[ -n "$SETUP_GITHUB" ] && [ "$SETUP_GITHUB" = "y" ] && echo "    - GitHub"
[ "$SETUP_WEBHOOKS" = "y" ] && echo "    - Webhook receiver (external event triggers)"
[ -n "$OBSIDIAN_VAULT_PATH" ] && echo "    - Obsidian vault indexed"
[ -n "$GIT_REMOTE_URL" ] && echo "    - Workspace git backup (nightly to $GIT_REMOTE_URL)"
[ "$SETUP_AUTO_UPDATE" = "y" ] && echo "    - Daily auto-update check (3:00 AM - skills+config auto-applied, templates notify)"
[ "$SETUP_AGENT_SPENDING" = "y" ] && echo "    - Agent spending via Privacy.com (agent-spend CLI installed)"
[ "$SETUP_COMMUNITY_SCOUT" = "y" ] && echo "    - Community scout (daily ecosystem scanning at 11 AM)"
echo "    - Project co-pilot (PROJECTS.md + per-project plans)"
echo "    - Salon deep conversations (Opus model, TOPICS.md)"
[ "$TTS_PROVIDER" != "skip" ] && [ -n "$TTS_PROVIDER" ] && echo "    - Text-to-speech via $TTS_PROVIDER"
echo "    - Self-improvement logging (ERR/LRN tags in memory)"
echo "    - Activity log + status board (activity.log, STATUS.md)"
echo ""
echo "  ${BOLD}Useful commands:${NC}"
echo "    openclaw status          - check gateway and channels"
echo "    openclaw logs --tail 50  - view recent logs"
echo "    openclaw doctor          - diagnose issues"
echo "    openclaw cron list       - see scheduled jobs"
echo "    cat $WORKSPACE/STATUS.md - see what the agent is working on"
echo "    tail $WORKSPACE/activity.log - see recent agent actions"
echo "    ./scripts/update.sh      - apply repo changes after git pull"
echo "    ./scripts/backup.sh      - export personal data for machine migration"
echo ""
echo "  ${BOLD}Your personal data lives in:${NC}"
echo "    Workspace: $WORKSPACE"
echo "    Memory:    $WORKSPACE/MEMORY.md + $WORKSPACE/memory/"
echo "    Config:    $ENV_FILE"
echo ""
echo "  ${BOLD}To migrate to another machine:${NC}"
echo "    1. Run: ./scripts/backup.sh"
echo "    2. Transfer the .tar.gz to the new machine"
echo "    3. Clone claw-kit and run: ./deploy.sh --migrate /path/to/backup.tar.gz"
echo ""
echo -e "  ${GREEN}Text your agent and say hello. ${NC}"
echo ""
