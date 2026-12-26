'use strict';
// Bildwerkstatt – Zeichenkern
// Eine pixelbasierte Leinwand (wie Paint) mit Werkzeugen, Auswahl in Formen, schwebenden Objekten
// (Text, Formen, eingefuegte Bilder, die man vor dem Festsetzen noch verschieben kann), Rueckgaengig/Wiederholen und Zoom.

(function () {
  const MAX_UNDO = 40;
  const MAX_EDGE = 6000; // groessere Bilder werden beim Oeffnen verkleinert

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

  function normRect(x1, y1, x2, y2) {
    const x = Math.min(x1, x2), y = Math.min(y1, y2);
    return { x, y, w: Math.abs(x2 - x1), h: Math.abs(y2 - y1) };
  }

  // Formpfad in ein Rechteck einpassen
  function shapePath(shape, r, points) {
    const p = new Path2D();
    const { x, y, w, h } = r;
    switch (shape) {
      case 'rect':
        p.rect(x, y, w, h);
        break;
      case 'ellipse':
        p.ellipse(x + w / 2, y + h / 2, Math.max(w / 2, 0.01), Math.max(h / 2, 0.01), 0, 0, Math.PI * 2);
        break;
      case 'rounded': {
        const rad = Math.min(w, h) * 0.2;
        p.roundRect(x, y, w, h, rad);
        break;
      }
      case 'heart': {
        const X = (u) => x + u * w, Y = (v) => y + v * h;
        p.moveTo(X(0.5), Y(1.0));
        p.bezierCurveTo(X(0.5), Y(1.0), X(0.0), Y(0.66), X(0.0), Y(0.32));
        p.bezierCurveTo(X(0.0), Y(0.1), X(0.16), Y(0.0), X(0.3), Y(0.0));
        p.bezierCurveTo(X(0.42), Y(0.0), X(0.5), Y(0.1), X(0.5), Y(0.22));
        p.bezierCurveTo(X(0.5), Y(0.1), X(0.58), Y(0.0), X(0.7), Y(0.0));
        p.bezierCurveTo(X(0.84), Y(0.0), X(1.0), Y(0.1), X(1.0), Y(0.32));
        p.bezierCurveTo(X(1.0), Y(0.66), X(0.5), Y(1.0), X(0.5), Y(1.0));
        p.closePath();
        break;
      }
      case 'star': {
        const cx = x + w / 2, cy = y + h / 2, rx = w / 2, ry = h / 2;
        for (let i = 0; i < 10; i++) {
          const ang = -Math.PI / 2 + i * Math.PI / 5;
          const f = i % 2 === 0 ? 1 : 0.42;
          const px = cx + Math.cos(ang) * rx * f, py = cy + Math.sin(ang) * ry * f;
          if (i === 0) p.moveTo(px, py); else p.lineTo(px, py);
        }
        p.closePath();
        break;
      }
      case 'lasso':
        if (points && points.length) {
          p.moveTo(points[0][0], points[0][1]);
          for (let i = 1; i < points.length; i++) p.lineTo(points[i][0], points[i][1]);
          p.closePath();
        }
        break;
      default:
        p.rect(x, y, w, h);
    }
    return p;
  }

  function bboxOfPoints(points) {
    let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
    for (const [px, py] of points) {
      if (px < minX) minX = px; if (py < minY) minY = py;
      if (px > maxX) maxX = px; if (py > maxY) maxY = py;
    }
    return { x: minX, y: minY, w: maxX - minX, h: maxY - minY };
  }

  // ---------- Bild anpassen: Rechenweg ----------
  // Werte jeweils -100 bis +100: brightness, contrast, saturation, warmth, sharpness; tone: 'none' | 'gray' | 'sepia'
  const ADJUST_PREVIEW_EDGE = 1600; // die Vorschau rechnet hoechstens in dieser Groesse
  const NEUTRAL_ADJUST = { brightness: 0, contrast: 0, saturation: 0, warmth: 0, sharpness: 0, tone: 'none' };

  function isNeutralAdjust(v) {
    return Object.keys(NEUTRAL_ADJUST).every((k) => (v[k] === undefined ? NEUTRAL_ADJUST[k] : v[k]) === NEUTRAL_ADJUST[k]);
  }

  function adjustFilter(v) {
    const parts = [];
    if (v.brightness) parts.push('brightness(' + (100 + v.brightness * 0.6) + '%)');
    if (v.contrast) parts.push('contrast(' + (100 + v.contrast * 0.6) + '%)');
    if (v.saturation) parts.push('saturate(' + (100 + v.saturation) + '%)');
    if (v.tone === 'gray') parts.push('grayscale(100%)');
    if (v.tone === 'sepia') parts.push('sepia(85%)');
    return parts.length ? parts.join(' ') : 'none';
  }

  // Unscharfe Kopie; das Bild liegt darunter, damit die Raender deckend bleiben
  function blurredCopy(src, radius) {
    const c = document.createElement('canvas');
    c.width = src.width; c.height = src.height;
    const cx = c.getContext('2d', { willReadFrequently: true });
    cx.drawImage(src, 0, 0);
    cx.filter = 'blur(' + radius.toFixed(2) + 'px)';
    cx.drawImage(src, 0, 0);
    cx.filter = 'none';
    return c;
  }

  // Neue Leinwand mit dem angepassten Bild. Die Unschaerfe-Radien wachsen mit der Bildgroesse,
  // damit Vorschau (verkleinert) und Ergebnis (volle Groesse) gleich aussehen.
  function renderAdjusted(src, v) {
    const w = src.width, h = src.height, edge = Math.max(w, h);
    let c = document.createElement('canvas');
    c.width = w; c.height = h;
    let cx = c.getContext('2d', { willReadFrequently: true });
    cx.filter = adjustFilter(v);
    cx.drawImage(src, 0, 0);
    cx.filter = 'none';
    const sharp = v.sharpness || 0;
    const warm = (v.warmth || 0) / 100;
    if (sharp < 0) {
      c = blurredCopy(c, (-sharp / 100) * 3 * edge / 1000);
      cx = c.getContext('2d', { willReadFrequently: true });
    }
    if (sharp > 0 || warm) {
      const img = cx.getImageData(0, 0, w, h);
      const d = img.data;
      const bd = sharp > 0 ? blurredCopy(c, Math.max(0.6, 1.2 * edge / 1000)).getContext('2d', { willReadFrequently: true }).getImageData(0, 0, w, h).data : null;
      const k = sharp / 100 * 1.5;
      const rAdd = warm * 28, gAdd = warm * 6, bAdd = -warm * 28;
      for (let i = 0; i < d.length; i += 4) {
        let r = d[i], g = d[i + 1], b = d[i + 2];
        if (bd) { r += k * (r - bd[i]); g += k * (g - bd[i + 1]); b += k * (b - bd[i + 2]); }
        d[i] = r + rAdd; d[i + 1] = g + gAdd; d[i + 2] = b + bAdd;
      }
      cx.putImageData(img, 0, 0);
    }
    return c;
  }

  class Editor {
    constructor(opts) {
      this.canvas = opts.canvas;
      this.overlay = opts.overlay;
      this.viewport = opts.viewport; // scrollbarer Container
      this.stage = opts.stage; // Element, das Leinwand und Overlay enthaelt
      this.ctx = this.canvas.getContext('2d', { willReadFrequently: true });
      this.octx = this.overlay.getContext('2d');
      this.onChange = opts.onChange || function () {};
      this.onPendingText = opts.onPendingText || function () {}; // Textfeld-Overlay steuern
      this.onPendingChange = opts.onPendingChange || function () {}; // schwebende Leiste positionieren
      this.onZoom = opts.onZoom || function () {};
      this.onCursor = opts.onCursor || function () {};

      this.hasImage = false;
      this.width = 0;
      this.height = 0;
      this.zoom = 1;
      this.undoStack = [];
      this.redoStack = [];
      this.selection = null; // {shape, rect, points}
      this.pending = null; // schwebendes Objekt
      this.drag = null; // aktueller Zieh-Vorgang
      this.hover = null; // Mausposition in Bildkoordinaten
      this.antsOffset = 0;
      this.animating = false;

      this.tool = 'select';
      this.selectShape = 'rect';
      this.color = '#e03131';
      this.size = 8;
      this.fill = false;
      this.fontSize = 48;
      this.bold = true;

      this.bindEvents();
    }

    // ---------- Laden / Neu ----------

    loadImage(img, meta) {
      let w = img.naturalWidth || img.width, h = img.naturalHeight || img.height;
      let scaled = false;
      if (Math.max(w, h) > MAX_EDGE) {
        const f = MAX_EDGE / Math.max(w, h);
        w = Math.round(w * f); h = Math.round(h * f);
        scaled = true;
      }
      this.setSize(w, h);
      this.ctx.clearRect(0, 0, w, h);
      this.ctx.drawImage(img, 0, 0, w, h);
      this.afterLoad(meta, scaled);
    }

    newImage(w, h, background) {
      this.setSize(w, h);
      this.ctx.clearRect(0, 0, w, h);
      if (background && background !== 'transparent') {
        this.ctx.fillStyle = background;
        this.ctx.fillRect(0, 0, w, h);
      }
      this.afterLoad({ name: null, path: null }, false);
    }

    afterLoad(meta, scaled) {
      this.hasImage = true;
      this.meta = meta || {};
      this.undoStack = [];
      this.redoStack = [];
      this.selection = null;
      this.adjust = null;
      this.discardPending(true);
      this.zoomToFit();
      this.redrawOverlay();
      this.onChange({ type: 'load', scaled });
    }

    setSize(w, h) {
      this.width = w; this.height = h;
      this.canvas.width = w; this.canvas.height = h;
      this.applyZoom();
    }

    // ---------- Zoom ----------

    // Das Overlay hat immer Bildschirmaufloesung (nicht Bildaufloesung), damit Animationen fluessig bleiben
    applyZoom() {
      const cssW = Math.max(1, Math.round(this.width * this.zoom));
      const cssH = Math.max(1, Math.round(this.height * this.zoom));
      const dpr = window.devicePixelRatio || 1;
      for (const el of [this.canvas, this.overlay]) {
        el.style.width = cssW + 'px';
        el.style.height = cssH + 'px';
      }
      // Overlay-Bitmap begrenzen (Chromium verweigert riesige Leinwaende stillschweigend)
      let s = this.zoom * dpr;
      const maxSide = 12000, maxArea = 60e6;
      const need = Math.max(this.width * s / maxSide, this.height * s / maxSide, Math.sqrt(this.width * this.height * s * s / maxArea));
      if (need > 1) s /= need;
      this.overlay.width = Math.max(1, Math.round(this.width * s));
      this.overlay.height = Math.max(1, Math.round(this.height * s));
      this.overlayScale = s;
      this.stage.style.width = cssW + 'px';
      this.stage.style.height = cssH + 'px';
      this.onZoom(this.zoom);
      this.onPendingText(this.pending && this.pending.type === 'text' ? this.pending : null);
      this.redrawOverlay();
    }

    setZoom(z) {
      this.zoom = clamp(z, 0.05, 16);
      this.applyZoom();
    }

    zoomToFit() {
      if (!this.hasImage) return;
      const pad = 40;
      const vw = this.viewport.clientWidth - pad, vh = this.viewport.clientHeight - pad;
      const z = Math.min(vw / this.width, vh / this.height, 4);
      this.setZoom(z > 0 ? z : 1);
    }

    zoomBy(factor) {
      this.setZoom(this.zoom * factor);
    }

    // ---------- Rueckgaengig ----------

    pushUndo() {
      if (!this.hasImage) return;
      const snap = this.snapshot();
      this.undoStack.push(snap);
      if (this.undoStack.length > MAX_UNDO) this.undoStack.shift();
      this.redoStack = [];
    }

    snapshot() {
      const w = this.width, h = this.height;
      const blobPromise = new Promise((resolve) => this.canvas.toBlob((b) => resolve(b), 'image/png'));
      return { w, h, blobPromise };
    }

    async restore(snap) {
      const blob = await snap.blobPromise;
      const bmp = await createImageBitmap(blob);
      this.setSize(snap.w, snap.h);
      this.ctx.clearRect(0, 0, snap.w, snap.h);
      this.ctx.drawImage(bmp, 0, 0);
      bmp.close && bmp.close();
      this.clampSelection();
      this.redrawOverlay();
    }

    canUndo() { return !this.busy && this.undoStack.length > 0; }
    canRedo() { return !this.busy && !this.pending && this.redoStack.length > 0; }

    // Waehrend ein Schritt wiederhergestellt wird, sind weitere Schritte gesperrt (Doppelklick-Schutz)
    async undo() {
      if (this.busy) return;
      if (this.pending) { this.discardPending(); this.onChange({ type: 'edit' }); return; }
      if (!this.canUndo()) return;
      this.busy = true;
      try {
        this.redoStack.push(this.snapshot());
        const snap = this.undoStack.pop();
        await this.restore(snap);
      } finally {
        this.busy = false;
      }
      this.onChange({ type: 'edit' });
    }

    async redo() {
      if (!this.canRedo()) return;
      this.busy = true;
      try {
        this.undoStack.push(this.snapshot());
        const snap = this.redoStack.pop();
        await this.restore(snap);
      } finally {
        this.busy = false;
      }
      this.onChange({ type: 'edit' });
    }

    // ---------- Werkzeuge / Optionen ----------

    setTool(tool) {
      if (this.pending && tool !== this.tool) this.commitPending();
      this.tool = tool;
      this.drag = null;
      this.redrawOverlay();
      this.updateCursor();
    }

    setOption(name, value) {
      this[name] = value;
      // Optionen wirken sofort auf das schwebende Objekt
      if (this.pending) {
        if (this.pending.type === 'shape') {
          if (name === 'color') this.pending.color = value;
          if (name === 'size') this.pending.size = value;
          if (name === 'fill') this.pending.fill = value;
        }
        if (this.pending.type === 'text') {
          if (name === 'color') this.pending.color = value;
          if (name === 'fontSize') this.pending.fontSize = value;
          if (name === 'bold') this.pending.bold = value;
          this.onPendingText(this.pending);
        }
        this.redrawOverlay();
      }
    }

    updateCursor() {
      let c = 'default';
      switch (this.tool) {
        case 'select': c = 'crosshair'; break;
        case 'pencil': case 'eraser': c = 'none'; break;
        case 'line': case 'arrow': case 'rect': case 'ellipse': c = 'crosshair'; break;
        case 'text': c = 'text'; break;
        case 'fill': c = 'cell'; break;
        default: c = 'default';
      }
      this.overlay.style.cursor = c;
    }

    // ---------- Koordinaten ----------

    toImage(e) {
      const r = this.overlay.getBoundingClientRect();
      return {
        x: (e.clientX - r.left) * (this.width / r.width),
        y: (e.clientY - r.top) * (this.height / r.height)
      };
    }

    // ---------- Ereignisse ----------

    bindEvents() {
      const ov = this.overlay;
      ov.addEventListener('pointerdown', (e) => this.onPointerDown(e));
      ov.addEventListener('pointermove', (e) => this.onPointerMove(e));
      ov.addEventListener('pointerup', (e) => this.onPointerUp(e));
      ov.addEventListener('pointercancel', (e) => this.onPointerUp(e));
      ov.addEventListener('pointerleave', () => { this.hover = null; this.redrawOverlay(); });
    }

    pendingRect() {
      const p = this.pending;
      if (!p) return null;
      if (p.type === 'shape') return normRect(p.x1, p.y1, p.x2, p.y2);
      return { x: p.x, y: p.y, w: p.w, h: p.h };
    }

    // Griff zum Groesse-Aendern: bei Linie/Pfeil am Endpunkt, sonst unten rechts; Text hat keinen
    handlePos() {
      const p = this.pending;
      if (!p || p.type === 'text') return null;
      if (p.type === 'shape' && (p.shape === 'line' || p.shape === 'arrow')) return { x: p.x2, y: p.y2 };
      const r = this.pendingRect();
      return { x: r.x + r.w, y: r.y + r.h };
    }

    pendingPad() { return (this.pending && this.pending.type === 'text' ? 12 : 6) / this.zoom; }

    hitPending(pt) {
      const r = this.pendingRect();
      if (!r) return null;
      const hs = 14 / this.zoom; // Griffgroesse in Bildpixeln
      const hp = this.handlePos();
      if (hp && Math.abs(pt.x - hp.x) < hs && Math.abs(pt.y - hp.y) < hs) return 'resize';
      const pad = this.pendingPad();
      if (pt.x >= r.x - pad && pt.x <= r.x + r.w + pad && pt.y >= r.y - pad && pt.y <= r.y + r.h + pad) return 'move';
      return null;
    }

    onPointerDown(e) {
      if (!this.hasImage || e.button !== 0 || this.busy) return;
      const pt = this.toImage(e);
      this.overlay.setPointerCapture(e.pointerId);

      // Schwebendes Objekt anfassen?
      if (this.pending) {
        const hit = this.hitPending(pt);
        if (hit) {
          this.drag = { kind: hit === 'resize' ? 'pendingResize' : 'pendingMove', start: pt, orig: JSON.parse(JSON.stringify(this.pendingGeometry())) };
          return;
        }
        // daneben geklickt: Objekt festsetzen und normal weiterarbeiten
        this.commitPending();
      }

      switch (this.tool) {
        case 'select':
          this.drag = { kind: 'select', start: pt, points: [[pt.x, pt.y]] };
          break;
        case 'pencil':
        case 'eraser':
          this.pushUndo();
          this.drag = { kind: 'draw', last: pt };
          this.drawDot(pt);
          this.onChange({ type: 'edit' });
          break;
        case 'line': case 'arrow': case 'rect': case 'ellipse':
          this.drag = { kind: 'shape', start: pt, cur: pt };
          break;
        case 'text':
          this.startText(pt);
          break;
        case 'fill':
          this.pushUndo();
          this.floodFill(Math.floor(pt.x), Math.floor(pt.y), this.color);
          this.onChange({ type: 'edit' });
          break;
        default:
          break;
      }
      this.redrawOverlay();
    }

    onPointerMove(e) {
      if (!this.hasImage) return;
      const pt = this.toImage(e);
      this.hover = pt;
      this.onCursor(pt);
      const d = this.drag;
      if (d) {
        if (d.kind === 'select') {
          d.cur = pt;
          if (this.selectShape === 'lasso') d.points.push([pt.x, pt.y]);
        } else if (d.kind === 'draw') {
          this.drawSegment(d.last, pt);
          d.last = pt;
        } else if (d.kind === 'shape') {
          d.cur = pt;
        } else if (d.kind === 'pendingMove') {
          this.movePending(d.orig, pt.x - d.start.x, pt.y - d.start.y);
        } else if (d.kind === 'pendingResize') {
          this.resizePending(d.orig, pt);
        }
      } else if (this.pending) {
        const hit = this.hitPending(pt);
        this.overlay.style.cursor = hit === 'resize' ? 'nwse-resize' : hit === 'move' ? 'move' : null;
        if (!hit) this.updateCursor();
      }
      this.redrawOverlay();
    }

    onPointerUp(e) {
      const d = this.drag;
      if (!d) return;
      this.drag = null;
      const pt = this.toImage(e);
      if (d.kind === 'select') {
        this.finishSelection(d, pt);
      } else if (d.kind === 'shape') {
        const r = normRect(d.start.x, d.start.y, pt.x, pt.y);
        const isLine = this.tool === 'line' || this.tool === 'arrow';
        if ((isLine && Math.hypot(r.w, r.h) > 3) || (!isLine && r.w > 3 && r.h > 3)) {
          this.pending = isLine
            ? { type: 'shape', shape: this.tool, x1: d.start.x, y1: d.start.y, x2: pt.x, y2: pt.y, color: this.color, size: this.size, fill: this.fill }
            : { type: 'shape', shape: this.tool, x1: r.x, y1: r.y, x2: r.x + r.w, y2: r.y + r.h, color: this.color, size: this.size, fill: this.fill };
          this.onChange({ type: 'pending' });
        }
      } else if (d.kind === 'draw') {
        this.onChange({ type: 'edit' });
      }
      this.redrawOverlay();
    }

    // ---------- Freihand ----------

    strokeStyle(ctx) {
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.lineWidth = this.size;
      if (this.tool === 'eraser') {
        ctx.globalCompositeOperation = 'destination-out';
        ctx.strokeStyle = 'rgba(0,0,0,1)';
        ctx.fillStyle = 'rgba(0,0,0,1)';
      } else {
        ctx.globalCompositeOperation = 'source-over';
        ctx.strokeStyle = this.color;
        ctx.fillStyle = this.color;
      }
    }

    drawDot(pt) {
      const ctx = this.ctx;
      ctx.save();
      this.strokeStyle(ctx);
      ctx.beginPath();
      ctx.arc(pt.x, pt.y, this.size / 2, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    }

    drawSegment(a, b) {
      const ctx = this.ctx;
      ctx.save();
      this.strokeStyle(ctx);
      ctx.beginPath();
      ctx.moveTo(a.x, a.y);
      ctx.lineTo(b.x, b.y);
      ctx.stroke();
      ctx.restore();
    }

    // ---------- Fuellen ----------

    floodFill(sx, sy, colorHex) {
      const w = this.width, h = this.height;
      if (sx < 0 || sy < 0 || sx >= w || sy >= h) return;
      const img = this.ctx.getImageData(0, 0, w, h);
      const d = img.data;
      const idx = (sy * w + sx) * 4;
      const tr = d[idx], tg = d[idx + 1], tb = d[idx + 2], ta = d[idx + 3];
      const c = hexToRgb(colorHex);
      if (tr === c.r && tg === c.g && tb === c.b && ta === 255) return;
      const tol = 40;
      const match = (i) => Math.abs(d[i] - tr) <= tol && Math.abs(d[i + 1] - tg) <= tol && Math.abs(d[i + 2] - tb) <= tol && Math.abs(d[i + 3] - ta) <= tol;
      const visited = new Uint8Array(w * h);
      const stack = [sx, sy];
      while (stack.length) {
        const y = stack.pop(), x = stack.pop();
        let xl = x;
        while (xl >= 0 && !visited[y * w + xl] && match((y * w + xl) * 4)) xl--;
        xl++;
        let xr = x;
        while (xr < w && !visited[y * w + xr] && match((y * w + xr) * 4)) xr++;
        xr--;
        if (xl > xr) continue;
        for (let xx = xl; xx <= xr; xx++) {
          const p = y * w + xx;
          visited[p] = 1;
          d[p * 4] = c.r; d[p * 4 + 1] = c.g; d[p * 4 + 2] = c.b; d[p * 4 + 3] = 255;
          if (y > 0 && !visited[(y - 1) * w + xx] && match(((y - 1) * w + xx) * 4)) { stack.push(xx, y - 1); }
          if (y < h - 1 && !visited[(y + 1) * w + xx] && match(((y + 1) * w + xx) * 4)) { stack.push(xx, y + 1); }
        }
      }
      this.ctx.putImageData(img, 0, 0);
    }

    // ---------- Auswahl ----------

    finishSelection(d, pt) {
      if (this.selectShape === 'lasso') {
        if (d.points.length < 3) { this.selection = null; this.onChange({ type: 'selection' }); return; }
        const bb = bboxOfPoints(d.points);
        if (bb.w < 2 || bb.h < 2) { this.selection = null; this.onChange({ type: 'selection' }); return; }
        this.selection = { shape: 'lasso', rect: bb, points: d.points };
      } else {
        const r = normRect(d.start.x, d.start.y, pt.x, pt.y);
        if (r.w < 3 || r.h < 3) { this.selection = null; this.onChange({ type: 'selection' }); return; }
        this.selection = { shape: this.selectShape, rect: r, points: null };
      }
      this.clampSelection();
      this.onChange({ type: 'selection' });
    }

    clampSelection() {
      const s = this.selection;
      if (!s) return;
      const r = s.rect;
      const x1 = clamp(r.x, 0, this.width), y1 = clamp(r.y, 0, this.height);
      const x2 = clamp(r.x + r.w, 0, this.width), y2 = clamp(r.y + r.h, 0, this.height);
      if (x2 - x1 < 1 || y2 - y1 < 1) { this.selection = null; return; }
      // Nur bei Rechteck-Auswahl echte Beschneidung, bei anderen Formen Clip spaeter ueber Leinwandgrenzen
      if (s.shape === 'rect') s.rect = { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
    }

    selectionPath() {
      const s = this.selection;
      if (!s) return null;
      return shapePath(s.shape, s.rect, s.points);
    }

    hasSelection() { return !!this.selection; }

    selectAll() {
      if (!this.hasImage) return;
      this.commitPending();
      this.selection = { shape: 'rect', rect: { x: 0, y: 0, w: this.width, h: this.height }, points: null };
      this.redrawOverlay();
      this.onChange({ type: 'selection' });
    }

    deselect() {
      if (!this.selection) return;
      this.selection = null;
      this.redrawOverlay();
      this.onChange({ type: 'selection' });
    }

    // Auswahl (oder ganzes Bild) als eigenes Bild mit transparentem Rand ausserhalb der Form
    extractSelection() {
      const s = this.selection;
      const r = s ? {
        x: Math.floor(clamp(s.rect.x, 0, this.width)), y: Math.floor(clamp(s.rect.y, 0, this.height)),
        w: 0, h: 0
      } : { x: 0, y: 0, w: this.width, h: this.height };
      if (s) {
        r.w = Math.ceil(clamp(s.rect.x + s.rect.w, 0, this.width)) - r.x;
        r.h = Math.ceil(clamp(s.rect.y + s.rect.h, 0, this.height)) - r.y;
      }
      if (r.w < 1 || r.h < 1) return null;
      const c = document.createElement('canvas');
      c.width = r.w; c.height = r.h;
      const cx = c.getContext('2d');
      cx.save();
      if (s) {
        cx.translate(-r.x, -r.y);
        cx.clip(shapePath(s.shape, s.rect, s.points));
      }
      cx.drawImage(this.canvas, 0, 0);
      cx.restore();
      return { canvas: c, rect: r };
    }

    copyDataUrl() {
      const ex = this.extractSelection();
      return ex ? ex.canvas.toDataURL('image/png') : null;
    }

    deleteSelection() {
      if (!this.selection) return;
      this.commitPending();
      this.pushUndo();
      const ctx = this.ctx;
      ctx.save();
      ctx.clip(this.selectionPath());
      ctx.clearRect(0, 0, this.width, this.height);
      ctx.restore();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    cropToSelection() {
      if (!this.selection) return;
      this.commitPending();
      const ex = this.extractSelection();
      if (!ex) return;
      this.pushUndo();
      this.setSize(ex.rect.w, ex.rect.h);
      this.ctx.clearRect(0, 0, this.width, this.height);
      this.ctx.drawImage(ex.canvas, 0, 0);
      this.selection = null;
      this.zoomToFit();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    // ---------- Schwebende Objekte ----------

    pendingGeometry() {
      const p = this.pending;
      if (p.type === 'shape') return { x1: p.x1, y1: p.y1, x2: p.x2, y2: p.y2 };
      return { x: p.x, y: p.y, w: p.w, h: p.h };
    }

    movePending(orig, dx, dy) {
      const p = this.pending;
      if (!p) return;
      if (p.type === 'shape') {
        p.x1 = orig.x1 + dx; p.y1 = orig.y1 + dy; p.x2 = orig.x2 + dx; p.y2 = orig.y2 + dy;
      } else {
        p.x = orig.x + dx; p.y = orig.y + dy;
        if (p.type === 'text') this.onPendingText(p);
      }
    }

    resizePending(orig, pt) {
      const p = this.pending;
      if (!p) return;
      if (p.type === 'shape') {
        if (p.shape === 'line' || p.shape === 'arrow') { p.x2 = pt.x; p.y2 = pt.y; }
        else { p.x2 = Math.max(p.x1 + 4, pt.x); p.y2 = Math.max(p.y1 + 4, pt.y); }
      } else if (p.type === 'image') {
        const ratio = orig.w / orig.h;
        let w = Math.max(8, pt.x - p.x);
        let h = Math.max(8, pt.y - p.y);
        if (w / h > ratio) w = h * ratio; else h = w / ratio;
        p.w = w; p.h = h;
      }
    }

    placeImage(img) {
      if (!this.hasImage) return;
      this.commitPending();
      let w = img.naturalWidth || img.width, h = img.naturalHeight || img.height;
      // Groesse an die Leinwand anpassen, falls zu gross
      const maxW = this.width * 0.9, maxH = this.height * 0.9;
      if (w > maxW || h > maxH) {
        const f = Math.min(maxW / w, maxH / h);
        w *= f; h *= f;
      }
      this.pending = { type: 'image', img, x: (this.width - w) / 2, y: (this.height - h) / 2, w, h };
      this.selection = null;
      this.redrawOverlay();
      this.onChange({ type: 'pending' });
    }

    startText(pt) {
      this.pending = {
        type: 'text', x: pt.x, y: pt.y, w: 10, h: this.fontSize * 1.2,
        text: '', fontSize: this.fontSize, color: this.color, bold: this.bold
      };
      this.onPendingText(this.pending);
      this.onChange({ type: 'pending' });
    }

    updatePendingText(text, wImg, hImg) {
      const p = this.pending;
      if (!p || p.type !== 'text') return;
      p.text = text;
      if (wImg) p.w = wImg;
      if (hImg) p.h = hImg;
      this.redrawOverlay();
    }

    hasPending() { return !!this.pending; }

    commitPending() {
      const p = this.pending;
      if (!p) return;
      if (p.type === 'text' && !p.text.trim()) { this.discardPending(); return; }
      this.pushUndo();
      this.renderPending(this.ctx, p);
      this.pending = null;
      this.onPendingText(null);
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    discardPending(silent) {
      if (!this.pending) return;
      this.pending = null;
      this.onPendingText(null);
      this.redrawOverlay();
      if (!silent) this.onChange({ type: 'pending' });
    }

    renderPending(ctx, p) {
      ctx.save();
      if (p.type === 'image') {
        ctx.drawImage(p.img, p.x, p.y, p.w, p.h);
      } else if (p.type === 'shape') {
        ctx.strokeStyle = p.color;
        ctx.fillStyle = p.color;
        ctx.lineWidth = p.size;
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        const r = normRect(p.x1, p.y1, p.x2, p.y2);
        if (p.shape === 'rect') {
          if (p.fill) ctx.fillRect(r.x, r.y, r.w, r.h); else ctx.strokeRect(r.x, r.y, r.w, r.h);
        } else if (p.shape === 'ellipse') {
          ctx.beginPath();
          ctx.ellipse(r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2, 0, 0, Math.PI * 2);
          if (p.fill) ctx.fill(); else ctx.stroke();
        } else if (p.shape === 'line' || p.shape === 'arrow') {
          ctx.beginPath();
          ctx.moveTo(p.x1, p.y1);
          ctx.lineTo(p.x2, p.y2);
          ctx.stroke();
          if (p.shape === 'arrow') {
            const ang = Math.atan2(p.y2 - p.y1, p.x2 - p.x1);
            const len = Math.max(12, p.size * 3.5);
            ctx.beginPath();
            ctx.moveTo(p.x2, p.y2);
            ctx.lineTo(p.x2 - len * Math.cos(ang - Math.PI / 6), p.y2 - len * Math.sin(ang - Math.PI / 6));
            ctx.lineTo(p.x2 - len * Math.cos(ang + Math.PI / 6), p.y2 - len * Math.sin(ang + Math.PI / 6));
            ctx.closePath();
            ctx.fill();
          }
        }
      } else if (p.type === 'text') {
        ctx.fillStyle = p.color;
        ctx.font = (p.bold ? 'bold ' : '') + p.fontSize + 'px ' + Editor.FONT;
        ctx.textBaseline = 'top';
        const lines = p.text.split('\n');
        const lh = p.fontSize * 1.2;
        lines.forEach((line, i) => ctx.fillText(line, p.x, p.y + i * lh));
      }
      ctx.restore();
    }

    // ---------- Bildoperationen ----------

    rotate(deg) {
      if (!this.hasImage) return;
      this.commitPending();
      this.pushUndo();
      const src = document.createElement('canvas');
      src.width = this.width; src.height = this.height;
      src.getContext('2d').drawImage(this.canvas, 0, 0);
      const swap = deg === 90 || deg === -90 || deg === 270;
      const nw = swap ? this.height : this.width, nh = swap ? this.width : this.height;
      this.setSize(nw, nh);
      const ctx = this.ctx;
      ctx.clearRect(0, 0, nw, nh);
      ctx.save();
      ctx.translate(nw / 2, nh / 2);
      ctx.rotate(deg * Math.PI / 180);
      ctx.drawImage(src, -src.width / 2, -src.height / 2);
      ctx.restore();
      this.selection = null;
      this.zoomToFit();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    flip(horizontal) {
      if (!this.hasImage) return;
      this.commitPending();
      this.pushUndo();
      const src = document.createElement('canvas');
      src.width = this.width; src.height = this.height;
      src.getContext('2d').drawImage(this.canvas, 0, 0);
      const ctx = this.ctx;
      ctx.clearRect(0, 0, this.width, this.height);
      ctx.save();
      if (horizontal) { ctx.translate(this.width, 0); ctx.scale(-1, 1); } else { ctx.translate(0, this.height); ctx.scale(1, -1); }
      ctx.drawImage(src, 0, 0);
      ctx.restore();
      this.selection = null;
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    resizeTo(w, h) {
      if (!this.hasImage || w < 1 || h < 1) return;
      this.commitPending();
      this.pushUndo();
      const src = document.createElement('canvas');
      src.width = this.width; src.height = this.height;
      src.getContext('2d').drawImage(this.canvas, 0, 0);
      this.setSize(Math.round(w), Math.round(h));
      const ctx = this.ctx;
      ctx.clearRect(0, 0, this.width, this.height);
      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(src, 0, 0, this.width, this.height);
      this.selection = null;
      this.zoomToFit();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    // ---------- Bild anpassen (Farbe, Helligkeit, Kontrast, Waerme, Schaerfe) ----------
    // Die Vorschau rechnet auf einer verkleinerten Kopie, damit die Regler auch bei grossen Fotos fluessig bleiben;
    // erst bei Fertig wird in voller Aufloesung gerechnet. Mit Auswahl wirkt alles nur innerhalb der Auswahl.

    static renderAdjusted(src, v) { return renderAdjusted(src, Object.assign({}, NEUTRAL_ADJUST, v)); }

    beginAdjust() {
      this.commitPending();
      const src = document.createElement('canvas');
      src.width = this.width; src.height = this.height;
      src.getContext('2d').drawImage(this.canvas, 0, 0);
      const f = Math.min(1, ADJUST_PREVIEW_EDGE / Math.max(this.width, this.height));
      let small = src;
      if (f < 1) {
        small = document.createElement('canvas');
        small.width = Math.max(1, Math.round(this.width * f));
        small.height = Math.max(1, Math.round(this.height * f));
        const sx = small.getContext('2d');
        sx.imageSmoothingQuality = 'high';
        sx.drawImage(src, 0, 0, small.width, small.height);
      }
      this.adjust = { src, small, clip: this.selection ? this.selectionPath() : null, values: null, frame: 0 };
    }

    // Kleine Kopie des Ausgangsbilds fuer die Vorschaubilder im Dialog
    adjustThumb(maxEdge) {
      const src = this.adjust ? this.adjust.small : this.canvas;
      const f = Math.min(1, maxEdge / Math.max(src.width, src.height));
      const c = document.createElement('canvas');
      c.width = Math.max(1, Math.round(src.width * f));
      c.height = Math.max(1, Math.round(src.height * f));
      const cx = c.getContext('2d');
      cx.imageSmoothingQuality = 'high';
      cx.drawImage(src, 0, 0, c.width, c.height);
      return c;
    }

    previewAdjust(v) {
      const a = this.adjust;
      if (!a) return;
      a.values = Object.assign({}, NEUTRAL_ADJUST, v);
      if (a.frame) return; // hoechstens einmal je Bildschirmbild rechnen
      a.frame = requestAnimationFrame(() => {
        a.frame = 0;
        if (this.adjust !== a) return;
        this.drawAdjusted(a, isNeutralAdjust(a.values) ? a.src : renderAdjusted(a.small, a.values));
      });
    }

    drawAdjusted(a, out) {
      const ctx = this.ctx;
      ctx.save();
      ctx.clearRect(0, 0, this.width, this.height);
      if (a.clip) {
        ctx.drawImage(a.src, 0, 0);
        ctx.clip(a.clip);
        ctx.clearRect(0, 0, this.width, this.height);
      }
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(out, 0, 0, this.width, this.height);
      ctx.restore();
    }

    endAdjust(apply) {
      const a = this.adjust;
      if (!a) return;
      if (a.frame) cancelAnimationFrame(a.frame);
      this.adjust = null;
      // Ausgangsbild zurueck auf die Leinwand
      this.ctx.clearRect(0, 0, this.width, this.height);
      this.ctx.drawImage(a.src, 0, 0);
      if (!apply || !a.values || isNeutralAdjust(a.values)) return;
      this.pushUndo();
      const out = renderAdjusted(a.src, a.values);
      const ctx = this.ctx;
      ctx.save();
      if (a.clip) ctx.clip(a.clip);
      ctx.clearRect(0, 0, this.width, this.height);
      ctx.drawImage(out, 0, 0);
      ctx.restore();
      this.onChange({ type: 'edit' });
    }

    // Ganzes Bild durch ein neues ersetzen (z. B. KI-Ergebnis)
    replaceWith(img, keepSize) {
      if (!this.hasImage) { this.loadImage(img, this.meta); return; }
      this.commitPending();
      this.pushUndo();
      const iw = img.naturalWidth || img.width, ih = img.naturalHeight || img.height;
      if (!keepSize) this.setSize(iw, ih);
      this.ctx.clearRect(0, 0, this.width, this.height);
      this.ctx.drawImage(img, 0, 0, this.width, this.height);
      this.selection = null;
      this.zoomToFit();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
    }

    // ---------- Freistellen (Hintergrund entfernen) ----------
    // runner(pngBytes) liefert { ok, width, height, mask } mit 255 = Motiv. Mit Auswahl nur innerhalb der Auswahl.

    async removeBackground(runner) {
      if (!this.hasImage || this.busy) return { ok: false };
      this.commitPending();
      const s = this.selection;
      let r = { x: 0, y: 0, w: this.width, h: this.height };
      if (s) {
        const x1 = Math.floor(clamp(s.rect.x, 0, this.width)), y1 = Math.floor(clamp(s.rect.y, 0, this.height));
        const x2 = Math.ceil(clamp(s.rect.x + s.rect.w, 0, this.width)), y2 = Math.ceil(clamp(s.rect.y + s.rect.h, 0, this.height));
        r = { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
        if (r.w < 8 || r.h < 8) return { ok: false, error: 'Die Auswahl ist zu klein.' };
      }
      const part = document.createElement('canvas');
      part.width = r.w; part.height = r.h;
      const px = part.getContext('2d', { willReadFrequently: true });
      px.drawImage(this.canvas, r.x, r.y, r.w, r.h, 0, 0, r.w, r.h);
      this.busy = true;
      let res;
      try {
        const blob = await new Promise((resolve) => part.toBlob(resolve, 'image/png'));
        res = await runner(new Uint8Array(await blob.arrayBuffer()));
      } catch (err) {
        res = { ok: false, error: String(err && err.message || err) };
      } finally {
        this.busy = false;
      }
      if (!res || !res.ok) return res || { ok: false };
      if (res.width !== r.w || res.height !== r.h || !res.mask || res.mask.length !== r.w * r.h) return { ok: false, error: 'Die Maske passt nicht zum Bild.' };
      const img = px.getImageData(0, 0, r.w, r.h);
      const d = img.data, m = res.mask;
      for (let i = 0, j = 3; i < m.length; i++, j += 4) d[j] = d[j] * m[i] / 255;
      px.putImageData(img, 0, 0);
      this.pushUndo();
      const ctx = this.ctx;
      ctx.save();
      if (s) ctx.clip(this.selectionPath());
      ctx.clearRect(r.x, r.y, r.w, r.h);
      ctx.drawImage(part, r.x, r.y);
      ctx.restore();
      this.redrawOverlay();
      this.onChange({ type: 'edit' });
      return { ok: true };
    }

    // Hat das Bild durchsichtige Stellen? (Hinweis vor dem Speichern als JPEG)
    hasTransparency() {
      if (!this.hasImage) return false;
      const d = this.ctx.getImageData(0, 0, this.width, this.height).data;
      for (let i = 3; i < d.length; i += 4) if (d[i] < 255) return true;
      return false;
    }

    // ---------- Export ----------

    toDataUrl(format, quality) {
      this.commitPending();
      if (format === 'jpeg' || format === 'jpg') {
        const c = document.createElement('canvas');
        c.width = this.width; c.height = this.height;
        const cx = c.getContext('2d');
        cx.fillStyle = '#ffffff';
        cx.fillRect(0, 0, c.width, c.height);
        cx.drawImage(this.canvas, 0, 0);
        return c.toDataURL('image/jpeg', quality || 0.92);
      }
      return this.canvas.toDataURL('image/png');
    }

    // Fuer die KI: Bild verkleinern, damit die Uebertragung schnell bleibt
    toDataUrlForAi(maxEdge) {
      this.commitPending();
      const m = maxEdge || 2048;
      let w = this.width, h = this.height;
      if (Math.max(w, h) > m) { const f = m / Math.max(w, h); w = Math.round(w * f); h = Math.round(h * f); }
      const c = document.createElement('canvas');
      c.width = w; c.height = h;
      const cx = c.getContext('2d');
      cx.imageSmoothingQuality = 'high';
      cx.drawImage(this.canvas, 0, 0, w, h);
      return c.toDataURL('image/png');
    }

    // ---------- Overlay zeichnen ----------

    redrawOverlay() {
      const ctx = this.octx;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, this.overlay.width, this.overlay.height);
      if (!this.hasImage) return;
      const s = this.overlayScale || 1;
      ctx.setTransform(s, 0, 0, s, 0, 0); // ab hier in Bildkoordinaten zeichnen
      const z = this.zoom;
      const d = this.drag;

      // Auswahl im Entstehen
      if (d && d.kind === 'select' && d.cur) {
        let path;
        if (this.selectShape === 'lasso') path = shapePath('lasso', null, d.points);
        else path = shapePath(this.selectShape, normRect(d.start.x, d.start.y, d.cur.x, d.cur.y));
        this.drawAnts(ctx, path, false);
      }
      // Fertige Auswahl
      if (this.selection) {
        this.drawAnts(ctx, this.selectionPath(), true);
      }
      // Form im Entstehen
      if (d && d.kind === 'shape' && d.cur) {
        this.renderPending(ctx, { type: 'shape', shape: this.tool, x1: d.start.x, y1: d.start.y, x2: d.cur.x, y2: d.cur.y, color: this.color, size: this.size, fill: this.fill });
      }
      // Schwebendes Objekt
      if (this.pending) {
        const p = this.pending;
        if (p.type !== 'text') this.renderPending(ctx, p);
        const r = this.pendingRect();
        ctx.save();
        ctx.setLineDash([6 / z, 4 / z]);
        ctx.lineWidth = 1.5 / z;
        ctx.strokeStyle = '#1c7ed6';
        const pad = this.pendingPad();
        ctx.strokeRect(r.x - pad, r.y - pad, r.w + pad * 2, r.h + pad * 2);
        ctx.setLineDash([]);
        const hp = this.handlePos();
        if (hp) {
          const hs = 12 / z;
          ctx.fillStyle = '#ffffff';
          ctx.fillRect(hp.x - hs / 2, hp.y - hs / 2, hs, hs);
          ctx.strokeRect(hp.x - hs / 2, hp.y - hs / 2, hs, hs);
        }
        ctx.restore();
      }
      // Pinselvorschau
      if (this.hover && !d && (this.tool === 'pencil' || this.tool === 'eraser')) {
        ctx.save();
        ctx.beginPath();
        ctx.arc(this.hover.x, this.hover.y, this.size / 2, 0, Math.PI * 2);
        ctx.strokeStyle = this.tool === 'eraser' ? '#333' : this.color;
        ctx.lineWidth = 1.5 / z;
        ctx.stroke();
        ctx.strokeStyle = 'rgba(255,255,255,0.8)';
        ctx.lineWidth = 0.75 / z;
        ctx.stroke();
        ctx.restore();
      }
      this.ensureAnimation();
      this.onPendingChange(this.pending ? this.pendingRect() : null, this.pending);
    }

    drawAnts(ctx, path, dim) {
      const z = this.zoom;
      ctx.save();
      if (dim) {
        // Aussenbereich leicht abdunkeln
        const outer = new Path2D();
        outer.rect(0, 0, this.width, this.height);
        outer.addPath(path);
        ctx.fillStyle = 'rgba(0,0,0,0.18)';
        ctx.fill(outer, 'evenodd');
      }
      ctx.lineWidth = 1.5 / z;
      ctx.strokeStyle = '#ffffff';
      ctx.stroke(path);
      ctx.strokeStyle = '#111111';
      ctx.setLineDash([6 / z, 6 / z]);
      ctx.lineDashOffset = -this.antsOffset / z;
      ctx.stroke(path);
      ctx.restore();
    }

    ensureAnimation() {
      const need = !!this.selection || (this.drag && this.drag.kind === 'select');
      if (need && !this.animating) {
        this.animating = true;
        let tick = 0;
        const step = () => {
          if (!this.selection && !(this.drag && this.drag.kind === 'select')) { this.animating = false; return; }
          if (tick++ % 3 === 0) { // etwa 20 Bilder pro Sekunde reichen fuer die Ameisenlinie
            this.antsOffset = (this.antsOffset + 1) % 1000;
            this.redrawOverlay();
          }
          requestAnimationFrame(step);
        };
        requestAnimationFrame(step);
      }
    }
  }

  Editor.FONT = '-apple-system, "Helvetica Neue", Helvetica, Arial, sans-serif';

  function hexToRgb(hex) {
    const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex || '#000000');
    return m ? { r: parseInt(m[1], 16), g: parseInt(m[2], 16), b: parseInt(m[3], 16) } : { r: 0, g: 0, b: 0 };
  }

  window.Editor = Editor;
})();
