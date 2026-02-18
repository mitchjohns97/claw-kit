#!/usr/bin/env node

// agent-spend — Privacy.com CLI for OpenClaw agent spending
//
// Reads credentials from ~/.openclaw/credentials/spending.json
// Outputs structured JSON for the agent to interpret
// NEVER outputs card numbers, CVVs, or raw API keys

import { readFileSync, writeFileSync, mkdirSync, readdirSync, unlinkSync, existsSync } from 'fs';
import { join } from 'path';
import { randomBytes } from 'crypto';

// --- Config ---
const CRED_PATH = join(process.env.HOME, '.openclaw', 'credentials', 'spending.json');
const PENDING_DIR = '/tmp/agent-spend-pending';
const PENDING_TTL_MS = 60 * 60 * 1000; // 1 hour
const API_BASE = 'https://api.privacy.com/v1';

// --- Helpers ---
function loadCredentials() {
  try {
    return JSON.parse(readFileSync(CRED_PATH, 'utf-8'));
  } catch (e) {
    console.log(JSON.stringify({
      error: 'credentials_missing',
      message: 'Cannot read spending credentials. Run setup steps in SKILL.md.'
    }));
    process.exit(1);
  }
}

async function apiCall(method, path, creds, body = null) {
  const opts = {
    method,
    headers: {
      'Authorization': creds.privacy_api_key,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    },
  };
  if (body) opts.body = JSON.stringify(body);

  const res = await fetch(`${API_BASE}${path}`, opts);
  if (!res.ok) {
    const text = await res.text();
    return { error: `API ${res.status}`, detail: text };
  }
  return res.json();
}

function aliasToToken(creds, alias) {
  const card = creds.cards?.[alias];
  if (!card) {
    console.log(JSON.stringify({
      error: 'unknown_card',
      message: `No card with alias "${alias}". Known aliases: ${Object.keys(creds.cards || {}).join(', ')}`
    }));
    process.exit(1);
  }
  return card.token;
}

function requiresApproval(creds, action) {
  const actions = creds.approval_required_for || ['unpause', 'limit', 'create'];
  return actions.includes(action);
}

function savePending(action, details) {
  mkdirSync(PENDING_DIR, { recursive: true, mode: 0o700 });
  const id = randomBytes(6).toString('hex');
  const pending = { id, action, details, created: Date.now() };
  writeFileSync(join(PENDING_DIR, `${id}.json`), JSON.stringify(pending), { mode: 0o600 });
  return id;
}

function loadPending(id) {
  const path = join(PENDING_DIR, `${id}.json`);
  if (!existsSync(path)) return null;
  const pending = JSON.parse(readFileSync(path, 'utf-8'));
  if (Date.now() - pending.created > PENDING_TTL_MS) {
    unlinkSync(path);
    return null;
  }
  return pending;
}

function clearPending(id) {
  const path = join(PENDING_DIR, `${id}.json`);
  if (existsSync(path)) unlinkSync(path);
}

function cleanExpiredPending() {
  if (!existsSync(PENDING_DIR)) return;
  for (const f of readdirSync(PENDING_DIR)) {
    try {
      const p = JSON.parse(readFileSync(join(PENDING_DIR, f), 'utf-8'));
      if (Date.now() - p.created > PENDING_TTL_MS) unlinkSync(join(PENDING_DIR, f));
    } catch { /* ignore */ }
  }
}

function centsToDollars(cents) {
  return (cents / 100).toFixed(2);
}

// --- Commands ---

async function cmdCards(creds) {
  const data = await apiCall('GET', '/card?page_size=100', creds);
  if (data.error) return console.log(JSON.stringify(data));

  const knownTokens = new Set(Object.values(creds.cards || {}).map(c => c.token));
  const agentCards = (data.data || []).filter(c => knownTokens.has(c.token));

  // Build alias lookup
  const tokenToAlias = {};
  for (const [alias, info] of Object.entries(creds.cards || {})) {
    tokenToAlias[info.token] = alias;
  }

  const cards = agentCards.map(c => ({
    alias: tokenToAlias[c.token] || 'unknown',
    last_four: c.last_four,
    state: c.state,
    type: c.type,
    hostname: c.hostname || null,
    spend_limit_dollars: centsToDollars(c.spend_limit || 0),
    duration: c.spend_limit_duration || 'UNKNOWN',
    memo: c.memo,
    purpose: creds.cards[tokenToAlias[c.token]]?.purpose || null,
  }));

  console.log(JSON.stringify({ cards }, null, 2));
}

