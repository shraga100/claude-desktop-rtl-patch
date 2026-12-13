#!/usr/bin/env node
'use strict';

// macOS patcher for Claude Desktop. Reuses the same sources as patch.ps1 (the RTL
// engine, the renderer payload, the Hebrew UI payload, the ASAR patcher and the
// Claude Code Hebrew helper) straight from src/, so it needs a checkout of the repo.
//
// What it does to Claude.app, and why:
//   1. Backs up the original app.asar, Info.plist, main executable, code-signature
//      seal and entitlements (outside the bundle), keyed by Claude's version.
//   2. Writes a patched app.asar from the backup (src/asar-patch.cjs verifies the
//      integrity of input and output).
//   3. Updates ElectronAsarIntegrity in Info.plist: Electron refuses to load an
//      app.asar whose header hash doesn't match.
//   4. Electron 45+ also keeps a SHA-256 digest of that whole ElectronAsarIntegrity
//      dictionary inside the Electron Framework binary (a slot in the
//      __DATA_CONST,__asar_integrity section, found by its sentinel) and refuses to
//      start when the dictionary no longer matches it. The digest is recomputed and
//      written there, and the framework is re-signed. The helper apps (GPU,
//      renderer, network...) are hardened and only load a framework signed by the
//      same team, so they are re-signed locally too, each with its own entitlements.
//   5. Re-signs the outer bundle with a local (ad-hoc) signature, because editing
//      the bundle breaks Anthropic's. Restricted entitlements tied to Anthropic's
//      team (keychain groups, associated domains) are dropped, since macOS kills an
//      ad-hoc app that claims them.
// `restore` puts the original files back, which makes Anthropic's own
// signature valid again.

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');

const REPO = path.resolve(__dirname, '..');
const SRC = path.join(REPO, 'src');
const ANTHROPIC_TEAM = 'Q6L2SF6YDW';
// CLAUDE_RTL_STATE_DIR is for tests: it keeps a trial run away from the real settings and backup.
const STATE_DIR = process.env.CLAUDE_RTL_STATE_DIR ||
    path.join(os.homedir(), 'Library', 'Application Support', 'Claude RTL Patch');
const CONFIG_FILE = path.join(STATE_DIR, 'config.json');
const BACKUP_ROOT = path.join(STATE_DIR, 'backup');
const CC_MANIFEST = path.join(STATE_DIR, 'claude-code-hebrew.json');

const FONT_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9 ._\-]{0,62}$/;
const FONT_SCOPES = ['all', 'hebrew', 'arabic'];
const FONT_PLACEMENTS = ['everywhere', 'settings'];
const HEBREW_UI = ['off', 'menu', 'auto'];
const ON_OFF = ['on', 'off'];
const KEEP_LTR = { on: 'en-GB', 'en-gb': 'en-GB', 'en-us': 'en-US', off: 'off' };

// Entitlements an ad-hoc signature may keep. Everything else (team/app identifiers,
// keychain-access-groups, com.apple.developer.*) needs Anthropic's certificate.
const KEEP_ENTITLEMENT = key => key.startsWith('com.apple.security.') && !key.startsWith('com.apple.security.application-groups');

const DEFAULT_CONFIG = {
    rtl: 'on', font: '', fontScope: 'all', fontPlacement: 'everywhere',
    hebrewUi: 'off', hebrewUiApplyId: '1', claudeCodeHebrew: 'off',
    keepLtr: 'off', keepLtrSet: false
};

// ---------------------------------------------------------------- pure helpers

