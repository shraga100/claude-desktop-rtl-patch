'use strict';

const test = require('node:test');
const assert = require('node:assert');
const core = require('../shared/rtl-core.js');

const cp = (s) => s.codePointAt(0);

test('isRTL covers expanded ranges', () => {
    assert.ok(core.isRTL(cp('א')), 'Hebrew');
    assert.ok(core.isRTL(cp('ا')), 'Arabic');
    assert.ok(core.isRTL(cp('ܐ')), 'Syriac');
    assert.ok(core.isRTL(cp('ހ')), 'Thaana');
    assert.ok(core.isRTL(cp('ߒ')), 'NKo');
    assert.ok(core.isRTL(cp('𞤀')), 'Adlam (astral)');
    assert.ok(!core.isRTL(cp('A')), 'Latin');
    assert.ok(!core.isRTL(cp('5')), 'digit');
    assert.ok(!core.isRTL(cp('$')), 'dollar');
});

test('RTL bidi control marks are strong-RTL (native-detector parity)', () => {
    assert.ok(core.isRTL(0x200F), 'RLM');
    assert.ok(core.isRTL(0x202B), 'RLE');
    assert.ok(core.isRTL(0x202E), 'RLO');
    assert.ok(core.isRTL(0x2067), 'RLI');
    assert.ok(!core.isRTL(0x200E), 'LRM stays LTR-neutral');
    assert.ok(!core.isRTL(0x202A), 'LRE stays LTR-neutral');
    // An author who forced RTL with a leading RLM gets first-strong rtl even
    // when the visible text starts Latin.
    assert.strictEqual(core.firstStrong('‏abc'), 'rtl');
    assert.ok(core.hasRTL('abc‏'));
});

test('hasRTL walks code points (astral safe)', () => {
    assert.ok(core.hasRTL('hello שלום'));
    assert.ok(core.hasRTL('text 𞤀𞤣'));       // Adlam only
    assert.ok(!core.hasRTL('plain ascii 123'));
    assert.ok(!core.hasRTL('price $5.99'));
});

test('firstStrong picks first strong character', () => {
    assert.strictEqual(core.firstStrong('שלום world'), 'rtl');
    assert.strictEqual(core.firstStrong('world שלום'), 'ltr');
    assert.strictEqual(core.firstStrong('123 — שלום'), 'rtl');
    assert.strictEqual(core.firstStrong('123 456'), null);
});

test('rtlShare: digits and punctuation never vote', () => {
    assert.strictEqual(core.rtlShare('עברית בלבד'), 1);
    assert.strictEqual(core.rtlShare('plain english only'), 0);
    assert.strictEqual(core.rtlShare('123 456 !!! שלום'), 1);
    assert.strictEqual(core.rtlShare('ab אב'), 0.5);
    assert.strictEqual(core.rtlShare(''), 0);
});

test('textDir: a Hebrew block that opens in Latin is RTL (what Claude gets wrong)', () => {
    for (const s of [
        'React היא ספרייה לבניית ממשקים, והיא פופולרית מאוד.',
        'https://example.com/docs הוא הקישור לתיעוד המלא.',
        'config.json הוא קובץ ההגדרות של הפרויקט.',
        'API חדש לניהול משתמשים',
        'Note: הציטוט הזה נפתח במילה באנגלית אבל כולו בעברית.',
    ]) {
        assert.strictEqual(core.firstStrong(s), 'ltr', 'native rule: ' + s);
        assert.strictEqual(core.textDir(s), 'rtl', s);
    }
});

test('textDir: English stays LTR, and Hebrew-first stays RTL', () => {
    assert.strictEqual(core.textDir('The word שלום means hello'), 'ltr');
    assert.strictEqual(core.textDir('Run the שלום command, then restart.'), 'ltr');
    assert.strictEqual(core.textDir('Getting Started'), 'ltr');
    assert.strictEqual(core.textDir('שלב 2: Deploy to production'), 'rtl');
    assert.strictEqual(core.textDir('123 + 5'), null);
    assert.strictEqual(core.textDir(''), null);
});

