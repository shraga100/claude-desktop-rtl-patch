'use strict';

// Hebrew interface option (-HebrewUi): src/hebrew-ui.js unlocks Anthropic's own
// Hebrew catalog by adding "he" to the picker's GrowthBook "released" list in the
// app_start bootstrap. These tests evaluate the MAIN-world function between the
// HEBREW-UI markers (the file has no module.exports on purpose).

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { inlineFile } = require('../tools/shared-inline.cjs');
// With shared/hebrew-ui-core.js inlined, as tools/build-payload.ps1 does.
const SRC = inlineFile(path.join(__dirname, '..', 'src', 'hebrew-ui.js'));
const PLACEHOLDER = '__HEBREW_UI_MODE__';

function extractFn() {
    const m = /\/\*HEBREW-UI-BEGIN\*\/([\s\S]*?)\/\*HEBREW-UI-END\*\//.exec(SRC);
    assert.ok(m, 'HEBREW-UI markers present');
    return m[1];
}

function loadFn(globals) {
    const ctx = vm.createContext(Object.assign({ URL, JSON, Object, Array, String, RegExp, Headers, Response, Promise }, globals || {}));
    vm.runInContext(extractFn() + '\n;this.claudeHebrewUi = claudeHebrewUi;', ctx);
    return ctx.claudeHebrewUi;
}

const api = loadFn()({ exportOnly: true });

const BASE = ['en-US', 'de-DE', 'es-419', 'fr-FR', 'ja-JP', 'zh-Hans'];
const CATALOGS = ['de-DE', 'fr-FR', 'he', 'ar', 'zh-Hans'];

function bootstrap({ released = BASE, locale = null, rules } = {}) {
    const feature = { defaultValue: { released: [...released] } };
    if (rules) feature.rules = rules;
    return {
        account: { uuid: 'x' },
        locale,
        org_growthbook: {
            features: { '111': { defaultValue: false }, '2420925338': feature },
            hashing_algorithm: 'djb2',
        },
    };
}
const releasedOf = (p) => p.org_growthbook.features['2420925338'].defaultValue.released;

