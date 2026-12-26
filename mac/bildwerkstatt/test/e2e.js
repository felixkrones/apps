'use strict';
// Durchlauf-Test: startet die App mit Playwright, bedient sie wie ein Mensch und prueft Ergebnisse.
// Aufruf: npm test   (unter Linux ohne Bildschirm: xvfb-run -a npm test)

const { _electron: electron } = require('playwright');
const path = require('path');
const fs = require('fs');
const os = require('os');

const ROOT = path.join(__dirname, '..');
const OUT = path.join(__dirname, 'out');
fs.mkdirSync(OUT, { recursive: true });

let failures = 0;
function check(cond, msg) {
  if (cond) console.log('  ok   ' + msg);
  else { failures++; console.log('  FEHLER ' + msg); }
}

async function dragOn(win, locator, fx1, fy1, fx2, fy2, steps) {
  const box = await locator.boundingBox();
  const x1 = box.x + box.width * fx1, y1 = box.y + box.height * fy1;
  const x2 = box.x + box.width * fx2, y2 = box.y + box.height * fy2;
  await win.mouse.move(x1, y1);
  await win.mouse.down();
  await win.mouse.move(x2, y2, { steps: steps || 12 });
  await win.mouse.up();
}

async function pixelAt(win, fx, fy) {
  return win.evaluate(([fx, fy]) => {
    const ed = window.__bw.editor;
    const d = ed.ctx.getImageData(Math.floor(ed.width * fx), Math.floor(ed.height * fy), 1, 1).data;
    return [d[0], d[1], d[2], d[3]];
  }, [fx, fy]);
}

async function dims(win) {
  return win.evaluate(() => [window.__bw.editor.width, window.__bw.editor.height]);
}