test('textDir: streamed text turns RTL once and does not swing back', () => {
    const full = 'Claude Desktop, Visual Studio Code, GitHub Actions, Docker וגם עוד הרבה מאוד ' +
        'כלים אחרים כמו TypeScript ו-Node.js שאנחנו משתמשים בהם כל יום.';
    let rtl = false, flips = 0;
    for (let i = 1; i <= full.length; i++) {
        const now = core.textDir(full.slice(0, i), rtl) === 'rtl';
        if (now !== rtl) { flips++; rtl = now; }
    }
    assert.ok(rtl);
    assert.strictEqual(flips, 1);
    // Same text, opposite verdicts, depending on what the block already is.
    const between = 'abcdefg אבג';
    assert.strictEqual(core.textDir(between), 'ltr');
    assert.strictEqual(core.textDir(between, true), 'rtl');
});

test('cellDir: contains-RTL beats first-strong (header starting with Latin term)', () => {
    assert.strictEqual(core.cellDir('blob מקומי (HEAD c16c988)'), 'rtl'); // Latin-first but Hebrew column
    assert.strictEqual(core.cellDir('blob מה-CDN'), 'rtl');
    assert.strictEqual(core.cellDir('קובץ'), 'rtl');
    assert.strictEqual(core.cellDir('patch.ps1'), 'ltr');
    assert.strictEqual(core.cellDir('9f954eb'), 'ltr');  // hex still has Latin letters (f,e,b)
    assert.strictEqual(core.cellDir('123.45'), null);    // truly neutral: no letters, no sway
});

test('tableDirFromCells: header majority RTL → rtl', () => {
    // The example from the discussion: עברית | English | תעתיק
    const headers = [core.firstStrong('עברית'), core.firstStrong('English'), core.firstStrong('תעתיק')];
    assert.strictEqual(core.tableDirFromCells(headers, []), 'rtl');
});

test('table with Latin-first Hebrew headers flips (regression: CDN comparison table)', () => {
    // Real case that previously failed: headers contain Hebrew but two start with "blob".
    const headers = ['קובץ', 'blob מקומי (HEAD c16c988)', 'blob מה-CDN', 'תוצאה'].map(core.cellDir);
    const firstCol = ['patch.ps1', 'patch.ps1.sig'].map(core.cellDir); // Latin first column
    assert.deepStrictEqual(headers, ['rtl', 'rtl', 'rtl', 'rtl']);
    assert.strictEqual(core.tableDirFromCells(headers, firstCol), 'rtl');
});

test('mostly-English table does NOT flip even with one Hebrew header', () => {
    const headers = ['Name', 'Value', 'שם'].map(core.cellDir);
    assert.strictEqual(core.tableDirFromCells(headers, []), null);
});

test('tableDirFromCells: header majority LTR → null (no flip)', () => {
    const headers = [core.firstStrong('Name'), core.firstStrong('Value'), core.firstStrong('שם')];
    assert.strictEqual(core.tableDirFromCells(headers, []), null);
});

test('tableDirFromCells: first column tie-breaks when headers are inconclusive', () => {
    const headers = [null, null];
    const firstCol = [core.firstStrong('שלום'), core.firstStrong('תודה'), core.firstStrong('בית')];
    assert.strictEqual(core.tableDirFromCells(headers, firstCol), 'rtl');
});

test('stripLeadingLTR drops leading filename then detects RTL', () => {
    const stripped = core.stripLeadingLTR('foo.js שלום עולם');
    assert.strictEqual(core.firstStrong(stripped), 'rtl');
});

test('hasMixedLines: a Hebrew line that opens in Latin is still a Hebrew line', () => {
    assert.equal(core.hasMixedLines('React היא ספרייה פופולרית לבניית ממשקים\nהיא מתאימה לאפליקציות דינמיות'), false);
    assert.equal(core.hasMixedLines('זו שורה בעברית\nThis line is in English'), true);
    assert.equal(core.hasMixedLines('One line\nanother line'), false);
    assert.equal(core.hasMixedLines('שורה בעברית\n123'), false);
});

test('rtlShare stays linear on a long token without a digit', () => {
    const s = 'א ' + 'a'.repeat(200000);
    const t = Date.now();
    assert.ok(core.rtlShare(s) < 0.01);
    assert.ok(Date.now() - t < 200, `took ${Date.now() - t} ms`);
});
