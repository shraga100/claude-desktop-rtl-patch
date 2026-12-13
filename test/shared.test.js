'use strict';

// shared/ is the one source of the code both products run (see tools/shared-inline.cjs).

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { MARKERS, sharedCode, inlineShared } = require('../tools/shared-inline.cjs');

const SHARED = path.join(__dirname, '..', 'shared');

test('shared/: ASCII only, no here-string terminator (patch.ps1 embeds it)', () => {
    for (const name of fs.readdirSync(SHARED)) {
        const code = fs.readFileSync(path.join(SHARED, name), 'utf8');
        assert.doesNotMatch(code, /[^\x00-\x7F]/, `${name} has a non-ASCII character`);
        assert.doesNotMatch(code, /^'@/m, `${name} has a line starting with '@`);
    }
});

test('shared/: every file is used by a marker, and every marker file exists', () => {
    const used = new Set(Object.values(MARKERS).flat());
    assert.deepEqual([...used].sort(), fs.readdirSync(SHARED).sort());
});

test('inlining cuts the export guards and leaves no marker', () => {
    for (const marker of Object.keys(MARKERS)) {
        const code = sharedCode(marker);
        assert.doesNotMatch(code, /module\.exports\s*=/, `${marker}: guard left in`);
        const out = inlineShared(`(function () {\n${marker}\n})();`);
        assert.ok(!out.includes(marker));
        assert.doesNotThrow(() => new Function(out), marker);
    }
    assert.throws(() => inlineShared('/*__FONT_SHARED__*/ /*__FONT_SHARED__*/'), /appears 2 times/);
});

test('each product source carries its markers once', () => {
    const root = path.join(__dirname, '..');
    const want = {
        'src/rtl-payload.js': ['/*__RTL_SHARED__*/', '/*__FONT_SHARED__*/'],
        'src/hebrew-ui.js': ['/*__HEBREW_UI_SHARED__*/'],
        'extension/src/rtl.js': ['/*__RTL_SHARED__*/'],
        'extension/src/main-world.js': ['/*__HEBREW_UI_SHARED__*/'],
        'extension/src/font.js': ['/*__FONT_SHARED__*/'],
    };
    for (const [file, markers] of Object.entries(want)) {
        const code = fs.readFileSync(path.join(root, file), 'utf8');
        for (const m of markers) assert.equal(code.split(m).length - 1, 1, `${file}: ${m}`);
    }
});