test('file is ASCII-only, has no here-string terminator and parses', () => {
    assert.ok(!/[^\x00-\x7F]/.test(SRC), 'ASCII only (embedded in patch.ps1)');
    assert.ok(!/^'@/m.test(SRC), "no line starting with '@");
    assert.doesNotThrow(() => new vm.Script(SRC));
});

test('mode placeholder appears exactly once', () => {
    assert.equal(SRC.split(PLACEHOLDER).length - 1, 1);
});

test('the file never touches module.exports (it is prepended to main-process chunks)', () => {
    assert.ok(!/module\.exports\s*=/.test(SRC));
    const mod = { exports: { keep: true } };
    // Main-process chunk: no window, require/module present.
    const ctx = vm.createContext({ module: mod, exports: mod.exports, require: () => { throw new Error('must not require'); }, console });
    vm.runInContext(SRC, ctx);
    assert.deepEqual(mod.exports, { keep: true });
});

test('parseCatalogLocales reads the meta attribute', () => {
    assert.deepEqual([...api.parseCatalogLocales('de-DE:a1.b2,he:432eb3cc6331.7ea7984c4251, bogus ,zh-Hans:a.b')], ['de-DE', 'he', 'zh-Hans']);
    assert.deepEqual([...api.parseCatalogLocales(null)], []);
});

test('isBootstrapUrl matches only app_start on claude.ai', () => {
    const org = '7dc4cfb2-490d-465e-8229-90463269dc93';
    assert.equal(api.isBootstrapUrl(`/edge-api/bootstrap/${org}/app_start?growthbook_format=sdk`, 'https://claude.ai/new'), true);
    assert.equal(api.isBootstrapUrl(`https://claude.ai/edge-api/bootstrap/${org}/app_start`), true);
    assert.equal(api.isBootstrapUrl(`/edge-api/bootstrap/${org}/app_start/x`, 'https://claude.ai/'), false);
    assert.equal(api.isBootstrapUrl(`https://evil.example/edge-api/bootstrap/${org}/app_start`), false);
    assert.equal(api.isBootstrapUrl('/api/account_profile', 'https://claude.ai/'), false);
});

test('rewriteBootstrapText adds "he" to the released list', () => {
    const r = api.rewriteBootstrapText(JSON.stringify(bootstrap()), { catalogLocales: CATALOGS });
    assert.equal(r.changed, true);
    assert.deepEqual(releasedOf(JSON.parse(r.text)), [...BASE, 'he']);
});

test('rewriteBootstrapText is idempotent', () => {
    const once = api.rewriteBootstrapText(JSON.stringify(bootstrap()), { catalogLocales: CATALOGS }).text;
    const twice = api.rewriteBootstrapText(once, { catalogLocales: CATALOGS });
    assert.equal(twice.changed, false);
    assert.equal(twice.reason, 'already');
});

test('no Hebrew catalog on the page: nothing changes', () => {
    const text = JSON.stringify(bootstrap());
    const r = api.rewriteBootstrapText(text, { catalogLocales: ['de-DE', 'fr-FR'] });
    assert.equal(r.changed, false);
    assert.equal(r.reason, 'no-catalog');
    assert.equal(r.text, text);
});

test('unknown shapes are left untouched', () => {
    assert.equal(api.rewriteBootstrapText('{"released": [', {}).reason, 'bad-json');
    assert.equal(api.rewriteBootstrapText('{"a":1}', {}).reason, 'no-released');
    const other = JSON.stringify({ org_growthbook: { features: { x: { defaultValue: { released: ['fr'] } } } } });
    assert.equal(api.rewriteBootstrapText(other, {}).reason, 'no-feature');
});

test('rule force values and variations get "he" too', () => {
    const p = bootstrap({ rules: [{ force: { released: [...BASE] } }, { variations: [{ released: [...BASE] }, { other: 1 }] }] });
    const out = JSON.parse(api.rewriteBootstrapText(JSON.stringify(p), {}).text);
    const f = out.org_growthbook.features['2420925338'];
    assert.ok(f.rules[0].force.released.includes('he'));
    assert.ok(f.rules[1].variations[0].released.includes('he'));
    assert.deepEqual(f.rules[1].variations[1], { other: 1 });
});

test('account locale is reported as "he" only while the local choice is Hebrew', () => {
    const p = JSON.stringify(bootstrap({ locale: 'en-US' }));
    assert.equal(JSON.parse(api.rewriteBootstrapText(p, { forceAccountLocale: true }).text).locale, 'he');
    assert.equal(JSON.parse(api.rewriteBootstrapText(p, { forceAccountLocale: false }).text).locale, 'en-US');
    assert.equal(JSON.parse(api.rewriteBootstrapText(JSON.stringify(bootstrap()), { forceAccountLocale: true }).text).locale, null);
});

test('planLocaleStorage: auto switches to Hebrew once, then respects the user', () => {
    const first = api.planLocaleStorage('auto', { 'spa:locale': 'en-US', 'spa:locale-source': null });
    assert.equal(first.set['spa:locale'], 'he');
    assert.equal(first.set['spa:locale-source'], 'user_choice');
    assert.equal(first.set[api.LS_APPLIED], '1');
    assert.deepEqual(JSON.parse(first.set[api.LS_PREV]), { locale: 'en-US', source: null });

    const later = api.planLocaleStorage('auto', { [api.LS_APPLIED]: '1', 'spa:locale': 'en-US', 'spa:locale-source': 'user_choice' });
    assert.deepEqual(Object.keys(later.set), []);
    assert.deepEqual([...later.remove], []);
});

test('planLocaleStorage: turning the option off and on again (a new ID) switches once more', () => {
    const ls = { [api.LS_APPLIED]: '1', 'spa:locale': 'en-US', 'spa:locale-source': 'user_choice' };
    const again = api.planLocaleStorage('auto', ls, '638000000000000000');
    assert.equal(again.set['spa:locale'], 'he');
    assert.equal(again.set[api.LS_APPLIED], '638000000000000000');
    assert.deepEqual(Object.keys(api.planLocaleStorage('auto', { ...ls, [api.LS_APPLIED]: '638000000000000000' }, '638000000000000000').set), []);
    assert.deepEqual(Object.keys(api.planLocaleStorage('auto', ls, '__HEBREW_UI_APPLY_ID__').set), []); // unreplaced placeholder
});

test('planLocaleStorage: menu mode never switches by itself', () => {
    const plan = api.planLocaleStorage('menu', { 'spa:locale': 'en-US' });
    assert.deepEqual(Object.keys(plan.set), []);
});

test('planLocaleStorage: the "auto" switch counts as picking Hebrew', () => {
    const first = api.planLocaleStorage('auto', { 'spa:locale': 'en-US' });
    assert.equal(first.set[api.LS_CHOICE], 'he');
});

test('planLocaleStorage: Hebrew the user picked is put back after a run without the patch', () => {
    // After a Claude update the new version starts unpatched and puts the account
    // language back in spa:locale; the last pick (LS_CHOICE) is still Hebrew.
    for (const mode of ['menu', 'auto']) {
        const plan = api.planLocaleStorage(mode, { [api.LS_APPLIED]: '1', [api.LS_CHOICE]: 'he', 'spa:locale': 'en-US', 'spa:locale-source': 'account' });
        assert.equal(plan.set['spa:locale'], 'he', mode);
        assert.equal(plan.set['spa:locale-source'], 'user_choice', mode);
        const gone = api.planLocaleStorage(mode, { [api.LS_APPLIED]: '1', [api.LS_CHOICE]: 'he' });
        assert.equal(gone.set['spa:locale'], 'he', `${mode}: also when spa:locale is gone`);
    }
});

test('planLocaleStorage: another language the user picked is kept', () => {
    const plan = api.planLocaleStorage('auto', { [api.LS_APPLIED]: '1', [api.LS_CHOICE]: 'en-US', 'spa:locale': 'en-US' });
    assert.deepEqual(Object.keys(plan.set), []);
    assert.deepEqual(Object.keys(api.planLocaleStorage('menu', { [api.LS_CHOICE]: 'he', 'spa:locale': 'he' }).set), [], 'already Hebrew');
    assert.deepEqual(Object.keys(api.planLocaleStorage('off', { [api.LS_CHOICE]: 'he', 'spa:locale': 'en-US' }).set), [], 'option off');
});

test('planLocaleStorage: an install from before the choice was kept records a current Hebrew', () => {
    const plan = api.planLocaleStorage('menu', { [api.LS_APPLIED]: '1', 'spa:locale': 'he' });
    assert.equal(JSON.stringify(plan.set), JSON.stringify({ [api.LS_CHOICE]: 'he' }));
    assert.deepEqual(Object.keys(api.planLocaleStorage('menu', { [api.LS_APPLIED]: '1', 'spa:locale': 'en-US' }).set), [], 'nothing to record');
});

test('localeOfUpdate reads the language of a picker save only', () => {
    assert.equal(api.localeOfUpdate('PUT', '{"locale":"he"}'), 'he');
    assert.equal(api.localeOfUpdate('patch', '{"locale":"en-US"}'), 'en-US');
    assert.equal(api.localeOfUpdate('PUT', '{"locale":"zh-Hans"}'), 'zh-Hans');
    assert.equal(api.localeOfUpdate('PUT', '{"locale":"he","full_name":"x"}'), null);
    assert.equal(api.localeOfUpdate('POST', '{"locale":"he"}'), null);
    assert.equal(api.localeOfUpdate('PUT', '{"locale":"<script>"}'), null);
    assert.equal(api.localeOfUpdate('PUT', '{"locale":5}'), null);
    assert.equal(api.localeOfUpdate('PUT', 'nope'), null);
});

test('isLocaleOnlyUpdate matches only a locale-only change to Hebrew', () => {
    assert.equal(api.isLocaleOnlyUpdate('PUT', '{"locale":"he"}'), true);
    assert.equal(api.isLocaleOnlyUpdate('patch', '{"locale":"he"}'), true);
    assert.equal(api.isLocaleOnlyUpdate('PUT', '{"locale":"en-US"}'), false);
    assert.equal(api.isLocaleOnlyUpdate('PUT', '{"locale":"he","full_name":"x"}'), false);
    assert.equal(api.isLocaleOnlyUpdate('POST', '{"locale":"he"}'), false);
    assert.equal(api.isLocaleOnlyUpdate('PUT', 'not json'), false);
    assert.equal(api.isLocaleOnlyUpdate('PUT', '["he"]'), false);
});

test('isProfileUrl and profileWithLocale', () => {
    assert.equal(api.isProfileUrl('/api/account_profile', 'https://claude.ai/new'), true);
    assert.equal(api.isProfileUrl('/api/account_profile/x', 'https://claude.ai/new'), false);
    assert.equal(api.isProfileUrl('https://evil.example/api/account_profile'), false);
    assert.deepEqual(JSON.parse(api.profileWithLocale('{"locale":"en-US","uuid":"u"}')), { locale: 'he', uuid: 'u' });
    assert.equal(api.profileWithLocale('[]'), null);
    assert.equal(api.profileWithLocale('nope'), null);
});

test('normalizeMode', () => {
    assert.equal(api.normalizeMode('auto'), 'auto');
    assert.equal(api.normalizeMode('menu'), 'menu');
    assert.equal(api.normalizeMode('on'), 'off');
    assert.equal(api.normalizeMode(undefined), 'off');
});

// --- what patch.ps1 actually injects -------------------------------------------------

const PATCH = fs.readFileSync(path.join(__dirname, '..', 'patch.ps1'), 'utf8').replace(/\r\n/g, '\n');
function hereString(name) {
    const m = new RegExp('\\$' + name + " = @'\\n([\\s\\S]*?)\\n'@").exec(PATCH);
    assert.ok(m, name + ' here-string present in patch.ps1');
    return m[1];
}

test('patch.ps1 carries the current src/hebrew-ui.js (run npm run build after editing it)', () => {
    const block = hereString('HEBREW_UI_CODE');
    assert.ok(block.includes(SRC.replace(/\r\n/g, '\n').trimEnd()), 'HEBREW_UI_CODE is out of date');
});

test('patch.ps1 replaces the mode placeholder with the quoted state', () => {
    assert.ok(PATCH.includes(`$HEBREW_UI_CODE.Replace("'__HEBREW_UI_MODE__'", "'$HebrewUiState'")`));
});

test('no line of patch.ps1 outside the payload carries both full RTL renderer markers', () => {
    // tools/build-payload.ps1 splices between these markers with a non-greedy regex;
    // a second START..END pair elsewhere would be overwritten by the payload.
    const starts = PATCH.split('// --- CLAUDE RTL PATCH START ---').length - 1;
    assert.equal(starts, 1);
});

// Emulates the renderer side of Install-PatchCore (Hebrew on, RTL off) and runs the
// result as a sandboxed preload: contextBridge.executeInMainWorld re-creates the
// function from its source in a separate "main world", as Electron does.
test('injected renderer payload unlocks Hebrew in the main world of a claude.ai preload', async () => {
    const injected = hereString('HEBREW_UI_CODE').replace("'__HEBREW_UI_MODE__'", "'menu'");
    const preload = '"use strict";\n' + injected + '\nexports.loaded = true;\n';

    const body = JSON.stringify(bootstrap());
    const mainWorld = { calls: 0 };
    mainWorld.window = mainWorld;
    Object.assign(mainWorld, {
        top: null, localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
        fetch: async () => new Response(body, { status: 200, headers: { 'content-type': 'application/json' } }),
        document: { querySelector: () => ({ getAttribute: () => 'de-DE:a.b,he:c.d' }) },
        location: { hostname: 'claude.ai', href: 'https://claude.ai/new' },
        URL, JSON, Object, Array, String, RegExp, Headers, Response, Promise,
    });
    mainWorld.top = mainWorld;
    const mainCtx = vm.createContext(mainWorld);

    const electron = {
        contextBridge: {
            executeInMainWorld({ func, args }) {
                vm.runInContext('(' + func.toString() + ').apply(null, ' + JSON.stringify(args) + ')', mainCtx);
            },
        },
    };
    const isolated = {};
    isolated.window = isolated;
    Object.assign(isolated, { top: null, location: { hostname: 'claude.ai' }, console });
    isolated.top = isolated;
    const mod = { exports: {} };
    const ctx = vm.createContext(Object.assign(isolated, {
        require: (n) => { assert.equal(n, 'electron'); return electron; },
        process: { contextIsolated: true }, module: mod, exports: mod.exports,
    }));
    vm.runInContext(preload, ctx);
    assert.equal(mod.exports.loaded, true, 'the preload itself still runs');

    const res = await vm.runInContext("fetch('/edge-api/bootstrap/org/app_start')", mainCtx);
    assert.deepEqual(releasedOf(await res.json()), [...BASE, 'he']);
});

// --- page wiring in a fake claude.ai window ---------------------------------------

const PROFILE = { uuid: 'acc', full_name: 'Test', locale: 'en-US' };

function fakePage({ host = 'claude.ai', mode = 'menu', locale, ls = {}, body, catalogs = 'de-DE:a.b,he:c.d,ar:e.f', top = true, profileStatus = 200, saveStatus = 400 } = {}) {
    const store = new Map(Object.entries(ls));
    const calls = [];
    const window = {};
    window.top = top ? window : {};
    window.localStorage = {
        getItem: (k) => (store.has(k) ? store.get(k) : null),
        setItem: (k, v) => store.set(k, String(v)),
        removeItem: (k) => store.delete(k),
    };
    window.fetch = async (input, init) => {
        const method = ((init && init.method) || 'GET').toUpperCase();
        calls.push({ url: String(input), method, body: init && init.body });
        if (String(input).endsWith('/api/account_profile')) {
            if (method === 'GET') {
                return new Response(JSON.stringify(PROFILE), { status: profileStatus, headers: { 'content-type': 'application/json' } });
            }
            return new Response(saveStatus === 200 ? '{"saved":true}' : '{"type":"error"}', { status: saveStatus, headers: { 'content-type': 'application/json' } });
        }
        return new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
    };
    const document = { querySelector: () => ({ getAttribute: () => catalogs }) };
    const location = { hostname: host, href: `https://${host}/new` };
    const fn = loadFn({ window, document, location });
    fn({ mode, locale });
    return { window, store, calls };
}

// --- Arabic (cfg.locale 'ar', -AssistLanguage / the patcher window) ---------------

test('arabic: the locale is Hebrew unless cfg.locale is "ar"', () => {
    assert.equal(api.LOCALE, 'he');
    assert.equal(loadFn()({ exportOnly: true, locale: 'ar' }).LOCALE, 'ar');
    assert.equal(loadFn()({ exportOnly: true, locale: 'fr' }).LOCALE, 'he');
    assert.match(loadFn()({ exportOnly: true, locale: 'ar' }).ltrLayoutCss(), /:root:lang\(ar\) /);
});

test('arabic: menu mode adds "ar" (not "he") to the released list', async () => {
    const page = fakePage({ locale: 'ar', body: JSON.stringify(bootstrap()) });
    const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
    assert.deepEqual(releasedOf(await res.json()), [...BASE, 'ar']);
});

test('arabic: auto mode picks Arabic, and a refused Arabic save is answered in the page', async () => {
    const page = fakePage({ mode: 'auto', locale: 'ar', ls: { 'spa:locale': 'en-US' }, body: JSON.stringify(bootstrap({ locale: 'en-US' })) });
    assert.equal(page.store.get('spa:locale'), 'ar');
    const boot = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
    assert.equal((await boot.json()).locale, 'ar');
    const res = await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"ar"}' });
    assert.equal(res.status, 200);
    assert.equal((await res.json()).locale, 'ar');
    assert.equal(page.store.get('claude-rtl-patch:hebrew-ui-choice'), 'ar');
    // A Hebrew save is not answered while the option is Arabic.
    const he = await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
    assert.equal(he.status, 400);
});

