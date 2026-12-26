'use strict';
// Dateien lesen und schreiben. HEIC/HEIF/TIFF werden auf dem Mac mit dem Bordmittel "sips" nach PNG gewandelt.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');

const MIME_BY_EXT = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  bmp: 'image/bmp',
  webp: 'image/webp',
  svg: 'image/svg+xml',
  avif: 'image/avif',
  ico: 'image/x-icon'
};

// Formate, die Chromium nicht selbst dekodiert
const NEEDS_CONVERSION = new Set(['heic', 'heif', 'tif', 'tiff', 'psd', 'jp2', 'jpf', 'pict', 'tga']);

function extOf(name) {
  return path.extname(name || '').replace('.', '').toLowerCase();
}

function sipsToPng(inputPath) {
  return new Promise((resolve, reject) => {
    if (process.platform !== 'darwin') {
      reject(new Error('Dieses Format kann nur auf dem Mac geöffnet werden (' + extOf(inputPath).toUpperCase() + ').'));
      return;
    }
    const outPath = path.join(os.tmpdir(), 'bildwerkstatt-' + Date.now() + '-' + Math.random().toString(36).slice(2) + '.png');
    execFile('sips', ['-s', 'format', 'png', inputPath, '--out', outPath], { timeout: 60000 }, (err) => {
      if (err) {
        reject(new Error('Das Bild konnte nicht umgewandelt werden: ' + (err.message || err)));
        return;
      }
      fs.readFile(outPath, (readErr, buf) => {
        fs.unlink(outPath, () => {});
        if (readErr) reject(readErr);
        else resolve(buf);
      });
    });
  });
}

function toDataUrl(buf, mime) {
  return 'data:' + mime + ';base64,' + buf.toString('base64');
}

async function bufferToResult(buf, name, filePath) {
  const ext = extOf(name);
  if (ext === 'pdf' || (buf.length > 4 && buf.subarray(0, 4).toString('latin1') === '%PDF')) {
    return { ok: true, kind: 'pdf', name, path: filePath || null, pdfBase64: buf.toString('base64') };
  }
  if (NEEDS_CONVERSION.has(ext)) {
    let tmpIn = filePath;
    let cleanup = false;
    if (!tmpIn) {
      tmpIn = path.join(os.tmpdir(), 'bildwerkstatt-in-' + Date.now() + '.' + ext);
      fs.writeFileSync(tmpIn, buf);
      cleanup = true;
    }
    try {
      const png = await sipsToPng(tmpIn);
      return { ok: true, kind: 'image', name, path: filePath || null, dataUrl: toDataUrl(png, 'image/png'), converted: true };
    } finally {
      if (cleanup) fs.unlink(tmpIn, () => {});
    }
  }
  const mime = MIME_BY_EXT[ext] || sniffMime(buf) || 'image/png';
  return { ok: true, kind: 'image', name, path: filePath || null, dataUrl: toDataUrl(buf, mime) };
}

function sniffMime(buf) {
  if (buf.length < 12) return null;
  const b = buf;
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'image/png';
  if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
  if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) return 'image/gif';
  if (b[0] === 0x42 && b[1] === 0x4d) return 'image/bmp';
  if (b.subarray(0, 4).toString('latin1') === 'RIFF' && b.subarray(8, 12).toString('latin1') === 'WEBP') return 'image/webp';
  const head = b.subarray(0, 64).toString('latin1');
  if (head.includes('<svg') || head.includes('<?xml')) return 'image/svg+xml';
  return null;
}

async function readFile(filePath) {
  try {
    const buf = await fs.promises.readFile(filePath);
    return await bufferToResult(buf, path.basename(filePath), filePath);
  } catch (err) {
    return { ok: false, error: 'Die Datei konnte nicht geöffnet werden: ' + (err.message || err) };
  }
}

// Fuer Dateien ohne Pfad (z. B. aus Fotos gezogen): Bytes kommen als Base64 aus dem Fenster
async function readBytes(payload) {
  try {
    const buf = Buffer.from(payload.base64, 'base64');
    return await bufferToResult(buf, payload.name || 'Bild', null);
  } catch (err) {
    return { ok: false, error: 'Die Datei konnte nicht gelesen werden: ' + (err.message || err) };
  }
}

async function writeImage(payload) {
  try {
    const m = /^data:([^;]+);base64,(.*)$/s.exec(payload.dataUrl || '');
    if (!m) throw new Error('Ungültige Bilddaten');
    await fs.promises.writeFile(payload.path, Buffer.from(m[2], 'base64'));
    return { ok: true, path: payload.path };
  } catch (err) {
    return { ok: false, error: 'Das Bild konnte nicht gespeichert werden: ' + (err.message || err) };
  }
}

module.exports = { readFile, readBytes, writeImage, extOf };