function parseArgs(argv) {
    const out = { command: 'apply', options: {}, app: null, restart: true, json: false };
    const args = argv.slice();
    if (args[0] && !args[0].startsWith('-')) out.command = args.shift();
    const take = (flag) => {
        const v = args.shift();
        if (v === undefined || v.startsWith('--')) throw new Error(flag + ' needs a value');
        return v;
    };
    const oneOf = (flag, v, list) => {
        const low = v.toLowerCase();
        if (!list.includes(low)) throw new Error(flag + ' must be one of: ' + list.join(', '));
        return low;
    };
    while (args.length) {
        const a = args.shift();
        switch (a) {
            case '--rtl': out.options.rtl = oneOf(a, take(a), ON_OFF); break;
            case '--font': {
                const v = take(a).trim();
                if (v.toLowerCase() === 'none') out.options.font = '';
                else if (FONT_NAME_RE.test(v)) out.options.font = v;
                else throw new Error('--font: use the font family name (letters, digits, space, dot, dash, underscore), or "none"');
                break;
            }
            case '--font-scope': out.options.fontScope = oneOf(a, take(a), FONT_SCOPES); break;
            case '--font-placement': out.options.fontPlacement = oneOf(a, take(a), FONT_PLACEMENTS); break;
            case '--hebrew-ui': out.options.hebrewUi = oneOf(a, take(a), HEBREW_UI); break;
            case '--keep-ltr': {
                const v = KEEP_LTR[take(a).toLowerCase()];
                if (!v) throw new Error('--keep-ltr must be one of: on, en-GB, en-US, off');
                out.options.keepLtr = v;
                break;
            }
            case '--claude-code-hebrew': out.options.claudeCodeHebrew = oneOf(a, take(a), ON_OFF); break;
            case '--app': out.app = take(a); break;
            case '--no-restart': out.restart = false; break;
            case '--json': out.json = true; break;
            case '-h': case '--help': out.command = 'help'; break;
            default: throw new Error('Unknown option: ' + a);
        }
    }
    if (!['apply', 'restore', 'status', 'help'].includes(out.command)) throw new Error('Unknown command: ' + out.command);
    return out;
}

// Merges new options over the saved config. Turning the Hebrew UI to 'auto' gets a
// new apply id, so the payload switches the language once more (same as patch.ps1).
function mergeConfig(saved, options, now = Date.now()) {
    const cfg = Object.assign({}, DEFAULT_CONFIG, saved || {}, options);
    if (options.hebrewUi === 'auto' && (saved || {}).hebrewUi !== 'auto') cfg.hebrewUiApplyId = String(now);
    if (!/^\d{1,20}$/.test(cfg.hebrewUiApplyId)) cfg.hebrewUiApplyId = '1';
    if (cfg.font && !FONT_NAME_RE.test(cfg.font)) cfg.font = '';
    return cfg;
}

function stripCoreGuard(core) {
    const i = core.indexOf('if (typeof module !==');
    return i >= 0 ? core.slice(0, i).trimEnd() + '\n' : core;
}

// Same assembly as tools/build-payload.ps1 + the apply step of patch.ps1.
function buildRendererPayload(cfg, src = SRC) {
    const read = f => fs.readFileSync(path.join(src, f), 'utf8').replace(/\r\n/g, '\n');
    let out = '';
    if (cfg.rtl === 'on' || cfg.font) {
        const core = stripCoreGuard(read('rtl-core.js')).replace(/\n+$/, '');
        const pay = read('rtl-payload.js');
        if (!pay.includes('/*__RTL_CORE__*/')) throw new Error('rtl-payload.js has no /*__RTL_CORE__*/ marker');
        out = pay.replace('/*__RTL_CORE__*/', () => core)
            .split('__RTL_CUSTOM_FONT_SCOPE__').join(cfg.font ? cfg.fontScope : '')
            .split('__RTL_CUSTOM_FONT_PLACEMENT__').join(cfg.fontPlacement)
            .split('__RTL_CUSTOM_FONT__').join(cfg.font)
            .split("'__RTL_TEXT_MODE__'").join("'" + cfg.rtl + "'")
            .replace(/\n+$/, '');
    }
    if (cfg.hebrewUi !== 'off') {
        const ui = read('hebrew-ui.js')
            .split("'__HEBREW_UI_MODE__'").join("'" + cfg.hebrewUi + "'")
            .split("'__HEBREW_UI_KEEP_LTR__'").join(cfg.keepLtr && cfg.keepLtr !== 'off' ? "'on'" : "'off'")
            .split("'__HEBREW_UI_APPLY_ID__'").join("'" + cfg.hebrewUiApplyId + "'");
        out = (out + '\n' + ui).trim();
    }
    if (!out) return '';
    return '// --- CLAUDE RTL PATCH START ---\n' + out + '\n// --- CLAUDE RTL PATCH END ---';
}

// Electron's IsIntegrityDictionaryValid (shell/common/asar/integrity_digest.mm):
// SHA-256 over every entry, sorted by path, of path + algorithm + hash.
const DIGEST_SENTINEL = Buffer.from('AGbevlPCksUGKNL8TSn7wGmJEuJsXb2A');

function integrityDictDigest(dict) {
    const h = crypto.createHash('sha256');
    for (const key of Object.keys(dict).sort()) {
        h.update(key, 'utf8');
        h.update(String(dict[key].algorithm), 'utf8');
        h.update(String(dict[key].hash), 'utf8');
    }
    return h.digest();
}

