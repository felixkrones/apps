# Bildwerkstatt

A simple image editor for the Mac, made for people without technical knowledge. German user interface, large labelled buttons, no keyboard shortcuts needed, everything also reachable by right click. Works roughly like a very small paint.net.

![Bildwerkstatt with an open picture](screenshot.jpg)

What it does:

- Opens PNG, JPEG, GIF, BMP, WebP, SVG, HEIC/HEIF, TIFF and PDF (page picker for multi-page PDFs). Via the Open button, drag and drop into the window, drag onto the Dock icon, or Finder "Open with".
- Draw (pen, eraser, fill), lines, arrows, rectangles, circles and text. Shapes and text stay movable until "Fertig" is clicked.
- Select an area as rectangle, circle, rounded rectangle, heart, star or freehand. Copy the selection (transparent outside the shape) to the clipboard, cut it, crop the image to it, or clear it.
- Paste images from the clipboard onto the current image, move and scale them.
- Rotate, flip, resize.
- "Anpassen": one-click looks as in Word and PowerPoint (Schwarzweiß, Sepia, Kräftiger, Blasser, Wärmer, Kühler, Schärfer) plus sliders for brightness, contrast, colour strength, warmth and sharpness. Opens as a panel on the right with live preview; with a selection it only changes the selected area.
- "Hintergrund entfernen": removes the background and keeps the subject, using Apple's built-in subject detection (Vision, macOS 14 or newer). Runs on the Mac, free, no internet. With a selection only the selected area is processed. Saving as JPEG asks first, because JPEG turns transparent areas white.
- AI editing: describe the change in plain words, compare before/after, apply or discard. Works with OpenAI or Google Gemini, key is entered once in the settings. After each edit a small line shows the tokens used and the approximate cost; the last five requests are offered again under "Zuletzt verwendet".
- Save as PNG or JPEG. The first save asks for a name ("<name> bearbeitet.png" in the same folder), so the original photo is never overwritten. Later saves write to that file silently.
- Undo/redo for every step. Prompt to save when closing with unsaved changes.

## Requirements for building

- Node.js 22 or newer (`node --version`).
- Xcode command line tools (`xcode-select --install`), needed by electron-builder for ad-hoc code signing and to compile the small Swift helper for background removal (`swiftc`).

## Build

```bash
cd mac/bildwerkstatt
npm install
npm run build          # universal build (Apple Silicon and Intel), dist/Bildwerkstatt-0.2.0-universal.dmg
# or, smaller:
npm run build:arm      # Apple Silicon only (M1 and newer)
npm run build:intel    # Intel Macs
```

Every build first runs `npm run native`, which compiles `native/bgremove.swift` into `native/bin/bgremove` (Apple Silicon and Intel in one file); electron-builder copies it into the app as `Contents/Resources/bgremove`. `npm start` uses `native/bin/bgremove` directly, so run `npm run native` once before testing background removal without a build.

The result is in `dist/`: a `.dmg` and a `.zip`. The first build downloads Electron once and takes a few minutes.

To run without building: `npm start`. With `BW_DEV=1 npm start` the developer tools open as well.

## Install on another Mac

1. Copy the `.dmg` over, open it and drag Bildwerkstatt into Programme (Applications).
2. The app is not notarised by Apple, so macOS may refuse the first start. Open System Settings, Privacy & Security, scroll down and click "Dennoch öffnen" (Open Anyway). This is needed only once.
3. macOS asks for access to the desktop, documents and downloads folder once. Click "Erlauben" (Allow).

By default the app only appears in the "Öffnen mit" (Open With) list and does not replace Vorschau (Preview).

## Set up the AI

Settings are at the bottom right ("Einstellungen", gear icon) or in the app menu.

1. Choose the service: OpenAI (ChatGPT) or Google Gemini.
2. Paste the API key, click "Verbindung testen". The test sends a tiny image and reports the raw error message from the service if something is wrong (wrong key, unknown model name, no billing).
3. Click "Speichern".

