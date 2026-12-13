'use strict';

// Custom text font option (issue #39): the placeholder contract between
// src/rtl-payload.js and patch.ps1's Resolve-CustomFont splice.

const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const NAME_PLACEHOLDER = '__RTL_CUSTOM_FONT__';
const SCOPE_PLACEHOLDER = '__RTL_CUSTOM_FONT_SCOPE__';
// Mirror $script:CustomFontNameRe / $script:CustomFontScopeRe in patch.ps1 -- keep in sync.
const FONT_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9 ._\-]{0,62}$/;
const FONT_SCOPE_RE = /^(all|arabic|hebrew)$/;

const payload = fs.readFileSync(path.join(__dirname, '..', 'src', 'rtl-payload.js'), 'utf8');
const core = fs.readFileSync(path.join(__dirname, '..', 'shared', 'rtl-core.js'), 'utf8');
const dom = fs.readFileSync(path.join(__dirname, '..', 'shared', 'rtl-dom.js'), 'utf8');

// Assemble exactly like tools/build-payload.ps1: strip the core's CommonJS
// guard, append the DOM layer, inline both at the marker.
function assemble() {
    let c = core;
    const guardIdx = c.indexOf('if (typeof module !==');
    if (guardIdx >= 0) c = c.slice(0, guardIdx).trimEnd() + '\n';
    c = c.trimEnd() + '\n\n' + dom;
    const marker = '/*__RTL_SHARED__*/';
    assert.ok(payload.includes(marker), 'shared marker present in payload');
    // Function replacement: a string replacement would expand $-patterns in the
    // core (build-payload.ps1 uses .NET String.Replace, which is literal).
    return payload.replace(marker, () => c.trimEnd());
}

test('payload carries each font placeholder exactly once', () => {
    // Neither placeholder is a substring of the other ('FONT__' vs 'FONT_SCOPE__'),
    // which is also what keeps patch.ps1's chained .Replace() calls safe.
    assert.ok(!SCOPE_PLACEHOLDER.includes(NAME_PLACEHOLDER));
    assert.strictEqual(payload.split(SCOPE_PLACEHOLDER).length - 1, 1);
    assert.strictEqual(payload.split(NAME_PLACEHOLDER).length - 1, 1);
});

test('assembled payload parses with the placeholders spliced', () => {
    const assembled = assemble();
    for (const name of ['Vazirmatn', 'Noto Naskh Arabic', '']) {
        for (const scope of ['arabic', 'hebrew', 'all']) {
            const spliced = assembled
                .replace(SCOPE_PLACEHOLDER, scope)
                .replace(NAME_PLACEHOLDER, name);
            assert.doesNotThrow(() => new vm.Script(spliced), `parse with '${name}'/${scope}`);
        }
    }
});

// Runs the assembled payload against a minimal fake DOM and records what it set up.
function runPayload(mode, font) {
    let code = assemble().replace(NAME_PLACEHOLDER, font).replace(SCOPE_PLACEHOLDER, 'hebrew');
    if (mode !== null) code = code.replace("'__RTL_TEXT_MODE__'", `'${mode}'`);
    const seen = { styles: [], listeners: [], observers: 0 };
    const el = () => ({ style: {}, appendChild() {}, setAttribute() {}, getAttribute() { return null; },
        querySelectorAll() { return []; }, closest() { return null; }, textContent: '' });
    const document = {
        readyState: 'complete', fonts: null, styleSheets: [],
        head: { appendChild(s) { seen.styles.push(s.id || 'unnamed'); }, querySelectorAll() { return []; } },
        body: Object.assign(el(), { appendChild(s) { seen.styles.push(s.id || 'unnamed'); } }),
        createElement: () => el(),
        getElementById: () => null,
        querySelectorAll: () => [],
        addEventListener(type) { seen.listeners.push(type); }
    };
    const ctx = { document, console: { error() {}, warn() {}, log() {} }, setTimeout() { return 1; }, clearTimeout() {},
        MutationObserver: function () { seen.observers++; this.observe = () => {}; this.takeRecords = () => []; },
        Set, Map, Date, Math, getComputedStyle: () => ({}) };
    ctx.window = ctx;
    vm.runInNewContext(code, ctx);
    return seen;
}