(async () => {
  const app = await electron.launch({
    executablePath: require(path.join(ROOT, 'node_modules', 'electron')),
    args: [ROOT, '--no-sandbox', '--disable-gpu'],
    env: Object.assign({}, process.env, { ELECTRON_ENABLE_LOGGING: '1', BW_FAKE_AI: '1', BW_FAKE_BG: '1', BW_USER_DATA: fs.mkdtempSync(path.join(os.tmpdir(), 'bw-test-settings-')) })
  });
  const win = await app.firstWindow();
  const errors = [];
  win.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  win.on('console', (m) => { if (m.type() === 'error') errors.push('console: ' + m.text()); });
  await win.waitForFunction(() => !!window.__bw);
  await win.setViewportSize({ width: 1280, height: 860 });

  console.log('1. Leerer Zustand');
  await win.waitForTimeout(300);
  await win.screenshot({ path: path.join(OUT, '01-leer.png') });
  check(await win.locator('#empty').isVisible(), 'Startbildschirm sichtbar');
  check(await win.locator('#tb-save').isDisabled(), 'Speichern ohne Bild deaktiviert');
  check(!(await win.locator('#tb-ai').getAttribute('class')).includes('primary'), 'KI-Knopf sieht aus wie die anderen Knöpfe');

  console.log('2. JPG öffnen');
  await win.evaluate((p) => window.__bw.openPath(p), path.join(__dirname, 'testfoto.jpg'));
  await win.waitForFunction(() => window.__bw.editor.hasImage);
  await win.waitForTimeout(300);
  let d = await dims(win);
  check(d[0] === 1600 && d[1] === 1200, 'Bildgröße 1600×1200: ' + d.join('×'));
  await win.screenshot({ path: path.join(OUT, '02-geoeffnet.png') });
  const overlay = win.locator('#overlay');

  console.log('3. Stift');
  await win.locator('#tools .tool[data-tool="pencil"]').click();
  await win.waitForTimeout(100);
  await win.evaluate(() => window.__bw.editor.setOption('size', 30));
  await dragOn(win, overlay, 0.1, 0.2, 0.4, 0.2, 20);
  let px = await pixelAt(win, 0.25, 0.2);
  check(px[0] > 180 && px[1] < 90 && px[2] < 90, 'Roter Strich gezeichnet: ' + px.join(','));
  check(await win.evaluate(() => window.__bw.state.dirty), 'Bild als geändert markiert');

  console.log('4. Rechteck (gefüllt) mit Verschieben');
  await win.locator('#tools .tool[data-tool="rect"]').click();
  await win.locator('#optionsbar .seg button', { hasText: 'Gefüllt' }).click();
  await win.locator('#optionsbar .swatch').nth(9).click(); // blau
  await dragOn(win, overlay, 0.6, 0.6, 0.8, 0.8);
  await win.waitForTimeout(150);
  check(await win.locator('#pending-bar').isVisible(), 'Schwebende Leiste "Fertig" sichtbar');
  await win.screenshot({ path: path.join(OUT, '03-rechteck-schwebend.png') });
  // verschieben: in der Mitte anfassen und nach links ziehen
  await dragOn(win, overlay, 0.7, 0.7, 0.5, 0.7);
  await win.locator('#pb-ok').click();
  await win.waitForTimeout(100);
  px = await pixelAt(win, 0.5, 0.7);
  check(px[2] > 150 && px[0] < 80, 'Blaues Rechteck nach Verschieben an neuer Stelle: ' + px.join(','));
  px = await pixelAt(win, 0.79, 0.79);
  check(!(px[2] > 150 && px[0] < 80), 'Alte Stelle nicht blau: ' + px.join(','));

  console.log('5. Text');
  await win.locator('#tools .tool[data-tool="text"]').click();
  await win.locator('#optionsbar .swatch').nth(0).click(); // schwarz
  const ob = await overlay.boundingBox();
  await win.mouse.click(ob.x + ob.width * 0.1, ob.y + ob.height * 0.45);
  await win.waitForTimeout(100);
  check(await win.locator('#textedit').isVisible(), 'Textfeld erscheint');
  await win.keyboard.type('Hallo Mama');
  await win.waitForTimeout(100);
  await win.screenshot({ path: path.join(OUT, '04-text-eingabe.png') });
  await win.locator('#pb-ok').click();
  await win.waitForTimeout(100);
  const dark = await win.evaluate(() => {
    const ed = window.__bw.editor;
    const x0 = Math.floor(ed.width * 0.1), y0 = Math.floor(ed.height * 0.45);
    const d = ed.ctx.getImageData(x0, y0, 400, 70).data;
    let n = 0;
    for (let i = 0; i < d.length; i += 4) if (d[i] < 40 && d[i + 1] < 40 && d[i + 2] < 40) n++;
    return n;
  });
  check(dark > 200, 'Text in schwarz gezeichnet (dunkle Pixel: ' + dark + ')');

  console.log('6. Auswahl als Herz, kopieren, zuschneiden');
  await win.locator('#tools .tool[data-tool="select"]').click();
  await win.locator('#optionsbar .seg button', { hasText: 'Herz' }).click();
  await dragOn(win, overlay, 0.55, 0.1, 0.95, 0.5);
  await win.waitForTimeout(200);
  check(await win.evaluate(() => window.__bw.editor.hasSelection()), 'Herz-Auswahl vorhanden');
  await win.screenshot({ path: path.join(OUT, '05-herz-auswahl.png') });
  await win.locator('#tb-copy').click();
  await win.waitForTimeout(300);
  const clip = await app.evaluate(async ({ clipboard, nativeImage }) => {
    if (typeof clipboard.readImage === 'function') { const i = clipboard.readImage(); return i.isEmpty() ? null : i.getSize(); }
    const items = await clipboard.read();
    for (const it of items) {
      const t = it.types.find((x) => x.startsWith('image/'));
      if (!t) continue;
      const buf = Buffer.from(await (await it.getType(t)).arrayBuffer());
      return Object.assign({ type: t, bytes: buf.length }, nativeImage.createFromBuffer(buf).getSize());
    }
    return null;
  });
  check(clip && clip.width > 100, 'Auswahl liegt in der Zwischenablage: ' + JSON.stringify(clip));
  const cornerAlpha = await win.evaluate(() => {
    const ex = window.__bw.editor.extractSelection();
    return ex.canvas.getContext('2d').getImageData(2, 2, 1, 1).data[3];
  });
  check(cornerAlpha === 0, 'Außerhalb der Herzform ist das kopierte Bild transparent');
  await win.locator('#tb-crop').click();
  await win.waitForTimeout(200);
  d = await dims(win);
  check(Math.abs(d[0] - 640) <= 2 && Math.abs(d[1] - 480) <= 2, 'Auf Herz zugeschnitten (etwa 640×480): ' + d.join('×'));
  await win.screenshot({ path: path.join(OUT, '06-zugeschnitten.png') });

  console.log('7. Rückgängig, Drehen, Spiegeln');
  await win.locator('#tb-undo').click();
  await win.waitForTimeout(300);
  d = await dims(win);
  check(d[0] === 1600, 'Rückgängig stellt 1600×1200 wieder her: ' + d.join('×'));
  await win.locator('#tb-rotateRight').click();
  await win.waitForTimeout(200);
  d = await dims(win);
  check(d[0] === 1200 && d[1] === 1600, 'Gedreht: ' + d.join('×'));
  await win.locator('#tb-undo').click();
  await win.waitForTimeout(300);
  await win.locator('#tb-flip').click();
  await win.waitForTimeout(200);
  await win.locator('#tb-redo').isDisabled();

  console.log('8. Größe ändern (Dialog)');
  await win.locator('#tb-resize').click();
  await win.waitForTimeout(150);
  await win.screenshot({ path: path.join(OUT, '07-groesse-dialog.png') });
  await win.locator('.chip', { hasText: '50 %' }).click();
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForTimeout(300);
  d = await dims(win);
  check(d[0] === 800 && d[1] === 600, 'Auf 50 % verkleinert: ' + d.join('×'));

  console.log('9. Anpassen: Helligkeit');
  await win.locator('#tb-adjust').click();
  await win.waitForTimeout(150);
  const before = await pixelAt(win, 0.5, 0.9);
  await win.locator('.adjust-row input').first().fill('50');
  await win.waitForTimeout(250);
  await win.screenshot({ path: path.join(OUT, '08-helligkeit-dialog.png') });
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForTimeout(200);
  const after = await pixelAt(win, 0.5, 0.9);
  check(after[1] > before[1], 'Heller geworden: ' + before.join(',') + ' -> ' + after.join(','));

  console.log('9b. Anpassen: Schwarzweiß und Schärfe');
  const undoAdj = await win.evaluate(() => window.__bw.editor.undoStack.length);
  await win.locator('#tb-adjust').click();
  await win.waitForTimeout(150);
  check(await win.locator('.adjust-tile.active', { hasText: 'Original' }).count() === 1, 'Vorschaubild Original anfangs markiert');
  await win.locator('.adjust-tile', { hasText: 'Schwarzweiß' }).click();
  await win.locator('.adjust-row input[data-key=sharpness]').fill('60');
  await win.waitForTimeout(250);
  await win.screenshot({ path: path.join(OUT, '08b-anpassen.png') });
  check(await win.locator('.adjust-tile.active', { hasText: 'Schwarzweiß' }).count() === 1, 'Vorschaubild Schwarzweiß markiert');
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForTimeout(300);
  const gray = await pixelAt(win, 0.3, 0.4);
  check(Math.abs(gray[0] - gray[1]) <= 2 && Math.abs(gray[1] - gray[2]) <= 2, 'Schwarzweiß übernommen: ' + gray.join(','));
  check(await win.evaluate(() => window.__bw.editor.undoStack.length) === undoAdj + 1, 'Anpassen ist ein Rückgängig-Schritt');

  console.log('9c. Hintergrund entfernen (Testmodus: Ellipse in der Mitte gilt als Motiv)');
  const undoBg = await win.evaluate(() => window.__bw.editor.undoStack.length);
  await win.locator('#tb-bgremove').click();
  await win.waitForFunction(() => !document.querySelector('#modal.open') && !window.__bw.editor.busy, null, { timeout: 15000 });
  await win.waitForTimeout(200);
  const corner = await pixelAt(win, 0.03, 0.03);
  const middle = await pixelAt(win, 0.5, 0.5);
  check(corner[3] === 0 && middle[3] === 255, 'Hintergrund entfernt: Ecke alpha ' + corner[3] + ', Mitte alpha ' + middle[3]);
  check(await win.evaluate(() => window.__bw.editor.undoStack.length) === undoBg + 1, 'Hintergrund entfernen ist ein Rückgängig-Schritt');
  check(await win.evaluate(() => window.__bw.editor.hasTransparency()), 'Durchsichtige Bereiche erkannt (Hinweis vor JPEG)');
  await win.screenshot({ path: path.join(OUT, '08c-freigestellt.png') });
  await win.locator('#tb-undo').click();
  await win.waitForFunction(() => !window.__bw.editor.busy, null, { timeout: 10000 });
  await win.waitForTimeout(150);
  check((await pixelAt(win, 0.03, 0.03))[3] === 255, 'Rückgängig bringt den Hintergrund zurück');

  console.log('10. Speichern als PNG und JPG (ohne Dialog)');
  const tmpPng = path.join(os.tmpdir(), 'bw-test-' + Date.now() + '.png');
  const tmpJpg = tmpPng.replace('.png', '.jpg');
  let r = await win.evaluate((p) => window.api.writeImage({ path: p, dataUrl: window.__bw.editor.toDataUrl('png') }), tmpPng);
  check(r.ok && fs.readFileSync(tmpPng).subarray(1, 4).toString() === 'PNG', 'PNG geschrieben');
  r = await win.evaluate((p) => window.api.writeImage({ path: p, dataUrl: window.__bw.editor.toDataUrl('jpeg') }), tmpJpg);
  check(r.ok && fs.readFileSync(tmpJpg)[0] === 0xff, 'JPG geschrieben');

  console.log('11. Einfügen aus der Zwischenablage');
  await app.evaluate(async ({ clipboard, nativeImage, ClipboardItem }, b64) => {
    const buf = Buffer.from(b64, 'base64');
    if (typeof clipboard.writeImage === 'function') clipboard.writeImage(nativeImage.createFromBuffer(buf));
    else await clipboard.write([new ClipboardItem({ 'image/png': new Blob([buf], { type: 'image/png' }) })]);
  }, fs.readFileSync(path.join(__dirname, 'testbild.png')).toString('base64'));
  await win.locator('#tb-paste').click();
  await win.waitForTimeout(300);
  check(await win.evaluate(() => window.__bw.editor.hasPending() && window.__bw.editor.pending.type === 'image'), 'Eingefügtes Bild schwebt');
  await win.screenshot({ path: path.join(OUT, '09-eingefuegt.png') });
  // an der Ecke kleiner ziehen
  const pr = await win.evaluate(() => { const e = window.__bw.editor; const r = e.pendingRect(); return { x: (r.x + r.w) * e.zoom, y: (r.y + r.h) * e.zoom, cx: (r.x + r.w / 2) * e.zoom, cy: (r.y + r.h / 2) * e.zoom }; });
  const ob2 = await overlay.boundingBox();
  await win.mouse.move(ob2.x + pr.x, ob2.y + pr.y);
  await win.mouse.down();
  await win.mouse.move(ob2.x + pr.x - 80, ob2.y + pr.y - 60, { steps: 8 });
  await win.mouse.up();
  const smaller = await win.evaluate(() => window.__bw.editor.pendingRect().w);
  check(smaller < 700, 'Eingefügtes Bild verkleinert: Breite ' + Math.round(smaller));
  await win.locator('#pb-ok').click();
  await win.waitForTimeout(100);
  check(!(await win.evaluate(() => window.__bw.editor.hasPending())), 'Eingefügtes Bild festgesetzt');

  console.log('12. Füllen');
  await win.locator('#tools .tool[data-tool="fill"]').click();
  await win.locator('#optionsbar .swatch').nth(5).click(); // gelb
  const ob3 = await overlay.boundingBox();
  await win.mouse.click(ob3.x + ob3.width * 0.05, ob3.y + ob3.height * 0.95);
  await win.waitForTimeout(400);
  px = await pixelAt(win, 0.05, 0.95);
  check(px[0] > 200 && px[1] > 150 && px[2] < 100, 'Fläche gelb gefüllt: ' + px.join(','));

  console.log('13. PDF mit Seitenwahl');
  await win.evaluate(() => window.api.setDirty(false));
  await win.evaluate(() => { window.__bw.state.dirty = false; });
  await win.evaluate((p) => { window.__bw.openPath(p); }, path.join(__dirname, 'test.pdf')); // nicht abwarten: Dialog wartet auf Klick
  await win.waitForSelector('.page', { timeout: 20000 });
  await win.waitForTimeout(400);
  await win.screenshot({ path: path.join(OUT, '10-pdf-seitenwahl.png') });
  const pages = await win.locator('.page').count();
  check(pages === 3, 'Drei PDF-Seiten angeboten: ' + pages);
  await win.locator('.page').nth(1).click();
  await win.waitForFunction(() => window.__bw.state.source && /Seite 2/.test(window.__bw.state.source.name), null, { timeout: 20000 });
  await win.waitForTimeout(300);
  d = await dims(win);
  check(d[1] > d[0] && d[1] >= 2000, 'PDF-Seite als Bild geladen: ' + d.join('×'));
  await win.screenshot({ path: path.join(OUT, '11-pdf-geladen.png') });

  console.log('14. PNG per Drag-and-drop-Pfad (readBytes)');
  const b64 = fs.readFileSync(path.join(__dirname, 'testbild.png')).toString('base64');
  await win.evaluate(() => { window.__bw.state.dirty = false; });
  await win.evaluate(async (b) => { const r = await window.api.readBytes({ name: 'testbild.png', base64: b }); await window.__bw.handleOpenResult(r); }, b64);
  await win.waitForTimeout(300);
  d = await dims(win);
  check(d[0] === 800 && d[1] === 600, 'PNG über Bytes geladen: ' + d.join('×'));

  console.log('15. Dialoge: Einstellungen, KI, Hilfe, Neu');
  await win.locator('#tb-settings').click();
  await win.waitForTimeout(200);
  await win.screenshot({ path: path.join(OUT, '12-einstellungen.png') });
  check(await win.locator('#st-provider').isVisible(), 'Einstellungsdialog offen');
  await win.locator('.dialog footer .btn', { hasText: 'Abbrechen' }).click();
  await win.locator('#tb-ai').click();
  await win.waitForTimeout(200);
  await win.screenshot({ path: path.join(OUT, '13-ki-ohne-schluessel.png') });
  check(await win.locator('.hint-box').isVisible(), 'KI-Dialog weist auf fehlenden Schlüssel hin');
  await win.locator('.dialog header .close').click();
  await win.locator('#tb-help').click();
  await win.waitForTimeout(200);
  await win.screenshot({ path: path.join(OUT, '14-hilfe.png') });
  await win.locator('.dialog footer .btn.primary').click();
  await win.evaluate(() => { window.__bw.state.dirty = false; });
  await win.locator('#tb-new').click();
  await win.waitForTimeout(200);
  await win.screenshot({ path: path.join(OUT, '15-neu.png') });
  await win.locator('.preset', { hasText: 'Mittel' }).click();
  await win.waitForTimeout(200);
  d = await dims(win);
  check(d[0] === 1280 && d[1] === 960, 'Neues Bild 1280×960: ' + d.join('×'));
  px = await pixelAt(win, 0.5, 0.5);
  check(px[0] === 255 && px[3] === 255, 'Neues Bild ist weiß');

  console.log('16. Pfeil und Linie');
  await win.locator('#tools .tool[data-tool="arrow"]').click();
  await win.locator('#optionsbar .swatch').nth(3).click();
  await dragOn(win, overlay, 0.2, 0.2, 0.6, 0.6);
  await win.waitForTimeout(100);
  await win.screenshot({ path: path.join(OUT, '16-pfeil.png') });
  await win.keyboard.press('Enter');
  px = await pixelAt(win, 0.4, 0.4);
  check(px[0] > 180 && px[1] < 90, 'Pfeil gezeichnet: ' + px.join(','));

  console.log('17. Escape hebt Auswahl auf, Radierer macht transparent');
  await win.locator('#tools .tool[data-tool="select"]').click();
  await win.locator('#optionsbar .seg button', { hasText: 'Rechteck' }).click();
  await dragOn(win, overlay, 0.1, 0.1, 0.3, 0.3);
  await win.keyboard.press('Escape');
  check(!(await win.evaluate(() => window.__bw.editor.hasSelection())), 'Auswahl per Escape aufgehoben');
  await win.locator('#tools .tool[data-tool="eraser"]').click();
  await win.evaluate(() => window.__bw.editor.setOption('size', 60));
  await dragOn(win, overlay, 0.7, 0.8, 0.9, 0.8);
  px = await pixelAt(win, 0.8, 0.8);
  check(px[3] === 0, 'Radierter Bereich transparent: alpha ' + px[3]);
  await win.screenshot({ path: path.join(OUT, '17-radiert.png') });

  console.log('17b. Tastenkürzel auf der Leinwand (Strg/Cmd+Z, +A, +C, +D)');
  const mod = process.platform === 'darwin' ? 'Meta' : 'Control';
  const dimsBefore = await dims(win);
  await win.locator('#tb-rotateRight').click();
  await win.waitForTimeout(200);
  await win.keyboard.press(mod + '+z');
  await win.waitForFunction((w) => !window.__bw.editor.busy && window.__bw.editor.width === w, dimsBefore[0], { timeout: 10000 });
  await win.waitForTimeout(100);
  d = await dims(win);
  check(d[0] === dimsBefore[0] && d[1] === dimsBefore[1], 'Rückgängig per Tastenkürzel: ' + d.join('×'));
  await win.keyboard.press(mod + '+a');
  await win.waitForTimeout(100);
  check(await win.evaluate(() => window.__bw.editor.hasSelection()), 'Alles auswählen per Tastenkürzel');
  await app.evaluate(async ({ clipboard }) => { await clipboard.writeText('leer'); });
  await win.keyboard.press(mod + '+c');
  await win.waitForTimeout(500);
  const hasImg = await app.evaluate(async ({ clipboard }) => { const items = await clipboard.read(); return items.some((i) => i.types.some((t) => t.startsWith('image/'))); });
  check(hasImg, 'Kopieren per Tastenkürzel legt ein Bild in die Zwischenablage');
  await win.keyboard.press(mod + '+d');
  await win.waitForTimeout(100);
  check(!(await win.evaluate(() => window.__bw.editor.hasSelection())), 'Auswahl aufheben per Tastenkürzel');

  console.log('18. KI-Dialog mit Schlüssel (Testmodus) und Einstellungen speichern');
  await win.locator('#tb-settings').click();
  await win.waitForTimeout(150);
  await win.locator('#st-key').fill('sk-test-1234567890');
  await win.locator('#st-provider').selectOption('gemini');
  await win.locator('#st-key').fill('AIza-test-0987654321');
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForTimeout(200);
  const st = await win.evaluate(() => window.api.getSettings());
  check(st.provider === 'gemini' && st.keyMasks.gemini && st.keyMasks.openai, 'Schlüssel für beide Dienste gespeichert (maskiert): ' + JSON.stringify(st.keyMasks));
  await win.locator('#tb-settings').click();
  await win.waitForTimeout(150);
  await win.screenshot({ path: path.join(OUT, '18-einstellungen-mit-schluessel.png') });
  await win.locator('.dialog footer .btn', { hasText: 'Abbrechen' }).click();
  await win.locator('#tb-ai').click();
  await win.waitForTimeout(150);
  check(await win.locator('.dialog textarea').isVisible(), 'KI-Dialog zeigt Eingabefeld');
  await win.locator('.chip').first().click();
  await win.screenshot({ path: path.join(OUT, '19-ki-eingabe.png') });
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForSelector('.compare', { timeout: 15000 });
  await win.waitForTimeout(200);
  await win.screenshot({ path: path.join(OUT, '20-ki-vergleich.png') });
  const usageLine = await win.locator('.usage').textContent();
  check(usageLine.includes('Tokens') && usageLine.includes('US-$'), 'Verbrauch und Kosten angezeigt: ' + usageLine);
  const undoBefore = await win.evaluate(() => window.__bw.editor.undoStack.length);
  await win.locator('.dialog footer .btn.primary').click();
  await win.waitForTimeout(300);
  const undoAfter = await win.evaluate(() => window.__bw.editor.undoStack.length);
  check(undoAfter === undoBefore + 1, 'KI-Ergebnis übernommen und rückgängig machbar');
  await win.locator('#tb-ai').click();
  await win.waitForTimeout(150);
  const recentTexts = await win.locator('.recent-item').allTextContents();
  check(recentTexts.length === 1 && recentTexts[0] === 'Mache den Himmel blauer', 'Letzter Wunsch zur Auswahl angeboten: ' + JSON.stringify(recentTexts));
  await win.locator('.recent-item').first().click();
  check(await win.locator('.dialog textarea').inputValue() === 'Mache den Himmel blauer', 'Klick übernimmt den Wunsch ins Eingabefeld');
  await win.screenshot({ path: path.join(OUT, '21-ki-zuletzt-verwendet.png') });
  const st2 = await win.evaluate(() => window.api.getSettings());
  check(st2.recentPrompts && st2.recentPrompts[0] === 'Mache den Himmel blauer', 'Wunsch dauerhaft gespeichert');
  await win.locator('.dialog header .close').click();

  console.log('Fenstertitel: ' + await win.title());
  await win.evaluate(() => window.api.setDirty(false));
  await app.close();

  if (errors.length) {
    console.log('\nKonsolenfehler:');
    for (const e of errors) console.log('  ' + e);
  }
  console.log('\n' + (failures ? failures + ' Fehler' : 'Alle Prüfungen bestanden') + '. Screenshots in test/out/');
  process.exit(failures ? 1 : 0);
})().catch((err) => {
  console.error('Testlauf abgebrochen:', err);
  process.exit(2);
});
