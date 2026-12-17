'use strict';
// Optional "Claude Code in Hebrew" or Arabic (patch.ps1 -ClaudeCodeHebrew, menu option F;
// the language comes from -AssistLanguage / the patcher window, see patch.ps1).
// Installs into / removes from a Claude Code config folder (normally ~\.claude):
//   hooks\claude-rtl-hebrew.cjs          the hook script, run by the same node.exe
//                                        the patch uses (no Python needed)
//   settings.json                        four hook entries running it, plus
//                                        "language" / "outputStyle" when not set
//   output-styles\claude-rtl-hebrew.md   the "hebrew" output style
//   CLAUDE.md                            a marked section with the language rules
// Everything it adds is recognizable (the hook file name, the CLAUDE.md markers)
// or recorded in a manifest kept in the patch's admin-only state folder, so
// "remove" takes away exactly that and nothing the user wrote.
// It never takes over an existing setup: other Hebrew hooks, another "hebrew"
// output style or an existing language section in CLAUDE.md are left in place
// and reported, and values the user already set are never changed.
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1.

const fs = require('fs');
const path = require('path');

const HOOK_FILE = 'claude-rtl-hebrew.cjs';
// The first version of this option ran a PowerShell hook; replaced on install.
const OLD_HOOK_FILE = 'claude-rtl-hebrew.ps1';
// Per language: the output style (file and name), the "language" setting and
// the keys of its texts in files.json. The hook script is the same for both.
const LANGS = {
    he: { styleFile: 'claude-rtl-hebrew.md', styleName: 'hebrew', language: 'hebrew', outputStyle: 'outputStyle', claudeMd: 'claudeMd' },
    ar: { styleFile: 'claude-rtl-arabic.md', styleName: 'arabic', language: 'arabic', outputStyle: 'outputStyleAr', claudeMd: 'claudeMdAr' }
};
const STYLE_FILE = LANGS.he.styleFile;
const STYLE_FILES = Object.keys(LANGS).map(k => LANGS[k].styleFile);
const LANGUAGES = Object.keys(LANGS).map(k => LANGS[k].language);
const STYLE_NAMES = Object.keys(LANGS).map(k => LANGS[k].styleName);
function langOf(code) { return LANGS[code] ? code : 'he'; }
const MD_START = '<!-- claude-rtl-patch:hebrew START. Managed by the Claude RTL patch (option F); changes here are replaced. -->';
const MD_END = '<!-- claude-rtl-patch:hebrew END -->';
// [event, mode argument, matcher]
const EVENTS = [
    ['SessionStart', 'session', 'startup|resume|compact|clear'],
    ['UserPromptSubmit', 'prompt', null],
    ['PostToolUse', 'post', null],
    ['Stop', 'stop', null]
];
// A heading "# <language>" in Hebrew or Arabic: someone already wrote language rules.
const LANGUAGE_HEADING = /^#{1,6}[ \t]*(\u05e9\u05e4\u05d4|\u0627\u0644\u0644\u063a\u0629)[ \t]*$/m;

function isLink(p) {
    try { return fs.lstatSync(p).isSymbolicLink(); } catch (_) { return false; }
}

// The elevated patcher writes into a folder the user can change, so it refuses
// to follow a link (symlink or junction) anywhere on the way to a file it writes.
function assertNoLinks(paths) {
    for (const p of paths) {
        if (isLink(p)) throw new Error('refusing to follow a link at ' + p);
    }
}

function readText(p) {
    try { return fs.readFileSync(p, 'utf8').replace(/^\ufeff/, ''); } catch (e) {
        if (e.code === 'ENOENT') return null;
        throw e;
    }
}

function writeAtomic(p, text, bom) {
    const tmp = p + '.claude-rtl-tmp';
    fs.writeFileSync(tmp, (bom ? '\ufeff' : '') + text, 'utf8');
    fs.renameSync(tmp, p);
}

function removeFile(p) {
    try { fs.unlinkSync(p); return true; } catch (e) {
        if (e.code === 'ENOENT') return false;
        throw e;
    }
}

// Both paths absolute and quoted, with forward slashes: the command works the
// same whether Claude Code runs it through Git Bash or cmd.exe, and does not
// depend on node being on the PATH Claude Code sees.
function hookCommand(dir, mode, nodePath, lang) {
    const slash = (s) => s.replace(/\\/g, '/');
    return '"' + slash(nodePath) + '" "' + slash(path.join(dir, 'hooks', HOOK_FILE)) + '" ' + mode + (lang === 'ar' ? ' ar' : '');
}