test('arabic: no Arabic catalog on the page: nothing changes', async () => {
    const page = fakePage({ locale: 'ar', catalogs: 'de-DE:a.b,he:c.d', body: JSON.stringify(bootstrap()) });
    const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
    assert.deepEqual(releasedOf(await res.json()), BASE);
});

test('patch.ps1 replaces the locale placeholder with the language of options E and F', () => {
    assert.ok(PATCH.includes(`.Replace("'__HEBREW_UI_LOCALE__'", "'$AssistLang'")`));
});

test('wiring: menu mode rewrites the bootstrap fetch on claude.ai', async () => {
    const page = fakePage({ body: JSON.stringify(bootstrap()) });
    const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start?x=1');
    assert.deepEqual(releasedOf(await res.json()), [...BASE, 'he']);
    const other = await page.window.fetch('/api/other');
    assert.deepEqual(releasedOf(await other.json()), BASE);
    assert.equal(page.store.has('spa:locale'), false, 'menu mode leaves the locale alone');
});

test('wiring: auto mode picks Hebrew before first paint and keeps it over the account locale', async () => {
    const page = fakePage({ mode: 'auto', ls: { 'spa:locale': 'en-US' }, body: JSON.stringify(bootstrap({ locale: 'en-US' })) });
    assert.equal(page.store.get('spa:locale'), 'he');
    const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
    assert.equal((await res.json()).locale, 'he');
});

