/*
 * Claude Hebrew Unlock — ISOLATED-world bridge (document_start, top frame of claude.ai).
 *
 * The MAIN-world script cannot read chrome.storage, and it must know the mode
 * synchronously, before claude.ai's own first-paint script picks a locale. So this
 * bridge mirrors the mode from chrome.storage (the source of truth, set by the popup)
 * into one localStorage key on claude.ai, which the MAIN-world script reads.
 * When the mode changes, the tab reloads once so the new mode applies cleanly.
 * The interface language (he/ar) is mirrored the same way; with no choice in the
 * popup it is Arabic when the browser's language is Arabic, else Hebrew.
 */
(() => {
  'use strict';

  const LS_MODE = 'claude-hebrew-unlock:mode';
  const MODES = ['auto', 'menu', 'off'];
  const DEFAULT_MODE = 'auto';
  const normalize = (m) => (MODES.includes(m) ? m : DEFAULT_MODE);
  const LS_LOCALE = 'claude-hebrew-unlock:locale';
  const browserLocale = () => (/^ar\b/i.test(navigator.language || '') ? 'ar' : 'he');
  const normalizeLocale = (l) => (l === 'he' || l === 'ar' ? l : browserLocale());

  function readLocale() {
    try {
      return localStorage.getItem(LS_LOCALE);
    } catch {
      return null;
    }
  }

  function writeLocale(locale) {
    try {
      localStorage.setItem(LS_LOCALE, locale);
      return readLocale() === locale;
    } catch {
      return false;
    }
  }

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
      const { mode, locale } = await chrome.storage.local.get(['mode', 'locale']);
      const wanted = normalize(mode);
      const usedThisLoad = normalize(readMirror()); // what the MAIN script acted on
      const written = readMirror() === wanted || writeMirror(wanted);
      // The MAIN script reads a missing locale as Hebrew.
      const wantedLocale = normalizeLocale(locale);
      const localeUsed = readLocale() === 'ar' ? 'ar' : 'he';
      const localeWritten = readLocale() === wantedLocale || writeLocale(wantedLocale);
      // Reload only if the write stuck, so a blocked localStorage can never loop.
      if ((usedThisLoad !== wanted && written && readMirror() === wanted) ||
          (localeUsed !== wantedLocale && localeWritten)) location.reload();
    } catch (err) {
      console.debug('[claude-hebrew-unlock] sync failed', err);
    }
  }

  chrome.storage.onChanged.addListener((changes, area) => {
    if (area !== 'local') return;
    let reload = false;
    if (changes.mode) {
      const wanted = normalize(changes.mode.newValue);
      if (normalize(readMirror()) !== wanted && writeMirror(wanted)) reload = true;
    }
    if (changes.locale) {
      const wantedLocale = normalizeLocale(changes.locale.newValue);
      if (readLocale() !== wantedLocale && writeLocale(wantedLocale)) reload = true;
    }
    if (reload) location.reload();
  });

  sync();
})();