Model names change over time, so the model field is editable. Defaults as of November 2026:

| Service | Endpoint | Default model |
|---|---|---|
| OpenAI | `POST /v1/images/edits` (JSON body with `images`; falls back to the older multipart form) | `gpt-image-2.6-sunburst` |
| Google Gemini | `POST /v1beta/interactions` | `gemini-nano-banana-2.1` |
| Google Gemini (older interface) | `POST /v1beta/models/{model}:generateContent` | `gemini-3.1-flash-image` |

If the test fails with a message about the model, change the model name to a current one from the provider's documentation. If the standard Gemini variant fails with an unexpected response format, switch to the older generateContent interface. All AI calls run in the main process; the key is never sent to the window and is stored in `~/Library/Application Support/Bildwerkstatt/settings.json` (file mode 600, plain text, see note in `main/settings.js`).

Images are sent to the AI downscaled to at most 2048 px on the long edge. If the result comes back in the same aspect ratio it is scaled to the original size; otherwise the result's size is used. The previous image is one "Rückgängig" away.

Usage and cost: after each AI edit a small line under the result shows the tokens used and the approximate cost in US dollars. The token numbers come from the service's response (`usage` at OpenAI, `usageMetadata` at Gemini); if the service sends none, the line says "unbekannt". Prices are stored per model in US dollars per 1 million tokens and can be changed in the settings (text input, image input, output). Defaults as of November 2026: `gpt-image-2.6-sunburst` 5 / 8 / 30, `gemini-nano-banana-2.1` 1.50 / 1.50 / 30, `gemini-3.1-flash-image` 0.50 / 0.50 / 60. The last five requests are kept in the settings file and offered under "Zuletzt verwendet" in the AI dialog.

## Tests

```bash
npm test                 # on macOS
xvfb-run -a npm test     # on Linux without a display
```

`test/e2e.js` starts the real app with Playwright, opens the test images and PDF, uses every tool with the mouse, checks pixels, clipboard, undo, dialogs and writes screenshots to `test/out/`. The AI call is replaced by a stub during the test (`BW_FAKE_AI=1`), background removal by a fixed ellipse mask (`BW_FAKE_BG=1`). Settings go to a temporary folder (`BW_USER_DATA`), so a test run never touches the real settings. Playwright is not a project dependency; install it first with `npm install --no-save playwright`.

## Project layout

```
main/main.js        window, menus, IPC, native dialogs, clipboard, close handling
main/preload.js     the small API the window may call (window.api)
main/files.js       reading files (sips conversion for HEIC/TIFF), writing PNG/JPEG
main/settings.js    settings file
main/ai.js          OpenAI and Gemini calls, token usage and cost
main/background.js  background removal: runs the Swift helper and returns the mask
native/bgremove.swift  helper using Apple Vision (VNGenerateForegroundInstanceMaskRequest), built by scripts/build-native.js
build/icon.svg      app icon source; build/icon.png (1024 px) is rendered from it
renderer/index.html, styles.css, icons.js
renderer/editor.js  canvas engine: tools, selection shapes, floating objects, undo, zoom
renderer/app.js     toolbar, options bar, dialogs, open/save flow, drag and drop
renderer/vendor/    pdf.js (copied from node_modules by `npm run vendor`)
build/icon.png      app icon (electron-builder converts it to .icns)
test/               end-to-end test and test files
```

## Known limits and ideas for the next round

- No layers. Objects (text, shapes, pasted images) are fixed into the pixels once "Fertig" is clicked; after that only "Rückgängig" helps.
- The eraser makes areas transparent. Saving as JPEG flattens them to white.
- Images larger than 6000 px on the long edge are downscaled on opening (memory).
- No save as PDF, no multi-page PDF editing.
- Ideas: A pipette for picking colours, an outline option for text so it stays readable on photos, "Senden per Mail" button, AI editing of a selected area only.