async function cmdTransactions(creds, cardAlias, days) {
  let path = '/transaction?page_size=50';

  if (cardAlias) {
    const token = aliasToToken(creds, cardAlias);
    path += `&card_token=${token}`;
  }

  if (days) {
    const begin = new Date();
    begin.setDate(begin.getDate() - days);
    path += `&begin=${begin.toISOString().split('T')[0]}`;
  }

  const data = await apiCall('GET', path, creds);
  if (data.error) return console.log(JSON.stringify(data));

  // Build alias lookup
  const tokenToAlias = {};
  for (const [alias, info] of Object.entries(creds.cards || {})) {
    tokenToAlias[info.token] = alias;
  }

  const knownTokens = new Set(Object.values(creds.cards || {}).map(c => c.token));
  const txns = (data.data || [])
    .filter(t => knownTokens.has(t.card_token))
    .map(t => ({
      card_alias: tokenToAlias[t.card_token] || 'unknown',
      amount_dollars: centsToDollars(t.amount || 0),
      merchant: t.merchant?.descriptor || t.merchant?.city || 'unknown',
      status: t.status,
      created: t.created,
    }));

  console.log(JSON.stringify({ transactions: txns, count: txns.length }, null, 2));
}

async function cmdSummary(creds) {
  // Get all cards
  const cardData = await apiCall('GET', '/card?page_size=100', creds);
  if (cardData.error) return console.log(JSON.stringify(cardData));

  const knownTokens = new Set(Object.values(creds.cards || {}).map(c => c.token));
  const agentCards = (cardData.data || []).filter(c => knownTokens.has(c.token));

  const tokenToAlias = {};
  for (const [alias, info] of Object.entries(creds.cards || {})) {
    tokenToAlias[info.token] = alias;
  }

  // Get this month's transactions
  const now = new Date();
  const monthStart = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-01`;
  const txnData = await apiCall('GET', `/transaction?page_size=200&begin=${monthStart}`, creds);

  let totalSpentCents = 0;
  const cardSpend = {};

  if (!txnData.error) {
    for (const t of (txnData.data || [])) {
      if (!knownTokens.has(t.card_token)) continue;
      if (t.status === 'DECLINED') continue;
      const amt = Math.abs(t.amount || 0);
      totalSpentCents += amt;
      const alias = tokenToAlias[t.card_token] || 'unknown';
      cardSpend[alias] = (cardSpend[alias] || 0) + amt;
    }
  }

  let totalLimitCents = 0;
  const alerts = [];
  const threshold = creds.alert_threshold_pct || 80;

  for (const c of agentCards) {
    const alias = tokenToAlias[c.token];
    const limit = c.spend_limit || 0;
    totalLimitCents += limit;
    const spent = cardSpend[alias] || 0;
    if (limit > 0) {
      const pct = Math.round((spent / limit) * 100);
      if (pct >= threshold) {
        alerts.push(`${alias} at ${pct}% of ${c.spend_limit_duration?.toLowerCase()} limit ($${centsToDollars(spent)}/$${centsToDollars(limit)})`);
      }
    }
  }

  const summary = {
    period: `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`,
    total_spent_dollars: centsToDollars(totalSpentCents),
    total_limit_dollars: centsToDollars(totalLimitCents),
    cards_active: agentCards.filter(c => c.state === 'OPEN').length,
    cards_paused: agentCards.filter(c => c.state === 'PAUSED').length,
    per_card: Object.entries(cardSpend).map(([alias, cents]) => ({
      alias,
      spent_dollars: centsToDollars(cents),
    })),
  };

  if (alerts.length > 0) summary.alerts = alerts;

  console.log(JSON.stringify(summary, null, 2));
}

async function cmdPause(creds, alias) {
  const token = aliasToToken(creds, alias);
  const result = await apiCall('PATCH', `/cards/${token}`, creds, { state: 'PAUSED' });
  if (result.error) return console.log(JSON.stringify(result));
  console.log(JSON.stringify({ action: 'pause', card: alias, result: 'paused' }));
}

async function cmdUnpause(creds, alias) {
  if (requiresApproval(creds, 'unpause')) {
    const id = savePending('unpause', { alias });
    console.log(JSON.stringify({
      action: 'unpause', card: alias,
      status: 'pending_approval', approval_id: id,
      message: `Unpause card "${alias}"? Reply to confirm.`
    }));
    return;
  }
  const token = aliasToToken(creds, alias);
  const result = await apiCall('PATCH', `/cards/${token}`, creds, { state: 'OPEN' });
  if (result.error) return console.log(JSON.stringify(result));
  console.log(JSON.stringify({ action: 'unpause', card: alias, result: 'unpaused' }));
}

async function cmdLimit(creds, alias, dollars) {
  const cents = Math.round(dollars * 100);
  if (requiresApproval(creds, 'limit')) {
    const id = savePending('limit', { alias, cents });
    console.log(JSON.stringify({
      action: 'limit', card: alias,
      requested_limit_dollars: dollars,
      status: 'pending_approval', approval_id: id,
      message: `Change spend limit on "${alias}" to $${dollars}? Reply to confirm.`
    }));
    return;
  }
  await executeLimit(creds, alias, cents);
}

async function executeLimit(creds, alias, cents) {
  const token = aliasToToken(creds, alias);
  const result = await apiCall('PATCH', `/cards/${token}`, creds, { spend_limit: cents });
  if (result.error) return console.log(JSON.stringify(result));
  console.log(JSON.stringify({
    action: 'limit', card: alias,
    result: 'updated', new_limit_dollars: centsToDollars(cents)
  }));
}

async function cmdCreate(creds, alias, merchant, limitDollars, duration) {
  const cents = Math.round(limitDollars * 100);
  const cardType = merchant ? 'MERCHANT_LOCKED' : 'SINGLE_USE';

  if (requiresApproval(creds, 'create')) {
    const id = savePending('create', { alias, merchant, cents, duration, cardType });
    console.log(JSON.stringify({
      action: 'create', alias,
      merchant: merchant || 'any (single-use)',
      limit_dollars: limitDollars, duration,
      status: 'pending_approval', approval_id: id,
      message: `Create new card "${alias}" (${merchant || 'single-use'}, $${limitDollars}/${duration})? Reply to confirm.`
    }));
    return;
  }
  await executeCreate(creds, alias, merchant, cents, duration, cardType);
}

async function executeCreate(creds, alias, merchant, cents, duration, cardType) {
  const body = {
    type: cardType,
    memo: alias,
    spend_limit: cents,
    spend_limit_duration: duration.toUpperCase(),
    state: 'OPEN',
  };
  // Note: merchant lock is set by hostname after creation in some API versions,
  // or may be handled differently. Check Privacy.com docs for current behavior.

  const result = await apiCall('POST', '/cards', creds, body);
  if (result.error) return console.log(JSON.stringify(result));

  // Save the new card to credentials
  try {
    const credData = JSON.parse(readFileSync(CRED_PATH, 'utf-8'));
    credData.cards[alias] = { token: result.token, purpose: `${merchant || 'general'}` };
    writeFileSync(CRED_PATH, JSON.stringify(credData, null, 2), { mode: 0o600 });
  } catch (e) {
    // Non-fatal — card was created but alias wasn't saved
  }

  console.log(JSON.stringify({
    action: 'create', alias,
    result: 'created',
    last_four: result.last_four,
    limit_dollars: centsToDollars(cents),
    duration,
  }));
}

async function cmdConfirm(creds, approvalId) {
  const pending = loadPending(approvalId);
  if (!pending) {
    console.log(JSON.stringify({
      error: 'approval_expired',
      message: 'Approval request not found or expired (1 hour TTL).'
    }));
    return;
  }

  const { action, details } = pending;
  clearPending(approvalId);

  switch (action) {
    case 'unpause': {
      const token = aliasToToken(creds, details.alias);
      const result = await apiCall('PATCH', `/cards/${token}`, creds, { state: 'OPEN' });
      if (result.error) return console.log(JSON.stringify(result));
      console.log(JSON.stringify({ action: 'unpause', card: details.alias, result: 'unpaused' }));
      break;
    }
    case 'limit':
      await executeLimit(creds, details.alias, details.cents);
      break;
    case 'create':
      await executeCreate(creds, details.alias, details.merchant, details.cents, details.duration, details.cardType);
      break;
    default:
      console.log(JSON.stringify({ error: 'unknown_action', action }));
  }
}

async function cmdCancel(approvalId) {
  clearPending(approvalId);
  console.log(JSON.stringify({ action: 'cancel', approval_id: approvalId, result: 'cancelled' }));
}

// --- Main ---
async function main() {
  cleanExpiredPending();

  const args = process.argv.slice(2);
  const cmd = args[0];

  if (!cmd || cmd === '--help' || cmd === '-h') {
    console.log(JSON.stringify({
      usage: 'agent-spend <command> [options]',
      commands: {
        cards: 'List agent cards with status and spend limits',
        transactions: 'List recent transactions [--card <alias>] [--days N]',
        summary: 'Monthly spending summary across all agent cards',
        pause: 'Pause a card: agent-spend pause <alias>',
        unpause: 'Unpause a card (may require approval): agent-spend unpause <alias>',
        limit: 'Change spend limit (may require approval): agent-spend limit <alias> <dollars>',
        create: 'Create new card (requires approval): agent-spend create <alias> --merchant <domain> --limit <dollars> --duration monthly',
        confirm: 'Confirm a pending action: agent-spend confirm <approval_id>',
        cancel: 'Cancel a pending action: agent-spend cancel <approval_id>',
      }
    }, null, 2));
    return;
  }

  const creds = (cmd !== 'cancel' && cmd !== '--help') ? loadCredentials() : null;

  switch (cmd) {
    case 'cards':
      await cmdCards(creds);
      break;

    case 'transactions': {
      let card = null, days = 30;
      for (let i = 1; i < args.length; i++) {
        if (args[i] === '--card' && args[i + 1]) { card = args[++i]; }
        else if (args[i] === '--days' && args[i + 1]) { days = parseInt(args[++i]); }
      }
      await cmdTransactions(creds, card, days);
      break;
    }

    case 'summary':
      await cmdSummary(creds);
      break;

    case 'pause':
      if (!args[1]) { console.log(JSON.stringify({ error: 'missing_alias', message: 'Usage: agent-spend pause <alias>' })); return; }
      await cmdPause(creds, args[1]);
      break;

    case 'unpause':
      if (!args[1]) { console.log(JSON.stringify({ error: 'missing_alias', message: 'Usage: agent-spend unpause <alias>' })); return; }
      await cmdUnpause(creds, args[1]);
      break;

    case 'limit':
      if (!args[1] || !args[2]) { console.log(JSON.stringify({ error: 'missing_args', message: 'Usage: agent-spend limit <alias> <dollars>' })); return; }
      await cmdLimit(creds, args[1], parseFloat(args[2]));
      break;

    case 'create': {
      if (!args[1]) { console.log(JSON.stringify({ error: 'missing_alias', message: 'Usage: agent-spend create <alias> --merchant <domain> --limit <dollars> --duration monthly' })); return; }
      let merchant = null, limitDollars = 25, duration = 'MONTHLY';
      for (let i = 2; i < args.length; i++) {
        if (args[i] === '--merchant' && args[i + 1]) { merchant = args[++i]; }
        else if (args[i] === '--limit' && args[i + 1]) { limitDollars = parseFloat(args[++i]); }
        else if (args[i] === '--duration' && args[i + 1]) { duration = args[++i]; }
      }
      await cmdCreate(creds, args[1], merchant, limitDollars, duration);
      break;
    }

    case 'confirm':
      if (!args[1]) { console.log(JSON.stringify({ error: 'missing_id', message: 'Usage: agent-spend confirm <approval_id>' })); return; }
      await cmdConfirm(creds, args[1]);
      break;

    case 'cancel':
      if (!args[1]) { console.log(JSON.stringify({ error: 'missing_id', message: 'Usage: agent-spend cancel <approval_id>' })); return; }
      await cmdCancel(args[1]);
      break;

    default:
      console.log(JSON.stringify({ error: 'unknown_command', command: cmd }));
  }
}

main().catch(e => {
  console.log(JSON.stringify({ error: 'unexpected', message: e.message }));
  process.exit(1);
});
