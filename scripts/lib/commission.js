// Val Ark — first-boot commissioning (roadmap Phase 1). Shared by scripts/server.js
// (the web wizard) and scripts/valark (console). Builds on lib/auth.js for identity.
//
// Security contract (docs/design/commissioning.md + recovery.md):
//   - An un-commissioned box is claimed with a printed/console CLAIM TOKEN. Setup
//     from the LAN is FAIL-CLOSED: no/most wrong token → refused. The box's own
//     console/localhost is trusted and may commission without a token (physical
//     possession = ownership), which is also what keeps recovery possible.
//   - The token is single-use: consumed when commissioning completes.
//   - Nothing here touches the content/model libraries (config lives in <state>).
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const auth = require('./auth');

function stateDir(dir) { return dir || auth.resolveStateDir(); }
function settingsPath(dir) { return path.join(stateDir(dir), 'settings.json'); }
function claimPath(dir) { return path.join(stateDir(dir), 'claim-token.txt'); }

function readSettings(dir) {
  try { return JSON.parse(fs.readFileSync(settingsPath(dir), 'utf8')); } catch (_) { return {}; }
}
function writeSettings(obj, dir) {
  const d = stateDir(dir);
  fs.mkdirSync(d, { recursive: true });
  const p = settingsPath(d);
  const tmp = p + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, p);
  return p;
}

function isCommissioned(dir) { return !!readSettings(dir).commissionedAt; }

// Change the download profile later (Settings → Downloads & Priorities). Drives the
// librarian's per-bucket curation weights (see catalog.sh _valark_profile).
function setProfile(dir, profile) {
  if (!PROFILES.includes(profile)) return { error: 'Unknown profile.' };
  const s = readSettings(dir);
  s.profile = profile;
  writeSettings(s, dir);
  return { ok: true, profile };
}

// One-time migration for boxes set up BEFORE the wizard existed: record them as
// commissioned so first-boot never hijacks a working Ark. Decided ONCE (at first
// server start, from whether a library already exists) and made sticky — so content
// that appears later (e.g. a LAN download on a genuinely fresh box) can NOT flip an
// un-owned box to "commissioned" and lock its owner out of the wizard.
function grandfather(dir) {
  if (isCommissioned(dir)) return false;
  const s = readSettings(dir);
  s.commissionedAt = new Date().toISOString();
  s.via = 'legacy';
  writeSettings(s, dir);
  return true;
}

// A short, human-typeable claim code (no ambiguous 0/O/1/I) proving possession.
function genToken() {
  const alpha = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const b = crypto.randomBytes(8);
  let s = '';
  for (let i = 0; i < 8; i++) s += alpha[b[i] % alpha.length];
  return s.slice(0, 4) + '-' + s.slice(4);
}
function readClaim(dir) { try { return fs.readFileSync(claimPath(dir), 'utf8').trim(); } catch (_) { return ''; } }
function ensureClaim(dir) {
  if (isCommissioned(dir)) return '';            // an owned box has no claim code
  let t = readClaim(dir);
  if (!t) {
    const d = stateDir(dir);
    fs.mkdirSync(d, { recursive: true });
    t = genToken();
    fs.writeFileSync(claimPath(d), t + '\n', { mode: 0o600 });
  }
  return t;
}
function consumeClaim(dir) { try { fs.unlinkSync(claimPath(dir)); } catch (_) {} }

