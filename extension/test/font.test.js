'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
// CHU_FONT lets test/dist.check.js run the same tests against the minified build;
// otherwise the source runs with ../shared inlined, as the build does.
const { requireInlined } = require('../../tools/shared-inline.cjs');
const font = process.env.CHU_FONT ? require(process.env.CHU_FONT) : requireInlined(require.resolve('../src/font.js'));

const URL_ = 'chrome-extension://abc/heebo.woff2';

test('normalizeFont: keeps real names, turns anything unsafe into off', () => {
  assert.equal(font.normalizeFont('Heebo'), 'Heebo');
  assert.equal(font.normalizeFont('  Frank   Ruhl Libre '), 'Frank Ruhl Libre');
  assert.equal(font.normalizeFont('David'), 'David');
  assert.equal(font.normalizeFont('גופן שלי'), 'גופן שלי');
  for (const bad of ['', ' ', null, undefined, 5, 'a"b', "a'b", 'a;b', 'a}b', 'a\\b', 'a(b)', '-x', 'x'.repeat(64)]) {
    assert.equal(font.normalizeFont(bad), '', String(bad));
  }
});

const build = (name) => font.fontCss(name, font.fontSources(name, URL_));

test('fontCss: off, an unsafe name or a missing font gives no CSS at all', () => {
  assert.equal(build(''), '');
  assert.equal(build(undefined), '');
  assert.equal(build('x"}body{color:red'), '');
  assert.equal(font.fontCss('David', []), '');
});

test('fontSources: Heebo comes from the package, any other font from the computer', () => {
  assert.deepEqual(font.fontSources('Heebo', URL_), [{ weight: '100 900', src: `url("${URL_}") format("woff2")` }]);
  const ruhl = font.fontSources('Frank Ruhl Libre', URL_);
  const src = (weight) => ruhl.find((s) => s.weight === weight).src;
  assert.deepEqual(ruhl.map((s) => s.weight), ['100', '200', '300', '400', '500', '600', '700', '800', '900']);
  // Full and PostScript names, with and without spaces.
  for (const n of ['Frank Ruhl Libre', 'FrankRuhlLibre', 'FrankRuhlLibre-Regular']) assert.ok(src('400').includes(`local("${n}")`), n);
  assert.equal(src('700'), 'local("Frank Ruhl Libre Bold"),local("Frank Ruhl Libre-Bold"),local("FrankRuhlLibre-Bold")');
});

test('fontCss: declares only the weights that are installed', () => {
  const all = font.fontSources('David', URL_).filter((s) => ['400', '700'].includes(s.weight));
  const css = font.fontCss('David', all);
  assert.deepEqual(css.match(/font-weight:\d+/g), ['font-weight:400', 'font-weight:700']);
});

test('fontCss: Hebrew letters only, and only where Claude uses its "System" font', () => {
  for (const name of ['Heebo', 'David']) {
    const css = build(name);
    const faces = css.match(/@font-face\{[^}]*\}/g);
    assert.ok(faces.length >= 1);
    for (const f of faces) assert.match(f, /unicode-range:U\+0590-05FF,U\+20AA,U\+FB1D-FB4F/);
    assert.match(css, /\[data-font="system"\]\{--cds-font-sans:"claude-hebrew-unlock-font",var\(--cds-font-system\)/);
    assert.ok(css.includes(':not([data-dyslexic-font],[data-atkinson-font])'));
    assert.ok(!/(^|[};,])(body|\*)\{/.test(css));
    assert.ok(css.includes(`content:" \\00b7  ${name}"`));
  }
});