// Writes the digest into every used slot (one per architecture). Returns how many
// slots were updated: 0 means this Electron has no such check (older than 45, or
// the digest was never filled in at packaging time).
function patchDigestSlots(buf, digest) {
    let count = 0;
    for (let i = buf.indexOf(DIGEST_SENTINEL); i >= 0; i = buf.indexOf(DIGEST_SENTINEL, i + 1)) {
        const used = buf[i + 32];
        const version = buf[i + 33];
        if (!used) continue;
        if (version !== 1) throw new Error('Unsupported Electron integrity digest (version ' + version + '); this Claude version is not supported yet.');
        digest.copy(buf, i + 34);
        count++;
    }
    return count;
}

function filterEntitlements(ents) {
    const kept = {};
    for (const k of Object.keys(ents || {})) if (KEEP_ENTITLEMENT(k)) kept[k] = ents[k];
    return kept;
}

// Electron's ElectronAsarIntegrity hash: SHA-256 of the archive's JSON header.
function asarHeaderHash(file) {
    const fd = fs.openSync(file, 'r');
    try {
        const pre = Buffer.alloc(16);
        if (fs.readSync(fd, pre, 0, 16, 0) !== 16) throw new Error('Not an ASAR archive: ' + file);
        const n = pre.readUInt32LE(12);
        if (n === 0 || n > 10 * 1024 * 1024) throw new Error('Abnormal ASAR header size in ' + file);
        const json = Buffer.alloc(n);
        if (fs.readSync(fd, json, 0, n, 16) !== n) throw new Error('Short ASAR header in ' + file);
        return crypto.createHash('sha256').update(json).digest('hex');
    } finally { fs.closeSync(fd); }
}

function plistXml(obj) {
    const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
    const val = v => {
        if (v === true) return '<true/>';
        if (v === false) return '<false/>';
        if (typeof v === 'number') return Number.isInteger(v) ? '<integer>' + v + '</integer>' : '<real>' + v + '</real>';
        if (Array.isArray(v)) return '<array>' + v.map(val).join('') + '</array>';
        if (v && typeof v === 'object') return '<dict>' + Object.keys(v).map(k => '<key>' + esc(k) + '</key>' + val(v[k])).join('') + '</dict>';
        return '<string>' + esc(v) + '</string>';
    };
    return '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">' + val(obj) + '</plist>\n';
}

// ---------------------------------------------------------------- system helpers

const log = m => console.log('  [*] ' + m);
const ok = m => console.log('  [+] ' + m);
const warn = m => console.log('  [!] ' + m);
const step = m => console.log('\n> ' + m);

function run(cmd, args, opts = {}) {
    const r = spawnSync(cmd, args, Object.assign({ encoding: 'utf8' }, opts));
    if (r.error) throw r.error;
    return r;
}

function must(cmd, args, what) {
    const r = run(cmd, args);
    if (r.status !== 0) throw new Error(what + ' failed: ' + ((r.stderr || r.stdout || '').trim() || 'exit ' + r.status));
    return r.stdout;
}

function readPlist(file) {
    return JSON.parse(must('plutil', ['-convert', 'json', '-o', '-', file], 'Reading ' + file));
}

