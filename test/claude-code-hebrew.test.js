'use strict';
// Install/remove of the optional Claude Code Hebrew setup (src/claude-code-hebrew.cjs)
// against throwaway config folders.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const cc = require('../src/claude-code-hebrew.cjs');
const hook = require('../src/claude-code-hebrew/hook.cjs');
const { spawnSync } = require('node:child_process');
const NODE = process.execPath;

const RES = path.join(__dirname, '..', 'src', 'claude-code-hebrew');
// As tools/build-payload.ps1 packs them: no BOM, LF line ends.
const strip = (s) => s.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');
const FILES = {
    hook: strip(fs.readFileSync(path.join(RES, 'hook.cjs'), 'utf8')),
    outputStyle: strip(fs.readFileSync(path.join(RES, 'output-style.md'), 'utf8')),
    claudeMd: strip(fs.readFileSync(path.join(RES, 'claude-md.md'), 'utf8')),
    outputStyleAr: strip(fs.readFileSync(path.join(RES, 'output-style-ar.md'), 'utf8')),
    claudeMdAr: strip(fs.readFileSync(path.join(RES, 'claude-md-ar.md'), 'utf8'))
};

function setup(t) {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cc-hebrew-'));
    t.after(() => fs.rmSync(root, { recursive: true, force: true }));
    const dir = path.join(root, '.claude');
    return { root, dir, manifest: path.join(root, 'manifest.json') };
}
const read = (p) => fs.readFileSync(p, 'utf8');
const json = (p) => JSON.parse(read(p));
const ourCommands = (s) => Object.values(s.hooks || {}).flat().flatMap(g => g.hooks).map(h => h.command).filter(c => c.includes(cc.HOOK_FILE));

test('fresh folder: installs everything, and remove leaves nothing behind', t => {
    const { dir, manifest } = setup(t);
    const r = cc.install(dir, FILES, manifest, NODE);
    assert.equal(r.hooks, 'installed');
    assert.equal(r.outputStyle, 'installed');
    assert.equal(r.claudeMd, 'installed');

    const s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'hebrew');
    assert.equal(s.outputStyle, 'hebrew');
    assert.deepEqual(Object.keys(s.hooks).sort(), ['PostToolUse', 'SessionStart', 'Stop', 'UserPromptSubmit']);
    assert.equal(s.hooks.SessionStart[0].matcher, 'startup|resume|compact|clear');
    const cmd = s.hooks.PostToolUse[0].hooks[0].command;
    assert.equal(cmd, '"' + NODE.replace(/\\/g, '/') + '" "' + path.join(dir, 'hooks', cc.HOOK_FILE).replace(/\\/g, '/') + '" post');
    assert.equal(read(path.join(dir, 'hooks', cc.HOOK_FILE)), FILES.hook);
    assert.ok(read(path.join(dir, 'CLAUDE.md')).startsWith(cc.MD_START));
    assert.ok(fs.existsSync(path.join(dir, 'output-styles', cc.STYLE_FILE)));

    const rm = cc.remove(dir, manifest);
    assert.equal(rm.hooks, 'removed');
    assert.ok(!fs.existsSync(path.join(dir, 'settings.json')), 'settings.json it created is gone');
    assert.ok(!fs.existsSync(path.join(dir, 'CLAUDE.md')), 'CLAUDE.md it created is gone');
    assert.ok(!fs.existsSync(path.join(dir, 'hooks', cc.HOOK_FILE)));
    assert.ok(!fs.existsSync(path.join(dir, 'output-styles', cc.STYLE_FILE)));
});

test('existing settings and CLAUDE.md: keeps the user\'s values, and remove restores them exactly', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(dir, { recursive: true });
    const settings = {
        model: 'opus',
        language: 'english',
        hooks: { PostToolUse: [{ matcher: 'Edit', hooks: [{ type: 'command', command: 'lint.sh' }] }] }
    };
    const settingsText = JSON.stringify(settings, null, 4) + '\n';
    fs.writeFileSync(path.join(dir, 'settings.json'), settingsText);
    const md = '# My rules\r\n\r\nUse tabs.\r\n';
    fs.writeFileSync(path.join(dir, 'CLAUDE.md'), md);

    const r = cc.install(dir, FILES, manifest, NODE);
    assert.equal(r.language, 'kept');
    assert.equal(r.outputStyleSetting, 'set');
    const s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'english', 'a language the user chose is never changed');
    assert.equal(s.hooks.PostToolUse.length, 2, "the user's own hook stays");
    assert.equal(s.hooks.PostToolUse[0].hooks[0].command, 'lint.sh');
    assert.ok(read(path.join(dir, 'settings.json')).includes('\n    "model"'), 'indentation kept');
    const mdAfter = read(path.join(dir, 'CLAUDE.md'));
    assert.ok(mdAfter.startsWith('# My rules\r\n\r\nUse tabs.\r\n\r\n' + cc.MD_START), 'section appended, CRLF kept');
    assert.ok(!/[^\r]\n/.test(mdAfter), 'no bare LF in a CRLF file');
    assert.equal(read(path.join(dir, 'settings.json.before-claude-rtl')), settingsText, 'one backup of the original');

    cc.remove(dir, manifest);
    assert.deepEqual(json(path.join(dir, 'settings.json')), settings);
    assert.equal(read(path.join(dir, 'CLAUDE.md')), md);
});

