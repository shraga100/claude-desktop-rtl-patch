// Builds the Chrome Web Store package.
//
//   npm run build   ->  dist/extension/                       (unpacked, minified; load it to test)
//                       dist/claude-hebrew-unlock-<ver>.zip   (upload this to the store)
//
// Every text file is minified as far as it safely goes: JS with terser (3 compress passes,
// mangled names), CSS with lightningcss, HTML with html-minifier-terser, JSON re-serialized.
// The bundled Latin Heebo is subset to the characters the popup can show; the Hebrew file is
// also offered as a font for claude.ai, so it ships whole. Icons and the
// font licence are copied as they are (icons are already optimized by make-icons.py). The ZIP uses
// maximum deflate, forward-slash paths, sorted entries and a fixed timestamp, so the same
// source always gives the same ZIP. The build fails if anything the manifest or the popup
// references is missing.
//
// The RTL fix is shared with the Claude Desktop patch at the root of the repository:
// ../shared/rtl-core.js and ../shared/rtl-dom.js are inlined into src/rtl.js at its
// /*__RTL_SHARED__*/ marker, before minifying.

import { readFile, writeFile, mkdir, rm, readdir, stat } from 'node:fs/promises';
import { dirname, join, relative, extname, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import { minify as minifyJs } from 'terser';
import { transform as transformCss } from 'lightningcss';
import { minify as minifyHtml } from 'html-minifier-terser';
import { zipSync } from 'fflate';
import subsetFont from 'subset-font';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const DIST = join(ROOT, 'dist');
const OUT = join(DIST, 'extension');
const INCLUDE = ['manifest.json', 'src', 'popup', 'icons'];
const ZIP_DATE = new Date('2020-01-01T00:00:00Z');
const SHARED = join(ROOT, '..', 'shared');
const SHARED_MARKER = '/*__RTL_SHARED__*/';
// Which files get the shared code, and from which files of ../shared, in order.
const SHARED_INLINE = { 'src/rtl.js': ['rtl-core.js', 'rtl-dom.js'] };

const TERSER = {
  ecma: 2020,
  compress: { passes: 3, ecma: 2020, pure_getters: false, drop_debugger: true },
  mangle: true,
  // The page-facing wrappers keep the native names (window.fetch.name === 'fetch').
  keep_fnames: /^(fetch|open)$/,
  format: { comments: false, ascii_only: false },
};

const CSS_TARGETS = { chrome: 111 << 16 };

const HTML = {
  collapseWhitespace: true,
  removeComments: true,
  removeRedundantAttributes: true,
  removeScriptTypeAttributes: true,
  removeStyleLinkTypeAttributes: true,
  removeAttributeQuotes: true,
  removeOptionalTags: true,
  removeEmptyAttributes: true,
  collapseBooleanAttributes: true,
  useShortDoctype: true,
  sortAttributes: true,
  sortClassName: true,
  minifyCSS: true,
  minifyJS: true,
  decodeEntities: true,
};

async function walk(path) {
  const info = await stat(path);
  if (!info.isDirectory()) return [path];
  const out = [];
  for (const name of await readdir(path)) out.push(...(await walk(join(path, name))));
  return out;
}

// Characters the bundled fonts must cover: everything the popup can display, plus all
// printable ASCII as a margin. Computed from the sources, so text changes stay covered.
const POPUP_TEXT_SOURCES = ['popup/popup.html', 'popup/popup.js'];
const WEB_FONTS = new Set();
let fontText = null;
async function popupText() {
  if (fontText) return fontText;
  let text = '';
  for (let c = 0x20; c < 0x7f; c++) text += String.fromCharCode(c);
  text += '←→–—…־׳״'; // arrows, dashes, ellipsis, maqaf, geresh, gershayim
  for (const rel of POPUP_TEXT_SOURCES) text += await readFile(join(ROOT, rel), 'utf8');
  fontText = [...new Set(text)].join('');
  return fontText;
}

async function minifyFile(rel, buf) {
  const ext = extname(rel).toLowerCase();
  if (ext === '.woff2') {
    if (WEB_FONTS.has(rel)) return buf; // shown on claude.ai too, so every letter is needed
    // Keep the variable weight axis; drop every glyph the popup never shows.
    const out = await subsetFont(buf, await popupText(), { targetFormat: 'woff2' });
    return out.length < buf.length ? Buffer.from(out) : buf;
  }
  if (ext === '.js') {
    const res = await minifyJs(buf.toString('utf8'), TERSER);
    if (!res.code) throw new Error(`terser produced nothing for ${rel}`);
    return Buffer.from(res.code, 'utf8');
  }
  if (ext === '.css') {
    const { code } = transformCss({ filename: rel, code: buf, minify: true, targets: CSS_TARGETS });
    return Buffer.from(code);
  }
  if (ext === '.html') {
    return Buffer.from(await minifyHtml(buf.toString('utf8'), HTML), 'utf8');
  }
  if (ext === '.json') {
    return Buffer.from(JSON.stringify(JSON.parse(buf.toString('utf8'))), 'utf8');
  }
  return buf; // png, woff2, txt (licence): unchanged
}

function referencedByManifest(manifest) {
  const refs = new Set(['manifest.json']);
  for (const cs of manifest.content_scripts || []) {
    for (const f of [...(cs.js || []), ...(cs.css || [])]) refs.add(f);
  }
  for (const war of manifest.web_accessible_resources || []) for (const f of war.resources) refs.add(f);
  if (manifest.background?.service_worker) refs.add(manifest.background.service_worker);
  if (manifest.action?.default_popup) refs.add(manifest.action.default_popup);
  for (const f of Object.values(manifest.icons || {})) refs.add(f);
  for (const f of Object.values(manifest.action?.default_icon || {})) refs.add(f);
  return refs;
}

function referencedByHtml(htmlRel, html) {
  const refs = new Set();
  for (const m of html.matchAll(/\b(?:src|href)=["']?([^"'\s>]+)/g)) {
    if (/^[a-z]+:/i.test(m[1])) continue;
    refs.add(posix.normalize(posix.join(posix.dirname(htmlRel), m[1])));
  }
  return refs;
}

function referencedByCss(cssRel, css) {
  const refs = new Set();
  for (const m of css.matchAll(/url\(\s*["']?([^"')]+)["']?\s*\)/g)) {
    if (/^(data|[a-z]+):/i.test(m[1])) continue;
    refs.add(posix.normalize(posix.join(posix.dirname(cssRel), m[1])));
  }
  return refs;
}

/** The source as it goes into the package: the shared code inlined where it is wanted. */
async function withShared(rel, buf) {
  const parts = SHARED_INLINE[rel];
  if (!parts) return buf;
  const code = buf.toString('utf8');
  if (code.split(SHARED_MARKER).length !== 2) throw new Error(`${rel}: expected one ${SHARED_MARKER}`);
  let shared = '';
  for (const f of parts) shared += `${(await readFile(join(SHARED, f), 'utf8')).trimEnd()}\n\n`;
  // A function, so '$' in the shared code is never read as a replacement pattern.
  return Buffer.from(code.replace(SHARED_MARKER, () => shared.trimEnd()), 'utf8');
}

const kb = (n) => `${(n / 1024).toFixed(1)} KB`;

async function main() {
  const manifest = JSON.parse(await readFile(join(ROOT, 'manifest.json'), 'utf8'));
  for (const { resources } of manifest.web_accessible_resources || []) {
    for (const f of resources) WEB_FONTS.add(f);
  }
  await rm(DIST, { recursive: true, force: true });

  const files = {};
  const rows = [];
  let before = 0;
  let after = 0;

  for (const entry of INCLUDE) {
    for (const abs of await walk(join(ROOT, entry))) {
      const rel = relative(ROOT, abs).split('\\').join('/');
      const src = await withShared(rel, await readFile(abs));
      const out = await minifyFile(rel, src);
      files[rel] = out;
      before += src.length;
      after += out.length;
      if (out !== src) rows.push([rel, src.length, out.length]);
      await mkdir(dirname(join(OUT, rel)), { recursive: true });
      await writeFile(join(OUT, rel), out);
    }
  }

  // Everything referenced must be in the package.
  const missing = [];
  const need = referencedByManifest(manifest);
  for (const [rel, buf] of Object.entries(files)) {
    if (rel.endsWith('.html')) for (const r of referencedByHtml(rel, buf.toString('utf8'))) need.add(r);
    if (rel.endsWith('.css')) for (const r of referencedByCss(rel, buf.toString('utf8'))) need.add(r);
  }
  for (const r of need) if (!files[r]) missing.push(r);
  if (missing.length) throw new Error(`Missing from the package: ${missing.join(', ')}`);

  const zipInput = {};
  for (const rel of Object.keys(files).sort()) {
    zipInput[rel] = [new Uint8Array(files[rel]), { level: 9, mtime: ZIP_DATE }];
  }
  const zip = zipSync(zipInput, { level: 9, mtime: ZIP_DATE });
  const zipName = `claude-hebrew-unlock-${manifest.version}.zip`;
  await writeFile(join(DIST, zipName), zip);

  for (const [rel, a, b] of rows) {
    console.log(`${rel.padEnd(28)} ${kb(a).padStart(9)} -> ${kb(b).padStart(9)}  (-${Math.round((1 - b / a) * 100)}%)`);
  }
  console.log(`\n${Object.keys(files).length} files: ${kb(before)} -> ${kb(after)} minified, ${kb(zip.length)} zipped`);
  console.log(`dist/${zipName}`);

  if (process.env.GITHUB_OUTPUT) {
    await writeFile(process.env.GITHUB_OUTPUT, `zip=dist/${zipName}\nversion=${manifest.version}\n`, { flag: 'a' });
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
