'use strict';
// Bildwerkstatt – Hauptprozess (Electron)
// Verantwortlich fuer Fenster, Dateien, Zwischenablage, Dialoge, Einstellungen und KI-Aufrufe.

const { app, BrowserWindow, ipcMain, dialog, Menu, clipboard, nativeImage, shell } = require('electron');
const ClipboardItem = require('electron').ClipboardItem; // ab Electron 45
const path = require('path');
const fs = require('fs');
const files = require('./files');
const settings = require('./settings');
const ai = require('./ai');
const background = require('./background');

// Nur fuer den automatischen Test: eigener Ordner fuer die Einstellungen, damit die echten unberuehrt bleiben
if (process.env.BW_USER_DATA) app.setPath('userData', process.env.BW_USER_DATA);

let win = null;
let pendingOpenPaths = [];
let rendererReady = false;
let isDirty = false;
let forceClose = false;
let editableFocused = false; // hat gerade ein Textfeld im Fenster den Fokus?

const IMAGE_EXTENSIONS = ['png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'tif', 'tiff', 'heic', 'heif', 'svg', 'avif', 'ico'];

// ---------- Fenster ----------

function createWindow() {
  win = new BrowserWindow({
    width: 1280,
    height: 860,
    minWidth: 900,
    minHeight: 600,
    title: 'Bildwerkstatt',
    backgroundColor: '#f2f2f4',
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false
    }
  });

  win.loadFile(path.join(__dirname, '..', 'renderer', 'index.html'));

  win.once('ready-to-show', () => {
    win.show();
  });

  win.webContents.on('did-finish-load', () => {
    rendererReady = true;
    flushPendingOpens();
  });

  if (process.env.BW_DEV) win.webContents.openDevTools({ mode: 'detach' });

  // Tastenkuerzel fuer die Leinwand (Cmd+Z, Cmd+C, Cmd+V ...). In Textfeldern bleiben die Standardfunktionen
  // der Menuerollen zustaendig, deshalb wird hier nur eingegriffen, wenn kein Textfeld den Fokus hat.
  win.webContents.on('before-input-event', (event, input) => {
    if (input.type !== 'keyDown' || editableFocused) return;
    const mod = process.platform === 'darwin' ? input.meta : input.control;
    if (!mod || input.alt) return;
    const key = (input.key || '').toLowerCase();
    let cmd = null;
    if (key === 'z') cmd = input.shift ? 'redo' : 'undo';
    else if (key === 'y') cmd = 'redo';
    else if (key === 'c') cmd = 'copy';
    else if (key === 'x') cmd = 'cut';
    else if (key === 'v') cmd = 'paste';
    else if (key === 'a') cmd = 'selectAll';
    else if (key === 'd') cmd = 'deselect';
    else if (key === 's') cmd = input.shift ? 'saveAs' : 'save';
    else if (key === 'o') cmd = 'open';
    else if (key === 'n') cmd = 'new';
    else if (key === '0') cmd = 'zoomFit';
    else if (key === '+' || key === '=') cmd = 'zoomIn';
    else if (key === '-') cmd = 'zoomOut';
    else if (key === 'backspace' || key === 'delete') cmd = 'delete';
    if (cmd) {
      event.preventDefault();
      sendCommand(cmd);
    }
  });

  // Links im Standardbrowser oeffnen, nie im App-Fenster
  win.webContents.setWindowOpenHandler(({ url }) => {
    if (/^https?:/.test(url)) shell.openExternal(url);
    return { action: 'deny' };
  });

  win.on('close', (e) => {
    if (forceClose || !isDirty) return;
    e.preventDefault();
    const choice = dialog.showMessageBoxSync(win, {
      type: 'question',
      buttons: ['Speichern', 'Nicht speichern', 'Abbrechen'],
      defaultId: 0,
      cancelId: 2,
      title: 'Änderungen speichern?',
      message: 'Das Bild wurde verändert.',
      detail: 'Möchten Sie die Änderungen speichern, bevor das Programm geschlossen wird?'
    });
    if (choice === 0) {
      win.webContents.send('request-save-then-close');
    } else if (choice === 1) {
      forceClose = true;
      win.close();
    }
  });

  win.on('closed', () => {
    win = null;
  });
}