test('installing twice changes nothing the second time', t => {
    const { dir, manifest } = setup(t);
    cc.install(dir, FILES, manifest, NODE);
    const s1 = read(path.join(dir, 'settings.json'));
    const m1 = read(path.join(dir, 'CLAUDE.md'));
    cc.install(dir, FILES, manifest, NODE);
    assert.equal(read(path.join(dir, 'settings.json')), s1);
    assert.equal(read(path.join(dir, 'CLAUDE.md')), m1);
    assert.equal(ourCommands(json(path.join(dir, 'settings.json'))).length, 4);

    // ...and still removes language/outputStyle it set on the first run.
    cc.remove(dir, manifest);
    assert.ok(!fs.existsSync(path.join(dir, 'settings.json')));
});

test('an existing Hebrew setup is left alone, not doubled', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(path.join(dir, 'output-styles'), { recursive: true });
    fs.writeFileSync(path.join(dir, 'settings.json'), JSON.stringify({
        language: 'hebrew', outputStyle: 'hebrew',
        hooks: { Stop: [{ hooks: [{ type: 'command', command: 'python -I "C:/u/.claude/hooks/hebrew_stop_check.py"' }] }] }
    }));
    fs.writeFileSync(path.join(dir, 'output-styles', 'hebrew.md'), '---\nname: hebrew\n---\nmine\n');
    fs.writeFileSync(path.join(dir, 'CLAUDE.md'), '# \u05e9\u05e4\u05d4\n\nmine\n');

    const r = cc.install(dir, FILES, manifest, NODE);
    assert.equal(r.hooks, 'skipped');
    assert.equal(r.outputStyle, 'skipped');
    assert.equal(r.claudeMd, 'skipped');
    assert.equal(r.notes.length, 3);
    const s = json(path.join(dir, 'settings.json'));
    assert.equal(ourCommands(s).length, 0);
    assert.ok(!fs.existsSync(path.join(dir, 'output-styles', cc.STYLE_FILE)));
    assert.equal(read(path.join(dir, 'CLAUDE.md')), '# \u05e9\u05e4\u05d4\n\nmine\n');

    cc.remove(dir, manifest);
    const after = json(path.join(dir, 'settings.json'));
    assert.equal(after.language, 'hebrew', 'values it did not set are not removed');
    assert.equal(after.hooks.Stop.length, 1);
});

test('upgrade from the PowerShell hook: its entries and file are replaced', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(path.join(dir, 'hooks'), { recursive: true });
    fs.writeFileSync(path.join(dir, 'hooks', 'claude-rtl-hebrew.ps1'), 'old');
    const old = 'powershell.exe -NoProfile -File "C:/u/.claude/hooks/claude-rtl-hebrew.ps1" stop';
    fs.writeFileSync(path.join(dir, 'settings.json'), JSON.stringify({ hooks: { Stop: [{ hooks: [{ type: 'command', command: old }] }] } }));
    const r = cc.install(dir, FILES, manifest, NODE);
    assert.equal(r.hooks, 'installed', 'its own old entries are not mistaken for foreign Hebrew hooks');
    const s = json(path.join(dir, 'settings.json'));
    assert.equal(s.hooks.Stop.length, 1);
    assert.match(s.hooks.Stop[0].hooks[0].command, /claude-rtl-hebrew\.cjs" stop$/);
    assert.ok(!fs.existsSync(path.join(dir, 'hooks', 'claude-rtl-hebrew.ps1')));
});

test('install needs the absolute node.exe path', t => {
    const { dir, manifest } = setup(t);
    assert.throws(() => cc.install(dir, FILES, manifest, 'node'), /absolute path of node\.exe/);
});

test('invalid settings.json: refuses before writing anything', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'settings.json'), '{ "a": 1, }');
    assert.throws(() => cc.install(dir, FILES, manifest, NODE), /not valid JSON/);
    assert.ok(!fs.existsSync(path.join(dir, 'hooks')));
    assert.ok(!fs.existsSync(path.join(dir, 'CLAUDE.md')));
    assert.equal(read(path.join(dir, 'settings.json')), '{ "a": 1, }');
});

