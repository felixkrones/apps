'use strict';
// Bildwerkstatt – Oberflaeche und Ablauf (Oeffnen, Speichern, Werkzeuge, Dialoge, KI)

(function () {
  const $ = (sel) => document.querySelector(sel);
  const api = window.api;

  // ---------- Zustand ----------
  const state = {
    source: null,      // { name, path } der geoeffneten Datei
    savePath: null,    // Pfad, unter dem zuletzt gespeichert wurde
    dirty: false,
    settings: null,
    aiBusy: false
  };

  const COLORS = ['#000000', '#ffffff', '#868e96', '#e03131', '#f76707', '#fcc419', '#40c057', '#2b8a3e', '#22b8cf', '#1c7ed6', '#1e3a8a', '#7950f2', '#e64980', '#a0522d'];

  const TOOLS = [
    { id: 'select', label: 'Auswählen', icon: 'select', hint: 'Ziehen Sie einen Rahmen um den Bereich. Rechtsklick: Kopieren, Ausschneiden, Zuschneiden.' },
    { id: 'pencil', label: 'Stift', icon: 'pencil', hint: 'Mit gedrückter Maustaste zeichnen.' },
    { id: 'eraser', label: 'Radierer', icon: 'eraser', hint: 'Mit gedrückter Maustaste wegradieren.' },
    { id: 'line', label: 'Linie', icon: 'line', hint: 'Von Anfang bis Ende ziehen. Danach lässt sich die Linie noch verschieben.' },
    { id: 'arrow', label: 'Pfeil', icon: 'arrow', hint: 'Vom Pfeilanfang zur Pfeilspitze ziehen.' },
    { id: 'rect', label: 'Rechteck', icon: 'rect', hint: 'Rahmen aufziehen. Danach lässt sich das Rechteck noch verschieben und in der Größe ändern.' },
    { id: 'ellipse', label: 'Kreis', icon: 'ellipse', hint: 'Rahmen aufziehen. Danach lässt sich der Kreis noch verschieben und in der Größe ändern.' },
    { id: 'text', label: 'Text', icon: 'text', hint: 'Klicken Sie an die Stelle, an der der Text stehen soll, und tippen Sie. Zum Abschließen auf „Fertig“ klicken.' },
    { id: 'fill', label: 'Füllen', icon: 'fill', hint: 'Klicken Sie auf eine Fläche, um sie mit der Farbe zu füllen.' }
  ];

  const SELECT_SHAPES = [
    { id: 'rect', label: 'Rechteck', icon: 'shapeRect' },
    { id: 'ellipse', label: 'Kreis', icon: 'shapeEllipse' },
    { id: 'rounded', label: 'Abgerundet', icon: 'shapeRounded' },
    { id: 'heart', label: 'Herz', icon: 'shapeHeart' },
    { id: 'star', label: 'Stern', icon: 'shapeStar' },
    { id: 'lasso', label: 'Freihand', icon: 'shapeLasso' }
  ];

  // ---------- Editor ----------
  const editor = new Editor({
    canvas: $('#canvas'),
    overlay: $('#overlay'),
    viewport: $('#viewport'),
    stage: $('#stage'),
    onChange: handleEditorChange,
    onPendingText: positionTextEditor,
    onPendingChange: positionPendingBar,
    onZoom: (z) => { $('#zoom-pct').textContent = Math.round(z * 100) + ' %'; }
  });

  // ---------- Aufbau der Leisten ----------

  function tbButton(id, label, iconName, title, cls) {
    const b = document.createElement('button');
    b.className = 'tb' + (cls ? ' ' + cls : '');
    b.id = 'tb-' + id;
    b.title = title || label;
    b.innerHTML = icon(iconName) + '<span>' + label + '</span>';
    return b;
  }

  function buildToolbar() {
    const tb = $('#toolbar');
    const groups = [
      [['open', 'Öffnen', 'open', 'Bild oder PDF öffnen'], ['new', 'Neu', 'newFile', 'Neues leeres Bild'], ['save', 'Speichern', 'save', 'Bild speichern'], ['saveAs', 'Speichern als', 'saveAs', 'Unter neuem Namen speichern']],
      [['undo', 'Rückgängig', 'undo', 'Letzten Schritt rückgängig machen'], ['redo', 'Wiederholen', 'redo', 'Rückgängig gemachten Schritt wiederholen']],
      [['copy', 'Kopieren', 'copy', 'Auswahl (oder ganzes Bild) in die Zwischenablage kopieren'], ['cut', 'Ausschneiden', 'cut', 'Auswahl ausschneiden und in die Zwischenablage legen'], ['paste', 'Einfügen', 'paste', 'Bild aus der Zwischenablage einfügen'], ['crop', 'Zuschneiden', 'crop', 'Bild auf die Auswahl zuschneiden']],
      [['rotateLeft', 'Links drehen', 'rotateLeft', 'Um 90° nach links drehen'], ['rotateRight', 'Rechts drehen', 'rotateRight', 'Um 90° nach rechts drehen'], ['flip', 'Spiegeln', 'flipH', 'Horizontal spiegeln'], ['resize', 'Größe', 'resize', 'Bildgröße ändern'], ['adjust', 'Anpassen', 'adjust', 'Farbe, Helligkeit, Kontrast und Schärfe anpassen'], ['bgremove', 'Hintergrund<br>entfernen', 'bgremove', 'Hintergrund entfernen: nur das Motiv bleibt, der Rest wird durchsichtig (mit Auswahl nur in der Auswahl)']],
      [['ai', 'KI-Bearbeitung', 'ai', 'Bild mit Worten verändern lassen']]
    ];
    for (const g of groups) {
      const div = document.createElement('div');
      div.className = 'group';
      for (const [id, label, ic, title, cls] of g) div.appendChild(tbButton(id, label, ic, title, cls));
      tb.appendChild(div);
    }
    // Hilfe und Einstellungen sitzen unten rechts in der Statusleiste, damit die Werkzeugleiste schmal bleibt
    const right = $('#statusbar .zoom');
    const mkSmall = (id, label, ic, title) => {
      const b = document.createElement('button');
      b.id = 'tb-' + id; b.title = title; b.className = 'status-btn';
      b.innerHTML = icon(ic) + label;
      right.appendChild(b);
    };
    mkSmall('help', 'Hilfe', 'help', 'Kurze Erklärung der Werkzeuge');
    mkSmall('settings', 'Einstellungen', 'settings', 'KI-Dienst einrichten');

    const on = (id, fn) => $('#tb-' + id).addEventListener('click', fn);
    on('open', openFileDialog);
    on('new', showNewDialog);
    on('save', () => saveImage(false));
    on('saveAs', () => saveImage(true));
    on('undo', () => editor.undo());
    on('redo', () => editor.redo());
    on('copy', copySelection);
    on('cut', cutSelection);
    on('paste', pasteImage);
    on('crop', () => editor.cropToSelection());
    on('rotateLeft', () => editor.rotate(-90));
    on('rotateRight', () => editor.rotate(90));
    on('flip', () => editor.flip(true));
    on('resize', showResizeDialog);
    on('adjust', showAdjustDialog);
    on('bgremove', removeBackground);
    on('ai', showAiDialog);
    on('help', showHelpDialog);
    on('settings', showSettingsDialog);
  }

  function buildTools() {
    const box = $('#tools');
    for (const t of TOOLS) {
      const b = document.createElement('button');
      b.className = 'tool' + (t.id === editor.tool ? ' active' : '');
      b.dataset.tool = t.id;
      b.title = t.hint;
      b.innerHTML = icon(t.icon) + '<span>' + t.label + '</span>';
      b.addEventListener('click', () => selectTool(t.id));
      box.appendChild(b);
    }
  }

  function selectTool(id) {
    editor.setTool(id);
    document.querySelectorAll('#tools .tool').forEach((b) => b.classList.toggle('active', b.dataset.tool === id));
    const t = TOOLS.find((x) => x.id === id);
    $('#status-hint').textContent = t ? t.hint : '';
    renderOptions();
  }

  // ---------- Optionsleiste ----------

  function renderOptions() {
    const bar = $('#optionsbar');
    bar.innerHTML = '';
    const tool = editor.tool;
    const add = (el) => bar.appendChild(el);

    if (tool === 'select') {
      const seg = document.createElement('div');
      seg.className = 'opt';
      seg.innerHTML = '<span class="opt-label">Form:</span>';
      const s = document.createElement('div');
      s.className = 'seg';
      for (const sh of SELECT_SHAPES) {
        const b = document.createElement('button');
        b.className = sh.id === editor.selectShape ? 'active' : '';
        b.innerHTML = icon(sh.icon) + sh.label;
        b.title = 'Auswahl als ' + sh.label;
        b.addEventListener('click', () => { editor.selectShape = sh.id; renderOptions(); });
        s.appendChild(b);
      }
      seg.appendChild(s);
      add(seg);

      const actions = document.createElement('div');
      actions.className = 'opt';
      const has = editor.hasSelection();
      const mk = (label, ic, fn, cls) => {
        const b = document.createElement('button');
        b.className = 'btn' + (cls ? ' ' + cls : '');
        b.innerHTML = icon(ic) + label;
        b.disabled = !has;
        b.addEventListener('click', fn);
        return b;
      };
      actions.appendChild(mk('Kopieren', 'copy', copySelection));
      actions.appendChild(mk('Ausschneiden', 'cut', cutSelection));
      actions.appendChild(mk('Zuschneiden', 'crop', () => editor.cropToSelection()));
      actions.appendChild(mk('Inhalt löschen', 'trash', () => editor.deleteSelection()));
      actions.appendChild(mk('Auswahl aufheben', 'deselect', () => editor.deselect()));
      add(actions);
      const hint = document.createElement('span');
      hint.className = 'opt-hint';
      hint.textContent = has ? 'Bereich ausgewählt. Kopiert wird nur der Inhalt der Form.' : 'Rahmen um den gewünschten Bereich ziehen.';
      add(hint);
      return;
    }

    if (tool !== 'eraser') add(colorPicker());

    if (tool === 'pencil' || tool === 'eraser' || tool === 'line' || tool === 'arrow' || tool === 'rect' || tool === 'ellipse') {
      add(sizeSlider('Strichstärke', 'size', 1, 80, editor.size));
    }
    if (tool === 'rect' || tool === 'ellipse') {
      const seg = document.createElement('div');
      seg.className = 'opt';
      seg.innerHTML = '<span class="opt-label">Art:</span>';
      const s = document.createElement('div');
      s.className = 'seg';
      const mk = (label, val) => {
        const b = document.createElement('button');
        b.className = editor.fill === val ? 'active' : '';
        b.textContent = label;
        b.addEventListener('click', () => { editor.setOption('fill', val); renderOptions(); });
        return b;
      };
      s.appendChild(mk('Nur Rahmen', false));
      s.appendChild(mk('Gefüllt', true));
      seg.appendChild(s);
      add(seg);
    }
    if (tool === 'text') {
      add(sizeSlider('Schriftgröße', 'fontSize', 10, 240, editor.fontSize));
      const b = document.createElement('button');
      b.className = 'btn' + (editor.bold ? ' primary' : '');
      b.innerHTML = icon('bold') + 'Fett';
      b.addEventListener('click', () => { editor.setOption('bold', !editor.bold); renderOptions(); });
      const wrap = document.createElement('div');
      wrap.className = 'opt';
      wrap.appendChild(b);
      add(wrap);
    }
    if (editor.hasPending()) {
      const wrap = document.createElement('div');
      wrap.className = 'opt';
      const ok = document.createElement('button');
      ok.className = 'btn primary';
      ok.innerHTML = icon('check') + 'Fertig';
      ok.addEventListener('click', () => editor.commitPending());
      wrap.appendChild(ok);
      add(wrap);
    }
  }

  function colorPicker() {
    const wrap = document.createElement('div');
    wrap.className = 'opt';
    wrap.innerHTML = '<span class="opt-label">Farbe:</span>';
    const sw = document.createElement('div');
    sw.className = 'swatches';
    for (const c of COLORS) {
      const b = document.createElement('button');
      b.className = 'swatch' + (c.toLowerCase() === editor.color.toLowerCase() ? ' active' : '');
      b.style.background = c;
      b.title = c;
      b.addEventListener('click', () => { editor.setOption('color', c); renderOptions(); });
      sw.appendChild(b);
    }
    const custom = document.createElement('input');
    custom.type = 'color';
    custom.className = 'swatch-custom';
    custom.title = 'Eigene Farbe wählen';
    custom.value = editor.color;
    custom.addEventListener('input', () => { editor.setOption('color', custom.value); });
    custom.addEventListener('change', () => renderOptions());
    sw.appendChild(custom);
    wrap.appendChild(sw);
    return wrap;
  }

  function sizeSlider(label, prop, min, max, value) {
    const wrap = document.createElement('div');
    wrap.className = 'opt';
    wrap.innerHTML = '<span class="opt-label">' + label + ':</span>';
    const input = document.createElement('input');
    input.type = 'range';
    input.min = min; input.max = max; input.value = value;
    const out = document.createElement('span');
    out.className = 'opt-label';
    out.style.minWidth = '34px';
    out.textContent = value;
    const prev = document.createElement('div');
    prev.className = 'size-preview';
    const dot = document.createElement('i');
    const paint = () => {
      const v = Number(input.value);
      out.textContent = v;
      const d = prop === 'fontSize' ? Math.min(40, v / 4) : Math.min(40, v);
      dot.style.width = dot.style.height = Math.max(2, d) + 'px';
      dot.style.background = editor.tool === 'eraser' ? '#333' : editor.color;
    };
    prev.appendChild(dot);
    paint();
    input.addEventListener('input', () => { editor.setOption(prop, Number(input.value)); paint(); });
    wrap.appendChild(input);
    wrap.appendChild(out);
    if (prop !== 'fontSize') wrap.appendChild(prev);
    return wrap;
  }

  // ---------- Reaktion auf Aenderungen ----------

  function handleEditorChange(ev) {
    if (ev.type === 'load') {
      $('#stage').classList.remove('hidden');
      $('#empty').classList.add('hidden');
      setDirty(false);
      if (ev.scaled) toast('Das Bild war sehr groß und wurde auf 6000 Pixel verkleinert.');
    } else if (ev.type === 'edit' || (ev.type === 'pending' && editor.hasPending())) {
      setDirty(true);
    }
    refreshButtons();
    if (ev.type === 'selection' || ev.type === 'pending' || ev.type === 'edit' || ev.type === 'load') renderOptions();
  }

  function setDirty(d) {
    state.dirty = d;
    api.setDirty(d);
    updateTitle();
  }

  function updateTitle() {
    const name = state.savePath ? baseName(state.savePath) : (state.source && state.source.name) || (editor.hasImage ? 'Unbenannt' : '');
    document.title = (name ? name + (state.dirty ? ' – geändert' : '') + ' – ' : '') + 'Bildwerkstatt';
    $('#status-file').textContent = name || 'Kein Bild geöffnet';
    $('#status-dims').textContent = editor.hasImage ? editor.width + ' × ' + editor.height + ' Pixel' : '';
  }

  function refreshButtons() {
    const has = editor.hasImage;
    const sel = editor.hasSelection();
    const dis = (id, v) => { $('#tb-' + id).disabled = v; };
    for (const id of ['save', 'saveAs', 'copy', 'rotateLeft', 'rotateRight', 'flip', 'resize', 'adjust', 'bgremove', 'ai']) dis(id, !has);
    dis('undo', !has || !(editor.canUndo() || editor.hasPending()));
    dis('redo', !has || !editor.canRedo());
    dis('cut', !has || !sel);
    dis('crop', !has || !sel);
    document.querySelectorAll('#tools .tool').forEach((b) => { b.disabled = !has; });
    updateTitle();
  }

  // ---------- Text-Overlay ----------

  const textEl = $('#textedit');
  function positionTextEditor(p) {
    if (!p) {
      textEl.style.display = 'none';
      textEl.value = '';
      setTimeout(syncEditableFocus, 0);
      return;
    }
    const z = editor.zoom;
    textEl.style.display = 'block';
    textEl.style.left = (p.x * z) + 'px';
    textEl.style.top = (p.y * z) + 'px';
    textEl.style.fontSize = (p.fontSize * z) + 'px';
    textEl.style.fontWeight = p.bold ? 'bold' : 'normal';
    textEl.style.color = p.color;
    if (textEl.value !== p.text) textEl.value = p.text;
    autosizeText();
    // Fokus erst nach dem Mausklick setzen, sonst nimmt der Klick ihn gleich wieder weg
    if (document.activeElement !== textEl) setTimeout(() => { if (textEl.style.display !== 'none') textEl.focus(); }, 0);
  }

  function autosizeText() {
    textEl.style.width = '10px';
    textEl.style.height = '10px';
    const w = textEl.scrollWidth + 4, h = textEl.scrollHeight;
    textEl.style.width = w + 'px';
    textEl.style.height = h + 'px';
    editor.updatePendingText(textEl.value, w / editor.zoom, h / editor.zoom);
  }
  textEl.addEventListener('input', autosizeText);
  textEl.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { editor.commitPending(); e.preventDefault(); }
    e.stopPropagation();
  });
  // Dem Hauptprozess sagen, ob ein Textfeld den Fokus hat (dann gehen Tastenkuerzel ans Textfeld, nicht an die Leinwand).
  // Wird ein fokussiertes Feld entfernt oder versteckt, feuert kein focusout, deshalb zusaetzlich nach Klicks und Dialogen pruefen.
  let lastEditableFocus = null;
  function syncEditableFocus() {
    const v = isEditableFocused();
    if (v !== lastEditableFocus) { lastEditableFocus = v; api.setEditableFocus(v); }
  }
  const syncSoon = () => setTimeout(syncEditableFocus, 0);
  document.addEventListener('focusin', syncEditableFocus);
  document.addEventListener('focusout', syncSoon);
  document.addEventListener('pointerdown', syncSoon, true);
  window.addEventListener('focus', syncSoon);

  // Schwebende Leiste "Fertig / Verwerfen"
  const bar = $('#pending-bar');
  bar.innerHTML = '<button class="btn primary" id="pb-ok">' + icon('check') + 'Fertig</button><button class="btn" id="pb-cancel">' + icon('x') + 'Verwerfen</button>';
  $('#pb-ok').addEventListener('click', () => editor.commitPending());
  $('#pb-cancel').addEventListener('click', () => editor.discardPending());
  // Ein Klick auf die Leiste darf den Text nicht als "daneben geklickt" werten
  bar.addEventListener('pointerdown', (e) => e.stopPropagation());

  function positionPendingBar(rect) {
    if (!rect) { bar.style.display = 'none'; return; }
    const z = editor.zoom;
    bar.style.display = 'flex';
    const stageW = editor.width * z;
    let left = (rect.x + rect.w / 2) * z - bar.offsetWidth / 2;
    left = Math.max(4, Math.min(stageW - bar.offsetWidth - 4, left));
    let top = (rect.y + rect.h) * z + 12;
    if (top + bar.offsetHeight > editor.height * z - 4) top = rect.y * z - bar.offsetHeight - 12;
    if (top < 4) top = 4;
    bar.style.left = left + 'px';
    bar.style.top = top + 'px';
  }

  // ---------- Oeffnen ----------

  function baseName(p) { return (p || '').split('/').pop(); }
  function dirName(p) { const i = (p || '').lastIndexOf('/'); return i > 0 ? p.slice(0, i) : ''; }
  function extOf(name) { const m = /\.([a-z0-9]+)$/i.exec(name || ''); return m ? m[1].toLowerCase() : ''; }
  function stripExt(name) { return (name || '').replace(/\.[a-z0-9]+$/i, ''); }

  async function confirmDiscard() {
    if (!state.dirty) return true;
    const r = await api.showMessage({
      type: 'question', title: 'Änderungen speichern?',
      message: 'Das aktuelle Bild wurde verändert.',
      detail: 'Möchten Sie es speichern, bevor Sie fortfahren?',
      buttons: ['Speichern', 'Nicht speichern', 'Abbrechen'], defaultId: 0, cancelId: 2
    });
    if (r === 2) return false;
    if (r === 0) return saveImage(false);
    return true;
  }

  async function openFileDialog() {
    if (!(await confirmDiscard())) return;
    const res = await api.openDialog();
    if (res) await handleOpenResult(res);
  }

  async function openPath(p) {
    if (!(await confirmDiscard())) return;
    const res = await api.readFile(p);
    await handleOpenResult(res);
  }

  async function handleOpenResult(res) {
    if (!res) return;
    if (!res.ok) { await api.showMessage({ type: 'error', title: 'Öffnen nicht möglich', message: res.error || 'Unbekannter Fehler' }); return; }
    if (res.kind === 'pdf') { await openPdf(res); return; }
    try {
      const img = await loadImageElement(res.dataUrl);
      editor.loadImage(img, { name: res.name, path: res.path });
      state.source = { name: res.name, path: res.path };
      state.savePath = null;
      selectTool('select');
      updateTitle();
    } catch (err) {
      await api.showMessage({ type: 'error', title: 'Öffnen nicht möglich', message: 'Dieses Bildformat wird leider nicht unterstützt.', detail: String(err && err.message || '') });
    }
  }

  function loadImageElement(src) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      img.onload = () => resolve(img);
      img.onerror = () => reject(new Error('Bild konnte nicht gelesen werden'));
      img.src = src;
    });
  }

  // ---------- PDF ----------

  let pdfjsPromise = null;
  function getPdfjs() {
    if (!pdfjsPromise) {
      pdfjsPromise = import('./vendor/pdf.min.mjs').then((lib) => {
        lib.GlobalWorkerOptions.workerSrc = new URL('./vendor/pdf.worker.min.mjs', location.href).href;
        return lib;
      });
    }
    return pdfjsPromise;
  }

  async function openPdf(res) {
    let pdf;
    try {
      const pdfjs = await getPdfjs();
      const bytes = Uint8Array.from(atob(res.pdfBase64), (c) => c.charCodeAt(0));
      pdf = await pdfjs.getDocument({ data: bytes }).promise;
    } catch (err) {
      await api.showMessage({ type: 'error', title: 'PDF nicht lesbar', message: 'Die PDF-Datei konnte nicht geöffnet werden.', detail: String(err && err.message || '') });
      return;
    }
    let pageNo = 1;
    if (pdf.numPages > 1) {
      pageNo = await choosePdfPage(pdf);
      if (!pageNo) return;
    }
    const c = document.createElement('canvas');
    try {
      const page = await pdf.getPage(pageNo);
      const base = page.getViewport({ scale: 1 });
      const scale = Math.max(2, 2400 / Math.max(base.width, base.height));
      const vp = page.getViewport({ scale });
      c.width = Math.round(vp.width); c.height = Math.round(vp.height);
      const cx = c.getContext('2d');
      cx.fillStyle = '#fff';
      cx.fillRect(0, 0, c.width, c.height);
      await page.render({ canvasContext: cx, viewport: vp }).promise;
    } catch (err) {
      await api.showMessage({ type: 'error', title: 'PDF nicht lesbar', message: 'Diese Seite konnte nicht dargestellt werden.', detail: String(err && err.message || '') });
      return;
    } finally {
      try { pdf.destroy(); } catch (_) { /* egal */ }
    }
    const name = stripExt(res.name) + (pdf.numPages > 1 ? ' Seite ' + pageNo : '') + '.png';
    editor.loadImage(c, { name, path: null });
    state.source = { name, path: res.path, fromPdf: true };
    state.savePath = null;
    selectTool('select');
    updateTitle();
  }

  function choosePdfPage(pdf) {
    return new Promise((resolve) => {
      const body = document.createElement('div');
      body.innerHTML = '<p>Diese PDF-Datei hat ' + pdf.numPages + ' Seiten. Welche Seite möchten Sie öffnen?</p>';
      const grid = document.createElement('div');
      grid.className = 'pages';
      body.appendChild(grid);
      const dlg = openDialog({ title: 'Seite wählen', body, wide: true, onClose: () => resolve(0), buttons: [{ label: 'Abbrechen', onClick: () => { dlg.close(); resolve(0); } }] });
      const max = Math.min(pdf.numPages, 60);
      (async () => {
        for (let i = 1; i <= max; i++) {
          if (currentDialog !== dlg) return; // Dialog wurde geschlossen
          let page;
          try { page = await pdf.getPage(i); } catch (_) { continue; }
          const vp0 = page.getViewport({ scale: 1 });
          const vp = page.getViewport({ scale: 160 / Math.max(vp0.width, vp0.height) });
          const c = document.createElement('canvas');
          c.width = Math.round(vp.width); c.height = Math.round(vp.height);
          const cx = c.getContext('2d');
          cx.fillStyle = '#fff'; cx.fillRect(0, 0, c.width, c.height);
          try { await page.render({ canvasContext: cx, viewport: vp }).promise; } catch (_) { /* leere Vorschau */ }
          const btn = document.createElement('button');
          btn.className = 'page';
          btn.appendChild(c);
          const cap = document.createElement('span');
          cap.textContent = 'Seite ' + i;
          btn.appendChild(cap);
          btn.addEventListener('click', () => { dlg.close(); resolve(i); });
          grid.appendChild(btn);
        }
        if (pdf.numPages > max) {
          const more = document.createElement('p');
          more.textContent = 'Es werden nur die ersten ' + max + ' Seiten angezeigt.';
          body.appendChild(more);
        }
      })();
    });
  }

  // ---------- Speichern ----------

  async function saveImage(forceDialog) {
    if (!editor.hasImage) return false;
    editor.commitPending();
    let target = state.savePath;
    if (!target || forceDialog) {
      const srcName = state.source && state.source.name;
      const srcExt = extOf(srcName);
      const fmt = (srcExt === 'jpg' || srcExt === 'jpeg') ? 'jpg' : 'png';
      const suggested = (srcName ? stripExt(srcName) + ' bearbeitet' : 'Bild') + '.' + fmt;
      const dir = state.savePath ? dirName(state.savePath) : (state.source && state.source.path ? dirName(state.source.path) : '');
      target = await api.saveDialog({ defaultPath: dir ? dir + '/' + suggested : undefined, suggestedName: suggested, format: fmt });
      if (!target) return false;
    }
    let ext = extOf(target);
    if (!['png', 'jpg', 'jpeg'].includes(ext)) { target += '.png'; ext = 'png'; }
    // JPEG kennt keine Durchsichtigkeit: vorher fragen, damit ein freigestelltes Bild nicht weiss hinterlegt wird
    if (ext !== 'png' && editor.hasTransparency()) {
      const choice = await api.showMessage({
        type: 'warning', title: 'Durchsichtige Bereiche',
        message: 'Das Bild hat durchsichtige Bereiche, zum Beispiel einen entfernten Hintergrund.',
        detail: 'Im JPEG-Format werden diese Bereiche weiß. Als PNG bleiben sie durchsichtig.',
        buttons: ['Als PNG speichern', 'Trotzdem als JPEG', 'Abbrechen'], defaultId: 0, cancelId: 2
      });
      if (choice === 2) return false;
      if (choice === 0) { target = target.slice(0, target.length - ext.length) + 'png'; ext = 'png'; }
    }
    const dataUrl = editor.toDataUrl(ext === 'png' ? 'png' : 'jpeg', 0.92);
    const res = await api.writeImage({ path: target, dataUrl });
    if (!res.ok) { await api.showMessage({ type: 'error', title: 'Speichern fehlgeschlagen', message: res.error }); return false; }
    state.savePath = target;
    setDirty(false);
    toast('Gespeichert: ' + baseName(target));
    return true;
  }

  // ---------- Zwischenablage ----------

  async function copySelection() {
    if (!editor.hasImage) return;
    editor.commitPending();
    const dataUrl = editor.copyDataUrl();
    if (!dataUrl) return;
    const r = await api.clipboardWriteImage(dataUrl);
    if (r.ok) toast(editor.hasSelection() ? 'Ausgewählter Bereich kopiert. Sie können ihn jetzt woanders einfügen.' : 'Ganzes Bild kopiert.');
    else toast('Kopieren fehlgeschlagen: ' + (r.error || ''));
  }

  async function cutSelection() {
    if (!editor.hasSelection()) return;
    editor.commitPending();
    const dataUrl = editor.copyDataUrl();
    if (!dataUrl) return;
    const r = await api.clipboardWriteImage(dataUrl);
    if (!r.ok) { toast('Ausschneiden fehlgeschlagen: ' + (r.error || '')); return; }
    editor.deleteSelection();
    toast('Ausgeschnitten. Der Bereich liegt jetzt in der Zwischenablage.');
  }

  async function pasteImage() {
    const dataUrl = await api.clipboardReadImage();
    if (!dataUrl) { toast('In der Zwischenablage ist kein Bild.'); return; }
    let img;
    try {
      img = await loadImageElement(dataUrl);
    } catch (_) {
      toast('Das Bild aus der Zwischenablage konnte nicht gelesen werden.');
      return;
    }
    if (!editor.hasImage) {
      editor.loadImage(img, { name: 'Eingefügtes Bild', path: null });
      state.source = { name: 'Eingefügtes Bild.png', path: null };
      state.savePath = null;
      selectTool('select');
      updateTitle();
    } else {
      editor.placeImage(img);
      toast('Eingefügt. Verschieben Sie das Bild und klicken Sie auf „Fertig“.');
    }
  }

  // ---------- Kontextmenue ----------

  async function showContextMenu(e) {
    e.preventDefault();
    const items = [];
    if (!editor.hasImage) {
      items.push({ id: 'open', label: 'Bild öffnen…' }, { id: 'paste', label: 'Aus Zwischenablage einfügen' }, { id: 'new', label: 'Neues Bild…' });
    } else {
      if (editor.hasPending()) items.push({ id: 'commit', label: 'Fertig (übernehmen)' }, { id: 'discard', label: 'Verwerfen' }, { type: 'separator' });
      if (editor.hasSelection()) {
        items.push(
          { id: 'copy', label: 'Auswahl kopieren' },
          { id: 'cut', label: 'Auswahl ausschneiden' },
          { id: 'crop', label: 'Auf Auswahl zuschneiden' },
          { id: 'delete', label: 'Inhalt der Auswahl löschen' },
          { id: 'deselect', label: 'Auswahl aufheben' },
          { type: 'separator' }
        );
      } else {
        items.push({ id: 'copy', label: 'Ganzes Bild kopieren' });
      }
      items.push({ id: 'paste', label: 'Einfügen' }, { id: 'selectAll', label: 'Alles auswählen' }, { type: 'separator' });
      items.push({ id: 'undo', label: 'Rückgängig', enabled: editor.canUndo() || editor.hasPending() }, { id: 'redo', label: 'Wiederholen', enabled: editor.canRedo() });
      items.push({ type: 'separator' }, { id: 'save', label: 'Speichern' });
    }
    const id = await api.showContextMenu(items);
    runCommand(id);
  }

  function runCommand(cmd) {
    switch (cmd) {
      case 'open': openFileDialog(); break;
      case 'new': showNewDialog(); break;
      case 'save': saveImage(false); break;
      case 'saveAs': saveImage(true); break;
      case 'undo': editor.undo(); break;
      case 'redo': editor.redo(); break;
      case 'copy': copySelection(); break;
      case 'cut': cutSelection(); break;
      case 'paste': pasteImage(); break;
      case 'crop': editor.cropToSelection(); break;
      case 'delete': editor.deleteSelection(); break;
      case 'selectAll': editor.selectAll(); break;
      case 'deselect': editor.deselect(); break;
      case 'commit': editor.commitPending(); break;
      case 'discard': editor.discardPending(); break;
      case 'zoomIn': editor.zoomBy(1.25); break;
      case 'zoomOut': editor.zoomBy(0.8); break;
      case 'zoomFit': editor.zoomToFit(); break;
      case 'settings': showSettingsDialog(); break;
      case 'about': showHelpDialog(); break;
      default: break;
    }
  }

  function isEditableFocused() {
    const el = document.activeElement;
    return el && (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA' || el.isContentEditable);
  }

  // Menuebefehle aus dem Hauptprozess: in Textfeldern normal arbeiten, sonst auf die Leinwand anwenden
  api.onMenuCommand((cmd) => {
    if (isEditableFocused() && ['cut', 'copy', 'paste', 'selectAll', 'undo', 'redo'].includes(cmd)) {
      api.webEdit(cmd);
      return;
    }
    if ($('#modal').classList.contains('open') && !['settings', 'about'].includes(cmd)) return;
    runCommand(cmd);
  });

  api.onOpenPath((p) => openPath(p));

  api.onRequestSaveThenClose(async () => {
    const ok = await saveImage(false);
    if (ok) api.closeNow();
  });

  // Rechtsklick in Textfeldern: natives Menue mit Einfuegen usw.
  document.addEventListener('contextmenu', async (e) => {
    const t = e.target;
    if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA')) {
      e.preventDefault();
      const id = await api.showContextMenu([
        { id: 'cut', label: 'Ausschneiden' }, { id: 'copy', label: 'Kopieren' }, { id: 'paste', label: 'Einfügen' }, { type: 'separator' }, { id: 'selectAll', label: 'Alles auswählen' }
      ]);
      if (id) { t.focus(); api.webEdit(id); }
      return;
    }
    if (t.closest && (t.closest('#viewport'))) showContextMenu(e);
  });

  // ---------- Ziehen und Ablegen ----------

  const vp = $('#viewport');
  let dragCounter = 0;
  window.addEventListener('dragenter', (e) => { e.preventDefault(); dragCounter++; vp.classList.add('dragging'); });
  window.addEventListener('dragleave', (e) => { e.preventDefault(); dragCounter = Math.max(0, dragCounter - 1); if (!dragCounter) vp.classList.remove('dragging'); });
  window.addEventListener('dragover', (e) => { e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; });
  window.addEventListener('drop', async (e) => {
    e.preventDefault();
    dragCounter = 0;
    vp.classList.remove('dragging');
    if ($('#modal').classList.contains('open')) return;
    const files = e.dataTransfer && e.dataTransfer.files;
    if (!files || !files.length) { toast('Bitte eine Bilddatei vom Schreibtisch oder aus einem Ordner hierher ziehen.'); return; }
    const file = files[0];
    if (!(await confirmDiscard())) return;
    const p = api.pathForFile(file);
    let res;
    if (p) {
      res = await api.readFile(p);
    } else {
      const buf = await file.arrayBuffer();
      let bin = '';
      const bytes = new Uint8Array(buf);
      for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      res = await api.readBytes({ name: file.name || 'Bild.png', base64: btoa(bin) });
    }
    await handleOpenResult(res);
  });

  // ---------- Tastatur (nur das Noetigste) ----------

  // Tastenkuerzel mit Cmd (Mac) bzw. Strg. Auf dem Mac faengt der Hauptprozess sie normalerweise schon vorher ab
  // (before-input-event); dies hier ist der Rueckfall, damit sie in jedem Fall funktionieren.
  const SHORTCUTS = { z: 'undo', y: 'redo', c: 'copy', x: 'cut', v: 'paste', a: 'selectAll', d: 'deselect', s: 'save', o: 'open', n: 'new', '0': 'zoomFit', '+': 'zoomIn', '=': 'zoomIn', '-': 'zoomOut' };
  document.addEventListener('keydown', (e) => {
    if (isEditableFocused()) return;
    if ($('#modal').classList.contains('open')) { if (e.key === 'Escape') closeDialog(); return; }
    const mod = navigator.platform.toLowerCase().includes('mac') ? e.metaKey : e.ctrlKey;
    if (mod && !e.altKey) {
      const k = e.key.toLowerCase();
      let cmd = SHORTCUTS[k] || null;
      if (k === 'z' && e.shiftKey) cmd = 'redo';
      if (k === 's' && e.shiftKey) cmd = 'saveAs';
      if (cmd) { e.preventDefault(); runCommand(cmd); return; }
    }
    if (e.key === 'Escape') {
      if (editor.hasPending()) editor.discardPending(); else editor.deselect();
    } else if ((e.key === 'Delete' || e.key === 'Backspace') && editor.hasSelection()) {
      editor.deleteSelection();
      e.preventDefault();
    } else if (e.key === 'Enter' && editor.hasPending()) {
      editor.commitPending();
    }
  });

  // ---------- Dialoge ----------

  const modal = $('#modal');
  let currentDialog = null;

  function openDialog(opts) {
    closeDialog();
    const d = document.createElement('div');
    d.className = 'dialog' + (opts.wide ? ' wide' : '') + (opts.side ? ' side' : '');
    const header = document.createElement('header');
    header.innerHTML = '<h2>' + opts.title + '</h2>';
    const close = document.createElement('button');
    close.className = 'close';
    close.title = 'Schließen';
    close.innerHTML = icon('x');
    header.appendChild(close);
    d.appendChild(header);
    const body = document.createElement('div');
    body.className = 'body';
    if (typeof opts.body === 'string') body.innerHTML = opts.body; else body.appendChild(opts.body);
    d.appendChild(body);
    const footer = document.createElement('footer');
    for (const b of opts.buttons || []) {
      const btn = document.createElement('button');
      btn.className = 'btn' + (b.primary ? ' primary' : '') + (b.left ? ' left' : '') + (b.cls ? ' ' + b.cls : '');
      btn.innerHTML = (b.icon ? icon(b.icon) : '') + b.label;
      btn.addEventListener('click', b.onClick);
      if (b.id) btn.id = b.id;
      footer.appendChild(btn);
    }
    if (opts.buttons && opts.buttons.length) d.appendChild(footer);
    modal.innerHTML = '';
    modal.appendChild(d);
    modal.classList.toggle('side', !!opts.side); // Seitenleiste: Bild bleibt sichtbar, kein Abdunkeln
    modal.classList.add('open');
    const handle = {
      el: d, body, footer,
      onClose: opts.onClose || null,
      close: () => { if (currentDialog === handle) { modal.classList.remove('open'); modal.innerHTML = ''; currentDialog = null; setTimeout(syncEditableFocus, 0); } },
      busy: false,
      // Schliessen durch X, Hintergrund oder Escape: wie "Abbrechen" (nicht waehrend die KI arbeitet)
      cancel: () => { if (handle.busy) return; handle.close(); if (handle.onClose) handle.onClose(); }
    };
    close.addEventListener('click', () => handle.cancel());
    currentDialog = handle;
    return handle;
  }

  function closeDialog() {
    if (currentDialog) currentDialog.cancel();
  }

  modal.addEventListener('mousedown', (e) => { if (e.target === modal && currentDialog && !modal.classList.contains('side')) currentDialog.cancel(); });

  // Neues Bild
  function showNewDialog() {
    confirmDiscard().then((ok) => {
      if (!ok) return;
      const body = document.createElement('div');
      body.innerHTML = '<p>Wie groß soll das neue, leere Bild sein?</p>';
      const grid = document.createElement('div');
      grid.className = 'presets';
      const presets = [
        ['Klein', 800, 600], ['Mittel', 1280, 960], ['Groß', 1920, 1080], ['Quadrat', 1080, 1080], ['Hochformat', 1080, 1440], ['Briefpapier (A4)', 2480, 3508]
      ];
      for (const [label, w, h] of presets) {
        const b = document.createElement('button');
        b.className = 'preset';
        const box = document.createElement('div');
        box.className = 'box';
        const f = 60 / Math.max(w, h);
        box.style.width = Math.round(w * f) + 'px'; box.style.height = Math.round(h * f) + 'px';
        b.appendChild(box);
        b.insertAdjacentHTML('beforeend', '<b>' + label + '</b><small>' + w + ' × ' + h + '</small>');
        b.addEventListener('click', () => {
          dlg.close();
          editor.newImage(w, h, '#ffffff');
          state.source = { name: 'Neues Bild.png', path: null };
          state.savePath = null;
          selectTool('pencil');
          updateTitle();
        });
        grid.appendChild(b);
      }
      body.appendChild(grid);
      const dlg = openDialog({ title: 'Neues Bild', body, buttons: [{ label: 'Abbrechen', onClick: () => dlg.close() }] });
    });
  }

  // Groesse aendern
  function showResizeDialog() {
    if (!editor.hasImage) return;
    editor.commitPending();
    const ow = editor.width, oh = editor.height;
    const body = document.createElement('div');
    body.innerHTML =
      '<p>Aktuelle Größe: ' + ow + ' × ' + oh + ' Pixel.</p>' +
      '<div class="chips" id="rs-chips"></div>' +
      '<div class="row"><div class="field"><label>Breite (Pixel)</label><input type="number" id="rs-w" min="1" max="12000" value="' + ow + '"></div>' +
      '<div class="field"><label>Höhe (Pixel)</label><input type="number" id="rs-h" min="1" max="12000" value="' + oh + '"></div></div>' +
      '<label class="check"><input type="checkbox" id="rs-lock" checked> Seitenverhältnis beibehalten</label>';
    const dlg = openDialog({
      title: 'Bildgröße ändern', body,
      buttons: [
        { label: 'Abbrechen', onClick: () => dlg.close() },
        { label: 'Größe ändern', primary: true, onClick: () => { const w = Number($('#rs-w').value), h = Number($('#rs-h').value); dlg.close(); if (w > 0 && h > 0) editor.resizeTo(w, h); } }
      ]
    });
    const wEl = $('#rs-w'), hEl = $('#rs-h'), lock = $('#rs-lock');
    wEl.addEventListener('input', () => { if (lock.checked) hEl.value = Math.max(1, Math.round(Number(wEl.value) * oh / ow)); });
    hEl.addEventListener('input', () => { if (lock.checked) wEl.value = Math.max(1, Math.round(Number(hEl.value) * ow / oh)); });
    const chips = $('#rs-chips');
    for (const pct of [25, 50, 75]) {
      const c = document.createElement('button');
      c.className = 'chip';
      c.textContent = pct + ' %';
      c.addEventListener('click', () => { wEl.value = Math.max(1, Math.round(ow * pct / 100)); hEl.value = Math.max(1, Math.round(oh * pct / 100)); });
      chips.appendChild(c);
    }
    for (const [label, w] of [['E-Mail-Größe (1200 breit)', 1200], ['Klein (800 breit)', 800]]) {
      const c = document.createElement('button');
      c.className = 'chip';
      c.textContent = label;
      c.addEventListener('click', () => { wEl.value = w; hEl.value = Math.max(1, Math.round(w * oh / ow)); });
      chips.appendChild(c);
    }
    wEl.focus(); wEl.select();
  }

  // Bild anpassen: wie die Bildkorrekturen in Word und PowerPoint (Vorschaubilder und Regler)
  const ADJUST_SLIDERS = [['brightness', 'Helligkeit'], ['contrast', 'Kontrast'], ['saturation', 'Farbkraft'], ['warmth', 'Wärme'], ['sharpness', 'Schärfe']];
  const ADJUST_NEUTRAL = { brightness: 0, contrast: 0, saturation: 0, warmth: 0, sharpness: 0, tone: 'none' };
  const ADJUST_PRESETS = [
    { label: 'Original', v: {} },
    { label: 'Schwarzweiß', v: { tone: 'gray' } },
    { label: 'Sepia', v: { tone: 'sepia' } },
    { label: 'Kräftiger', v: { saturation: 50 } },
    { label: 'Blasser', v: { saturation: -50 } },
    { label: 'Wärmer', v: { warmth: 50 } },
    { label: 'Kühler', v: { warmth: -50 } },
    { label: 'Schärfer', v: { sharpness: 50 } }
  ];

  function showAdjustDialog() {
    if (!editor.hasImage) return;
    editor.beginAdjust();
    const vals = Object.assign({}, ADJUST_NEUTRAL);
    const body = document.createElement('div');
    const intro = document.createElement('p');
    intro.textContent = editor.hasSelection()
      ? 'Die Änderungen gelten nur für die Auswahl. Klicken Sie auf ein Vorschaubild oder verschieben Sie die Regler.'
      : 'Klicken Sie auf ein Vorschaubild oder verschieben Sie die Regler. Das Bild zeigt sofort das Ergebnis.';
    body.appendChild(intro);

    // Vorschaubilder: ein Klick schaltet die Wirkung ein, ein zweiter wieder aus
    const isOn = (pv) => {
      const keys = Object.keys(pv);
      if (!keys.length) return Object.keys(ADJUST_NEUTRAL).every((k) => vals[k] === ADJUST_NEUTRAL[k]);
      return keys.every((k) => vals[k] === pv[k]);
    };
    const tiles = document.createElement('div');
    tiles.className = 'adjust-tiles';
    const thumb = editor.adjustThumb(160);
    const tileList = [];
    for (const p of ADJUST_PRESETS) {
      const t = document.createElement('button');
      t.className = 'adjust-tile';
      t.title = p.label;
      const lab = document.createElement('span');
      lab.textContent = p.label;
      t.append(Editor.renderAdjusted(thumb, p.v), lab);
      t.addEventListener('click', () => {
        const keys = Object.keys(p.v);
        if (!keys.length) Object.assign(vals, ADJUST_NEUTRAL);
        else {
          const on = isOn(p.v);
          for (const k of keys) vals[k] = on ? ADJUST_NEUTRAL[k] : p.v[k];
        }
        update();
      });
      tiles.appendChild(t);
      tileList.push({ el: t, pv: p.v });
    }
    body.appendChild(tiles);

    // Regler von -100 bis +100
    const rows = {};
    for (const [key, label] of ADJUST_SLIDERS) {
      const row = document.createElement('div');
      row.className = 'adjust-row';
      const name = document.createElement('span');
      name.textContent = label;
      const inp = document.createElement('input');
      inp.type = 'range'; inp.min = '-100'; inp.max = '100'; inp.step = '1'; inp.value = '0';
      inp.dataset.key = key;
      inp.addEventListener('input', () => { vals[key] = Number(inp.value); update(); });
      const out = document.createElement('output');
      row.append(name, inp, out);
      body.appendChild(row);
      rows[key] = { inp, out };
    }

    const update = () => {
      for (const [key] of ADJUST_SLIDERS) {
        rows[key].inp.value = String(vals[key]);
        rows[key].out.textContent = (vals[key] > 0 ? '+' : '') + vals[key];
      }
      for (const t of tileList) t.el.classList.toggle('active', isOn(t.pv));
      editor.previewAdjust(vals);
    };

    const dlg = openDialog({
      title: 'Bild anpassen', body, side: true,
      onClose: () => editor.endAdjust(false),
      buttons: [
        { label: 'Zurücksetzen', left: true, onClick: () => { Object.assign(vals, ADJUST_NEUTRAL); update(); } },
        { label: 'Abbrechen', onClick: () => { editor.endAdjust(false); dlg.close(); } },
        { label: 'Fertig', primary: true, icon: 'check', onClick: () => { editor.endAdjust(true); dlg.close(); } }
      ]
    });
    update();
  }

  // Freistellen: Hintergrund entfernen (Apple Vision auf dem Mac, das Bild verlaesst den Rechner nicht)
  async function removeBackground() {
    if (!editor.hasImage || editor.busy) return;
    editor.commitPending();
    const body = document.createElement('div');
    body.className = 'progress';
    const spinner = document.createElement('div');
    spinner.className = 'spinner';
    const text = document.createElement('div');
    text.textContent = 'Der Hintergrund wird entfernt …';
    body.append(spinner, text);
    const dlg = openDialog({ title: 'Hintergrund entfernen', body, buttons: [] });
    dlg.busy = true;
    const res = await editor.removeBackground((bytes) => api.removeBackground(bytes));
    dlg.busy = false;
    dlg.close();
    if (res && res.ok) {
      toast('Hintergrund entfernt. Speichern Sie als PNG, damit er durchsichtig bleibt.');
      return;
    }
    if (!res || !res.error) return;
    let hint = '';
    if (res.noSubject) hint = editor.hasSelection() ? ' Versuchen Sie eine andere Auswahl.' : ' Tipp: Wählen Sie zuerst den Bereich mit dem Motiv aus.';
    await api.showMessage({ type: 'info', title: 'Hintergrund entfernen', message: res.error + hint });
  }

  // ---------- KI ----------

  const AI_EXAMPLES = ['Mache den Himmel blauer', 'Entferne die Person im Hintergrund', 'Mache das Bild heller und freundlicher', 'Entferne den Fleck in der Mitte', 'Verwandle das Foto in ein Aquarell', 'Füge Schnee hinzu'];

  async function showAiDialog() {
    if (!editor.hasImage) return;
    editor.commitPending();
    state.settings = await api.getSettings();
    const provider = state.settings.provider;
    const keyProv = provider === 'gemini-generate' ? 'gemini' : provider;
    const hasKey = !!state.settings.keyMasks[keyProv];
    let recent = (state.settings.recentPrompts || []).slice();

    const body = document.createElement('div');
    const dlg = openDialog({ title: 'Bild mit KI verändern', body, wide: true, buttons: [] });
    dlg.onClose = () => { state.aiBusy = false; };

    const renderPrompt = (prefill, errorMsg) => {
      body.innerHTML = '';
      if (!hasKey) {
        body.innerHTML = '<div class="hint-box">Für die KI-Bearbeitung muss einmalig ein Zugangsschlüssel eingetragen werden. Das macht am besten jemand, der sich damit auskennt.</div>';
        setFooter([{ label: 'Schließen', onClick: () => dlg.close() }, { label: 'Einstellungen öffnen', primary: true, onClick: () => { dlg.close(); showSettingsDialog(); } }]);
        return;
      }
      body.innerHTML = '<p>Beschreiben Sie in ganz normalen Worten, was am Bild geändert werden soll. Das Bild selbst bleibt sonst wie es ist.</p>';
      // Die letzten Wuensche zum erneuten Auswaehlen
      if (recent.length) {
        const list = document.createElement('div');
        list.className = 'recent';
        const lab = document.createElement('div');
        lab.className = 'recent-label';
        lab.textContent = 'Zuletzt verwendet';
        list.appendChild(lab);
        for (const p of recent) {
          const b = document.createElement('button');
          b.className = 'recent-item';
          b.textContent = p;
          b.title = p;
          b.addEventListener('click', () => { ta.value = p; ta.focus(); ta.setSelectionRange(p.length, p.length); });
          list.appendChild(b);
        }
        body.appendChild(list);
      }
      const chips = document.createElement('div');
      chips.className = 'chips';
      for (const ex of AI_EXAMPLES) {
        const c = document.createElement('button');
        c.className = 'chip';
        c.textContent = ex;
        c.addEventListener('click', () => { ta.value = ex; ta.focus(); });
        chips.appendChild(c);
      }
      body.appendChild(chips);
      const field = document.createElement('div');
      field.className = 'field';
      field.innerHTML = '<label>Was soll geändert werden?</label>';
      const ta = document.createElement('textarea');
      ta.placeholder = 'Zum Beispiel: Mache den Himmel blauer';
      ta.value = prefill || '';
      field.appendChild(ta);
      body.appendChild(field);
      if (errorMsg) {
        const eb = document.createElement('div');
        eb.className = 'error-box';
        eb.textContent = errorMsg;
        body.appendChild(eb);
      }
      setFooter([
        { label: 'Abbrechen', onClick: () => dlg.close() },
        { label: 'Bild verändern', primary: true, icon: 'ai', onClick: () => runAi(ta.value) }
      ]);
      ta.focus();
    };

    const setFooter = (buttons) => {
      dlg.footer.innerHTML = '';
      for (const b of buttons) {
        const btn = document.createElement('button');
        btn.className = 'btn' + (b.primary ? ' primary' : '') + (b.left ? ' left' : '');
        btn.innerHTML = (b.icon ? icon(b.icon) : '') + b.label;
        btn.addEventListener('click', b.onClick);
        dlg.footer.appendChild(btn);
      }
      if (!dlg.footer.parentNode) dlg.el.appendChild(dlg.footer);
    };

    const runAi = async (prompt) => {
      if (!prompt.trim()) { renderPrompt('', 'Bitte zuerst beschreiben, was geändert werden soll.'); return; }
      const clean = prompt.trim();
      recent = [clean].concat(recent.filter((s) => s.toLowerCase() !== clean.toLowerCase())).slice(0, 5);
      state.aiBusy = true;
      dlg.busy = true;
      body.innerHTML = '<div class="progress"><div class="spinner"></div><div>Die KI bearbeitet das Bild. Das dauert meist 10 bis 60 Sekunden …</div></div>';
      setFooter([]);
      const before = editor.toDataUrlForAi(2048);
      const res = await api.aiEdit({ dataUrl: before, prompt });
      state.aiBusy = false;
      dlg.busy = false;
      if (!currentDialog || currentDialog !== dlg) return;
      if (!res.ok) { renderPrompt(prompt, res.error || 'Unbekannter Fehler'); return; }
      const cmp = document.createElement('div');
      cmp.className = 'compare';
      cmp.innerHTML = '<figure><figcaption>Vorher</figcaption><img src="' + before + '"></figure><figure><figcaption>Nachher</figcaption><img src="' + res.dataUrl + '"></figure>';
      body.innerHTML = '';
      body.appendChild(cmp);
      const use = document.createElement('div');
      use.className = 'usage';
      use.textContent = usageText(res.usage, res.cost);
      body.appendChild(use);
      setFooter([
        { label: 'Verwerfen', onClick: () => dlg.close() },
        { label: 'Nochmal anders', onClick: () => renderPrompt(prompt) },
        { label: 'Übernehmen', primary: true, icon: 'check', onClick: async () => {
          const img = await loadImageElement(res.dataUrl);
          const ar = (img.naturalWidth / img.naturalHeight) / (editor.width / editor.height);
          editor.replaceWith(img, Math.abs(ar - 1) < 0.03);
          dlg.close();
          toast('KI-Ergebnis übernommen. Mit „Rückgängig“ kommen Sie zum alten Bild zurück.');
        } }
      ]);
    };

    renderPrompt('');
  }

  // Kleine Angabe unter dem KI-Ergebnis: Tokens und ungefaehre Kosten
  function usageText(usage, cost) {
    if (!usage) return 'Verbrauch: unbekannt (der Dienst hat keine Angaben geliefert)';
    const n = (x) => Math.round(x).toLocaleString('de-DE');
    const t = 'Verbrauch: ' + n(usage.input + usage.output) + ' Tokens (Eingabe ' + n(usage.input) + ', Ausgabe ' + n(usage.output) + ')';
    if (typeof cost !== 'number') return t + ', Kosten unbekannt (kein Preis für dieses Modell hinterlegt)';
    if (cost < 0.005) return t + ', unter 0,01 US-$';
    return t + ', ca. ' + cost.toLocaleString('de-DE', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' US-$';
  }

  // ---------- Einstellungen ----------

  const PROVIDERS = [
    { id: 'openai', label: 'OpenAI (ChatGPT)', keyLabel: 'OpenAI API-Schlüssel', keyHint: 'Schlüssel unter platform.openai.com erstellen.', keyProv: 'openai' },
    { id: 'gemini', label: 'Google Gemini', keyLabel: 'Gemini API-Schlüssel', keyHint: 'Schlüssel unter aistudio.google.com erstellen.', keyProv: 'gemini' },
    { id: 'gemini-generate', label: 'Google Gemini (ältere Schnittstelle „generateContent“)', keyLabel: 'Gemini API-Schlüssel', keyHint: 'Nur nötig, falls die normale Gemini-Variante nicht funktioniert.', keyProv: 'gemini' }
  ];
  const DEFAULT_MODELS = { openai: 'gpt-image-2.6-sunburst', gemini: 'gemini-nano-banana-2.1', 'gemini-generate': 'gemini-3.1-flash-image' };

  async function showSettingsDialog() {
    state.settings = await api.getSettings();
    const s = state.settings;
    const body = document.createElement('div');
    body.innerHTML =
      '<p>Hier wird der KI-Dienst eingerichtet. Diese Angaben müssen nur einmal gemacht werden.</p>' +
      '<div class="field"><label>KI-Dienst</label><select id="st-provider"></select></div>' +
      '<div class="field"><label id="st-key-label">API-Schlüssel</label><input type="password" id="st-key" placeholder="Schlüssel hier einfügen" autocomplete="off"><small id="st-key-hint" style="color:var(--muted)"></small></div>' +
      '<div class="row" style="align-items:center;margin:-6px 0 14px"><label class="check"><input type="checkbox" id="st-show"> Schlüssel anzeigen</label><button class="btn" id="st-key-remove" style="margin-left:auto">Gespeicherten Schlüssel entfernen</button></div>' +
      '<div class="row"><div class="field"><label>Modell</label><input type="text" id="st-model"></div><div class="field" style="flex:0"><button class="btn" id="st-model-reset">Standard</button></div></div>' +
      '<div id="st-result"></div>';
    const dlg = openDialog({
      title: 'Einstellungen', body,
      buttons: [
        { label: 'Verbindung testen', left: true, id: 'st-test', onClick: () => testConnection() },
        { label: 'Abbrechen', onClick: () => dlg.close() },
        { label: 'Speichern', primary: true, onClick: async () => { await persist(); dlg.close(); toast('Einstellungen gespeichert.'); } }
      ]
    });
    const provEl = $('#st-provider'), keyEl = $('#st-key'), modelEl = $('#st-model'), result = $('#st-result');

    // Preise je Modell fuer die Kostenanzeige nach jeder KI-Bearbeitung
    const prices = Object.assign({}, s.prices || {});
    const priceEdits = {};
    const priceField = document.createElement('div');
    priceField.className = 'field';
    const priceLabel = document.createElement('label');
    priceLabel.textContent = 'Preise des Modells in US-$ je 1 Mio. Tokens (für die Kostenanzeige)';
    const priceRow = document.createElement('div');
    priceRow.className = 'row price-row';
    const priceEls = {};
    for (const [k, l] of [['textIn', 'Text-Eingabe'], ['imageIn', 'Bild-Eingabe'], ['out', 'Ausgabe']]) {
      const f = document.createElement('div');
      f.className = 'field';
      const lab = document.createElement('small');
      lab.textContent = l;
      const inp = document.createElement('input');
      inp.type = 'number'; inp.min = '0'; inp.step = '0.01';
      inp.id = 'st-price-' + k;
      f.append(lab, inp);
      priceRow.appendChild(f);
      priceEls[k] = inp;
    }
    priceField.append(priceLabel, priceRow);
    result.parentNode.insertBefore(priceField, result);
    const fillPrices = (model) => {
      const p = prices[model];
      for (const k of Object.keys(priceEls)) priceEls[k].value = p ? String(p[k]) : '';
    };
    const readPrices = () => {
      const v = {};
      let any = false;
      for (const k of Object.keys(priceEls)) {
        const t = priceEls[k].value.trim().replace(',', '.');
        if (t !== '') any = true;
        v[k] = Number(t) || 0;
      }
      return any ? v : null;
    };
    for (const p of PROVIDERS) {
      const o = document.createElement('option');
      o.value = p.id; o.textContent = p.label;
      provEl.appendChild(o);
    }
    provEl.value = s.provider;
    const models = Object.assign({}, s.models);
    const keyEdits = {};
    let shownProvider = s.provider;

    const refresh = () => {
      const p = PROVIDERS.find((x) => x.id === provEl.value);
      $('#st-key-label').textContent = p.keyLabel;
      const removed = keyEdits[p.keyProv] === '';
      $('#st-key-hint').textContent = p.keyHint + (s.keyMasks[p.keyProv] && !removed ? ' Gespeichert: ' + s.keyMasks[p.keyProv] : ' Noch kein Schlüssel gespeichert.');
      $('#st-key-remove').style.display = s.keyMasks[p.keyProv] && !removed ? '' : 'none';
      keyEl.value = keyEdits[p.keyProv] || '';
      keyEl.placeholder = s.keyMasks[p.keyProv] ? 'Neuen Schlüssel eingeben, um den gespeicherten zu ersetzen' : 'Schlüssel hier einfügen';
      modelEl.value = models[p.id] || DEFAULT_MODELS[p.id];
      fillPrices(modelEl.value);
      shownProvider = p.id;
    };
    const stash = () => {
      const p = PROVIDERS.find((x) => x.id === shownProvider);
      if (keyEl.value.trim()) keyEdits[p.keyProv] = keyEl.value.trim();
      else if (keyEdits[p.keyProv] && keyEdits[p.keyProv] !== '') delete keyEdits[p.keyProv];
      models[p.id] = modelEl.value.trim() || DEFAULT_MODELS[p.id];
      const pv = readPrices();
      const m = models[p.id];
      if (JSON.stringify(pv) !== JSON.stringify(prices[m] || null)) {
        priceEdits[m] = pv; // null = eigene Preise entfernen
        if (pv) prices[m] = pv; else delete prices[m];
      }
    };
    provEl.addEventListener('change', () => { stash(); refresh(); });
    $('#st-show').addEventListener('change', (e) => { keyEl.type = e.target.checked ? 'text' : 'password'; });
    $('#st-model-reset').addEventListener('click', () => { modelEl.value = DEFAULT_MODELS[provEl.value]; fillPrices(modelEl.value); });
    modelEl.addEventListener('change', () => fillPrices(modelEl.value.trim()));
    $('#st-key-remove').addEventListener('click', () => {
      const p = PROVIDERS.find((x) => x.id === provEl.value);
      keyEdits[p.keyProv] = ''; // leerer Eintrag = beim Speichern loeschen
      keyEl.value = '';
      refresh();
    });
    refresh();

    const persist = async () => {
      stash();
      state.settings = await api.setSettings({ provider: provEl.value, models, keys: keyEdits, prices: priceEdits });
      Object.assign(s, state.settings);
      for (const k of Object.keys(keyEdits)) delete keyEdits[k];
      for (const k of Object.keys(priceEdits)) delete priceEdits[k];
      for (const k of Object.keys(prices)) delete prices[k];
      Object.assign(prices, state.settings.prices || {});
    };
    const testConnection = async () => {
      await persist();
      refresh();
      result.innerHTML = '<div class="progress"><div class="spinner"></div><div>Verbindung wird geprüft …</div></div>';
      $('#st-test').disabled = true;
      const r = await api.aiTest();
      $('#st-test').disabled = false;
      result.innerHTML = r.ok ? '<div class="ok-box">' + r.detail + '</div>' : '<div class="error-box">' + escapeHtml(r.error) + '</div>';
    };
  }

  function escapeHtml(s) { return String(s || '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }

  // ---------- Hilfe ----------

  async function showHelpDialog() {
    const info = await api.appInfo();
    const rows = [
      ['open', '<b>Öffnen</b> Ein Foto, Bild oder eine PDF-Datei auswählen. Sie können Dateien auch einfach ins Fenster ziehen.'],
      ['save', '<b>Speichern</b> Beim ersten Mal fragt das Programm nach einem Namen. Das Originalfoto bleibt unverändert.'],
      ['select', '<b>Auswählen</b> Rahmen um einen Bereich ziehen, oben die Form wählen (Rechteck, Kreis, Herz …). Dann mit Rechtsklick oder den Knöpfen kopieren, ausschneiden oder zuschneiden.'],
      ['pencil', '<b>Stift und Radierer</b> Frei zeichnen oder etwas entfernen. Farbe und Strichstärke oben einstellen.'],
      ['rect', '<b>Linie, Pfeil, Rechteck, Kreis</b> Aufziehen, dann verschieben oder an der Ecke in der Größe ändern. Mit „Fertig“ festsetzen.'],
      ['text', '<b>Text</b> An eine Stelle klicken und tippen. Schriftgröße und Farbe oben wählen, dann „Fertig“.'],
      ['paste', '<b>Einfügen</b> Ein kopiertes Bild landet auf dem aktuellen Bild und kann verschoben und verkleinert werden.'],
      ['ai', '<b>KI-Bearbeitung</b> Beschreiben Sie in Worten, was sich ändern soll. Sie sehen Vorher und Nachher und entscheiden dann.'],
      ['undo', '<b>Rückgängig</b> Jeder Schritt lässt sich zurücknehmen.']
    ];
    const body = document.createElement('div');
    body.innerHTML = '<div class="help-grid">' + rows.map(([ic, text]) => '<div>' + icon(ic) + '</div><div>' + text + '</div>').join('') + '</div>' +
      '<p style="margin-top:16px;color:var(--muted);font-size:13px">Bildwerkstatt Version ' + escapeHtml(info.version) + '</p>';
    const dlg = openDialog({ title: 'Hilfe', body, buttons: [{ label: 'Schließen', primary: true, onClick: () => dlg.close() }] });
  }

  // Werkzeugleiste: passt sie nicht in einer Zeile, nur Symbole zeigen (Beschriftung bleibt als Tooltip)
  function fitToolbar() {
    const tb = $('#toolbar');
    tb.classList.remove('compact');
    // Hoehe bis 100 px erlaubt eine zweizeilige Beschriftung (Hintergrund entfernen); umbrechende Leiste ist hoeher
    if (tb.scrollWidth > tb.clientWidth + 1 || tb.offsetHeight > 100) tb.classList.add('compact');
  }

  // ---------- Toast ----------

  let toastTimer = null;
  function toast(msg) {
    const t = $('#toast');
    t.textContent = msg;
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove('show'), 3200);
  }

  // ---------- Start ----------

  function init() {
    buildToolbar();
    buildTools();
    $('#empty-icon').innerHTML = icon('image');
    $('#empty-open').innerHTML = icon('open') + 'Bild öffnen';
    $('#empty-paste').innerHTML = icon('clipboard') + 'Aus Zwischenablage einfügen';
    $('#empty-new').innerHTML = icon('newFile') + 'Neues leeres Bild';
    $('#empty-open').addEventListener('click', openFileDialog);
    $('#empty-paste').addEventListener('click', pasteImage);
    $('#empty-new').addEventListener('click', showNewDialog);
    $('#zoom-in').innerHTML = icon('zoomIn');
    $('#zoom-out').innerHTML = icon('zoomOut');
    $('#zoom-fit').innerHTML = icon('fit') + 'Einpassen';
    $('#zoom-in').addEventListener('click', () => editor.zoomBy(1.25));
    $('#zoom-out').addEventListener('click', () => editor.zoomBy(0.8));
    $('#zoom-fit').addEventListener('click', () => editor.zoomToFit());
    window.addEventListener('resize', () => { fitToolbar(); if (editor.hasImage) editor.zoomToFit(); });
    fitToolbar();
    // Trackpad: mit zwei Fingern zusammenziehen oder spreizen = zoomen
    vp.addEventListener('wheel', (e) => {
      if (e.ctrlKey && editor.hasImage) { e.preventDefault(); editor.zoomBy(Math.exp(-e.deltaY * 0.01)); }
    }, { passive: false });
    selectTool('select');
    refreshButtons();
  }

  // Fuer Tests von aussen erreichbar
  window.__bw = { editor, state, openPath, handleOpenResult, saveImage, toast };

  init();
})();
