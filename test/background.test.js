'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// CHU_BACKGROUND lets test/dist.check.js run the same tests against the minified build.
const FILE = process.env.CHU_BACKGROUND || path.join(__dirname, '..', 'src', 'background.js');

/** Runs the service worker with a fake chrome, fires onInstalled, returns what it did. */
async function install(reason, tabs, failing = []) {
  const calls = { queries: [], reloaded: [] };
  let listener;
  const chrome = {
    runtime: { onInstalled: { addListener: (fn) => { listener = fn; } } },
    tabs: {
      query: async (q) => { calls.queries.push(q.url); return tabs; },
      reload: async (id) => {
        if (failing.includes(id)) throw new Error('No tab with id');
        calls.reloaded.push(id);
      },
    },
  };
  vm.runInNewContext(fs.readFileSync(FILE, 'utf8'), { chrome, console });
  await listener({ reason });
  return calls;
}

test('install: reloads the open claude.ai tabs, except sleeping ones', async () => {
  const calls = await install('install', [{ id: 1 }, { id: 2, discarded: true }, { id: 3 }]);
  assert.deepEqual(calls, { queries: ['https://claude.ai/*'], reloaded: [1, 3] });
});

test('install: a tab that closed meanwhile does not stop the others', async () => {
  assert.deepEqual((await install('install', [{ id: 1 }, { id: 2 }], [1])).reloaded, [2]);
});

test('update: never touches the tabs', async () => {
  for (const reason of ['update', 'chrome_update']) {
    assert.deepEqual(await install(reason, [{ id: 1 }]), { queries: [], reloaded: [] });
  }
});