test('never follows a link (junction) in the config folder', t => {
    const { root, dir, manifest } = setup(t);
    fs.mkdirSync(dir, { recursive: true });
    const elsewhere = path.join(root, 'elsewhere');
    fs.mkdirSync(elsewhere);
    fs.symlinkSync(elsewhere, path.join(dir, 'hooks'), 'junction');
    assert.throws(() => cc.install(dir, FILES, manifest, NODE), /refusing to follow a link/);
    assert.deepEqual(fs.readdirSync(elsewhere), []);
});

test('the section can be updated and removed in the middle of a file', () => {
    const block = cc.MD_START + '\nold\n' + cc.MD_END + '\n';
    assert.equal(cc.stripSection('A\n\n' + block + '\nB\n'), 'A\n\nB\n');
    assert.equal(cc.stripSection(block), '');
    assert.equal(cc.stripSection('no section'), null);
});

test('resources: ASCII-safe helper, BOM-free sources for embedding', () => {
    const helper = fs.readFileSync(path.join(__dirname, '..', 'src', 'claude-code-hebrew.cjs'), 'utf8');
    assert.ok(!/[^\x00-\x7F]/.test(helper), 'claude-code-hebrew.cjs is ASCII-only');
    assert.match(FILES.outputStyle, /^---\r?\nname: hebrew\r?\n/);
    assert.match(FILES.outputStyle, /keep-coding-instructions: true/);
    assert.match(FILES.claudeMd, /^# \u05e9\u05e4\u05d4/);
});

// --- Arabic -------------------------------------------------------------------------
test('arabic: installs the Arabic style, rules and hook argument', t => {
    const { dir, manifest } = setup(t);
    const r = cc.install(dir, FILES, manifest, NODE, 'ar');
    assert.equal(r.outputStyle, 'installed');
    const s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'arabic');
    assert.equal(s.outputStyle, 'arabic');
    assert.ok(ourCommands(s).every(c => / ar$/.test(c)), 'every hook runs with "ar"');
    assert.ok(fs.existsSync(path.join(dir, 'output-styles', cc.LANGS.ar.styleFile)));
    assert.ok(!fs.existsSync(path.join(dir, 'output-styles', cc.STYLE_FILE)));
    assert.ok(read(path.join(dir, 'CLAUDE.md')).includes('\u0627\u0644\u0644\u063a\u0629'), 'the Arabic rules');
    cc.remove(dir, manifest);
    assert.ok(!fs.existsSync(path.join(dir, 'settings.json')));
    assert.ok(!fs.existsSync(path.join(dir, 'output-styles', cc.LANGS.ar.styleFile)));
});

test('arabic: switching between Hebrew and Arabic replaces what the patch set, keeps the user\'s values', t => {
    const { dir, manifest } = setup(t);
    cc.install(dir, FILES, manifest, NODE, 'he');
    cc.install(dir, FILES, manifest, NODE, 'ar');
    let s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'arabic');
    assert.equal(s.outputStyle, 'arabic');
    assert.equal(ourCommands(s).length, 4, 'one set of hooks');
    assert.ok(!fs.existsSync(path.join(dir, 'output-styles', cc.STYLE_FILE)), 'the Hebrew style is gone');
    const md = read(path.join(dir, 'CLAUDE.md'));
    assert.equal(md.split(cc.MD_START).length, 2, 'one section');
    assert.ok(!md.includes('\u05e9\u05e4\u05d4'), 'no Hebrew rules left');
    cc.install(dir, FILES, manifest, NODE, 'he');
    s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'hebrew');
    assert.ok(ourCommands(s).every(c => / post$| prompt$| session$| stop$/.test(c)));

    // A language the user chose stays.
    s.language = 'french';
    fs.writeFileSync(path.join(dir, 'settings.json'), JSON.stringify(s));
    cc.install(dir, FILES, manifest, NODE, 'ar');
    assert.equal(json(path.join(dir, 'settings.json')).language, 'french');
});

test('arabic: a user CLAUDE.md with an Arabic language heading is left alone', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'CLAUDE.md'), '# \u0627\u0644\u0644\u063a\u0629\n\nmine\n');
    assert.equal(cc.install(dir, FILES, manifest, NODE, 'ar').claudeMd, 'skipped');
});

