'use strict';
// Einstellungen (KI-Anbieter, Modell, Schluessel, Preise, zuletzt verwendete Wuensche).
// Abgelegt als JSON im Benutzerordner der App, nur fuer den Benutzer lesbar (Dateirechte 600).
// Bewusst ohne Schluesselbund (safeStorage): bei selbst gebauten, nur ad hoc signierten Apps aendert sich die
// Signatur mit jedem Build, und macOS wuerde dann bei jedem Update nach dem Schluesselbund-Passwort fragen.

const fs = require('fs');
const path = require('path');

const DEFAULTS = {
  provider: 'openai', // 'openai' | 'gemini' | 'gemini-generate'
  models: {
    openai: 'gpt-image-2.6-sunburst',
    gemini: 'gemini-nano-banana-2.1',
    'gemini-generate': 'gemini-3.1-flash-image'
  },
  keys: {}, // 'openai' | 'gemini' -> Schluessel
  prices: {}, // eigene Preise: Modellname -> { textIn, imageIn, out } in US-Dollar je 1 Mio. Tokens
  recentPrompts: [] // die letzten Wuensche an die KI, neuester zuerst
};

// Listenpreise in US-Dollar je 1 Mio. Tokens (Stand November 2026, Preisangaben der Anbieter)
const DEFAULT_PRICES = {
  'gpt-image-2.6-sunburst': { textIn: 5, imageIn: 8, out: 30 },
  'gemini-nano-banana-2.1': { textIn: 1.5, imageIn: 1.5, out: 30 },
  'gemini-3.1-flash-image': { textIn: 0.5, imageIn: 0.5, out: 60 }
};

const MAX_RECENT = 5;

let file = null;
let data = null;

function init(app) {
  file = path.join(app.getPath('userData'), 'settings.json');
  load();
}

function load() {
  data = JSON.parse(JSON.stringify(DEFAULTS));
  try {
    if (fs.existsSync(file)) {
      const parsed = JSON.parse(fs.readFileSync(file, 'utf8'));
      data.provider = parsed.provider || data.provider;
      data.models = Object.assign({}, data.models, parsed.models || {});
      data.keys = Object.assign({}, parsed.keys || {});
      data.prices = Object.assign({}, parsed.prices || {});
      if (Array.isArray(parsed.recentPrompts)) {
        data.recentPrompts = parsed.recentPrompts.filter((s) => typeof s === 'string' && s.trim()).slice(0, MAX_RECENT);
      }
    }
  } catch (_) { /* defekte Datei ignorieren */ }
}

function save() {
  try {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(data, null, 2), { encoding: 'utf8', mode: 0o600 });
    try { fs.chmodSync(file, 0o600); } catch (_) { /* Windows */ }
  } catch (_) { /* nichts */ }
}

function keyFor(provider) {
  // OpenAI hat einen Schluessel, beide Gemini-Varianten teilen sich einen
  return provider === 'gemini-generate' ? 'gemini' : provider;
}

function mask(k) {
  if (!k) return '';
  if (k.length <= 8) return '••••';
  return k.slice(0, 4) + '••••••••' + k.slice(-4);
}

function priceFor(model) {
  const p = data.prices[model] || DEFAULT_PRICES[model];
  return p ? Object.assign({}, p) : null;
}

// Fuer das Fenster: Schluessel nur maskiert
function getPublic() {
  const out = {
    provider: data.provider,
    models: Object.assign({}, data.models),
    keyMasks: {},
    prices: Object.assign({}, DEFAULT_PRICES, data.prices),
    recentPrompts: data.recentPrompts.slice()
  };
  for (const p of ['openai', 'gemini']) out.keyMasks[p] = mask(data.keys[p]);
  return out;
}

// Fuer KI-Aufrufe im Hauptprozess
function getFull() {
  const provider = data.provider;
  return {
    provider,
    model: data.models[provider],
    apiKey: data.keys[keyFor(provider)] || '',
    prices: priceFor(data.models[provider])
  };
}

function update(patch) {
  const p = patch || {};
  if (p.provider) data.provider = p.provider;
  if (p.models) data.models = Object.assign({}, data.models, p.models);
  if (p.keys) {
    for (const [prov, value] of Object.entries(p.keys)) {
      if (typeof value !== 'string') continue;
      if (value.trim() === '') { delete data.keys[prov]; continue; }
      data.keys[prov] = value.trim();
    }
  }
  if (p.prices) {
    // null = eigene Preise entfernen (dann gelten wieder die Listenpreise)
    for (const [model, value] of Object.entries(p.prices)) {
      if (!model) continue;
      if (!value) { delete data.prices[model]; continue; }
      const clean = {};
      for (const k of ['textIn', 'imageIn', 'out']) {
        const n = Number(value[k]);
        clean[k] = Number.isFinite(n) && n >= 0 ? n : 0;
      }
      data.prices[model] = clean;
    }
  }
  save();
  return getPublic();
}

// Wunsch an die KI merken (neuester zuerst, ohne Doppelte, hoechstens 5)
function addRecentPrompt(prompt) {
  const t = String(prompt || '').trim();
  if (t) {
    const lower = t.toLowerCase();
    data.recentPrompts = [t].concat(data.recentPrompts.filter((s) => s.toLowerCase() !== lower)).slice(0, MAX_RECENT);
    save();
  }
  return data.recentPrompts.slice();
}

module.exports = { init, getPublic, getFull, update, addRecentPrompt };
