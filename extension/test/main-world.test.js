'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
// CHU_CORE lets test/dist.check.js run the same tests against the minified build;
// otherwise the source runs with ../shared inlined, as the build does.
const { requireInlined } = require('../../tools/shared-inline.cjs');
const core = process.env.CHU_CORE ? require(process.env.CHU_CORE) : requireInlined(require.resolve('../src/main-world.js'));

const BASE = ['en-US', 'de-DE', 'es-419', 'fr-FR', 'ja-JP', 'zh-Hans'];

function bootstrap({ released = BASE, locale = null, extraFeatures = {}, rules } = {}) {
  const feature = { defaultValue: { released: [...released] } };
  if (rules) feature.rules = rules;
  return {
    account: { uuid: 'x' },
    locale,
    org_growthbook: {
      features: {
        '111': { defaultValue: false },
        '2420925338': feature,
        ...extraFeatures,
      },
      hashing_algorithm: 'djb2',
    },
  };
}

const released = (payload) => payload.org_growthbook.features['2420925338'].defaultValue.released;

test('parseCatalogLocales reads locale codes from the meta attribute', () => {
  const attr = 'de-DE:af775981c2a6.0b4a7d4a5aa0,he:36ebf4b138b0.5cd4004dfa16,ar:32d0.9c9c, bogus ,zh-Hans:a.b';
  assert.deepEqual(core.parseCatalogLocales(attr), ['de-DE', 'he', 'ar', 'zh-Hans']);
  assert.deepEqual(core.parseCatalogLocales(''), []);
  assert.deepEqual(core.parseCatalogLocales(null), []);
});

test('isBootstrapUrl matches only the app_start bootstrap on claude.ai', () => {
  const org = '7dc4cfb2-490d-465e-8229-90463269dc93';
  assert.equal(core.isBootstrapUrl(`/edge-api/bootstrap/${org}/app_start?growthbook_format=sdk`, 'https://claude.ai/new'), true);
  assert.equal(core.isBootstrapUrl(`https://claude.ai/edge-api/bootstrap/${org}/app_start`), true);
  assert.equal(core.isBootstrapUrl(`/edge-api/bootstrap/${org}/app_start/extra`, 'https://claude.ai/'), false);
  assert.equal(core.isBootstrapUrl('/api/account_profile', 'https://claude.ai/'), false);
  assert.equal(core.isBootstrapUrl(`https://evil.example/edge-api/bootstrap/${org}/app_start`), false);
  assert.equal(core.isBootstrapUrl('::::', 'not a url'), false);
});

test('adds "he" to the released list and keeps everything else', () => {
  const input = bootstrap();
  const res = core.rewriteBootstrapText(JSON.stringify(input), { catalogLocales: ['de-DE', 'he'] });
  assert.equal(res.changed, true);
  const out = JSON.parse(res.text);
  assert.deepEqual(released(out), [...BASE, 'he']);
  assert.deepEqual(out.org_growthbook.features['111'], { defaultValue: false });
  assert.deepEqual(out.account, input.account);
  assert.equal(out.locale, null);
});

test('finds the feature by shape, not by its hash key', () => {
  const input = bootstrap();
  input.org_growthbook.features = { renamed123: { defaultValue: { released: [...BASE] } } };
  const out = JSON.parse(core.rewriteBootstrapText(JSON.stringify(input)).text);
  assert.ok(out.org_growthbook.features.renamed123.defaultValue.released.includes('he'));
});

test('also patches released lists inside rules (force and variations)', () => {
  const input = bootstrap({
    rules: [
      { force: { released: [...BASE] } },
      { variations: [{ released: [...BASE] }, { other: 1 }] },
      null,
    ],
  });
  const out = JSON.parse(core.rewriteBootstrapText(JSON.stringify(input)).text);
  const f = out.org_growthbook.features['2420925338'];
  assert.ok(f.rules[0].force.released.includes('he'));
  assert.ok(f.rules[1].variations[0].released.includes('he'));
  assert.deepEqual(f.rules[1].variations[1], { other: 1 });
});

test('does nothing when the page has no Hebrew catalog', () => {
  const text = JSON.stringify(bootstrap());
  const res = core.rewriteBootstrapText(text, { catalogLocales: ['de-DE', 'fr-FR'] });
  assert.equal(res.changed, false);
  assert.equal(res.reason, 'no-catalog');
  assert.equal(res.text, text);
});