function signatureInfo(app) {
    const r = run('codesign', ['-dv', app]);
    const text = (r.stderr || '') + (r.stdout || '');
    const team = (text.match(/^TeamIdentifier=(.*)$/m) || [])[1] || '';
    const adhoc = /Signature=adhoc/.test(text) || /flags=0x[0-9a-f]*\(.*adhoc/.test(text);
    const valid = run('codesign', ['--verify', '--strict', app]).status === 0;
    return { team: team === 'not set' ? '' : team, adhoc, valid };
}

function entitlementsOf(app) {
    const r = run('codesign', ['-d', '--entitlements', '-', '--xml', app]);
    const xml = (r.stdout || '').trim();
    if (r.status !== 0 || !xml.startsWith('<?xml')) return {};
    const p = run('plutil', ['-convert', 'json', '-o', '-', '-'], { input: xml });
    return p.status === 0 ? JSON.parse(p.stdout) : {};
}

function findApp(explicit) {
    const candidates = explicit ? [explicit] : ['/Applications/Claude.app', path.join(os.homedir(), 'Applications', 'Claude.app')];
    for (const c of candidates) {
        if (fs.existsSync(path.join(c, 'Contents', 'Resources', 'app.asar'))) return path.resolve(c);
    }
    throw new Error(explicit ? 'Not a Claude app bundle: ' + explicit
        : 'Claude.app was not found in /Applications or ~/Applications. Pass --app <path>.');
}

function appPaths(app) {
    const contents = path.join(app, 'Contents');
    const plist = path.join(contents, 'Info.plist');
    const info = readPlist(plist);
    return {
        app, contents, plist, info,
        asar: path.join(contents, 'Resources', 'app.asar'),
        exe: path.join(contents, 'MacOS', info.CFBundleExecutable || 'Claude'),
        seal: path.join(contents, '_CodeSignature', 'CodeResources'),
        framework: path.join(contents, 'Frameworks', 'Electron Framework.framework'),
        frameworkBin: path.join(contents, 'Frameworks', 'Electron Framework.framework', 'Versions', 'A', 'Electron Framework'),
        frameworkSeal: path.join(contents, 'Frameworks', 'Electron Framework.framework', 'Versions', 'A', '_CodeSignature', 'CodeResources'),
        helpers: fs.readdirSync(path.join(contents, 'Frameworks')).filter(n => n.endsWith('.app')).sort()
            .map(n => path.join(contents, 'Frameworks', n)),
        bundleId: info.CFBundleIdentifier || 'com.anthropic.claudefordesktop',
        version: String(info.CFBundleShortVersionString || info.CFBundleVersion || 'unknown')
    };
}

function isRunning(p) {
    return run('pgrep', ['-f', p.exe]).status === 0;
}

function sleep(ms) { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms); }

function quitClaude(p) {
    if (!isRunning(p)) return false;
    log('Quitting Claude...');
    run('osascript', ['-e', 'tell application id "' + p.bundleId + '" to quit']);
    for (let i = 0; i < 20 && isRunning(p); i++) sleep(500);
    // Apple Events can be refused (no Automation permission for whatever runs this);
    // SIGTERM makes Electron quit the same orderly way.
    if (isRunning(p)) run('pkill', ['-TERM', '-f', p.exe]);
    for (let i = 0; i < 40 && isRunning(p); i++) sleep(500);
    if (isRunning(p)) throw new Error('Claude is still running. Quit it (Cmd+Q) and run the patcher again.');
    return true;
}

function launchClaude(p) {
    const r = run('open', [p.app]);
    if (r.status === 0) ok('Claude restarted.');
    else warn('Could not start Claude: ' + (r.stderr || '').trim());
}

function assertWritable(p) {
    const probe = path.join(p.contents, 'Resources', '.rtl-patch-write-test');
    try {
        fs.writeFileSync(probe, '');
        fs.unlinkSync(probe);
    } catch (e) {
        if (e.code === 'EPERM' || e.code === 'EACCES') {
            throw new Error('macOS blocked writing into ' + p.app + '.\n' +
                '      Allow the app you ran this from (your terminal, or Claude RTL Patcher) under\n' +
                '      System Settings > Privacy & Security > App Management, then quit and reopen it and try again.');
        }
        throw e;
    }
}

function clone(from, to) {
    fs.rmSync(to, { force: true });
    fs.copyFileSync(from, to, fs.constants.COPYFILE_FICLONE);
}

function loadConfig() {
    try { return JSON.parse(fs.readFileSync(CONFIG_FILE, 'utf8')); } catch (e) { return null; }
}

function saveConfig(cfg) {
    fs.mkdirSync(STATE_DIR, { recursive: true });
    fs.writeFileSync(CONFIG_FILE, JSON.stringify(cfg, null, 2) + '\n');
}

function backupDir(p) { return path.join(BACKUP_ROOT, p.version.replace(/[^A-Za-z0-9._-]/g, '_')); }

const BACKUP_FILES = ['app.asar', 'Info.plist', 'executable', 'CodeResources', 'entitlements.json',
    'Electron Framework', 'Electron Framework.CodeResources'];

function hasBackup(dir) {
    return BACKUP_FILES.every(f => fs.existsSync(path.join(dir, f))) && fs.existsSync(path.join(dir, 'helpers'));
}

