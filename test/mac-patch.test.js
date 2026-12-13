'use strict';

// macOS patcher (mac/patch-mac.cjs): option parsing, saved settings, payload
// assembly (must match what patch.ps1 embeds), entitlement filtering, and the
// ElectronAsarIntegrity header hash.

const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const mac = require('../mac/patch-mac.cjs');

const ROOT = path.join(__dirname, '..');
const START = '// --- CLAUDE RTL PATCH START ---';
const END = '// --- CLAUDE RTL PATCH END ---';

test('parseArgs: defaults to apply, reads every option', () => {
    assert.deepStrictEqual(mac.parseArgs([]), { command: 'apply', options: {}, app: null, restart: true, json: false });
    assert.strictEqual(mac.parseArgs(['status', '--json']).json, true);
    const o = mac.parseArgs(['apply', '--rtl', 'OFF', '--font', 'Heebo', '--font-scope', 'hebrew',
        '--font-placement', 'settings', '--hebrew-ui', 'auto', '--claude-code-hebrew', 'on',
        '--app', '/tmp/Claude.app', '--no-restart']);
    assert.deepStrictEqual(o, {
        command: 'apply', app: '/tmp/Claude.app', restart: false, json: false,
        options: { rtl: 'off', font: 'Heebo', fontScope: 'hebrew', fontPlacement: 'settings', hebrewUi: 'auto', claudeCodeHebrew: 'on' }
    });
    assert.strictEqual(mac.parseArgs(['--font', 'none']).options.font, '');
    assert.strictEqual(mac.parseArgs(['--keep-ltr', 'on']).options.keepLtr, 'en-GB');
    assert.strictEqual(mac.parseArgs(['--keep-ltr', 'EN-US']).options.keepLtr, 'en-US');
    assert.strictEqual(mac.parseArgs(['--keep-ltr', 'off']).options.keepLtr, 'off');
    assert.throws(() => mac.parseArgs(['--keep-ltr', 'fr']), /--keep-ltr/);
    assert.strictEqual(mac.parseArgs(['restore']).command, 'restore');
    assert.strictEqual(mac.parseArgs(['--help']).command, 'help');
});

test('parseArgs: refuses bad values and unsafe font names', () => {
    assert.throws(() => mac.parseArgs(['--rtl', 'maybe']), /must be one of/);
    assert.throws(() => mac.parseArgs(['--rtl']), /needs a value/);
    assert.throws(() => mac.parseArgs(['--font', "Heebo'; alert(1)//"]), /--font/);
    assert.throws(() => mac.parseArgs(['--bogus']), /Unknown option/);
    assert.throws(() => mac.parseArgs(['explode']), /Unknown command/);
});

test('mergeConfig: keeps saved settings and bumps the Hebrew UI apply id only on a switch to auto', () => {
    const saved = Object.assign({}, mac.DEFAULT_CONFIG, { font: 'Rubik', hebrewUi: 'menu', hebrewUiApplyId: '5' });
    const kept = mac.mergeConfig(saved, { rtl: 'off' }, 99);
    assert.strictEqual(kept.font, 'Rubik');
    assert.strictEqual(kept.rtl, 'off');
    assert.strictEqual(kept.hebrewUiApplyId, '5');
    assert.strictEqual(mac.mergeConfig(saved, { hebrewUi: 'auto' }, 99).hebrewUiApplyId, '99');
    const again = Object.assign({}, saved, { hebrewUi: 'auto' });
    assert.strictEqual(mac.mergeConfig(again, { hebrewUi: 'auto' }, 123).hebrewUiApplyId, '5');
    assert.strictEqual(mac.mergeConfig({ font: 'bad"name' }, {}).font, '');
});

test('buildRendererPayload: matches the payload embedded in patch.ps1', () => {
    const ps = fs.readFileSync(path.join(ROOT, 'patch.ps1'), 'utf8').replace(/\r\n/g, '\n');
    const s = ps.indexOf(START);
    const e = ps.indexOf(END, s);
    assert.ok(s >= 0 && e > s, 'markers found in patch.ps1');
    const embedded = ps.slice(s, e + END.length);
    // Placeholders passed through as themselves reproduce the unsubstituted payload.
    const raw = mac.buildRendererPayload({
        rtl: '__RTL_TEXT_MODE__', font: '__RTL_CUSTOM_FONT__', fontScope: '__RTL_CUSTOM_FONT_SCOPE__',
        fontPlacement: '__RTL_CUSTOM_FONT_PLACEMENT__', hebrewUi: 'off'
    });
    assert.strictEqual(raw, embedded, 'run "npm run build" if src/ changed, or fix the Mac assembly');
});