test('wiring: a refused Hebrew save is answered in the page', async () => {
    const page = fakePage({ body: '{}' });
    const res = await page.window.fetch('/api/account_profile', {
        method: 'PUT', body: '{"locale":"he"}', headers: { 'content-type': 'application/json' }, credentials: 'include',
    });
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), Object.assign({}, PROFILE, { locale: 'he' }));
    assert.deepEqual(page.calls.map((c) => c.method), ['PUT', 'GET']);
});

test('wiring: once the server accepts Hebrew, its own answer is used', async () => {
    const page = fakePage({ body: '{}', saveStatus: 200 });
    const res = await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
    assert.deepEqual(await res.json(), { saved: true });
    assert.deepEqual(page.calls.map((c) => [c.method, c.body]), [['PUT', '{"locale":"he"}']]);
});

test('wiring: other failures of the save (signed out, server error) are not hidden', async () => {
    for (const saveStatus of [401, 403, 429, 500]) {
        const page = fakePage({ body: '{}', saveStatus });
        const res = await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
        assert.equal(res.status, saveStatus);
        assert.deepEqual(page.calls.map((c) => c.method), ['PUT']);
    }
});

test('wiring: other profile updates still reach the server', async () => {
    const page = fakePage({ body: '{}' });
    await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"en-US"}' });
    await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he","full_name":"x"}' });
    assert.deepEqual(page.calls.map((c) => c.method), ['PUT', 'PUT']);
});

