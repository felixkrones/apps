'use strict';
// KI-Bildbearbeitung: Bild + Wunsch in Worten hinein, bearbeitetes Bild heraus.
// Unterstuetzt OpenAI (Images API), Google Gemini (Interactions API) und Gemini (generateContent).
// Alle Aufrufe laufen im Hauptprozess, damit kein CORS-Problem entsteht und der Schluessel das Fenster nie erreicht.

const TIMEOUT_MS = 180000;

function parseDataUrl(dataUrl) {
  const m = /^data:([^;]+);base64,(.*)$/s.exec(dataUrl || '');
  if (!m) throw new Error('Ungültige Bilddaten');
  return { mime: m[1], base64: m[2] };
}

function wrapPrompt(prompt) {
  return 'Edit this image as described below. Keep the composition, people, objects and everything else exactly as they are; change only what is requested. Return the edited image.\n\nRequest: ' + prompt.trim();
}

async function fetchWithTimeout(url, options) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
  try {
    return await fetch(url, Object.assign({}, options, { signal: controller.signal }));
  } catch (err) {
    if (err && err.name === 'AbortError') throw new Error('Zeitüberschreitung: Der Dienst hat nicht rechtzeitig geantwortet.');
    throw new Error('Keine Verbindung zum Dienst: ' + (err.message || err));
  } finally {
    clearTimeout(timer);
  }
}

async function readJsonOrText(res) {
  const text = await res.text();
  try { return { json: JSON.parse(text), text }; } catch (_) { return { json: null, text }; }
}

function apiError(res, body) {
  const j = body.json;
  let msg = '';
  if (j && j.error) msg = j.error.message || j.error.status || JSON.stringify(j.error);
  else if (j && j.message) msg = j.message;
  else msg = (body.text || '').slice(0, 400);
  return new Error('Der Dienst meldet einen Fehler (' + res.status + '): ' + msg);
}

// Sucht im Antwort-JSON rekursiv nach dem ersten Base64-Bild
function findImage(node, depth) {
  if (depth > 12 || node === null || typeof node !== 'object') return null;
  if (Array.isArray(node)) {
    for (const item of node) {
      const r = findImage(item, depth + 1);
      if (r) return r;
    }
    return null;
  }
  if (typeof node.b64_json === 'string' && node.b64_json.length > 200) {
    return { base64: node.b64_json, mime: node.mime_type || node.mimeType || 'image/png' };
  }
  const mime = node.mime_type || node.mimeType;
  if (typeof node.data === 'string' && node.data.length > 200 && typeof mime === 'string' && mime.startsWith('image/')) {
    return { base64: node.data, mime };
  }
  if (node.inlineData && typeof node.inlineData.data === 'string') {
    return { base64: node.inlineData.data, mime: node.inlineData.mimeType || 'image/png' };
  }
  if (node.inline_data && typeof node.inline_data.data === 'string') {
    return { base64: node.inline_data.data, mime: node.inline_data.mime_type || 'image/png' };
  }
  for (const key of Object.keys(node)) {
    const r = findImage(node[key], depth + 1);
    if (r) return r;
  }
  return null;
}

function findText(node, depth) {
  if (depth > 12 || node === null || typeof node !== 'object') return '';
  if (Array.isArray(node)) return node.map((n) => findText(n, depth + 1)).filter(Boolean).join(' ');
  if (typeof node.text === 'string') return node.text;
  return Object.keys(node).map((k) => findText(node[k], depth + 1)).filter(Boolean).join(' ');
}

function sniffMime(base64) {
  const head = Buffer.from(base64.slice(0, 16), 'base64');
  if (head[0] === 0x89 && head[1] === 0x50) return 'image/png';
  if (head[0] === 0xff && head[1] === 0xd8) return 'image/jpeg';
  if (head.subarray(0, 4).toString('latin1') === 'RIFF') return 'image/webp';
  return null;
}

function toResult(img, json) {
  const mime = sniffMime(img.base64) || img.mime || 'image/png';
  return { dataUrl: 'data:' + mime + ';base64,' + img.base64, usage: extractUsage(json) };
}

// ---------- Verbrauch und Kosten ----------
// Die Dienste nennen die Felder unterschiedlich: OpenAI 'usage', Gemini 'usageMetadata'.

