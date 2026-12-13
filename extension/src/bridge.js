/*
 * Claude Hebrew Unlock — ISOLATED-world bridge (document_start, top frame of claude.ai).
 *
 * The MAIN-world script cannot read chrome.storage, and it must know the mode
 * synchronously, before claude.ai's own first-paint script picks a locale. So this
 * bridge mirrors the mode from chrome.storage (the source of truth, set by the popup)
 * into one localStorage key on claude.ai, which the MAIN-world script reads.
 * When the mode changes, the tab reloads once so the new mode applies cleanly.
 */
(() => {
  'use strict';

  const LS_MODE = 'claude-hebrew-unlock:mode';
  const MODES = ['auto', 'menu', 'off'];
  const DEFAULT_MODE = 'auto';
  const normalize = (m) => (MODES.includes(m) ? m : DEFAULT_MODE);

  function readMirror() {
    try {
      return localStorage.getItem(LS_MODE);
    } catch {
      return null;
    }
  }

  function writeMirror(mode) {
    try {
      localStorage.setItem(LS_MODE, mode);
      return true;
    } catch {
      return false;
    }
  }

  async function sync() {
    try {
      const { mode } = await chrome.storage.local.get('mode');
      const wanted = normalize(mode);
      const usedThisLoad = normalize(readMirror()); // what the MAIN script acted on
      const written = readMirror() === wanted || writeMirror(wanted);
      // Reload only if the write stuck, so a blocked localStorage can never loop.
      if (usedThisLoad !== wanted && written && readMirror() === wanted) location.reload();
    } catch (err) {
      console.debug('[claude-hebrew-unlock] sync failed', err);
    }
  }

  chrome.storage.onChanged.addListener((changes, area) => {
    if (area !== 'local' || !changes.mode) return;
    const wanted = normalize(changes.mode.newValue);
    if (normalize(readMirror()) === wanted) return;
    if (writeMirror(wanted)) location.reload();
  });

  sync();
})();