test('wiring: if reading the profile fails, the refusal reaches the app', async () => {
    const page = fakePage({ body: '{}', profileStatus: 500 });
    const res = await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
    assert.equal(res.status, 400);
    assert.deepEqual(page.calls.map((c) => c.method), ['PUT', 'GET']);
});

test('wiring: picking Hebrew in the menu is remembered, also when answered in the page', async () => {
    for (const saveStatus of [400, 200]) {
        const page = fakePage({ body: '{}', saveStatus });
        await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
        assert.equal(page.store.get('claude-rtl-patch:hebrew-ui-choice'), 'he', `save answered ${saveStatus}`);
    }
});

test('wiring: picking another language is remembered only when the server saved it', async () => {
    const saved = fakePage({ body: '{}', saveStatus: 200, ls: { 'claude-rtl-patch:hebrew-ui-choice': 'he' } });
    await saved.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"en-US"}' });
    assert.equal(saved.store.get('claude-rtl-patch:hebrew-ui-choice'), 'en-US');
    const failed = fakePage({ body: '{}', saveStatus: 500, ls: { 'claude-rtl-patch:hebrew-ui-choice': 'he' } });
    await failed.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"en-US"}' });
    assert.equal(failed.store.get('claude-rtl-patch:hebrew-ui-choice'), 'he');
    const other = fakePage({ body: '{}', saveStatus: 200 });
    await other.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"en-US","full_name":"x"}' });
    assert.equal(other.store.has('claude-rtl-patch:hebrew-ui-choice'), false, 'not a language pick');
});