function isOurs(hook) {
    return !!(hook && typeof hook.command === 'string' && /claude-rtl-hebrew\.(cjs|ps1)\b/.test(hook.command));
}

// Commands of other hooks that look like a Hebrew or Arabic setup of their own.
function foreignHebrewHooks(settings) {
    const found = [];
    const hooks = settings && settings.hooks;
    if (!hooks || typeof hooks !== 'object') return found;
    for (const event of Object.keys(hooks)) {
        for (const group of Array.isArray(hooks[event]) ? hooks[event] : []) {
            for (const h of (group && Array.isArray(group.hooks)) ? group.hooks : []) {
                if (h && typeof h.command === 'string' && /hebrew|arabic/i.test(h.command) && !isOurs(h)) found.push(h.command);
            }
        }
    }
    return found;
}

// Removes our hook entries and the groups they leave empty; returns how many
// were removed. prune also drops events (and "hooks") left empty; without it
// they stay, so a re-install puts our entries back in the same place.
function stripOurHooks(settings, prune) {
    let removed = 0;
    const hooks = settings.hooks;
    if (!hooks || typeof hooks !== 'object') return 0;
    for (const event of Object.keys(hooks)) {
        if (!Array.isArray(hooks[event])) continue;
        const kept = [];
        for (const group of hooks[event]) {
            if (group && Array.isArray(group.hooks)) {
                const rest = group.hooks.filter(h => !isOurs(h));
                removed += group.hooks.length - rest.length;
                if (rest.length === 0 && group.hooks.length > 0) continue;
                group.hooks = rest;
            }
            kept.push(group);
        }
        if (kept.length || !prune) hooks[event] = kept; else delete hooks[event];
    }
    if (prune && Object.keys(hooks).length === 0) delete settings.hooks;
    return removed;
}

function addOurHooks(settings, dir, nodePath, lang) {
    if (!settings.hooks || typeof settings.hooks !== 'object' || Array.isArray(settings.hooks)) settings.hooks = {};
    for (const [event, mode, matcher] of EVENTS) {
        const group = {};
        if (matcher) group.matcher = matcher;
        group.hooks = [{ type: 'command', command: hookCommand(dir, mode, nodePath, lang), timeout: 15 }];
        if (!Array.isArray(settings.hooks[event])) settings.hooks[event] = [];
        settings.hooks[event].push(group);
    }
}

function detectIndent(text) {
    const m = /\n([ \t]+)"/.exec(text || '');
    return m ? m[1] : 2;
}

// Another output style file (not ours) that declares this name ("hebrew", "arabic").
function foreignStyle(stylesDir, name) {
    let names;
    try { names = fs.readdirSync(stylesDir); } catch (_) { return null; }
    for (const n of names) {
        if (STYLE_FILES.indexOf(n) >= 0 || !/\.md$/i.test(n)) continue;
        const text = readText(path.join(stylesDir, n)) || '';
        const fm = /^---\r?\n([\s\S]*?)\r?\n---/.exec(text);
        if (fm && new RegExp('^name:[ \\t]*["\']?' + name + '["\']?[ \\t]*$', 'im').test(fm[1])) return n;
    }
    return null;
}

function stripSection(text) {
    const a = text.indexOf(MD_START);
    if (a === -1) return null;
    const b = text.indexOf(MD_END, a);
    if (b === -1) return null;
    const before = text.slice(0, a).replace(/(\r?\n)+$/, '');
    const after = text.slice(b + MD_END.length).replace(/^(\r?\n)+/, '');
    if (!before) return after;
    if (!after) return before + (/\r\n/.test(text) ? '\r\n' : '\n');
    return before + (/\r\n/.test(text) ? '\r\n\r\n' : '\n\n') + after;
}

function loadManifest(file) {
    try { return JSON.parse(fs.readFileSync(file, 'utf8')) || {}; } catch (_) { return {}; }
}

function saveManifest(file, all) {
    fs.writeFileSync(file, JSON.stringify(all, null, 2) + '\n', 'utf8');
}

function paths(dir) {
    return {
        dir,
        hooksDir: path.join(dir, 'hooks'),
        hookFile: path.join(dir, 'hooks', HOOK_FILE),
        oldHookFile: path.join(dir, 'hooks', OLD_HOOK_FILE),
        stylesDir: path.join(dir, 'output-styles'),
        styleFiles: STYLE_FILES.map(f => path.join(dir, 'output-styles', f)),
        settings: path.join(dir, 'settings.json'),
        claudeMd: path.join(dir, 'CLAUDE.md')
    };
}