// Returns the backup folder holding this version's original files, creating it
// when the installed app is still Anthropic's original.
function ensureBackup(p) {
    const dir = backupDir(p);
    const sig = signatureInfo(p.app);
    if (sig.valid && sig.team === ANTHROPIC_TEAM) {
        log('Claude ' + p.version + ' is the original, signed by Anthropic. Backing it up...');
        const tmp = dir + '.tmp';
        fs.rmSync(tmp, { recursive: true, force: true });
        fs.mkdirSync(tmp, { recursive: true });
        clone(p.asar, path.join(tmp, 'app.asar'));
        clone(p.plist, path.join(tmp, 'Info.plist'));
        clone(p.exe, path.join(tmp, 'executable'));
        clone(p.seal, path.join(tmp, 'CodeResources'));
        clone(p.frameworkBin, path.join(tmp, 'Electron Framework'));
        clone(p.frameworkSeal, path.join(tmp, 'Electron Framework.CodeResources'));
        fs.mkdirSync(path.join(tmp, 'helpers'));
        for (const h of p.helpers) must('ditto', [h, path.join(tmp, 'helpers', path.basename(h))], 'Backing up ' + path.basename(h));
        fs.writeFileSync(path.join(tmp, 'entitlements.json'), JSON.stringify(entitlementsOf(p.app), null, 2));
        if (readPlist(path.join(tmp, 'Info.plist')).ElectronAsarIntegrity === undefined) {
            warn('This Claude version has no ElectronAsarIntegrity entry; continuing without it.');
        }
        fs.rmSync(dir, { recursive: true, force: true });
        fs.renameSync(tmp, dir);
        ok('Backup saved to ' + dir);
        return dir;
    }
    if (hasBackup(dir)) {
        const saved = readPlist(path.join(dir, 'Info.plist'));
        if (String(saved.CFBundleShortVersionString || saved.CFBundleVersion) === p.version) {
            log('Claude is already modified; using the saved original of version ' + p.version + '.');
            return dir;
        }
    }
    throw new Error('Claude.app is not Anthropic\'s original and there is no backup of version ' + p.version + '.\n' +
        '      Reinstall Claude from https://claude.ai/download and run the patcher again.');
}

function pruneOtherBackups(keep) {
    if (!fs.existsSync(BACKUP_ROOT)) return;
    for (const name of fs.readdirSync(BACKUP_ROOT)) {
        const d = path.join(BACKUP_ROOT, name);
        if (d !== keep) fs.rmSync(d, { recursive: true, force: true });
    }
}

function restoreFiles(p, dir) {
    const tmpAsar = p.asar + '.rtl-restore';
    clone(path.join(dir, 'app.asar'), tmpAsar);
    fs.renameSync(tmpAsar, p.asar);
    clone(path.join(dir, 'Info.plist'), p.plist);
    clone(path.join(dir, 'executable'), p.exe);
    fs.chmodSync(p.exe, 0o755);
    clone(path.join(dir, 'CodeResources'), p.seal);
    const tmpFw = p.frameworkBin + '.rtl-restore';
    clone(path.join(dir, 'Electron Framework'), tmpFw);
    fs.chmodSync(tmpFw, 0o755);
    fs.renameSync(tmpFw, p.frameworkBin);
    clone(path.join(dir, 'Electron Framework.CodeResources'), p.frameworkSeal);
    for (const name of fs.readdirSync(path.join(dir, 'helpers'))) {
        const target = path.join(p.contents, 'Frameworks', name);
        fs.rmSync(target, { recursive: true, force: true });
        must('ditto', [path.join(dir, 'helpers', name), target], 'Restoring ' + name);
    }
}

// The helpers are hardened with library validation: they only load an Electron
// Framework signed by the same team, so they need the same local signature.
function resignHelpers(p) {
    for (const h of p.helpers) {
        const ents = filterEntitlements(entitlementsOf(h));
        const entFile = path.join(STATE_DIR, 'helper-entitlements.plist');
        fs.writeFileSync(entFile, plistXml(ents));
        must('codesign', ['--force', '--sign', '-', '--entitlements', entFile, h], 'Re-signing ' + path.basename(h));
    }
    log('Re-signed ' + p.helpers.length + ' helper app(s).');
}

// Brings the framework's dictionary digest in line with the new Info.plist.
function updateFrameworkDigest(p, dir, plistFile) {
    const dict = readPlist(plistFile).ElectronAsarIntegrity;
    const buf = fs.readFileSync(path.join(dir, 'Electron Framework'));
    const n = dict ? patchDigestSlots(buf, integrityDictDigest(dict)) : 0;
    if (n === 0) { log('Electron Framework keeps no integrity digest; left as it is.'); return false; }
    const tmp = p.frameworkBin + '.rtl-new';
    fs.writeFileSync(tmp, buf, { mode: 0o755 });
    fs.renameSync(tmp, p.frameworkBin);
    must('codesign', ['--force', '--sign', '-', p.framework], 'Re-signing Electron Framework');
    log('Updated the integrity digest in Electron Framework (' + n + ' slot' + (n > 1 ? 's' : '') + ').');
    return true;
}