test('hook: Arabic text is not English, and the Arabic texts come with "ar"', () => {
    const AR = '\u0627\u0646\u062a\u0647\u064a\u062a \u0645\u0646 \u0641\u062d\u0635 \u0627\u0644\u0645\u0644\u0641 config.json \u0648\u0634\u063a\u0651\u0644\u062a \u0627\u0644\u0627\u062e\u062a\u0628\u0627\u0631\u0627\u062a \u0648\u0643\u0644 \u0634\u064a\u0621 \u064a\u0639\u0645\u0644 the build works fine.';
    assert.equal(hook.isEnglish(AR), false);
    assert.equal(hook.respond('stop', { last_assistant_message: AR }, 'ar'), null);
    const block = hook.respond('stop', { last_assistant_message: EN }, 'ar');
    assert.equal(block.decision, 'block');
    assert.match(block.reason, /[\u0600-\u06ff]/, 'asks in Arabic');
    assert.doesNotMatch(block.reason, /[\u0590-\u05ff]/);
    const he = hook.respond('session', { source: 'startup' }).hookSpecificOutput.additionalContext;
    assert.match(he, /[\u0590-\u05ff]/, 'Hebrew by default');
    const ar = hook.respond('session', { source: 'startup' }, 'ar').hookSpecificOutput.additionalContext;
    assert.match(ar, /[\u0600-\u06ff]/);
    const r = spawnSync(NODE, [path.join(RES, 'hook.cjs'), 'prompt', 'ar'], { input: JSON.stringify({ prompt: EN }) });
    const out = JSON.parse(r.stdout.toString('latin1')).hookSpecificOutput.additionalContext;
    assert.match(out, /[\u0600-\u06ff]/);
});

// --- the hook itself --------------------------------------------------------------
const EN = 'Now I am checking the configuration file and the hooks to see what is going on.';
const HE = '\u05e1\u05d9\u05d9\u05de\u05ea\u05d9 \u05dc\u05d1\u05d3\u05d5\u05e7 \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 config.json \u05d5\u05d0\u05ea `npm test`.';

test('hook: tells English from Hebrew, ignoring code, paths and identifiers', () => {
    assert.equal(hook.isEnglish(EN), true);
    assert.equal(hook.isEnglish(HE), false);
    assert.equal(hook.isEnglish('No response requested.'), false, 'too short to judge');
    assert.equal(hook.isEnglish(HE + ' ```\nconst something = require("a lot of english words here");\n```'), false);
});

test('hook: Stop blocks an English final answer once, never a Hebrew one', () => {
    assert.equal(hook.respond('stop', { last_assistant_message: EN }).decision, 'block');
    assert.equal(hook.respond('stop', { last_assistant_message: HE }), null);
    assert.equal(hook.respond('stop', { last_assistant_message: EN, stop_hook_active: true }), null);
});

test('hook: reminders at session start and with each message', () => {
    const s = hook.respond('session', { source: 'compact' }).hookSpecificOutput;
    assert.equal(s.hookEventName, 'SessionStart');
    const plain = hook.respond('session', { source: 'startup' }).hookSpecificOutput.additionalContext;
    assert.ok(s.additionalContext.length > plain.length, 'after a compaction it adds a note');
    const p1 = hook.respond('prompt', { prompt: HE }).hookSpecificOutput.additionalContext;
    const p2 = hook.respond('prompt', { prompt: EN }).hookSpecificOutput.additionalContext;
    assert.ok(p2.length > p1.length, 'an English message gets an extra note');
});

test('hook: post reads the transcript tail and warns about an English line', t => {
    const { root } = setup(t);
    const file = path.join(root, 't.jsonl');
    const rows = [
        { type: 'user', message: { content: HE } },
        { type: 'assistant', message: { content: [{ type: 'text', text: EN }, { type: 'tool_use', name: 'Bash' }] } },
        { type: 'user', message: { content: [{ type: 'tool_result', content: 'ok' }] } }
    ];
    fs.writeFileSync(file, 'x'.repeat(500000) + '\n' + rows.map(r => JSON.stringify(r)).join('\n') + '\n');
    assert.equal(hook.lastAssistantText(file), EN, 'found past a cut first line in a big file');
    const out = hook.respond('post', { transcript_path: file, session_id: 'test-' + Date.now() });
    assert.match(out.hookSpecificOutput.additionalContext, /Now I am checking/);
    // A new real user message starts a new turn: nothing to warn about.
    fs.appendFileSync(file, JSON.stringify({ type: 'user', message: { content: HE } }) + '\n');
    assert.equal(hook.lastAssistantText(file), null);
});

test('hook: run as a process, it prints ASCII-only JSON and exits 0', () => {
    const run = (mode, input) => spawnSync(NODE, [path.join(RES, 'hook.cjs'), mode], { input: JSON.stringify(input) });
    const r = run('stop', { last_assistant_message: EN });
    assert.equal(r.status, 0);
    const text = r.stdout.toString('latin1');
    assert.ok(!/[^\x00-\x7F]/.test(text), 'ASCII only');
    assert.equal(JSON.parse(text).decision, 'block');
    const bad = spawnSync(NODE, [path.join(RES, 'hook.cjs'), 'stop'], { input: 'not json' });
    assert.equal(bad.status, 0);
    assert.equal(bad.stdout.length, 0);
});
