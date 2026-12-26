'use strict';
// Baut das Hilfsprogramm zum Freistellen (native/bgremove.swift) fuer Apple Silicon und Intel.
// Laeuft vor jedem Mac-Build (npm run native). Braucht die Xcode-Befehlszeilenwerkzeuge (swiftc).

const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

if (process.platform !== 'darwin') {
  console.log('native: nur auf dem Mac, uebersprungen');
  process.exit(0);
}

const root = path.join(__dirname, '..');
const src = path.join(root, 'native', 'bgremove.swift');
const binDir = path.join(root, 'native', 'bin');
const out = path.join(binDir, 'bgremove');
fs.mkdirSync(binDir, { recursive: true });

const parts = [];
for (const arch of ['arm64', 'x86_64']) {
  const p = out + '-' + arch;
  execFileSync('xcrun', ['swiftc', '-O', '-target', arch + '-apple-macos14', src, '-o', p], { stdio: 'inherit' });
  parts.push(p);
}
execFileSync('lipo', ['-create'].concat(parts, ['-output', out]), { stdio: 'inherit' });
for (const p of parts) fs.unlinkSync(p);
console.log('native: ' + out);
