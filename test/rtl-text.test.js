'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
// The shared RTL core, from the extension's point of view. CHU_RTL lets
// extension/test/dist.check.js run the same tests against the minified build.
const core = require(process.env.CHU_RTL || '../shared/rtl-core.js');

test('hasRTL: RTL scripts, astral blocks and bidi marks, not Latin or digits', () => {
  for (const s of ['א', 'hello שלום', 'ا', 'ܐ', 'ހ', 'ߒ', '\u{1E900}', 'abc‏', '‫', '‮', '⁧', 'שׁ']) {
    assert.equal(core.hasRTL(s), true, s);
  }
  for (const s of ['', null, undefined, 'plain 123', 'price $5.99', '‎', '‪', '日本語', '😀', '﻿']) {
    assert.equal(core.hasRTL(s), false, String(s));
  }
});

test('firstStrong and rtlShare: digits and punctuation never vote', () => {
  assert.equal(core.firstStrong('שלום world'), 'rtl');
  assert.equal(core.firstStrong('world שלום'), 'ltr');
  assert.equal(core.firstStrong('123 — שלום'), 'rtl');
  assert.equal(core.firstStrong('123 456'), null);
  assert.equal(core.rtlShare('123 !!! שלום'), 1);
  assert.equal(core.rtlShare('ab אב'), 0.5);
  assert.equal(core.rtlShare(''), 0);
  // The global regexes must not keep state between calls.
  assert.equal(core.rtlShare('ab אב'), 0.5);
});

test('textDir: a Hebrew block that opens in Latin is RTL (what Claude gets wrong)', () => {
  for (const s of [
    'React היא ספרייה לבניית ממשקים, והיא פופולרית מאוד.',
    'https://example.com/docs הוא הקישור לתיעוד המלא.',
    'config.json הוא קובץ ההגדרות של הפרויקט.',
    'API חדש לניהול משתמשים',
    'Note: הציטוט הזה נפתח במילה באנגלית אבל כולו בעברית.',
  ]) {
    assert.equal(core.firstStrong(s), 'ltr', `native rule: ${s}`);
    assert.equal(core.textDir(s), 'rtl', s);
  }
});

test('textDir: English stays LTR, Hebrew-first stays RTL', () => {
  assert.equal(core.textDir('The word שלום means hello'), 'ltr');
  assert.equal(core.textDir('Run the שלום command, then restart.'), 'ltr');
  assert.equal(core.textDir('Getting Started'), 'ltr');
  assert.equal(core.textDir('שלב 2: Deploy to production'), 'rtl');
  assert.equal(core.textDir('123 + 5'), null);
  assert.equal(core.textDir(''), null);
});

test('textDir: names with digits or underscores do not outvote a Hebrew sentence', () => {
  // A list item from a real answer: it opened in Latin, and its long module names held
  // more letters than its Hebrew, so its list stayed LTR.
  const item = 'mod_aac ו-mod_shine (הקלטת MP3): נמצאים ב-רשימת awesome-freeswitch של rts-cn.';
  assert.equal(core.textDir(item), 'rtl');
  assert.equal(core.textDir('mod_bcg729: קודק G.729A של Belledonne, bcg729 בקוד פתוח'), 'rtl');
  assert.equal(core.rtlShare('mod_x11 python3 node_modules שלום'), 1);
  // English prose that mentions a name is still English.
  assert.equal(core.textDir('Install mod_vosk on FreeSWITCH 1.10 and restart the שירות'), 'ltr');
});

test('textDir: streamed text turns RTL once and does not swing back', () => {
  const full = 'Claude Desktop, Visual Studio Code, GitHub Actions, Docker וגם עוד הרבה מאוד ' +
    'כלים אחרים כמו TypeScript ו-Node.js שאנחנו משתמשים בהם כל יום.';
  let rtl = false;
  let flips = 0;
  for (let i = 1; i <= full.length; i++) {
    const now = core.textDir(full.slice(0, i), rtl) === 'rtl';
    if (now !== rtl) flips++;
    rtl = now;
  }
  assert.equal(rtl, true);
  assert.equal(flips, 1);
  assert.equal(core.textDir('abcdefg אבג'), 'ltr');
  assert.equal(core.textDir('abcdefg אבג', true), 'rtl');
});

test('hasMixedLines: a Hebrew line that opens in Latin is still a Hebrew line', () => {
  assert.equal(core.hasMixedLines('React היא ספרייה פופולרית לבניית ממשקים\nהיא מתאימה לאפליקציות'), false);
  assert.equal(core.hasMixedLines('זו שורה בעברית\nThis line is in English'), true);
  assert.equal(core.hasMixedLines('One line\nanother line'), false);
  assert.equal(core.hasMixedLines('שורה בעברית\n123'), false);
});

test('tables: Hebrew headers that open in Latin flip, English tables do not', () => {
  const dir = (headers, firstCol = []) =>
    core.tableDirFromCells(headers.map(core.cellDir), firstCol.map(core.cellDir));
  assert.equal(dir(['קובץ', 'blob מקומי (HEAD c16c988)', 'blob מה-CDN'], ['patch.ps1', 'a.sig']), 'rtl');
  assert.equal(dir(['API', 'תיאור', 'הערות'], ['GET', 'POST']), 'rtl');
  assert.equal(dir(['שם', 'Type', 'Size', 'Owner'], ['קובץ']), 'rtl');
  assert.equal(dir(['Name', 'Value', 'שם']), null);
  assert.equal(dir(['Name', 'Value'], ['שלום', 'תודה']), null);
  assert.equal(dir(['1', '2'], ['שלום', 'תודה', 'x']), 'rtl');
  assert.equal(dir([], []), null);
  assert.equal(core.cellDir('123.45'), null);
});