test('returns the original text for non-matching or broken payloads', () => {
  for (const text of ['', 'not json "released"', '{"a":1}', JSON.stringify({ x: { features: { a: { defaultValue: { released: ['fr-FR'] } } } } }), null]) {
    const res = core.rewriteBootstrapText(text);
    assert.equal(res.changed, false);
    assert.equal(res.text, text);
  }
});

test('is idempotent: a list that already has "he" is left alone', () => {
  const text = JSON.stringify(bootstrap({ released: [...BASE, 'he'] }));
  const res = core.rewriteBootstrapText(text);
  assert.equal(res.changed, false);
  assert.equal(res.reason, 'already');
  assert.equal(res.text, text);
});

test('forceAccountLocale replaces an explicit account locale, but not null', () => {
  const withLocale = JSON.stringify(bootstrap({ locale: 'en-US' }));
  assert.equal(JSON.parse(core.rewriteBootstrapText(withLocale, { forceAccountLocale: true }).text).locale, 'he');
  assert.equal(JSON.parse(core.rewriteBootstrapText(withLocale, { forceAccountLocale: false }).text).locale, 'en-US');
  const nullLocale = JSON.stringify(bootstrap({ locale: null }));
  assert.equal(JSON.parse(core.rewriteBootstrapText(nullLocale, { forceAccountLocale: true }).text).locale, null);
});

test('can unlock another hidden locale (e.g. Arabic)', () => {
  const out = JSON.parse(core.rewriteBootstrapText(JSON.stringify(bootstrap()), { locale: 'ar' }).text);
  assert.ok(released(out).includes('ar'));
  assert.ok(!released(out).includes('he'));
});

test('planLocaleStorage auto: remembers the previous choice once and selects Hebrew', () => {
  const first = core.planLocaleStorage('auto', { 'spa:locale': 'en-US', 'spa:locale-source': null });
  assert.equal(first.set['spa:locale'], 'he');
  assert.equal(first.set['spa:locale-source'], 'user_choice');
  assert.equal(first.set[core.LS_APPLIED], '1');
  assert.deepEqual(JSON.parse(first.set[core.LS_PREV]), { locale: 'en-US', source: null });

  const again = core.planLocaleStorage('auto', {
    'spa:locale': 'he', 'spa:locale-source': 'user_choice',
    [core.LS_APPLIED]: '1', [core.LS_PREV]: first.set[core.LS_PREV],
  });
  assert.deepEqual(again, { set: {}, remove: [] });
});

test('planLocaleStorage off: restores the previous locale only if the extension applied Hebrew', () => {
  const restored = core.planLocaleStorage('off', {
    'spa:locale': 'he', 'spa:locale-source': 'user_choice',
    [core.LS_APPLIED]: '1', [core.LS_PREV]: JSON.stringify({ locale: 'fr-FR', source: 'user_choice' }),
  });
  assert.equal(restored.set['spa:locale'], 'fr-FR');
  assert.equal(restored.set['spa:locale-source'], 'user_choice');
  assert.deepEqual(restored.remove.sort(), [core.LS_APPLIED, core.LS_PREV].sort());

  const noPrev = core.planLocaleStorage('off', { 'spa:locale': 'he', [core.LS_APPLIED]: '1', [core.LS_PREV]: 'garbage' });
  assert.equal(noPrev.set['spa:locale'], 'en-US');
  assert.ok(noPrev.remove.includes('spa:locale-source'));

  const prevWasHe = core.planLocaleStorage('off', { [core.LS_APPLIED]: '1', [core.LS_PREV]: JSON.stringify({ locale: 'he', source: null }) });
  assert.equal(prevWasHe.set['spa:locale'], 'en-US');

  assert.deepEqual(core.planLocaleStorage('off', { 'spa:locale': 'de-DE' }), { set: {}, remove: [] });
});

test('planLocaleStorage off: Hebrew chosen in menu mode goes back to English', () => {
  assert.deepEqual(
    core.planLocaleStorage('off', { 'spa:locale': 'he', 'spa:locale-source': 'user_choice' }),
    { set: { 'spa:locale': 'en-US' }, remove: ['spa:locale-source'] },
  );
  assert.deepEqual(
    core.planLocaleStorage('off', { 'spa:locale': 'he', 'spa:locale-source': null }),
    { set: { 'spa:locale': 'en-US' }, remove: [] },
  );
});

