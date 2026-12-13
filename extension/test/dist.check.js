'use strict';

// Checks the built package (run `npm run build` first): the minified scripts pass the
// same unit tests as the source, and the ZIP holds exactly the files the extension needs.

const path = require('node:path');
const fs = require('node:fs');
const test = require('node:test');
const assert = require('node:assert/strict');
const { unzipSync, strFromU8 } = require('fflate');

const ROOT = path.join(__dirname, '..');
const OUT = path.join(ROOT, 'dist', 'extension');
const version = JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest.json'), 'utf8')).version;
const ZIP = path.join(ROOT, 'dist', `claude-hebrew-unlock-${version}.zip`);

if (!fs.existsSync(ZIP)) throw new Error(`Build first: ${ZIP} not found`);

process.env.CHU_CORE = path.join(OUT, 'src', 'main-world.js');
require('./main-world.test.js');
process.env.CHU_RTL = path.join(OUT, 'src', 'rtl.js');
require('../../test/rtl-text.test.js');
process.env.CHU_FONT = path.join(OUT, 'src', 'font.js');
require('./font.test.js');
process.env.CHU_BACKGROUND = path.join(OUT, 'src', 'background.js');
require('./background.test.js');

test('dist: the ZIP holds only runtime files, with forward-slash paths', () => {
  const entries = Object.keys(unzipSync(fs.readFileSync(ZIP)));
  assert.ok(entries.includes('manifest.json'));
  for (const name of entries) {
    assert.ok(!name.includes('\\'), `backslash in ${name}`);
    assert.match(name, /^(manifest\.json|src\/|popup\/|icons\/)/, `unexpected file ${name}`);
  }
  assert.ok(entries.includes('popup/fonts/OFL.txt'), 'font licence must ship with the font');
});

test('dist: the zipped manifest is valid and keeps the source settings', () => {
  const zip = unzipSync(fs.readFileSync(ZIP));
  const built = JSON.parse(strFromU8(zip['manifest.json']));
  const source = JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest.json'), 'utf8'));
  assert.deepEqual(built, source);
  for (const cs of built.content_scripts) for (const f of [...cs.js, ...(cs.css || [])]) assert.ok(zip[f], `missing ${f}`);
  for (const war of built.web_accessible_resources) {
    for (const f of war.resources) {
      assert.deepEqual(Buffer.from(zip[f]), fs.readFileSync(path.join(ROOT, f)), `${f} must ship whole`);
    }
  }
  assert.ok(zip[built.action.default_popup], 'missing popup');
});

test('dist: the minified fetch wrapper keeps the native name', () => {
  const code = fs.readFileSync(path.join(OUT, 'src', 'main-world.js'), 'utf8');
  assert.match(code, /function fetch\(/);
  // Against the source as built, with ../shared inlined.
  const { inlineFile } = require('../../tools/shared-inline.cjs');
  assert.ok(code.length < inlineFile(path.join(ROOT, 'src', 'main-world.js')).length / 2, 'not minified');
});

test('dist: popup HTML and CSS are minified', () => {
  const html = fs.readFileSync(path.join(OUT, 'popup', 'popup.html'), 'utf8');
  const css = fs.readFileSync(path.join(OUT, 'popup', 'popup.css'), 'utf8');
  assert.ok(!/\n\s/.test(html), 'HTML still has indentation');
  assert.ok(!/\/\*/.test(css) && !css.includes('\n  '), 'CSS still has comments or indentation');
});

test('dist: the shared code (../shared) is inlined at every marker', () => {
  for (const [file, marker] of [['rtl.js', 'RTL'], ['main-world.js', 'HEBREW_UI'], ['font.js', 'FONT']]) {
    const src = fs.readFileSync(path.join(ROOT, 'src', file), 'utf8');
    const built = fs.readFileSync(path.join(OUT, 'src', file), 'utf8');
    assert.ok(src.includes(`/*__${marker}_SHARED__*/`), `${file}: the source keeps the marker`);
    assert.ok(!built.includes('_SHARED__'), `${file}: the build has no marker left`);
  }
  const rtl = fs.readFileSync(path.join(OUT, 'src', 'rtl.js'), 'utf8');
  assert.match(rtl, /data-chu-rtl/);
  assert.match(rtl, /MutationObserver/);
});