test('wiring: after a run without the patch, Hebrew is back before first paint', async () => {
    const page = fakePage({
        mode: 'menu', body: JSON.stringify(bootstrap({ locale: 'en-US' })),
        ls: { 'claude-rtl-patch:hebrew-ui-choice': 'he', 'spa:locale': 'en-US', 'spa:locale-source': 'account' },
    });
    assert.equal(page.store.get('spa:locale'), 'he');
    assert.equal(page.store.get('spa:locale-source'), 'user_choice');
    const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
    assert.equal((await res.json()).locale, 'he');
});

test('wiring: no Hebrew catalog on the page: the picker request is left alone', async () => {
    const page = fakePage({ body: '{}', catalogs: 'de-DE:a.b' });
    await page.window.fetch('/api/account_profile', { method: 'PUT', body: '{"locale":"he"}' });
    assert.deepEqual(page.calls.map((c) => c.method), ['PUT']);
});

test('wiring: no-op outside the claude.ai top frame or when off', async () => {
    for (const opts of [{ host: 'example.com' }, { top: false }, { mode: 'off' }, { mode: '__HEBREW_UI_MODE__' }]) {
        const page = fakePage(Object.assign({ body: JSON.stringify(bootstrap()) }, opts));
        const res = await page.window.fetch('/edge-api/bootstrap/abc/app_start');
        assert.deepEqual(releasedOf(await res.json()), BASE, JSON.stringify(opts));
    }
});