function setAsarHash(plistFile, hash) {
    must('/usr/libexec/PlistBuddy', ['-c', 'Set :ElectronAsarIntegrity:Resources/app.asar:hash ' + hash, plistFile],
        'Updating the archive hash in Info.plist');
}

function resign(p, ents) {
    const kept = filterEntitlements(ents);
    const dropped = Object.keys(ents || {}).filter(k => !(k in kept));
    const entFile = path.join(STATE_DIR, 'entitlements.plist');
    fs.writeFileSync(entFile, plistXml(kept));
    must('codesign', ['--force', '--sign', '-', '--entitlements', entFile, p.app], 'Re-signing Claude.app');
    if (dropped.length) log('Entitlements left out (they need Anthropic\'s certificate): ' + dropped.join(', '));
    const v = run('codesign', ['--verify', '--strict', p.app]);
    if (v.status !== 0) throw new Error('The re-signed app failed verification: ' + (v.stderr || '').trim());
}

function syncClaudeCodeHebrew(state) {
    const helper = path.join(SRC, 'claude-code-hebrew.cjs');
    const dir = path.join(os.homedir(), '.claude');
    try {
        let r;
        if (state === 'on') {
            const resDir = path.join(SRC, 'claude-code-hebrew');
            const rd = f => fs.readFileSync(path.join(resDir, f), 'utf8').replace(/^﻿/, '').replace(/\r\n/g, '\n');
            const filesJson = path.join(STATE_DIR, 'claude-code-hebrew-files.json');
            fs.writeFileSync(filesJson, JSON.stringify({ hook: rd('hook.cjs'), outputStyle: rd('output-style.md'), claudeMd: rd('claude-md.md') }));
            r = run(process.execPath, [helper, 'install', dir, filesJson, CC_MANIFEST, process.execPath]);
            fs.rmSync(filesJson, { force: true });
        } else {
            if (!fs.existsSync(CC_MANIFEST)) return;
            r = run(process.execPath, [helper, 'remove', dir, CC_MANIFEST]);
        }
        let report = null;
        try { report = JSON.parse((r.stdout || '').trim().split('\n').pop()); } catch (e) { /* below */ }
        if (!report || !report.ok) { warn('Claude Code in Hebrew: ' + ((report && report.error) || (r.stderr || r.stdout || '').trim())); return; }
        if (state === 'on') ok('Claude Code in Hebrew set up in ' + dir + '. New Claude Code sessions pick it up.');
        else ok('Claude Code in Hebrew removed from ' + dir + '.');
    } catch (e) {
        warn('Claude Code in Hebrew: ' + e.message);
    }
}

// Option C on a Mac: macOS takes an app's language from AppleLanguages, so the
// per-app setting (System Settings > General > Language & Region > Applications)
// keeps Claude in English and its window left-to-right. No change to Claude.app,
// and it survives updates. Only a value this script wrote is ever removed; one
// the person set is left alone. Returns the new keepLtrSet flag.
function syncKeepLtr(bundleId, state, weSetIt) {
    const current = run('defaults', ['read', bundleId, 'AppleLanguages']);
    const hasValue = current.status === 0;
    if (state !== 'off') {
        if (hasValue && !weSetIt) {
            warn('Window layout: Claude already has its own language set (' + current.stdout.replace(/\s+/g, ' ').trim() +
                '); left as it is. Change it in System Settings > General > Language & Region > Applications.');
            return false;
        }
        must('defaults', ['write', bundleId, 'AppleLanguages', '-array', state], 'Setting Claude\'s language');
        ok('Window layout: Claude set to ' + state + ', so its window stays left-to-right (takes effect when Claude restarts).');
        return true;
    }
    if (weSetIt && hasValue) {
        must('defaults', ['delete', bundleId, 'AppleLanguages'], 'Removing Claude\'s language setting');
        ok('Window layout: Claude follows the system language again (takes effect when Claude restarts).');
    }
    return false;
}

// ---------------------------------------------------------------- commands