function install(dir, files, manifestFile, nodePath, langCode) {
    const lang = langOf(langCode);
    const L = LANGS[lang];
    const p = paths(path.resolve(dir));
    const styleFile = path.join(p.stylesDir, L.styleFile);
    if (typeof files[L.outputStyle] !== 'string' || typeof files[L.claudeMd] !== 'string') throw new Error('no ' + lang + ' texts in the files to install');
    const report = { action: 'install', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (typeof nodePath !== 'string' || !path.isAbsolute(nodePath)) throw new Error('the absolute path of node.exe is required');
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir].concat(p.styleFiles, [p.settings, p.claudeMd]));

    // Read and validate everything before writing anything.
    const settingsText = readText(p.settings);
    let settings = {};
    if (settingsText !== null && settingsText.trim()) {
        try { settings = JSON.parse(settingsText); } catch (e) {
            throw new Error(p.settings + ' is not valid JSON (' + e.message + '); fix it and apply again');
        }
        if (!settings || typeof settings !== 'object' || Array.isArray(settings)) throw new Error(p.settings + ' is not a JSON object');
    }
    const mdText = readText(p.claudeMd);
    const all = loadManifest(manifestFile);
    const key = p.dir.toLowerCase();
    const mine = Object.assign({ language: false, outputStyle: false, createdClaudeMd: false, createdSettings: false }, all[key] || {});

    fs.mkdirSync(p.dir, { recursive: true });
    fs.mkdirSync(p.hooksDir, { recursive: true });
    fs.mkdirSync(p.stylesDir, { recursive: true });
    assertNoLinks([p.hooksDir, p.stylesDir]);

    writeAtomic(p.hookFile, files.hook, false);
    removeFile(p.oldHookFile);

    // settings.json
    const original = JSON.stringify(settings);
    stripOurHooks(settings, false);
    const foreign = foreignHebrewHooks(settings);
    if (foreign.length) {
        stripOurHooks(settings, true);   // drop events our old entries left empty
        report.hooks = 'skipped';
        report.notes.push('Hebrew hooks of your own are already set (' + foreign[0] + '); not adding a second set.');
    } else {
        addOurHooks(settings, p.dir, nodePath, lang);
        report.hooks = 'installed';
    }
    // Values an earlier install of the other language set are ours to switch.
    if (mine.language && settings.language !== L.language && LANGUAGES.indexOf(settings.language) >= 0) delete settings.language;
    if (mine.outputStyle && settings.outputStyle !== L.styleName && STYLE_NAMES.indexOf(settings.outputStyle) >= 0) delete settings.outputStyle;
    if (settings.language === undefined) { settings.language = L.language; mine.language = true; report.language = 'set'; }
    else report.language = settings.language === L.language ? 'already' : 'kept';
    if (settings.outputStyle === undefined) { settings.outputStyle = L.styleName; mine.outputStyle = true; report.outputStyleSetting = 'set'; }
    else report.outputStyleSetting = settings.outputStyle === L.styleName ? 'already' : 'kept';
    if (JSON.stringify(settings) !== original) {
        const backup = p.settings + '.before-claude-rtl';
        if (settingsText !== null && !fs.existsSync(backup)) fs.writeFileSync(backup, settingsText, 'utf8');
        if (settingsText === null) mine.createdSettings = true;
        writeAtomic(p.settings, JSON.stringify(settings, null, detectIndent(settingsText)) + '\n', false);
    }

    // Output style
    for (const f of p.styleFiles) if (f !== styleFile) removeFile(f);   // the other language's
    const otherStyle = foreignStyle(p.stylesDir, L.styleName);
    if (otherStyle) {
        removeFile(styleFile);
        report.outputStyle = 'skipped';
        report.notes.push('An output style named "' + L.styleName + '" already exists (' + otherStyle + '); using it.');
    } else {
        writeAtomic(styleFile, files[L.outputStyle], false);
        report.outputStyle = 'installed';
    }

    // CLAUDE.md
    const crlf = mdText !== null && /\r\n/.test(mdText);
    const block = (MD_START + '\n' + files[L.claudeMd].replace(/\s+$/, '') + '\n' + MD_END + '\n');
    const blockEol = crlf ? block.replace(/\n/g, '\r\n') : block;
    const stripped = mdText === null ? null : stripSection(mdText);
    if (stripped !== null) {
        const nl = crlf ? '\r\n' : '\n';
        writeAtomic(p.claudeMd, (stripped.replace(/(\r?\n)+$/, '') ? stripped.replace(/(\r?\n)+$/, '') + nl + nl : '') + blockEol, false);
        report.claudeMd = 'updated';
    } else if (mdText !== null && LANGUAGE_HEADING.test(mdText)) {
        report.claudeMd = 'skipped';
        report.notes.push('CLAUDE.md already has a language section; left as is.');
    } else if (mdText === null || !mdText.trim()) {
        writeAtomic(p.claudeMd, blockEol, false);
        if (mdText === null) mine.createdClaudeMd = true;
        report.claudeMd = 'installed';
    } else {
        const nl = crlf ? '\r\n' : '\n';
        writeAtomic(p.claudeMd, mdText.replace(/(\r?\n)+$/, '') + nl + nl + blockEol, false);
        report.claudeMd = 'installed';
    }

    mine.lang = lang;
    all[key] = mine;
    saveManifest(manifestFile, all);
    return report;
}