// --- window layout option (keepLtr) ------------------------------------------------

function fakeDom(keepLtr, mode = 'menu') {
    class HTMLElement {
        get dir() { return this._dir || ''; }
        set dir(v) { this._dir = v; }
    }
    const added = [];
    const html = new HTMLElement();
    const document = {
        documentElement: html, querySelector: () => null,
        createElement: () => ({}), head: { prepend: (el) => added.push(el) },
    };
    const fetch = async () => new Response('{}');
    const window = { HTMLElement, fetch, nativeFetch: fetch, localStorage: null };
    window.top = window;
    loadFn({ window, document, location: { hostname: 'claude.ai', href: 'https://claude.ai/new' } })({ mode, keepLtr });
    return { html, other: new HTMLElement(), added, window };
}

test('keepLtr: the page itself is not turned RTL, other elements still are', () => {
    const { html, other, added } = fakeDom(true);
    html.dir = 'rtl';
    assert.equal(html.dir, '');
    other.dir = 'rtl';
    assert.equal(other.dir, 'rtl');
    html.dir = 'ltr';
    assert.equal(html.dir, 'ltr');
    assert.equal(added.length, 1);
    assert.match(added[0].textContent, /^@layer claude-rtl-ltr-layout\{/);
});

test('keepLtr: without the option nothing changes', () => {
    for (const page of [fakeDom(false), fakeDom(false, 'off')]) {
        page.html.dir = 'rtl';
        assert.equal(page.html.dir, 'rtl');
        assert.equal(page.added.length, 0);
    }
});

test('keepLtr: works with the Hebrew interface off, without touching requests', () => {
    const { html, added, window } = fakeDom(true, 'off');
    html.dir = 'rtl';
    assert.equal(html.dir, '');
    assert.equal(added.length, 1);
    assert.equal(window.fetch, window.nativeFetch);
});

test('patch.ps1 injects the code for the window layout option alone too', () => {
    assert.match(PATCH, /if \(\$HebrewUiState -ne 'off' -or \$EnLocale -ne 'off'\) \{\n\s+\$keepLtr = /);
});

test('keepLtr: the placeholder is off until patch.ps1 replaces it', () => {
    assert.ok(SRC.includes("keepLtr: '__HEBREW_UI_KEEP_LTR__' === 'on'"));
    const ps1 = fs.readFileSync(path.join(__dirname, '..', 'patch.ps1'), 'utf8');
    assert.ok(ps1.includes("Replace(\"'__HEBREW_UI_KEEP_LTR__'\""));
});
