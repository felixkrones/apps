'use strict';
// Bruecke zwischen Oberflaeche (Renderer) und Hauptprozess. Nur diese Funktionen sind im Fenster sichtbar.

const { contextBridge, ipcRenderer, webUtils } = require('electron');

contextBridge.exposeInMainWorld('api', {
  // Dateien
  openDialog: () => ipcRenderer.invoke('dialog:open'),
  readFile: (filePath) => ipcRenderer.invoke('file:read', filePath),
  readBytes: (payload) => ipcRenderer.invoke('file:readBytes', payload),
  pathForFile: (file) => {
    try {
      return webUtils.getPathForFile(file) || '';
    } catch (_) {
      return '';
    }
  },
  saveDialog: (opts) => ipcRenderer.invoke('dialog:save', opts),
  writeImage: (payload) => ipcRenderer.invoke('file:write', payload),

  // Zwischenablage
  clipboardWriteImage: (dataUrl) => ipcRenderer.invoke('clipboard:writeImage', dataUrl),
  clipboardReadImage: () => ipcRenderer.invoke('clipboard:readImage'),
  webEdit: (action) => ipcRenderer.invoke('web:edit', action),

  // Menues und Dialoge
  showContextMenu: (items) => ipcRenderer.invoke('menu:context', items),
  showMessage: (opts) => ipcRenderer.invoke('dialog:message', opts),

  // App
  setDirty: (dirty) => ipcRenderer.invoke('app:setDirty', dirty),
  setEditableFocus: (focused) => ipcRenderer.invoke('app:editableFocus', focused),
  closeNow: () => ipcRenderer.invoke('app:closeNow'),
  appInfo: () => ipcRenderer.invoke('app:info'),
  openExternal: (url) => ipcRenderer.invoke('shell:openExternal', url),

  // Einstellungen und KI
  getSettings: () => ipcRenderer.invoke('settings:get'),
  setSettings: (patch) => ipcRenderer.invoke('settings:set', patch),
  aiEdit: (payload) => ipcRenderer.invoke('ai:edit', payload),
  aiTest: () => ipcRenderer.invoke('ai:test'),

  // Freistellen (Hintergrund entfernen)
  removeBackground: (bytes) => ipcRenderer.invoke('image:removeBackground', bytes),

  // Ereignisse vom Hauptprozess
  onOpenPath: (cb) => ipcRenderer.on('open-path', (_e, p) => cb(p)),
  onMenuCommand: (cb) => ipcRenderer.on('menu-command', (_e, cmd) => cb(cmd)),
  onRequestSaveThenClose: (cb) => ipcRenderer.on('request-save-then-close', () => cb())
});