function flushPendingOpens() {
  if (!win || !rendererReady) return;
  while (pendingOpenPaths.length) {
    const p = pendingOpenPaths.shift();
    win.webContents.send('open-path', p);
  }
}

function queueOpen(p) {
  if (!p) return;
  pendingOpenPaths.push(p);
  flushPendingOpens();
}

// Datei per Finder ("Öffnen mit") oder Dock-Symbol
app.on('open-file', (event, filePath) => {
  event.preventDefault();
  queueOpen(filePath);
});

// Einzelinstanz: zweite Starts leiten ihre Datei an das offene Fenster weiter
const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
} else {
  app.on('second-instance', (event, argv) => {
    const p = argvFilePath(argv);
    if (p) queueOpen(p);
    if (win) {
      if (win.isMinimized()) win.restore();
      win.focus();
    }
  });
}

function argvFilePath(argv) {
  const candidates = argv.slice(1).filter((a) => !a.startsWith('-') && !a.startsWith('--'));
  for (const c of candidates) {
    try {
      if (fs.existsSync(c) && fs.statSync(c).isFile()) return c;
    } catch (_) { /* ignorieren */ }
  }
  return null;
}

// ---------- Menue (deutsch, minimal) ----------

function sendCommand(cmd) {
  if (win) win.webContents.send('menu-command', cmd);
}

