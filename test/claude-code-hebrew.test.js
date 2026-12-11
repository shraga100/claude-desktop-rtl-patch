'use strict';
// Install/remove of the optional Claude Code Hebrew setup (src/claude-code-hebrew.cjs)
// against throwaway config folders.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const cc = require('../src/claude-code-hebrew.cjs');

const RES = path.join(__dirname, '..', 'src', 'claude-code-hebrew');
const strip = (s) => s.replace(/^\uFEFF/, '');
const FILES = {
    hook: strip(fs.readFileSync(path.join(RES, 'hook.ps1'), 'utf8')),
    outputStyle: strip(fs.readFileSync(path.join(RES, 'output-style.md'), 'utf8')),
    claudeMd: strip(fs.readFileSync(path.join(RES, 'claude-md.md'), 'utf8'))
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
    const r = cc.install(dir, FILES, manifest);
    assert.equal(r.hooks, 'installed');
    assert.equal(r.outputStyle, 'installed');
    assert.equal(r.claudeMd, 'installed');

    const s = json(path.join(dir, 'settings.json'));
    assert.equal(s.language, 'hebrew');
    assert.equal(s.outputStyle, 'hebrew');
    assert.deepEqual(Object.keys(s.hooks).sort(), ['PostToolUse', 'SessionStart', 'Stop', 'UserPromptSubmit']);
    assert.equal(s.hooks.SessionStart[0].matcher, 'startup|resume|compact|clear');
    assert.match(s.hooks.PostToolUse[0].hooks[0].command, /^powershell\.exe .* -File ".*\/hooks\/claude-rtl-hebrew\.ps1" post$/);
    assert.ok(!s.hooks.PostToolUse[0].hooks[0].command.includes('\\'), 'forward slashes only');

    const hook = fs.readFileSync(path.join(dir, 'hooks', cc.HOOK_FILE));
    assert.deepEqual([...hook.subarray(0, 3)], [0xef, 0xbb, 0xbf], 'hook script has a UTF-8 BOM');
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

    const r = cc.install(dir, FILES, manifest);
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
    cc.install(dir, FILES, manifest);
    const s1 = read(path.join(dir, 'settings.json'));
    const m1 = read(path.join(dir, 'CLAUDE.md'));
    cc.install(dir, FILES, manifest);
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

    const r = cc.install(dir, FILES, manifest);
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

test('invalid settings.json: refuses before writing anything', t => {
    const { dir, manifest } = setup(t);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'settings.json'), '{ "a": 1, }');
    assert.throws(() => cc.install(dir, FILES, manifest), /not valid JSON/);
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
    assert.throws(() => cc.install(dir, FILES, manifest), /refusing to follow a link/);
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