// Recovery code: the one-time reset code printed on the recovery card at setup. Stored
// (like the claim token) in the 0600 settings file so the card can be reprinted; a LAN
// device that has it can reset a forgotten admin passcode. Longer than the claim code.
function genRecoveryCode() {
  const alpha = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const b = crypto.randomBytes(12);
  let s = '';
  for (let i = 0; i < 12; i++) s += alpha[b[i] % alpha.length];
  return s.slice(0, 4) + '-' + s.slice(4, 8) + '-' + s.slice(8);
}
function readRecovery(dir) { return readSettings(dir).recovery || ''; }
function ensureRecovery(dir) {
  const s = readSettings(dir);
  if (!s.recovery) { s.recovery = genRecoveryCode(); writeSettings(s, dir); }
  return s.recovery;
}
function regenerateRecovery(dir) {
  const s = readSettings(dir);
  s.recovery = genRecoveryCode();
  writeSettings(s, dir);
  return s.recovery;
}
function verifyRecovery(code, dir) {
  const expected = readRecovery(dir);
  if (!expected) return false;
  const a = Buffer.from(String(code || '').toUpperCase().replace(/[\s-]/g, ''));
  const b = Buffer.from(expected.toUpperCase().replace(/[\s-]/g, ''));
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

// Forgot-password: set a new admin passcode. Trusted (localhost/console) may do it
// with no code; from the LAN you must present the recovery code from the card. On
// success the code is ROTATED (single-use) and a fresh session is the caller's to take.
function recoverAdmin(dir, opts, ctx) {
  opts = opts || {}; ctx = ctx || {};
  if (!ctx.trusted && !verifyRecovery(opts.code, dir)) {
    return { error: 'Invalid recovery code. Check the card printed when you set up this box.' };
  }
  const pw = String(opts.password || '');
  if (pw.length < 8) return { error: 'New passcode must be at least 8 characters.' };
  auth.setPassword(pw, 'admin', dir);       // (re)writes a fresh auth.json — heals a corrupt one
  // Heal a corrupt settings.json too (Safe Mode) so recovery actually clears it. A
  // corrupt file can't be parsed to keep old values, so reset to a minimal commissioned
  // state — content is untouched (it lives outside <state>).
  try { JSON.parse(fs.readFileSync(settingsPath(dir), 'utf8')); }
  catch (e) { if (e.code !== 'ENOENT') writeSettings({ name: 'valark', commissionedAt: new Date().toISOString(), via: 'safe-mode-repair' }, dir); }
  const fresh = regenerateRecovery(dir);    // single-use: old code is now dead
  return { ok: true, recovery: fresh };
}

// Public state for the wizard — NEVER leaks the claim token itself.
function state(dir, trusted) {
  const s = readSettings(dir);
  const a = auth.status(dir);
  const commissioned = !!s.commissionedAt;
  return {
    commissioned,
    adminSet: a.adminSet,
    useMode: a.useMode,
    name: s.name || null,
    profile: s.profile || null,
    trusted: !!trusted,
    hasClaim: !commissioned && !!readClaim(dir),
    // From the LAN you must present the claim code; on the box/localhost you don't.
    needsClaim: !commissioned && !trusted && !!readClaim(dir),
  };
}

const PROFILES = ['knowledge', 'ai', 'tools', 'survival', 'balanced'];
const USE_MODES = ['open', 'passworded', 'accounts'];
const MOD_SENS = ['strict', 'balanced', 'lenient'];
// Both actions MOVE a flagged file out of the store — they differ only in the review
// label. There is deliberately no "leave it served while enabled" action (that would let
// an admin defeat enforcement while the Safety card still reports screening as on).
const MOD_ACTIONS = ['block', 'quarantine'];

// On-device content moderation settings (Phase 7). FAIL-CLOSED: an absent OR corrupt
// settings.json resolves to enabled=ON — readSettings() swallows JSON errors and returns
// {}, so the default must be ON, never a silent off (same class as the Safe-Mode useMode
// fix). Only an explicit `enabled:false` turns screening off.
function getModeration(dir) {
  const m = readSettings(dir).moderation;
  const o = (m && typeof m === 'object') ? m : {};
  return {
    enabled: o.enabled === false ? false : true,           // default + fail-closed ON
    sensitivity: MOD_SENS.includes(o.sensitivity) ? o.sensitivity : 'balanced',
    surfaces: Array.isArray(o.surfaces) ? o.surfaces.filter(x => typeof x === 'string') : ['forum'],
    action: MOD_ACTIONS.includes(o.action) ? o.action : 'block',
  };
}
function setModeration(dir, opts) {
  opts = opts || {};
  const m = getModeration(dir);
  if (typeof opts.enabled === 'boolean') m.enabled = opts.enabled;
  if (MOD_SENS.includes(opts.sensitivity)) m.sensitivity = opts.sensitivity;
  if (MOD_ACTIONS.includes(opts.action)) m.action = opts.action;
  if (Array.isArray(opts.surfaces)) m.surfaces = opts.surfaces.filter(x => typeof x === 'string');
  const s = readSettings(dir);
  s.moderation = m;
  writeSettings(s, dir);
  return { ok: true, moderation: m };
}

// Who may start downloads and requests: 'anyone' (default, every box set up
// before this setting keeps working as it did) lets anyone the Use Mode lets in start a
// download, a mirror or a per-item request; 'admin' keeps reading and downloading what is
// already here open but makes everything that fetches new bytes (and so can evict
// lower-priority content) admin-only. An operator override (VALARK_REQUESTS, passed in by
// the caller from the environment or .env) wins over the saved choice and locks the toggle.
const REQUEST_POLICIES = ['anyone', 'admin'];
function getRequests(dir, override) {
  const o = String(override || '').trim().toLowerCase();
  if (REQUEST_POLICIES.includes(o)) return { requests: o, locked: true };
  const v = readSettings(dir).requests;
  return { requests: REQUEST_POLICIES.includes(v) ? v : 'anyone', locked: false };
}
function setRequests(dir, value) {
  if (!REQUEST_POLICIES.includes(value)) return { error: 'Requests must be "anyone" or "admin".' };
  const s = readSettings(dir);
  s.requests = value;
  writeSettings(s, dir);
  return { ok: true, requests: value };
}

// Complete first-boot setup. Fail-closed on the claim token unless the caller is the
// trusted box/localhost. `ctx.trusted` comes from the server's isLocalhost(req).
function commission(dir, opts, ctx) {
  opts = opts || {}; ctx = ctx || {};
  if (isCommissioned(dir)) return { error: 'This Val Ark is already set up.' };

  const trusted = !!ctx.trusted;
  if (!trusted) {
    const expected = readClaim(dir);
    const given = String(opts.token || '').toUpperCase().replace(/[\s-]/g, '');
    if (!expected || given !== expected.toUpperCase().replace(/[\s-]/g, '')) {
      return { error: 'Invalid or missing claim code. Find it on the box’s screen or label.' };
    }
  }

  const name = (String(opts.name || 'valark').trim().slice(0, 40).replace(/[^A-Za-z0-9 _-]/g, '') || 'valark');
  const profile = PROFILES.includes(opts.profile) ? opts.profile : 'balanced';
  const useMode = USE_MODES.includes(opts.useMode) ? opts.useMode : 'open';

  // Admin passcode is OPTIONAL (Jordan can skip; localhost still administers).
  const pwGiven = opts.password != null && String(opts.password).length > 0;
  if (pwGiven && String(opts.password).length < 8) return { error: 'Passcode must be at least 8 characters.' };
  // A gated mode with no passcode would lock every LAN visitor out (the admin passcode
  // is the only sign-in today), so refuse it before anything is written (#303).
  if (useMode !== 'open' && !pwGiven && !auth.status(dir).adminSet) {
    return { error: 'Set an admin passcode to make this box private, or choose Open.' };
  }
  if (pwGiven) auth.setPassword(String(opts.password), 'admin', dir);
  if (useMode !== 'open') auth.setUseMode(useMode, dir);

  const s = readSettings(dir);
  s.name = name;
  s.profile = profile;
  s.emphasis = opts.emphasis || profile;
  s.commissionedAt = new Date().toISOString();
  s.recovery = s.recovery || genRecoveryCode();   // the one-time code for the recovery card
  writeSettings(s, dir);
  consumeClaim(dir);
  return { ok: true, commissioned: true, name, profile, useMode, adminSet: auth.status(dir).adminSet, recovery: s.recovery };
}

// Config health → Safe Mode. readSettings/readStore SWALLOW JSON errors and return
// defaults, which would silently treat a box with a CORRUPT config as un-set. So check
// explicitly: a MISSING file is fine (a fresh box), but a PRESENT-but-unparseable one
// trips Safe Mode — the box still boots, but into a recovery-only state.
function configHealth(dir) {
  const reasons = [];
  const files = [['settings.json', settingsPath(dir)], ['auth.json', path.join(stateDir(dir), 'auth.json')]];
  for (const [name, p] of files) {
    let raw;
    try { raw = fs.readFileSync(p, 'utf8'); }
    catch (e) { if (e.code === 'ENOENT') continue; reasons.push(name + ' is unreadable'); continue; }
    try { JSON.parse(raw); } catch (_) { reasons.push(name + ' is corrupt'); }
  }
  return { safeMode: reasons.length > 0, reasons };
}

// The box name as a DNS label for <label>.local (#306). One rule, mirrored by
// lib/mdns.sh to_label() and the wizard's _mdnsLabel(): lower case, spaces and
// underscores become '-', anything else outside [a-z0-9-] is dropped, repeated '-'
// squeezed, no leading/trailing '-', at most 63 characters; empty -> 'valark'.
function mdnsLabel(name) {
  const l = String(name || '').toLowerCase().replace(/[ _]/g, '-').replace(/[^a-z0-9-]/g, '')
    .replace(/-+/g, '-').replace(/^-+|-+$/g, '').slice(0, 63).replace(/-+$/, '');
  return l || 'valark';
}

module.exports = { state, commission, mdnsLabel, isCommissioned, ensureClaim, readClaim, consumeClaim, readSettings, writeSettings, PROFILES,
  ensureRecovery, readRecovery, regenerateRecovery, verifyRecovery, recoverAdmin, grandfather, configHealth, setProfile,
  getModeration, setModeration, getRequests, setRequests, REQUEST_POLICIES };

// ---- CLI mode (invoked by scripts/valark) ------------------------------------
if (require.main === module) {
  const cmd = process.argv[2];
  const emit = (o) => process.stdout.write(JSON.stringify(o) + '\n');
  try {
    switch (cmd) {
      case 'claim':  emit({ claim: ensureClaim(), commissioned: isCommissioned() }); break;
      case 'status': emit(state(undefined, true)); break;
      case 'moderation': emit(getModeration()); break;   // fail-closed settings for the loop sweep
      default: process.stderr.write('unknown commission command: ' + cmd + '\n'); process.exit(2);
    }
  } catch (e) { emit({ ok: false, error: e.message }); process.exit(1); }
}