test('buildRendererPayload: substitutes settings and adds the Hebrew UI', () => {
    const cfg = mac.mergeConfig({}, { font: 'Heebo', fontScope: 'hebrew', hebrewUi: 'auto' }, 42);
    const out = mac.buildRendererPayload(cfg);
    assert.ok(out.startsWith(START) && out.endsWith(END));
    assert.ok(!/__RTL_[A-Z_]+__|__HEBREW_UI_[A-Z_]+__/.test(out), 'no placeholder left');
    assert.ok(out.includes("var CUSTOM_FONT = 'Heebo'"));
    assert.ok(out.includes("var RTL_TEXT = 'on' !== 'off'"));
    assert.ok(out.includes("mode: 'auto'") && out.includes("applyId: '42'"));
    assert.ok(out.includes("keepLtr: 'off' === 'on'"));
    const ltr = mac.buildRendererPayload(mac.mergeConfig({}, { hebrewUi: 'menu', keepLtr: 'en-GB' }));
    assert.ok(ltr.includes("keepLtr: 'on' === 'on'"));
    assert.strictEqual(mac.buildRendererPayload(mac.mergeConfig({}, { rtl: 'off' })), '');
    const uiOnly = mac.buildRendererPayload(mac.mergeConfig({}, { rtl: 'off', hebrewUi: 'menu' }));
    assert.ok(uiOnly.startsWith(START) && !uiOnly.includes('CUSTOM_FONT'));
    // Valid JavaScript.
    assert.doesNotThrow(() => new Function(out));
});

test('filterEntitlements: keeps sandbox-free security entitlements, drops team-bound ones', () => {
    const kept = mac.filterEntitlements({
        'com.apple.application-identifier': 'Q6L2SF6YDW.com.anthropic.claudefordesktop',
        'com.apple.developer.team-identifier': 'Q6L2SF6YDW',
        'com.apple.developer.associated-domains': ['webcredentials:claude.ai'],
        'keychain-access-groups': ['Q6L2SF6YDW.x'],
        'com.apple.security.application-groups': ['Q6L2SF6YDW.g'],
        'com.apple.security.cs.allow-jit': true,
        'com.apple.security.virtualization': true,
        'com.apple.security.device.audio-input': true
    });
    assert.deepStrictEqual(Object.keys(kept).sort(), [
        'com.apple.security.cs.allow-jit', 'com.apple.security.device.audio-input', 'com.apple.security.virtualization']);
});

test('plistXml: writes a well-formed plist', () => {
    const xml = mac.plistXml({ 'a&b': true, list: ['x<y'], n: 3 });
    assert.ok(xml.includes('<key>a&amp;b</key><true/>'));
    assert.ok(xml.includes('<array><string>x&lt;y</string></array>'));
    assert.ok(xml.includes('<integer>3</integer>'));
});

test('asarHeaderHash: SHA-256 of the JSON header, as Electron checks it', (t) => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mac-patch-'));
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const json = Buffer.from(JSON.stringify({ files: { 'a.txt': { size: 1, offset: '0' } } }));
    const padded = Math.ceil(json.length / 4) * 4;
    const pre = Buffer.alloc(16);
    pre.writeUInt32LE(4, 0); pre.writeUInt32LE(8 + padded, 4); pre.writeUInt32LE(4 + padded, 8); pre.writeUInt32LE(json.length, 12);
    const file = path.join(dir, 'x.asar');
    fs.writeFileSync(file, Buffer.concat([pre, json, Buffer.alloc(padded - json.length), Buffer.from('a')]));
    assert.strictEqual(mac.asarHeaderHash(file), crypto.createHash('sha256').update(json).digest('hex'));
});

test('integrityDictDigest: matches the digest Claude 19.9903.1 ships in Electron Framework', () => {
    const dict = {
        'Resources/ion-dist.asar': { algorithm: 'SHA256', hash: '82040917d82f1c0939e326f88f36a9c515d473f47dadcc95c452539bad201a59' },
        'Resources/app.asar': { algorithm: 'SHA256', hash: '3d155608ab48778036b0e5d59a99d295e11d8516d790d90f7c10b8c057a7b9da' }
    };
    assert.strictEqual(mac.integrityDictDigest(dict).toString('hex'),
        '498a6233eee19b9c4e4e172b7ccc81f6cb20da9373175ddd192fc3d10e97c820');
});

test('patchDigestSlots: fills used slots, skips unused ones, refuses unknown versions', () => {
    const sentinel = Buffer.from('AGbevlPCksUGKNL8TSn7wGmJEuJsXb2A');
    const slot = (used, version) => Buffer.concat([sentinel, Buffer.from([used, version]), Buffer.alloc(32)]);
    const digest = Buffer.alloc(32, 0xab);
    const buf = Buffer.concat([Buffer.alloc(7), slot(1, 1), Buffer.alloc(5), slot(0, 0), slot(1, 1)]);
    assert.strictEqual(mac.patchDigestSlots(buf, digest), 2);
    assert.ok(buf.subarray(7 + 34, 7 + 66).equals(digest));
    assert.ok(buf.subarray(7 + 66 + 5 + 34, 7 + 66 + 5 + 66).equals(Buffer.alloc(32)), 'unused slot left alone');
    assert.strictEqual(mac.patchDigestSlots(Buffer.alloc(100), digest), 0);
    assert.throws(() => mac.patchDigestSlots(slot(1, 2), digest), /Unsupported/);
});