test('-Rtl off: applies only the custom font, never the direction logic', () => {
    const off = runPayload('off', 'Heebo');
    assert.ok(!off.styles.includes('claude-rtl-styles'), 'no RTL stylesheet');
    assert.deepStrictEqual(off.listeners, [], 'no input listener');
    assert.strictEqual(off.observers, 0, 'no DOM observer');

    for (const mode of ['on', null]) { // null: placeholder left unreplaced = on
        const on = runPayload(mode, '');
        assert.ok(on.styles.includes('claude-rtl-styles'), `RTL stylesheet (${mode})`);
    }
    assert.strictEqual(assemble().split("'__RTL_TEXT_MODE__'").length - 1, 1, 'mode placeholder exactly once');
});

test('unreplaced placeholders fall back to off / arabic scope', () => {
    // The payload guards:
    //   if (CUSTOM_FONT.indexOf('__') === 0) CUSTOM_FONT = '';
    //   if (CUSTOM_FONT_SCOPE.indexOf('__') === 0) CUSTOM_FONT_SCOPE = 'arabic';
    assert.match(payload, /CUSTOM_FONT\.indexOf\('__'\) === 0\) CUSTOM_FONT = ''/);
    assert.match(payload, /CUSTOM_FONT_SCOPE\.indexOf\('__'\) === 0\) CUSTOM_FONT_SCOPE = 'arabic'/);
});

