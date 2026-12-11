/*
 * Claude Hebrew Unlock — MAIN-world script (runs at document_start on claude.ai).
 *
 * claude.ai already ships Anthropic's own Hebrew UI catalog; it is only left out of
 * the language picker by a remote "released locales" list in the app_start bootstrap.
 * This script adds "he" to that list (and, in "auto" mode, makes Hebrew the active
 * locale). Because the server refuses to save "he" as the account language, it also
 * answers the picker's save request locally, so picking Hebrew works. It never ships
 * or injects any translation of its own.
 *
 * The file has two halves:
 *   1. Pure helpers (no DOM, no globals) — exported for the Node unit tests.
 *   2. Browser wiring — only runs when loaded in a page.
 *
 * Safety rules: never throw into the page, and on any doubt hand back the original
 * response untouched, so a change on Anthropic's side degrades to plain English.
 */
(function () {
  'use strict';

  const TARGET_LOCALE = 'he';
  const MODES = ['auto', 'menu', 'off'];
  const DEFAULT_MODE = 'auto';

  // Keys this extension owns in claude.ai's localStorage (shared with the bridge script).
  const LS_MODE = 'claude-hebrew-unlock:mode';
  const LS_APPLIED = 'claude-hebrew-unlock:applied';
  const LS_PREV = 'claude-hebrew-unlock:prev';
  // Keys that belong to claude.ai itself.
  const SPA_LOCALE = 'spa:locale';
  const SPA_LOCALE_SOURCE = 'spa:locale-source';

  const BOOTSTRAP_PATH = /^\/edge-api\/bootstrap\/[^/]+\/app_start$/;
  const PROFILE_PATH = '/api/account_profile';

  // ---------------------------------------------------------------------------
  // 1. Pure helpers
  // ---------------------------------------------------------------------------

  function normalizeMode(value) {
    return MODES.includes(value) ? value : DEFAULT_MODE;
  }

  /** Locale codes listed in <meta name="i18n-catalogs" data-i18n-catalogs="de-DE:abc.def,he:...">. */
  function parseCatalogLocales(attr) {
    if (typeof attr !== 'string') return [];
    const out = [];
    for (const part of attr.split(',')) {
      const m = /^([\w-]+):[\w-]+\.[\w-]+$/.exec(part.trim());
      if (m) out.push(m[1]);
    }
    return out;
  }

  function isBootstrapUrl(url, base) {
    try {
      const u = new URL(String(url), base || 'https://claude.ai/');
      return u.hostname === 'claude.ai' && BOOTSTRAP_PATH.test(u.pathname);
    } catch {
      return false;
    }
  }

  /** A "released locales" array: contains the always-shipped base locales. */
  function isReleasedList(value) {
    return Array.isArray(value) && value.includes('en-US') && value.includes('de-DE') &&
      value.every((v) => typeof v === 'string');
  }

  /**
   * Add `locale` to every "released" list of the GrowthBook features.
   * Looks at defaultValue, rule `force` values and rule `variations`, so a targeting
   * rule cannot silently override the default. Returns how many lists it changed.
   */
  function addLocaleToFeatures(features, locale) {
    let found = 0;
    let changed = 0;
    if (!features || typeof features !== 'object') return { found, changed };
    const visit = (value) => {
      if (value && typeof value === 'object' && isReleasedList(value.released)) {
        found++;
        if (!value.released.includes(locale)) {
          value.released.push(locale);
          changed++;
        }
      }
    };
    for (const key of Object.keys(features)) {
      const f = features[key];
      if (!f || typeof f !== 'object') continue;
      visit(f.defaultValue);
      if (Array.isArray(f.rules)) {
        for (const rule of f.rules) {
          if (!rule || typeof rule !== 'object') continue;
          visit(rule.force);
          if (Array.isArray(rule.variations)) rule.variations.forEach(visit);
        }
      }
    }
    return { found, changed };
  }

  /** Find the GrowthBook features object in the bootstrap payload. */
  function findFeatures(payload) {
    if (!payload || typeof payload !== 'object') return null;
    if (payload.org_growthbook && typeof payload.org_growthbook.features === 'object') {
      return payload.org_growthbook.features;
    }
    // Fallback if the key is renamed: any top-level object with a `features` map.
    for (const key of Object.keys(payload)) {
      const v = payload[key];
      if (v && typeof v === 'object' && v.features && typeof v.features === 'object') {
        return v.features;
      }
    }
    return null;
  }

  /**
   * Rewrite the app_start bootstrap JSON text.
   *  - options.locale: locale to unlock (default "he").
   *  - options.catalogLocales: locales the page has catalogs for; if given and the
   *    locale is not in it, nothing is changed.
   *  - options.forceAccountLocale: also replace an explicit account locale (top-level
   *    `locale` string) with the unlocked one, so "auto" mode wins over it.
   * Returns { text, changed, reason }. `text` is the original text when unchanged.
   */
  function rewriteBootstrapText(text, options) {
    const opts = options || {};
    const locale = opts.locale || TARGET_LOCALE;
    const unchanged = (reason) => ({ text, changed: false, reason });

    if (typeof text !== 'string' || text.indexOf('"released"') === -1) return unchanged('no-released');
    if (Array.isArray(opts.catalogLocales) && !opts.catalogLocales.includes(locale)) {
      return unchanged('no-catalog');
    }
    let payload;
    try {
      payload = JSON.parse(text);
    } catch {
      return unchanged('bad-json');
    }
    const features = findFeatures(payload);
    const { found, changed } = addLocaleToFeatures(features, locale);
    if (!found) return unchanged('no-feature');

    let localeChanged = false;
    if (opts.forceAccountLocale && typeof payload.locale === 'string' && payload.locale !== locale) {
      payload.locale = locale;
      localeChanged = true;
    }
    if (!changed && !localeChanged) return unchanged('already');
    return { text: JSON.stringify(payload), changed: true, reason: 'ok' };
  }

  /**
   * Decide the localStorage writes for the current mode, before the app boots.
   * `ls` is a plain snapshot { [key]: string|null }. Returns { set: {}, remove: [] }.
   */
  function planLocaleStorage(mode, ls, locale) {
    const target = locale || TARGET_LOCALE;
    const set = {};
    const remove = [];
    const get = (k) => (ls && typeof ls[k] === 'string' ? ls[k] : null);
    const applied = get(LS_APPLIED) === '1';

    if (mode === 'auto') {
      if (!applied) {
        set[LS_PREV] = JSON.stringify({ locale: get(SPA_LOCALE), source: get(SPA_LOCALE_SOURCE) });
        set[LS_APPLIED] = '1';
      }
      if (get(SPA_LOCALE) !== target) set[SPA_LOCALE] = target;
      if (get(SPA_LOCALE_SOURCE) !== 'user_choice') set[SPA_LOCALE_SOURCE] = 'user_choice';
    } else if (mode === 'off' && applied) {
      // Put back what the user had before this extension switched the site to Hebrew.
      let prev = {};
      try {
        prev = JSON.parse(get(LS_PREV) || '{}') || {};
      } catch {
        prev = {};
      }
      const prevLocale = typeof prev.locale === 'string' && prev.locale !== target ? prev.locale : 'en-US';
      set[SPA_LOCALE] = prevLocale;
      if (typeof prev.source === 'string') set[SPA_LOCALE_SOURCE] = prev.source;
      else remove.push(SPA_LOCALE_SOURCE);
      remove.push(LS_APPLIED, LS_PREV);
    } else if (mode === 'off' && get(SPA_LOCALE) === target) {
      // Hebrew was picked in "menu" mode (by the user, or by Claude from the browser
      // language). It is no longer available, so start in English instead of flashing
      // Hebrew until the app notices; Claude may then re-detect a released language.
      set[SPA_LOCALE] = 'en-US';
      if (get(SPA_LOCALE_SOURCE) !== null) remove.push(SPA_LOCALE_SOURCE);
    }
    return { set, remove };
  }

  // --- Picking Hebrew in Claude's own language picker -------------------------
  //
  // The picker saves the choice with PUT /api/account_profile {"locale":"he"} and only
  // switches the UI when that succeeds. The server rejects "he" (400, "not one of the
  // permitted values"), so without help the choice silently does nothing. The page
  // answers that one request itself: it reads the profile (GET) and hands it back with
  // locale "he". Nothing is written to the account; the choice lives in the browser,
  // where claude.ai keeps it anyway (spa:locale).

  function isProfileUrl(url, base) {
    try {
      const u = new URL(String(url), base || 'https://claude.ai/');
      return u.hostname === 'claude.ai' && u.pathname === PROFILE_PATH;
    } catch {
      return false;
    }
  }

  /** True for a profile update that changes the locale to `locale` and nothing else. */
  function isLocaleOnlyUpdate(method, bodyText, locale) {
    const m = String(method || '').toUpperCase();
    if (m !== 'PUT' && m !== 'PATCH') return false;
    if (typeof bodyText !== 'string') return false;
    let body;
    try {
      body = JSON.parse(bodyText);
    } catch {
      return false;
    }
    if (!body || typeof body !== 'object' || Array.isArray(body)) return false;
    const keys = Object.keys(body);
    return keys.length === 1 && keys[0] === 'locale' && body.locale === (locale || TARGET_LOCALE);
  }

  /** The profile JSON with `locale` set, or null if it is not a JSON object. */
  function profileWithLocale(profileText, locale) {
    try {
      const profile = JSON.parse(profileText);
      if (!profile || typeof profile !== 'object' || Array.isArray(profile)) return null;
      profile.locale = locale || TARGET_LOCALE;
      return JSON.stringify(profile);
    } catch {
      return null;
    }
  }

  /**
   * Whether the bootstrap's account locale must be replaced with Hebrew. The server cannot
   * store "he", so an account locale (say en-US, saved by an earlier pick) would otherwise
   * win over the browser's Hebrew choice on every load. In "auto" always; in "menu" only
   * once the user picked Hebrew in the picker.
   */
  function shouldForceAccountLocale(mode, spaLocale, spaSource, locale) {
    if (mode === 'auto') return true;
    if (mode === 'menu') return spaLocale === (locale || TARGET_LOCALE) && spaSource === 'user_choice';
    return false;
  }

  const api = {
    TARGET_LOCALE, MODES, DEFAULT_MODE, LS_MODE, LS_APPLIED, LS_PREV, SPA_LOCALE, SPA_LOCALE_SOURCE,
    normalizeMode, parseCatalogLocales, isBootstrapUrl, isReleasedList, addLocaleToFeatures,
    findFeatures, rewriteBootstrapText, planLocaleStorage,
    isProfileUrl, isLocaleOnlyUpdate, profileWithLocale, shouldForceAccountLocale,
  };

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = api;
  }

  // ---------------------------------------------------------------------------
  // 2. Browser wiring
  // ---------------------------------------------------------------------------

  if (typeof window === 'undefined' || typeof window.fetch !== 'function') return;
  if (window.top !== window) return;
  if (window.__claudeHebrewUnlock) return;
  Object.defineProperty(window, '__claudeHebrewUnlock', { value: true });

  const storage = (() => {
    try {
      return window.localStorage;
    } catch {
      return null;
    }
  })();

  function lsGet(key) {
    try {
      return storage ? storage.getItem(key) : null;
    } catch {
      return null;
    }
  }

  function currentMode() {
    return normalizeMode(lsGet(LS_MODE));
  }

  // --- Locale choice, before the page's first-paint script reads it ---------
  try {
    if (storage) {
      const snapshot = {};
      for (const k of [LS_APPLIED, LS_PREV, SPA_LOCALE, SPA_LOCALE_SOURCE]) snapshot[k] = lsGet(k);
      const plan = planLocaleStorage(currentMode(), snapshot, TARGET_LOCALE);
      for (const [k, v] of Object.entries(plan.set)) storage.setItem(k, v);
      for (const k of plan.remove) storage.removeItem(k);
    }
  } catch {
    /* never break the page */
  }

  function catalogLocales() {
    try {
      const meta = document.querySelector('meta[name="i18n-catalogs"]');
      if (!meta) return null; // unknown: do not block on it
      return parseCatalogLocales(meta.getAttribute('data-i18n-catalogs') || '');
    } catch {
      return null;
    }
  }

  function rewrite(text) {
    const mode = currentMode();
    if (mode === 'off') return { text, changed: false, reason: 'off' };
    const cats = catalogLocales();
    const result = rewriteBootstrapText(text, {
      locale: TARGET_LOCALE,
      catalogLocales: cats || undefined,
      forceAccountLocale: shouldForceAccountLocale(
        mode, lsGet(SPA_LOCALE), lsGet(SPA_LOCALE_SOURCE), TARGET_LOCALE),
    });
    if (result.reason === 'no-catalog' && lsGet(LS_APPLIED) === '1') {
      // Anthropic removed the Hebrew catalog: give the user's old choice back.
      try {
        const plan = planLocaleStorage('off', {
          [LS_APPLIED]: '1', [LS_PREV]: lsGet(LS_PREV),
          [SPA_LOCALE]: lsGet(SPA_LOCALE), [SPA_LOCALE_SOURCE]: lsGet(SPA_LOCALE_SOURCE),
        }, TARGET_LOCALE);
        for (const [k, v] of Object.entries(plan.set)) storage.setItem(k, v);
        for (const k of plan.remove) storage.removeItem(k);
      } catch {
        /* ignore */
      }
    }
    return result;
  }

  // --- fetch ------------------------------------------------------------------
  const nativeFetch = window.fetch;

  async function patchResponse(response) {
    try {
      if (!response || !response.ok) return response;
      const type = response.headers.get('content-type') || '';
      if (type && !/json/i.test(type)) return response;
      const text = await response.clone().text();
      const result = rewrite(text);
      if (!result.changed) return response;
      const headers = new Headers(response.headers);
      headers.delete('content-length');
      headers.delete('content-encoding');
      const patched = new Response(result.text, {
        status: response.status,
        statusText: response.statusText,
        headers,
      });
      try {
        Object.defineProperty(patched, 'url', { value: response.url });
        Object.defineProperty(patched, 'redirected', { value: response.redirected });
      } catch {
        /* cosmetic only */
      }
      return patched;
    } catch {
      return response;
    }
  }

  function requestUrl(input) {
    try {
      if (typeof input === 'string') return input;
      if (input instanceof URL) return input.href;
      if (input && typeof input.url === 'string') return input.url;
    } catch {
      /* ignore */
    }
    return '';
  }

  function requestMethod(input, init) {
    try {
      const m = (init && init.method) || (input && typeof input === 'object' && input.method) || 'GET';
      return String(m).toUpperCase();
    } catch {
      return 'GET';
    }
  }

  function hebrewAvailable() {
    const cats = catalogLocales();
    return cats === null || cats.includes(TARGET_LOCALE);
  }

  /** Answers the picker's "save Hebrew" request locally; see isLocaleOnlyUpdate. */
  async function answerLocaleUpdate(self, args, url, init) {
    try {
      const headers = new Headers(init.headers || undefined);
      headers.delete('content-type');
      const res = await nativeFetch.call(self, url, {
        method: 'GET',
        headers,
        credentials: init.credentials || 'same-origin',
      });
      if (res.ok) {
        const text = profileWithLocale(await res.text(), TARGET_LOCALE);
        if (text !== null) {
          return new Response(text, { status: 200, headers: { 'content-type': 'application/json' } });
        }
      }
    } catch {
      /* fall back to the real request below */
    }
    return nativeFetch.apply(self, args);
  }

  const wrappedFetch = function fetch(input, init) {
    try {
      if (init && typeof init.body === 'string' && currentMode() !== 'off' &&
          isLocaleOnlyUpdate(requestMethod(input, init), init.body, TARGET_LOCALE) &&
          isProfileUrl(requestUrl(input), location.href) && hebrewAvailable()) {
        return answerLocaleUpdate(this, arguments, requestUrl(input), init);
      }
    } catch {
      /* fall through to the real request */
    }
    const promise = nativeFetch.apply(this, arguments);
    try {
      if (currentMode() !== 'off' && requestMethod(input, init) === 'GET' &&
          isBootstrapUrl(requestUrl(input), location.href)) {
        return promise.then(patchResponse);
      }
    } catch {
      /* fall through */
    }
    return promise;
  };
  try {
    Object.defineProperty(wrappedFetch, 'toString', { value: () => nativeFetch.toString() });
  } catch {
    /* ignore */
  }
  window.fetch = wrappedFetch;

  // --- XMLHttpRequest (in case the bootstrap ever moves off fetch) ------------
  try {
    const proto = XMLHttpRequest.prototype;
    const nativeOpen = proto.open;
    const textDesc = Object.getOwnPropertyDescriptor(proto, 'responseText');
    const respDesc = Object.getOwnPropertyDescriptor(proto, 'response');
    const state = new WeakMap();

    proto.open = function open(method, url) {
      try {
        if (String(method).toUpperCase() === 'GET' && isBootstrapUrl(url, location.href)) {
          state.set(this, { done: false, text: null });
        } else {
          state.delete(this);
        }
      } catch {
        /* ignore */
      }
      return nativeOpen.apply(this, arguments);
    };

    const patchedText = (xhr) => {
      const s = state.get(xhr);
      if (!s || xhr.readyState !== 4 || xhr.status < 200 || xhr.status >= 300) return null;
      if (!s.done) {
        s.done = true;
        try {
          const type = xhr.responseType;
          if (type === '' || type === 'text') {
            const raw = textDesc.get.call(xhr);
            const r = rewrite(raw);
            s.text = r.changed ? r.text : null;
          } else if (type === 'json') {
            // The browser already parsed it; nothing to rewrite at the text level.
            s.text = null;
          }
        } catch {
          s.text = null;
        }
      }
      return s.text;
    };

    if (textDesc && textDesc.get) {
      Object.defineProperty(proto, 'responseText', {
        configurable: true,
        enumerable: textDesc.enumerable,
        get() {
          const t = patchedText(this);
          return t !== null ? t : textDesc.get.call(this);
        },
      });
    }
    if (respDesc && respDesc.get) {
      Object.defineProperty(proto, 'response', {
        configurable: true,
        enumerable: respDesc.enumerable,
        get() {
          if (this.responseType === 'json' && state.has(this) && this.readyState === 4) {
            try {
              const value = respDesc.get.call(this);
              if (value && typeof value === 'object' && currentMode() !== 'off') {
                const features = findFeatures(value);
                const cats = catalogLocales();
                if (!cats || cats.includes(TARGET_LOCALE)) {
                  addLocaleToFeatures(features, TARGET_LOCALE);
                  if (currentMode() === 'auto' && typeof value.locale === 'string') value.locale = TARGET_LOCALE;
                }
              }
              return value;
            } catch {
              return respDesc.get.call(this);
            }
          }
          const t = patchedText(this);
          return t !== null ? t : respDesc.get.call(this);
        },
      });
    }
  } catch {
    /* XHR hook is best-effort */
  }
})();
