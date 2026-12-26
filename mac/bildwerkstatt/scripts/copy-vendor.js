// Kopiert pdf.js aus node_modules in renderer/vendor, damit die App ohne Bundler auskommt.
const fs = require('fs');
const path = require('path');
const src = path.join(__dirname, '..', 'node_modules', 'pdfjs-dist', 'build');
const dst = path.join(__dirname, '..', 'renderer', 'vendor');
fs.mkdirSync(dst, { recursive: true });
for (const f of ['pdf.min.mjs', 'pdf.worker.min.mjs']) {
  fs.copyFileSync(path.join(src, f), path.join(dst, f));
  console.log('kopiert:', f);
}