function apply(opts) {
    const cfg = mergeConfig(loadConfig(), opts.options);
    const p = appPaths(findApp(opts.app));
    console.log('Claude Desktop RTL patch for macOS - Claude ' + p.version + ' at ' + p.app);
    log('RTL text: ' + cfg.rtl + ', font: ' + (cfg.font ? cfg.font + ' (' + cfg.fontScope + ', ' + cfg.fontPlacement + ')' : 'none') +
        ', Hebrew interface: ' + cfg.hebrewUi + ', window layout LTR: ' + cfg.keepLtr + ', Claude Code in Hebrew: ' + cfg.claudeCodeHebrew);

    const renderer = buildRendererPayload(cfg);
    const needsApp = !!renderer;
    if (needsApp) {
        assertWritable(p);
        fs.mkdirSync(STATE_DIR, { recursive: true });
        quitClaude(p);
        const dir = ensureBackup(p);
        const ents = JSON.parse(fs.readFileSync(path.join(dir, 'entitlements.json'), 'utf8'));
        const { patchArchive } = require(path.join(SRC, 'asar-patch.cjs'));

        step('Patching app.asar');
        const tmpAsar = p.asar + '.rtl-new';
        fs.rmSync(tmpAsar, { force: true });
        const report = patchArchive(path.join(dir, 'app.asar'), tmpAsar, renderer, '');
        if (!report.ok) throw new Error('ASAR patch failed: ' + (report.error || 'unknown error') + '. Claude was not modified.');
        ok('Injected the patch into ' + report.injected.length + ' file(s) (' + report.seconds.toFixed(1) + 's, verified).');
        for (const f of report.notUtf8) warn('Left unchanged (not valid UTF-8): ' + f);
        for (const f of report.unpacked) warn('Left unchanged (stored outside app.asar): ' + f);
        if (report.injected.length === 0) {
            fs.rmSync(tmpAsar, { force: true });
            throw new Error('No renderer files were found to patch; this Claude version may not be supported yet.');
        }

        step('Updating Info.plist and re-signing');
        try {
            const hash = asarHeaderHash(tmpAsar);
            const tmpPlist = p.plist + '.rtl-new';
            clone(path.join(dir, 'Info.plist'), tmpPlist);
            if (readPlist(tmpPlist).ElectronAsarIntegrity) setAsarHash(tmpPlist, hash);
            fs.renameSync(tmpAsar, p.asar);
            fs.renameSync(tmpPlist, p.plist);
            log('New archive hash: ' + hash);
            updateFrameworkDigest(p, dir, p.plist);
            resignHelpers(p);
            resign(p, ents);
            ok('Claude.app re-signed with a local signature.');
        } catch (e) {
            warn('Something failed; putting the original Claude back...');
            fs.rmSync(tmpAsar, { force: true });
            fs.rmSync(p.plist + '.rtl-new', { force: true });
            fs.rmSync(p.frameworkBin + '.rtl-new', { force: true });
            restoreFiles(p, dir);
            throw e;
        }
        pruneOtherBackups(dir);
    } else {
        log('Nothing to inject into Claude for these options.');
        const sig = signatureInfo(p.app);
        if (!(sig.valid && sig.team === ANTHROPIC_TEAM) && hasBackup(backupDir(p))) {
            warn('Claude is still patched from an earlier run. Run "restore" to remove that patch.');
        }
    }

    cfg.keepLtrSet = syncKeepLtr(p.bundleId, cfg.keepLtr, !!cfg.keepLtrSet);
    syncClaudeCodeHebrew(cfg.claudeCodeHebrew);
    saveConfig(cfg);
    ok('Done.');
    if (needsApp && opts.restart) launchClaude(p);
    printCaveats(needsApp);
}

function restore(opts) {
    const p = appPaths(findApp(opts.app));
    const dir = backupDir(p);
    const sig = signatureInfo(p.app);
    if (sig.valid && sig.team === ANTHROPIC_TEAM) {
        ok('Claude ' + p.version + ' is already the original, signed by Anthropic.');
    } else {
        if (!hasBackup(dir)) {
            throw new Error('No backup of Claude ' + p.version + ' was found. Reinstall Claude from https://claude.ai/download to get the original.');
        }
        assertWritable(p);
        quitClaude(p);
        step('Restoring the original Claude ' + p.version);
        restoreFiles(p, dir);
        const after = signatureInfo(p.app);
        if (!after.valid || after.team !== ANTHROPIC_TEAM) {
            throw new Error('The restored app does not verify as Anthropic\'s. Reinstall Claude from https://claude.ai/download.');
        }
        ok('Original files restored; Anthropic\'s signature verifies again.');
        if (opts.restart) launchClaude(p);
    }
    syncClaudeCodeHebrew('off');
    const cfg = loadConfig();
    if (cfg) {
        const keepLtrSet = syncKeepLtr(p.bundleId, 'off', !!cfg.keepLtrSet);
        saveConfig(Object.assign(cfg, { claudeCodeHebrew: 'off', keepLtr: 'off', keepLtrSet }));
    }
}