function remove(dir, manifestFile) {
    const p = paths(path.resolve(dir));
    const report = { action: 'remove', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (!fs.existsSync(p.dir)) { report.hooks = report.outputStyle = report.claudeMd = 'absent'; return report; }
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir].concat(p.styleFiles, [p.settings, p.claudeMd]));
    const all = loadManifest(manifestFile);
    const key = p.dir.toLowerCase();
    const mine = all[key] || {};

    const settingsText = readText(p.settings);
    if (settingsText !== null && settingsText.trim()) {
        let settings = null;
        try { settings = JSON.parse(settingsText); } catch (e) {
            report.notes.push(p.settings + ' is not valid JSON; its hook entries were left in place.');
        }
        if (settings && typeof settings === 'object' && !Array.isArray(settings)) {
            const n = stripOurHooks(settings, true);
            report.hooks = n ? 'removed' : 'absent';
            if (mine.language && LANGUAGES.indexOf(settings.language) >= 0) { delete settings.language; report.language = 'removed'; }
            if (mine.outputStyle && STYLE_NAMES.indexOf(settings.outputStyle) >= 0) { delete settings.outputStyle; report.outputStyleSetting = 'removed'; }
            if (mine.createdSettings && Object.keys(settings).length === 0) removeFile(p.settings);
            else if (JSON.stringify(settings) !== JSON.stringify(JSON.parse(settingsText))) {
                writeAtomic(p.settings, JSON.stringify(settings, null, detectIndent(settingsText)) + '\n', false);
            }
        }
    } else {
        report.hooks = 'absent';
    }

    removeFile(p.hookFile);
    removeFile(p.oldHookFile);
    let styleRemoved = false;
    for (const f of p.styleFiles) if (removeFile(f)) styleRemoved = true;
    report.outputStyle = styleRemoved ? 'removed' : 'absent';

    const mdText = readText(p.claudeMd);
    const stripped = mdText === null ? null : stripSection(mdText);
    if (stripped === null) {
        report.claudeMd = 'absent';
    } else if (!stripped.trim() && mine.createdClaudeMd) {
        removeFile(p.claudeMd);
        report.claudeMd = 'removed';
    } else {
        writeAtomic(p.claudeMd, stripped, false);
        report.claudeMd = 'removed';
    }

    delete all[key];
    saveManifest(manifestFile, all);
    return report;
}

function asciiJson(value) {
    return JSON.stringify(value).replace(/[\u007f-\uffff]/g, c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
}

module.exports = { install, remove, hookCommand, foreignHebrewHooks, stripOurHooks, stripSection, MD_START, MD_END, HOOK_FILE, STYLE_FILE, LANGS };

if (require.main === module) {
    // Usage: node claude-code-hebrew.cjs install <claudeDir> <files.json> <manifest.json> <node.exe> [he|ar]
    //        node claude-code-hebrew.cjs remove  <claudeDir> <manifest.json>
    const [action, dir, a, b, c, d] = process.argv.slice(2);
    try {
        let report;
        if (action === 'install' && dir && a && b && c) report = install(dir, JSON.parse(fs.readFileSync(a, 'utf8')), b, c, d);
        else if (action === 'remove' && dir && a) report = remove(dir, a);
        else throw new Error('usage: claude-code-hebrew.cjs install <dir> <files.json> <manifest.json> <node.exe> | remove <dir> <manifest.json>');
        report.ok = true;
        process.stdout.write(asciiJson(report) + '\n');
    } catch (e) {
        process.stdout.write(asciiJson({ ok: false, error: String(e && e.message || e) }) + '\n');
        process.exitCode = 1;
    }
}
