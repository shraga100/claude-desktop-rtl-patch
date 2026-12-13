/*
 * Claude Hebrew Unlock — service worker. Its only job: make Hebrew show right after install.
 *
 * "auto" is the default mode, but Chrome does not run a new extension's content scripts in
 * tabs that are already open, so those would stay in English until refreshed by hand.
 * Runs on a first install only: an update never reloads the user's tabs.
 */
'use strict';

const CLAUDE_TABS = 'https://claude.ai/*';

chrome.runtime.onInstalled.addListener(async ({ reason }) => {
  if (reason !== 'install') return;
  try {
    const tabs = await chrome.tabs.query({ url: CLAUDE_TABS });
    // A discarded (sleeping) tab loads afresh anyway when the user opens it.
    await Promise.allSettled(tabs.filter((t) => !t.discarded).map((t) => chrome.tabs.reload(t.id)));
  } catch (err) {
    console.debug('[claude-hebrew-unlock] could not reload open tabs', err);
  }
});
