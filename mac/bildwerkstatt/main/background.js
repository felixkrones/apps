'use strict';
// Hintergrund entfernen mit Apples eingebauter Motiv-Erkennung (Vision, ab macOS 14).
// Ein kleines Hilfsprogramm (native/bgremove.swift) liefert eine Maske: 255 = Motiv, 0 = Hintergrund.
// Das Fenster setzt damit die Durchsichtigkeit; das Bild selbst verlaesst den Mac nicht.

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');
const { app } = require('electron');

function helperPath() {
  return app.isPackaged
    ? path.join(process.resourcesPath, 'bgremove')
    : path.join(__dirname, '..', 'native', 'bin', 'bgremove');
}

// Breite und Hoehe stehen im IHDR-Block einer PNG-Datei ab Byte 16
function pngSize(buf) {
  if (buf.length < 24 || buf[1] !== 0x50 || buf[2] !== 0x4e || buf[3] !== 0x47) return null;
  return { width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
}

// Nur fuer den automatischen Test: Ellipse in der Bildmitte gilt als Motiv
function fakeMask(size) {
  const { width, height } = size;
  const mask = Buffer.alloc(width * height);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const dx = (x - width / 2) / (width * 0.3), dy = (y - height / 2) / (height * 0.3);
      if (dx * dx + dy * dy <= 1) mask[y * width + x] = 255;
    }
  }
  return mask;
}

function run(file, args) {
  return new Promise((resolve) => {
    execFile(file, args, { timeout: 120000, maxBuffer: 1024 * 1024 }, (err, _stdout, stderr) => {
      resolve({ code: err ? (typeof err.code === 'number' ? err.code : -1) : 0, error: err, stderr: String(stderr || '') });
    });
  });
}

async function removeBackground(bytes) {
  const buf = Buffer.from(bytes);
  const size = pngSize(buf);
  if (!size) return { ok: false, error: 'Ungültige Bilddaten.' };
  if (process.env.BW_FAKE_BG) return { ok: true, width: size.width, height: size.height, mask: fakeMask(size) };
  if (process.platform !== 'darwin') return { ok: false, error: 'Hintergrund entfernen gibt es nur auf dem Mac.' };
  const helper = helperPath();
  if (!fs.existsSync(helper)) return { ok: false, error: 'Das Hilfsprogramm zum Entfernen des Hintergrunds fehlt (' + helper + ').' };
  const dir = await fs.promises.mkdtemp(path.join(os.tmpdir(), 'bw-bg-'));
  const inPath = path.join(dir, 'bild.png');
  const outPath = path.join(dir, 'maske.bin');
  try {
    await fs.promises.writeFile(inPath, buf);
    const r = await run(helper, [inPath, outPath]);
    if (r.code === 4) return { ok: false, noSubject: true, error: 'Im Bild wurde kein Motiv gefunden.' };
    if (r.code !== 0) {
      const tooOld = /newer than running|Symbol not found|incompatible/i.test(r.stderr);
      if (tooOld) return { ok: false, error: 'Hintergrund entfernen braucht macOS 14 (Sonoma) oder neuer.' };
      return { ok: false, error: 'Das Entfernen des Hintergrunds hat nicht geklappt. ' + (r.stderr.trim() || (r.error && r.error.message) || '') };
    }
    const data = await fs.promises.readFile(outPath);
    const nl = data.indexOf(10);
    const [w, h] = data.subarray(0, nl).toString('latin1').trim().split(' ').map(Number);
    const mask = data.subarray(nl + 1);
    if (!(w > 0 && h > 0) || mask.length !== w * h) return { ok: false, error: 'Das Entfernen des Hintergrunds lieferte eine ungültige Maske.' };
    return { ok: true, width: w, height: h, mask };
  } finally {
    fs.promises.rm(dir, { recursive: true, force: true }).catch(() => {});
  }
}

module.exports = { removeBackground };