test('planLocaleStorage menu: leaves the user\'s choice alone', () => {
  assert.deepEqual(core.planLocaleStorage('menu', { 'spa:locale': 'he', [core.LS_APPLIED]: '1' }), { set: {}, remove: [] });
});

test('normalizeMode falls back to auto', () => {
  assert.equal(core.normalizeMode('off'), 'off');
  assert.equal(core.normalizeMode('menu'), 'menu');
  assert.equal(core.normalizeMode(null), 'auto');
  assert.equal(core.normalizeMode('weird'), 'auto');
});

test('isProfileUrl: only claude.ai /api/account_profile', () => {
  assert.equal(core.isProfileUrl('/api/account_profile', 'https://claude.ai/new'), true);
  assert.equal(core.isProfileUrl('https://claude.ai/api/account_profile?x=1'), true);
  assert.equal(core.isProfileUrl('/api/account_profile/avatar', 'https://claude.ai/'), false);
  assert.equal(core.isProfileUrl('https://evil.example/api/account_profile'), false);
  assert.equal(core.isProfileUrl('/api/organizations/x/account_profile', 'https://claude.ai/'), false);
});

test('isLocaleOnlyUpdate: the picker\'s exact request, and nothing broader', () => {
  // What claude.ai sends when Hebrew is picked (captured 2026-12-11).
  assert.equal(core.isLocaleOnlyUpdate('PUT', '{"locale":"he"}', 'he'), true);
  assert.equal(core.isLocaleOnlyUpdate('patch', '{"locale":"he"}', 'he'), true);
  // Other languages are the server's business.
  assert.equal(core.isLocaleOnlyUpdate('PUT', '{"locale":"en-US"}', 'he'), false);
  // Anything else in the body must reach the server.
  assert.equal(core.isLocaleOnlyUpdate('PUT', '{"locale":"he","full_name":"x"}', 'he'), false);
  assert.equal(core.isLocaleOnlyUpdate('GET', '{"locale":"he"}', 'he'), false);
  assert.equal(core.isLocaleOnlyUpdate('PUT', 'not json', 'he'), false);
  assert.equal(core.isLocaleOnlyUpdate('PUT', '["he"]', 'he'), false);
  assert.equal(core.isLocaleOnlyUpdate('PUT', null, 'he'), false);
});

test('profileWithLocale: keeps the profile, sets the locale', () => {
  const out = JSON.parse(core.profileWithLocale('{"uuid":"u1","locale":null,"full_name":"A"}', 'he'));
  assert.deepEqual(out, { uuid: 'u1', locale: 'he', full_name: 'A' });
  assert.equal(core.profileWithLocale('not json', 'he'), null);
  assert.equal(core.profileWithLocale('[1]', 'he'), null);
  assert.equal(core.profileWithLocale('null', 'he'), null);
});

test('shouldForceAccountLocale: auto always, menu only after picking Hebrew, off never', () => {
  assert.equal(core.shouldForceAccountLocale('auto', 'en-US', null, 'he'), true);
  assert.equal(core.shouldForceAccountLocale('menu', 'he', 'user_choice', 'he'), true);
  // Claude picked Hebrew from the browser language, not the user: leave the account alone.
  assert.equal(core.shouldForceAccountLocale('menu', 'he', null, 'he'), false);
  assert.equal(core.shouldForceAccountLocale('menu', 'en-US', 'user_choice', 'he'), false);
  assert.equal(core.shouldForceAccountLocale('off', 'he', 'user_choice', 'he'), false);
});

test('locale: Hebrew by default, Arabic when chosen, and the core unlocks either', () => {
  assert.equal(core.normalizeLocale(undefined), 'he');
  assert.equal(core.normalizeLocale('ar'), 'ar');
  assert.equal(core.normalizeLocale('fr'), 'he');
  assert.deepEqual(core.LOCALES, ['he', 'ar']);
  const ar = core.rewriteBootstrapText(JSON.stringify(bootstrap()), { locale: 'ar' });
  assert.deepEqual(released(JSON.parse(ar.text)), [...BASE, 'ar']);
  const plan = core.planLocaleStorage('auto', { 'spa:locale': 'en-US' }, 'ar');
  assert.equal(plan.set['spa:locale'], 'ar');
});