test('scope unicode-ranges: arabic and hebrew mapped, all unmapped (no range)', () => {
    assert.match(payload, /arabic: 'U\+0600-06FF/);
    assert.match(payload, /hebrew: 'U\+0590-05FF,U\+FB1D-FB4F'/);
    // 'all' must NOT appear as a RANGES key: it works by omitting unicode-range.
    assert.doesNotMatch(payload, /all: 'U\+/);
});

test('font-name sanitizer admits real names, rejects literal-escape attempts', () => {
    for (const good of ['Vazirmatn', 'Noto Naskh Arabic', 'IRANSansX', 'Scheherazade New', 'Heebo', 'Rubik',
        'Afek 1.4 AAA', 'EFT_Aderet']) {
        assert.ok(FONT_NAME_RE.test(good), good);
    }
    for (const bad of [
        '', ' leading-space', '.dot-first', '__RTL_CUSTOM_FONT__', 'a"),*{direction:ltr}', "x'ics",
        'back\\slash', 'semi;colon', 'a'.repeat(64), '<script>',
    ]) {
        assert.ok(!FONT_NAME_RE.test(bad), JSON.stringify(bad));
    }
});

test('scope sanitizer admits only the three known scopes', () => {
    for (const good of ['all', 'arabic', 'hebrew']) assert.ok(FONT_SCOPE_RE.test(good), good);
    for (const bad of ['', 'latin', 'arabic; }', 'ALL TEXT', '__RTL_CUSTOM_FONT_SCOPE__']) {
        assert.ok(!FONT_SCOPE_RE.test(bad), JSON.stringify(bad));
    }
});

const PLACEMENT_PLACEHOLDER = '__RTL_CUSTOM_FONT_PLACEMENT__';

test('placement placeholder: exactly once, safe to chain with the other two', () => {
    assert.strictEqual(payload.split(PLACEMENT_PLACEHOLDER).length - 1, 1);
    assert.ok(!PLACEMENT_PLACEHOLDER.includes(NAME_PLACEHOLDER));
    assert.ok(!PLACEMENT_PLACEHOLDER.includes(SCOPE_PLACEHOLDER));
    const assembled = assemble();
    for (const place of ['everywhere', 'settings', PLACEMENT_PLACEHOLDER]) {
        const spliced = assembled.replace(SCOPE_PLACEHOLDER, 'hebrew').replace(NAME_PLACEHOLDER, 'Heebo')
            .replace(PLACEMENT_PLACEHOLDER, place);
        assert.doesNotThrow(() => new vm.Script(spliced), place);
    }
});

// Runs the payload with -Rtl off and captures the custom-font sheet text.
function runFont(placement, sysStack, font = 'Heebo', scope = 'hebrew') {
    let code = assemble().replace(NAME_PLACEHOLDER, font).replace(SCOPE_PLACEHOLDER, scope)
        .replace("'__RTL_TEXT_MODE__'", "'off'");
    if (placement !== null) code = code.replace(PLACEMENT_PLACEHOLDER, placement);
    const sheets = {};
    const el = () => ({ style: {}, sheet: { disabled: false }, appendChild() {}, setAttribute() {},
        getAttribute() { return null; }, querySelectorAll() { return []; }, closest() { return null; }, textContent: '' });
    const root = Object.assign(el(), {
        appendChild(s) { s.parentNode = root; s.nextSibling = null; sheets[s.id] = s; }
    });
    const document = {
        readyState: 'complete', fonts: { add() {} }, styleSheets: [], documentElement: root,
        head: Object.assign(el(), { appendChild(s) { sheets[s.id] = s; } }),
        body: el(),
        createElement: () => el(),
        getElementById: (id) => sheets[id] || null,
        querySelectorAll: () => [],
        addEventListener() {}
    };
    const reads = [];
    const faces = [];
    function FontFace(family, src, opts) { faces.push({ family, src, opts }); this.load = () => Promise.resolve(this); }
    const ctx = { document, FontFace, console: { error() {}, warn() {}, log() {} }, setTimeout() { return 1; }, clearTimeout() {},
        MutationObserver: function () { this.observe = () => {}; }, Set, Map, Date, Math, RegExp,
        getComputedStyle: (node) => ({
            fontFamily: 'anthropic-sans, sans-serif',
            getPropertyValue(name) {
                const own = sheets['claude-rtl-custom-font'];
                reads.push({ name, ownDisabled: own ? own.sheet.disabled : null });
                return name === '--cds-font-system' ? sysStack : '';
            }
        }) };
    ctx.window = ctx;
    vm.runInNewContext(code, ctx);
    const s = sheets['claude-rtl-custom-font'];
    // Plain copies: deepStrictEqual compares prototypes, and these come from the vm.
    return { text: s ? s.textContent : '', reads, faces: JSON.parse(JSON.stringify(faces)) };
}

test("placement 'settings': only --cds-font-system is redefined, System entry is labelled", () => {
    const { text, reads, faces } = runFont('settings', ' ui-sans-serif, system-ui, "Segoe UI", sans-serif');
    assert.ok(faces.every(f => f.family === 'claude-rtl-custom' && f.opts.unicodeRange === 'U+0590-05FF,U+FB1D-FB4F'), 'scope still applies');
    assert.doesNotMatch(text, /@font-face/, 'faces are added only once they load');
    assert.ok(text.includes('html:root:root,html:root:root[data-cjk-order]{--cds-font-system:"claude-rtl-custom",ui-sans-serif, system-ui, "Segoe UI", sans-serif !important}'), text);
    assert.ok(text.includes('span.truncate[style*="var(--font-system)"]::after{content:" \\00b7  Heebo"}'), 'label');
    assert.doesNotMatch(text, /(^|\})body\{font-family/, 'no global body override');
    assert.ok(reads.length > 0 && reads.every(r => r.name === '--cds-font-system'), 'reads only the system stack');
});

test('font faces: full and PostScript names, with and without spaces, one face per weight', () => {
    for (const place of ['settings', 'everywhere']) {
        const { faces } = runFont(place, 'ui-sans-serif', 'Asimon AAA', 'all');
        assert.deepStrictEqual(faces.map(f => f.opts.weight), ['100', '200', '300', '400', '500', '600', '700', '800', '900'], place);
        assert.strictEqual(faces[3].src, 'local("Asimon AAA"),local("Asimon AAA Regular"),local("Asimon AAA-Regular"),local("AsimonAAA-Regular"),local("AsimonAAA")');
        assert.strictEqual(faces[6].src, 'local("Asimon AAA Bold"),local("Asimon AAA-Bold"),local("AsimonAAA-Bold")');
        assert.ok(faces.every(f => !('unicodeRange' in f.opts)), "scope 'all' has no range");
    }
    const one = runFont('settings', '', 'Heebo').faces;
    assert.strictEqual(one[3].src, 'local("Heebo"),local("Heebo Regular"),local("Heebo-Regular")', 'no duplicates');
});

test("placement 'settings': falls back to a plain stack when Claude's is missing or ours", () => {
    for (const bad of ['', '"claude-rtl-custom", ui-sans-serif', 'x;}body{color:red']) {
        const { text } = runFont('settings', bad);
        assert.ok(text.includes('--cds-font-system:"claude-rtl-custom",ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif !important'), JSON.stringify(bad));
    }
});

test("placement 'everywhere' (and unreplaced) keeps the global override, never the variable", () => {
    for (const place of ['everywhere', null, 'bogus']) {
        const { text } = runFont(place, 'ui-sans-serif');
        assert.match(text, /body\{font-family:"claude-rtl-custom",anthropic-sans, sans-serif\}/, String(place));
        assert.doesNotMatch(text, /--cds-font-system/, String(place));
    }
});