function numOrNull(v) {
  if (v === null || v === undefined || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

function findObject(node, key, depth) {
  if (depth > 8 || node === null || typeof node !== 'object') return null;
  if (!Array.isArray(node) && node[key] && typeof node[key] === 'object' && !Array.isArray(node[key])) return node[key];
  for (const k of Object.keys(node)) {
    const r = findObject(node[k], key, depth + 1);
    if (r) return r;
  }
  return null;
}

// Gemini: [{ modality: 'TEXT', tokenCount: 12 }, { modality: 'IMAGE', tokenCount: 1290 }]
function modalitySplit(list) {
  if (!Array.isArray(list)) return null;
  let text = 0, image = 0, found = false;
  for (const d of list) {
    const n = numOrNull(d && (d.tokenCount !== undefined ? d.tokenCount : d.token_count));
    if (n === null) continue;
    found = true;
    if (/image/i.test(String(d.modality || ''))) image += n; else text += n;
  }
  return found ? { text, image } : null;
}

function extractUsage(json) {
  const um = findObject(json, 'usageMetadata', 0) || findObject(json, 'usage_metadata', 0);
  if (um) {
    const input = numOrNull(um.promptTokenCount !== undefined ? um.promptTokenCount : um.prompt_token_count);
    const output = numOrNull(um.candidatesTokenCount !== undefined ? um.candidatesTokenCount : um.candidates_token_count);
    const thoughts = numOrNull(um.thoughtsTokenCount) || 0;
    const split = modalitySplit(um.promptTokensDetails || um.prompt_tokens_details);
    if (input !== null || output !== null) {
      return { input: input || 0, output: (output || 0) + thoughts, textIn: split ? split.text : null, imageIn: split ? split.image : null };
    }
  }
  const u = findObject(json, 'usage', 0);
  if (u) {
    const pick = (keys) => { for (const k of keys) { const n = numOrNull(u[k]); if (n !== null) return n; } return null; };
    const input = pick(['input_tokens', 'total_input_tokens', 'prompt_tokens', 'inputTokens']);
    const output = pick(['output_tokens', 'total_output_tokens', 'completion_tokens', 'outputTokens']);
    const det = u.input_tokens_details || u.prompt_tokens_details || null;
    const textIn = det && typeof det === 'object' ? numOrNull(det.text_tokens) : null;
    const imageIn = det && typeof det === 'object' ? numOrNull(det.image_tokens) : null;
    if (input !== null || output !== null) return { input: input || 0, output: output || 0, textIn, imageIn };
  }
  return null;
}

// Ungefaehre Kosten in US-Dollar (Preise je 1 Mio. Tokens)
function estimateCost(usage, price) {
  if (!usage || !price) return null;
  let text = usage.textIn, image = usage.imageIn;
  if (text === null && image === null) { text = 0; image = usage.input; } // ohne Aufteilung zaehlt der Bildpreis
  else if (image === null) image = Math.max(0, usage.input - text);
  else if (text === null) text = Math.max(0, usage.input - image);
  return (text * price.textIn + image * price.imageIn + usage.output * price.out) / 1e6;
}

// ---------- OpenAI ----------

async function openaiEdit({ apiKey, model, dataUrl, prompt }) {
  if (!apiKey) throw new Error('Für OpenAI ist noch kein API-Schlüssel hinterlegt (Einstellungen).');
  const { mime, base64 } = parseDataUrl(dataUrl);
  const url = 'https://api.openai.com/v1/images/edits';
  const headers = { Authorization: 'Bearer ' + apiKey };

  // Aktuelle API: JSON-Körper mit "images". Lehnt das Modell einen optionalen Parameter ab, wird er weggelassen.
  const payload = {
    model,
    prompt: wrapPrompt(prompt),
    images: [{ image_url: dataUrl }],
    input_fidelity: 'high',
    output_format: 'png',
    n: 1
  };
  const optional = ['input_fidelity', 'output_format', 'n'];
  let res, body;
  for (let attempt = 0; attempt < 4; attempt++) {
    res = await fetchWithTimeout(url, {
      method: 'POST',
      headers: Object.assign({ 'Content-Type': 'application/json' }, headers),
      body: JSON.stringify(payload)
    });
    body = await readJsonOrText(res);
    if (res.ok || res.status !== 400) break;
    const param = body.json && body.json.error && body.json.error.param;
    const rejected = optional.find((k) => k in payload && (param === k || new RegExp('\\b' + k + '\\b').test(body.text)));
    if (!rejected) break;
    delete payload[rejected];
  }

  // Aeltere API: Multipart-Formular mit "image"
  if (!res.ok && res.status === 400 && /images|image_url|multipart|content[- ]type|unknown parameter|unrecognized/i.test(body.text)) {
    const form = new FormData();
    form.append('model', model);
    form.append('prompt', wrapPrompt(prompt));
    form.append('image', new Blob([Buffer.from(base64, 'base64')], { type: mime }), 'bild.' + (mime === 'image/jpeg' ? 'jpg' : 'png'));
    form.append('input_fidelity', 'high');
    form.append('n', '1');
    res = await fetchWithTimeout(url, { method: 'POST', headers, body: form });
    body = await readJsonOrText(res);
  }

  if (!res.ok) throw apiError(res, body);
  const img = findImage(body.json, 0);
  if (img) return toResult(img, body.json);
  // Manche Antworten liefern eine URL statt Base64
  const u = body.json && body.json.data && body.json.data[0] && body.json.data[0].url;
  if (u) {
    const r = await fetchWithTimeout(u, {});
    const buf = Buffer.from(await r.arrayBuffer());
    return toResult({ base64: buf.toString('base64'), mime: r.headers.get('content-type') || 'image/png' }, body.json);
  }
  throw new Error('Die Antwort enthielt kein Bild.');
}

// ---------- Google Gemini: Interactions API ----------

async function geminiInteractionsEdit({ apiKey, model, dataUrl, prompt }) {
  if (!apiKey) throw new Error('Für Gemini ist noch kein API-Schlüssel hinterlegt (Einstellungen).');
  const { mime, base64 } = parseDataUrl(dataUrl);
  const headers = { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey };
  const res = await fetchWithTimeout('https://generativelanguage.googleapis.com/v1beta/interactions', {
    method: 'POST',
    headers,
    body: JSON.stringify({
      model,
      input: [
        { type: 'text', text: wrapPrompt(prompt) },
        { type: 'image', mime_type: mime, data: base64 }
      ]
    })
  });
  let body = await readJsonOrText(res);
  if (!res.ok) throw apiError(res, body);

  // Falls der Dienst asynchron arbeitet: Status abfragen
  let json = body.json;
  let tries = 0;
  while (json && json.id && json.status && !/completed|succeeded|done/i.test(json.status) && !findImage(json, 0) && tries < 90) {
    if (/failed|error|cancel/i.test(json.status)) throw new Error('Die KI-Bearbeitung ist fehlgeschlagen (' + json.status + ').');
    await new Promise((r) => setTimeout(r, 2000));
    const poll = await fetchWithTimeout('https://generativelanguage.googleapis.com/v1beta/interactions/' + encodeURIComponent(json.id), { headers });
    body = await readJsonOrText(poll);
    if (!poll.ok) throw apiError(poll, body);
    json = body.json;
    tries++;
  }
  const img = findImage(json, 0);
  if (img) return toResult(img, body.json);
  const text = findText(json, 0);
  throw new Error('Die Antwort enthielt kein Bild.' + (text ? ' Antwort: ' + text.slice(0, 300) : ''));
}

// ---------- Google Gemini: generateContent ----------

async function geminiGenerateEdit({ apiKey, model, dataUrl, prompt }) {
  if (!apiKey) throw new Error('Für Gemini ist noch kein API-Schlüssel hinterlegt (Einstellungen).');
  const { mime, base64 } = parseDataUrl(dataUrl);
  const url = 'https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':generateContent';
  const res = await fetchWithTimeout(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
    body: JSON.stringify({
      contents: [{ parts: [{ text: wrapPrompt(prompt) }, { inline_data: { mime_type: mime, data: base64 } }] }],
      generationConfig: { responseModalities: ['IMAGE', 'TEXT'] }
    })
  });
  const body = await readJsonOrText(res);
  if (!res.ok) throw apiError(res, body);
  const img = findImage(body.json, 0);
  if (img) return toResult(img, body.json);
  const text = findText(body.json, 0);
  throw new Error('Die Antwort enthielt kein Bild.' + (text ? ' Antwort: ' + text.slice(0, 300) : ''));
}

// ---------- Einstieg ----------

async function editImage({ settings, dataUrl, prompt }) {
  if (!prompt || !prompt.trim()) throw new Error('Bitte beschreiben Sie zuerst, was geändert werden soll.');
  const args = { apiKey: settings.apiKey, model: settings.model, dataUrl, prompt };
  switch (settings.provider) {
    case 'openai': return openaiEdit(args);
    case 'gemini': return geminiInteractionsEdit(args);
    case 'gemini-generate': return geminiGenerateEdit(args);
    default: throw new Error('Unbekannter KI-Anbieter: ' + settings.provider);
  }
}

// Kleines Testbild (64x64 PNG), um Schluessel und Modell zu pruefen
const TEST_PNG = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAAbElEQVR4Xu3SAQnAMBAEwTRUYOVUYlSFyFgCMwru2X++f42bvXPsm/c7IOeFagrUFKgpUFOgpkBNgZoCNQVqCtQUqClQU6CmQE2BmgI1BWoK1BSoKVBToKZATYGaAjUFagrUFKgpUFOgpkDtAANBQY4JEv2sAAAAAElFTkSuQmCC';

async function testConnection(settings) {
  const result = await editImage({
    settings,
    dataUrl: 'data:image/png;base64,' + TEST_PNG,
    prompt: 'Make the whole image slightly brighter.'
  });
  return 'Verbindung erfolgreich, Bild erhalten (' + Math.round(result.dataUrl.length * 0.75 / 1024) + ' KB).';
}

module.exports = { editImage, testConnection, estimateCost };
