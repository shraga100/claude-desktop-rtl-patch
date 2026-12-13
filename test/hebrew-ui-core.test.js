'use strict';

// shared/hebrew-ui-core.js on its own. The wrappers' tests (test/hebrew-ui.test.js,
// extension/test/main-world.test.js) cover it from each product's side.

const test = require('node:test');
const assert = require('node:assert/strict');
const core = require('../shared/hebrew-ui-core.js');

const BASE = ['en-US', 'de-DE', 'es-419', 'fr-FR', 'ja-JP', 'zh-Hans'];

test('evaluated features (value, no defaultValue): "he" is added and the account locale forced', () => {
    // The shape claude.ai sent in 2026-12: hashed keys, each feature already evaluated.
    const payload = {
        locale: 'en-US',
        org_growthbook: {
            features: {
                'JQIy1Z8QObOa95CfCQ3faM27KzWmUPSpHOAQS6sHpU8=': {
                    value: { released: [...BASE] }, on: true, off: false, source: 'force',
                    experiment: null, experimentResult: null, ruleId: 'x'
                },
                'other=': { value: true, on: true, off: false, source: 'force' }
            }
        }
    };
    const r = core.rewriteBootstrapText(JSON.stringify(payload), { forceAccountLocale: true, catalogLocales: ['de-DE', 'he'] });
    assert.equal(r.reason, 'ok');
    const out = JSON.parse(r.text);
    assert.ok(out.org_growthbook.features['JQIy1Z8QObOa95CfCQ3faM27KzWmUPSpHOAQS6sHpU8='].value.released.includes('he'));
    assert.equal(out.org_growthbook.features['other='].value, true);
    assert.equal(out.locale, 'he');
    assert.equal(core.rewriteBootstrapText(r.text, {}).reason, 'already');
});