function status(opts) {
    let p;
    try { p = appPaths(findApp(opts.app)); } catch (e) {
        if (!opts.json) throw e;
        console.log(JSON.stringify({ found: false, error: e.message, config: mergeConfig(loadConfig(), {}) }));
        return;
    }
    const sig = signatureInfo(p.app);
    const patched = !(sig.valid && sig.team === ANTHROPIC_TEAM);
    if (opts.json) {
        console.log(JSON.stringify({
            found: true, app: p.app, version: p.version, patched,
            signature: { team: sig.team, adhoc: sig.adhoc, valid: sig.valid },
            backup: hasBackup(backupDir(p)) ? backupDir(p) : null,
            config: mergeConfig(loadConfig(), {})
        }));
        return;
    }
    console.log('Claude ' + p.version + ' at ' + p.app);
    console.log('  Signature: ' + (sig.team ? 'team ' + sig.team : sig.adhoc ? 'local (ad-hoc)' : 'none') + (sig.valid ? ', valid' : ', INVALID'));
    console.log('  Patched:   ' + (patched ? 'yes' : 'no'));
    console.log('  Backup:    ' + (hasBackup(backupDir(p)) ? backupDir(p) : 'none for this version'));
    console.log('  Settings:  ' + JSON.stringify(mergeConfig(loadConfig(), {})));
}

function printCaveats(patchedApp) {
    if (!patchedApp) return;
    console.log('\nGood to know:');
    console.log('  - Before a Claude update, run "restore" (or reinstall Claude after it), then patch again:');
    console.log('    the built-in updater may refuse to update an app that is not signed by Anthropic.');
    console.log('  - macOS may ask again for permissions you gave Claude (microphone, screen, files).');
    console.log('  - If macOS asks whether Claude may use "Claude Safe Storage" in your keychain, click Always Allow,');
    console.log('    or Claude may sign you out.');
    console.log('  - Passkeys / security keys inside Claude need Anthropic\'s signature and will not work while patched.');
}

const HELP = `Claude Desktop RTL patch for macOS

Usage: ./patch-mac.sh [apply|restore|status] [options]

Commands:
  apply      Patch Claude with the saved settings plus any options given (default)
  restore    Put back the original Claude (Anthropic's signature verifies again)
  status     Show whether Claude is patched, the backup, and the saved settings

Options (saved and reused on the next apply):
  --rtl on|off                       Hebrew/Arabic text direction fix (default on)
  --font "<family>"|none             Show text in an installed font, e.g. "Heebo"
  --font-scope all|hebrew|arabic     Which letters the font applies to (default all)
  --font-placement everywhere|settings
  --hebrew-ui off|menu|auto          Claude's own Hebrew interface (default off)
  --claude-code-hebrew on|off        Claude Code answers in Hebrew (default off)
  --keep-ltr on|en-GB|en-US|off      Keep Claude in English with a left-to-right window,
                                     via macOS's per-app language (on = en-GB; default off)

Other:
  --app <path>       Claude.app to patch (default /Applications/Claude.app)
  --no-restart       Don't start Claude afterwards
`;

function main(argv) {
    if (process.platform !== 'darwin') { console.error('This script is for macOS. On Windows use patch.ps1.'); return 1; }
    let opts;
    try { opts = parseArgs(argv); } catch (e) { console.error('Error: ' + e.message + '\n\n' + HELP); return 2; }
    try {
        if (opts.command === 'help') console.log(HELP);
        else if (opts.command === 'restore') restore(opts);
        else if (opts.command === 'status') status(opts);
        else apply(opts);
        return 0;
    } catch (e) {
        console.error('\n  [x] ' + e.message);
        return 1;
    }
}

module.exports = { integrityDictDigest, patchDigestSlots, syncKeepLtr, parseArgs, mergeConfig, buildRendererPayload, filterEntitlements, asarHeaderHash, plistXml, stripCoreGuard, DEFAULT_CONFIG };

if (require.main === module) process.exitCode = main(process.argv.slice(2));