function buildMenu() {
  const isMac = process.platform === 'darwin';
  const template = [];
  if (isMac) {
    template.push({
      label: app.name,
      submenu: [
        { label: 'Über Bildwerkstatt', click: () => sendCommand('about') },
        { type: 'separator' },
        { label: 'Einstellungen…', accelerator: 'Cmd+,', click: () => sendCommand('settings') },
        { type: 'separator' },
        { role: 'hide', label: 'Bildwerkstatt ausblenden' },
        { role: 'hideOthers', label: 'Andere ausblenden' },
        { role: 'unhide', label: 'Alle einblenden' },
        { type: 'separator' },
        { role: 'quit', label: 'Bildwerkstatt beenden' }
      ]
    });
  }
  template.push({
    label: 'Datei',
    submenu: [
      { label: 'Neu…', accelerator: 'CmdOrCtrl+N', click: () => sendCommand('new') },
      { label: 'Öffnen…', accelerator: 'CmdOrCtrl+O', click: () => sendCommand('open') },
      { type: 'separator' },
      { label: 'Speichern', accelerator: 'CmdOrCtrl+S', click: () => sendCommand('save') },
      { label: 'Speichern als…', accelerator: 'Shift+CmdOrCtrl+S', click: () => sendCommand('saveAs') },
      { type: 'separator' },
      isMac ? { role: 'close', label: 'Fenster schließen' } : { role: 'quit', label: 'Beenden' }
    ]
  });
  // Rollen: so funktionieren Kopieren/Einfuegen auch in Textfeldern und in den Datei-Dialogen.
  // Fuer die Leinwand faengt before-input-event die Tasten vorher ab; Menueklicks gehen an die Leinwand.
  template.push({
    label: 'Bearbeiten',
    submenu: [
      { role: 'undo', label: 'Rückgängig' },
      { role: 'redo', label: 'Wiederholen' },
      { type: 'separator' },
      { role: 'cut', label: 'Ausschneiden' },
      { role: 'copy', label: 'Kopieren' },
      { role: 'paste', label: 'Einfügen' },
      { role: 'selectAll', label: 'Alles auswählen' },
      { type: 'separator' },
      { label: 'Bild: Rückgängig', click: () => sendCommand('undo') },
      { label: 'Bild: Auswahl kopieren', click: () => sendCommand('copy') },
      { label: 'Bild: Einfügen', click: () => sendCommand('paste') },
      { label: 'Bild: Auswahl aufheben', accelerator: 'CmdOrCtrl+D', click: () => sendCommand('deselect') }
    ]
  });
  template.push({
    label: 'Ansicht',
    submenu: [
      { label: 'Vergrößern', accelerator: 'CmdOrCtrl+Plus', click: () => sendCommand('zoomIn') },
      { label: 'Verkleinern', accelerator: 'CmdOrCtrl+-', click: () => sendCommand('zoomOut') },
      { label: 'Ins Fenster einpassen', accelerator: 'CmdOrCtrl+0', click: () => sendCommand('zoomFit') },
      { type: 'separator' },
      { role: 'togglefullscreen', label: 'Vollbild' }
    ]
  });
  template.push({
    label: 'Fenster',
    submenu: [
      { role: 'minimize', label: 'Im Dock ablegen' },
      { role: 'zoom', label: 'Zoomen' }
    ]
  });
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

// ---------- IPC ----------

ipcMain.handle('dialog:open', async () => {
  const result = await dialog.showOpenDialog(win, {
    title: 'Bild öffnen',
    buttonLabel: 'Öffnen',
    properties: ['openFile'],
    filters: [
      { name: 'Bilder und PDF', extensions: [...IMAGE_EXTENSIONS, 'pdf'] },
      { name: 'Alle Dateien', extensions: ['*'] }
    ]
  });
  if (result.canceled || !result.filePaths.length) return null;
  return files.readFile(result.filePaths[0]);
});

ipcMain.handle('file:read', async (_e, filePath) => files.readFile(filePath));

ipcMain.handle('file:readBytes', async (_e, payload) => files.readBytes(payload));

ipcMain.handle('dialog:save', async (_e, opts) => {
  const o = opts || {};
  const ext = (o.format || 'png').toLowerCase();
  const filters = ext === 'jpg' || ext === 'jpeg'
    ? [{ name: 'JPEG-Bild', extensions: ['jpg', 'jpeg'] }, { name: 'PNG-Bild', extensions: ['png'] }]
    : [{ name: 'PNG-Bild', extensions: ['png'] }, { name: 'JPEG-Bild', extensions: ['jpg', 'jpeg'] }];
  const result = await dialog.showSaveDialog(win, {
    title: 'Bild speichern',
    buttonLabel: 'Speichern',
    defaultPath: o.defaultPath || path.join(app.getPath('pictures'), o.suggestedName || 'Bild.png'),
    filters
  });
  if (result.canceled || !result.filePath) return null;
  return result.filePath;
});

ipcMain.handle('file:write', async (_e, payload) => files.writeImage(payload));

// Zwischenablage: neue API (clipboard.write/read mit ClipboardItem, ab Electron 45) mit Rueckfall auf die alte
ipcMain.handle('clipboard:writeImage', async (_e, dataUrl) => {
  try {
    const m = /^data:([^;]+);base64,(.*)$/s.exec(dataUrl || '');
    if (!m) return { ok: false, error: 'Ungültige Bilddaten' };
    const buf = Buffer.from(m[2], 'base64');
    if (typeof clipboard.writeImage === 'function') {
      const img = nativeImage.createFromBuffer(buf);
      if (img.isEmpty()) return { ok: false, error: 'Leeres Bild' };
      clipboard.writeImage(img);
    } else {
      await clipboard.write([new ClipboardItem({ 'image/png': new Blob([buf], { type: 'image/png' }) })]);
    }
    return { ok: true };
  } catch (err) {
    return { ok: false, error: String(err && err.message || err) };
  }
});

ipcMain.handle('clipboard:readImage', async () => {
  try {
    if (typeof clipboard.readImage === 'function') {
      const img = clipboard.readImage();
      if (!img || img.isEmpty()) return null;
      return img.toDataURL();
    }
    const items = await clipboard.read();
    for (const item of items) {
      const type = (item.types || []).find((t) => t === 'image/png') || (item.types || []).find((t) => t.startsWith('image/'));
      if (!type) continue;
      const blob = await item.getType(type);
      const buf = Buffer.from(await blob.arrayBuffer());
      if (!buf.length) continue;
      return 'data:' + type + ';base64,' + buf.toString('base64');
    }
    return null;
  } catch (_) {
    return null;
  }
});

// Kopieren/Einfuegen in Textfeldern (die Menue-Tastenkuerzel landen zuerst hier)
ipcMain.handle('web:edit', async (_e, action) => {
  if (!win) return;
  const wc = win.webContents;
  switch (action) {
    case 'cut': wc.cut(); break;
    case 'copy': wc.copy(); break;
    case 'paste': wc.paste(); break;
    case 'selectAll': wc.selectAll(); break;
    case 'undo': wc.undo(); break;
    case 'redo': wc.redo(); break;
    default: break;
  }
});

// Natives Kontextmenue (Rechtsklick)
ipcMain.handle('menu:context', async (_e, items) => {
  return new Promise((resolve) => {
    let resolved = false;
    const done = (id) => {
      if (resolved) return;
      resolved = true;
      resolve(id);
    };
    const template = (items || []).map((it) => {
      if (it.type === 'separator') return { type: 'separator' };
      return {
        label: it.label,
        enabled: it.enabled !== false,
        click: () => done(it.id)
      };
    });
    const menu = Menu.buildFromTemplate(template);
    menu.popup({ window: win, callback: () => setTimeout(() => done(null), 50) });
  });
});

ipcMain.handle('dialog:message', async (_e, opts) => {
  const o = opts || {};
  const result = await dialog.showMessageBox(win, {
    type: o.type || 'info',
    title: o.title || 'Bildwerkstatt',
    message: o.message || '',
    detail: o.detail || undefined,
    buttons: o.buttons || ['OK'],
    defaultId: o.defaultId || 0,
    cancelId: typeof o.cancelId === 'number' ? o.cancelId : undefined
  });
  return result.response;
});

ipcMain.handle('app:setDirty', async (_e, dirty) => {
  isDirty = !!dirty;
});

ipcMain.handle('app:editableFocus', async (_e, focused) => {
  editableFocused = !!focused;
});

ipcMain.handle('app:closeNow', async () => {
  forceClose = true;
  if (win) win.close();
});

ipcMain.handle('app:info', async () => ({
  version: app.getVersion(),
  platform: process.platform,
  picturesDir: app.getPath('pictures')
}));

ipcMain.handle('settings:get', async () => settings.getPublic());
ipcMain.handle('settings:set', async (_e, patch) => settings.update(patch));

ipcMain.handle('ai:edit', async (_e, payload) => {
  try {
    const recentPrompts = settings.addRecentPrompt(payload.prompt);
    // Nur fuer den automatischen Test: liefert das Eingabebild unveraendert zurueck, mit Beispiel-Verbrauch
    if (process.env.BW_FAKE_AI) {
      await new Promise((r) => setTimeout(r, 300));
      const usage = { input: 1300, output: 1100, textIn: 60, imageIn: 1240 };
      return { ok: true, dataUrl: payload.dataUrl, usage, cost: ai.estimateCost(usage, settings.getFull().prices), recentPrompts };
    }
    const s = settings.getFull();
    const result = await ai.editImage({ settings: s, dataUrl: payload.dataUrl, prompt: payload.prompt });
    return { ok: true, dataUrl: result.dataUrl, usage: result.usage, cost: ai.estimateCost(result.usage, s.prices), recentPrompts };
  } catch (err) {
    return { ok: false, error: String(err && err.message || err) };
  }
});

ipcMain.handle('ai:test', async () => {
  try {
    const s = settings.getFull();
    const result = await ai.testConnection(s);
    return { ok: true, detail: result };
  } catch (err) {
    return { ok: false, error: String(err && err.message || err) };
  }
});

// Freistellen: Maske vom Hilfsprogramm (Apple Vision)
ipcMain.handle('image:removeBackground', async (_e, bytes) => {
  try {
    return await background.removeBackground(bytes);
  } catch (err) {
    return { ok: false, error: String(err && err.message || err) };
  }
});

ipcMain.handle('shell:openExternal', async (_e, url) => {
  if (/^https?:/.test(url)) await shell.openExternal(url);
});

// ---------- App-Lebenszyklus ----------

app.whenReady().then(() => {
  settings.init(app);
  buildMenu();
  createWindow();
  // Datei als Startargument (Windows/Linux oder Testlauf)
  const p = argvFilePath(process.argv);
  if (p) queueOpen(p);

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

// Fenster zu = Programm beendet (einfacher fuer Einsteiger, auch auf dem Mac)
app.on('window-all-closed', () => {
  app.quit();
});
