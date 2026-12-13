// Hebrew interface (optional, -HebrewUi menu|auto).
// claude.ai already ships Anthropic's own Hebrew UI catalog (/i18n/s/he.json) and
// lists "he" as an RTL locale; only the language picker leaves it out. The picker
// offers the base locales plus GrowthBook dynamic config "witty_scone_main"
// ("released"), which arrives in GET /edge-api/bootstrap/<org>/app_start. This
// adds "he" to that list in the page's MAIN world, so Hebrew can be picked, and
// in "auto" mode switches the interface to Hebrew once. No translation is shipped.
//
// The server refuses "he" as the account locale (PUT /api/account_profile -> 400),
// and the picker only switches when that save succeeds. So when that one request (a
// locale-only change to "he") is refused, it is answered in the page: the profile is
// read (GET) and handed back with locale "he". Once the server accepts Hebrew, its
// own answer is used and the choice is saved to the account like any other. Until
// then it lives in claude.ai's localStorage (spa:locale). While it is Hebrew, the account
// locale in the bootstrap is reported as "he" too, or the app would switch back to
// the account's language on load.
//
// The window layout option (keepLtr) works here too, also with the mode 'off': then
// only the layout is kept left-to-right, and no language or request is touched.
//
// Prepended to the renderer bundles with the RTL payload. Only the claude.ai top
// frame of a preload with require('electron') acts; everywhere else this is a no-op.
// On any doubt the original response is handed back untouched (English stays).
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1.
;(function () {
    'use strict';

    /*HEBREW-UI-BEGIN*/
    function claudeHebrewUi(cfg) {
        'use strict';
        var LOCALE = 'he';
        var LS_APPLIED = 'claude-rtl-patch:hebrew-ui-applied';
        var LS_PREV = 'claude-rtl-patch:hebrew-ui-prev';
        var SPA_LOCALE = 'spa:locale';
        var SPA_SOURCE = 'spa:locale-source';
        var BOOTSTRAP_PATH = /^\/edge-api\/bootstrap\/[^\/]+\/app_start$/;
        var PROFILE_PATH = '/api/account_profile';

        // ---- pure helpers (unit-tested) ------------------------------------------
        function normalizeMode(m) { return m === 'auto' || m === 'menu' ? m : 'off'; }

        // Locale codes in <meta name="i18n-catalogs" data-i18n-catalogs="de-DE:a.b,he:c.d">.
        function parseCatalogLocales(attr) {
            var out = [];
            if (typeof attr !== 'string') return out;
            var parts = attr.split(',');
            for (var i = 0; i < parts.length; i++) {
                var m = /^([\w-]+):[\w-]+\.[\w-]+$/.exec(parts[i].trim());
                if (m) out.push(m[1]);
            }
            return out;
        }

        function isBootstrapUrl(url, base) {
            try {
                var u = new URL(String(url), base || 'https://claude.ai/');
                return u.hostname === 'claude.ai' && BOOTSTRAP_PATH.test(u.pathname);
            } catch (_) { return false; }
        }

        // A "released locales" list always carries the base locales.
        function isReleasedList(v) {
            if (!Array.isArray(v) || v.indexOf('en-US') < 0 || v.indexOf('de-DE') < 0) return false;
            for (var i = 0; i < v.length; i++) if (typeof v[i] !== 'string') return false;
            return true;
        }

        // Adds the locale to every "released" list: defaultValue, rule force values
        // and rule variations, so a targeting rule cannot hide it again.
        function addLocaleToFeatures(features, locale) {
            var res = { found: 0, changed: 0 };
            if (!features || typeof features !== 'object') return res;
            function visit(v) {
                if (v && typeof v === 'object' && isReleasedList(v.released)) {
                    res.found++;
                    if (v.released.indexOf(locale) < 0) { v.released.push(locale); res.changed++; }
                }
            }
            var keys = Object.keys(features);
            for (var i = 0; i < keys.length; i++) {
                var f = features[keys[i]];
                if (!f || typeof f !== 'object') continue;
                visit(f.defaultValue);
                if (Array.isArray(f.rules)) {
                    for (var j = 0; j < f.rules.length; j++) {
                        var r = f.rules[j];
                        if (!r || typeof r !== 'object') continue;
                        visit(r.force);
                        if (Array.isArray(r.variations)) r.variations.forEach(visit);
                    }
                }
            }
            return res;
        }

        function findFeatures(payload) {
            if (!payload || typeof payload !== 'object') return null;
            var gb = payload.org_growthbook;
            if (gb && gb.features && typeof gb.features === 'object') return gb.features;
            var keys = Object.keys(payload); // fallback if the key is renamed
            for (var i = 0; i < keys.length; i++) {
                var v = payload[keys[i]];
                if (v && typeof v === 'object' && v.features && typeof v.features === 'object') return v.features;
            }
            return null;
        }

        // opts: { catalogs: [..] | null, localChoice: 'he'|other|null }.
        // Returns { text, changed, reason }; text is the original when unchanged.
        function rewriteBootstrapText(text, opts) {
            opts = opts || {};
            function same(reason) { return { text: text, changed: false, reason: reason }; }
            if (typeof text !== 'string' || text.indexOf('"released"') < 0) return same('no-released');
            if (Array.isArray(opts.catalogs) && opts.catalogs.indexOf(LOCALE) < 0) return same('no-catalog');
            var payload;
            try { payload = JSON.parse(text); } catch (_) { return same('bad-json'); }
            var r = addLocaleToFeatures(findFeatures(payload), LOCALE);
            if (!r.found) return same('no-feature');
            var localeChanged = false;
            if (opts.localChoice === LOCALE && typeof payload.locale === 'string' && payload.locale !== LOCALE) {
                payload.locale = LOCALE;
                localeChanged = true;
            }
            if (!r.changed && !localeChanged) return same('already');
            return { text: JSON.stringify(payload), changed: true, reason: 'ok' };
        }

        // localStorage writes before claude.ai's first-paint script picks a locale.
        // "auto" switches to Hebrew ONCE per activation (applyId; remembering the
        // previous choice); after that the user's own pick in the language menu is
        // respected, until the option is turned off and on again.
        function planLocaleStorage(mode, ls, applyId) {
            var id = applyId && String(applyId).indexOf('__') !== 0 ? String(applyId) : '1';
            var plan = { set: {}, remove: [] };
            function get(k) { return ls && typeof ls[k] === 'string' ? ls[k] : null; }
            if (mode === 'auto' && get(LS_APPLIED) !== id) {
                plan.set[LS_PREV] = JSON.stringify({ locale: get(SPA_LOCALE), source: get(SPA_SOURCE) });
                plan.set[LS_APPLIED] = id;
                plan.set[SPA_LOCALE] = LOCALE;
                plan.set[SPA_SOURCE] = 'user_choice';
            }
            return plan;
        }

        // keepLtr (window layout option on): CSS for Hebrew text in an LTR page. Each
        // text box orders its words by its own content while staying on the left side;
        // chats, editors and code are left alone. A first, low-priority layer, so
        // Claude's own alignment (centered text, for example) still wins.
        function ltrLayoutCss() {
            var H = ':root:lang(he) ';
            var SKIP = ':not([dir],[dir] *,[contenteditable],[contenteditable] *,pre,pre *,code,kbd,kbd *,svg,svg *,.katex,.katex *,.whitespace-pre)';
            return '@layer claude-rtl-ltr-layout{' +
                H + 'body{text-align:left}' +
                H + ':where([dir="rtl"],[contenteditable],textarea){text-align:start}' +
                H + '.text-start:not([dir="rtl"] *,[contenteditable] *){text-align:left!important}' +
                H + 'body :where(div,p,span,label,button,a,h1,h2,h3,h4,h5,h6,li,td,th,legend,summary,output)' + SKIP +
                '{unicode-bidi:plaintext!important}' +
                H + '::placeholder,' + H + '[contenteditable]::before,' + H + '[contenteditable] ::before{unicode-bidi:plaintext!important}' +
                H + 'input::placeholder{text-align:left}}';
        }

        function isProfileUrl(url, base) {
            try {
                var u = new URL(String(url), base || 'https://claude.ai/');
                return u.hostname === 'claude.ai' && u.pathname === PROFILE_PATH;
            } catch (_) { return false; }
        }

        // True for a profile update that sets the locale to Hebrew and nothing else.
        function isLocaleOnlyUpdate(method, bodyText) {
            var m = String(method || '').toUpperCase();
            if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return false;
            var body;
            try { body = JSON.parse(bodyText); } catch (_) { return false; }
            if (!body || typeof body !== 'object' || Array.isArray(body)) return false;
            var keys = Object.keys(body);
            return keys.length === 1 && keys[0] === 'locale' && body.locale === LOCALE;
        }

        // The profile JSON with locale "he", or null if it is not a JSON object.
        function profileWithLocale(text) {
            try {
                var p = JSON.parse(text);
                if (!p || typeof p !== 'object' || Array.isArray(p)) return null;
                p.locale = LOCALE;
                return JSON.stringify(p);
            } catch (_) { return null; }
        }

        var api = {
            LOCALE: LOCALE, LS_APPLIED: LS_APPLIED, LS_PREV: LS_PREV, SPA_LOCALE: SPA_LOCALE, SPA_SOURCE: SPA_SOURCE,
            normalizeMode: normalizeMode, parseCatalogLocales: parseCatalogLocales, isBootstrapUrl: isBootstrapUrl,
            isReleasedList: isReleasedList, addLocaleToFeatures: addLocaleToFeatures, findFeatures: findFeatures,
            rewriteBootstrapText: rewriteBootstrapText, planLocaleStorage: planLocaleStorage, ltrLayoutCss: ltrLayoutCss,
            isProfileUrl: isProfileUrl, isLocaleOnlyUpdate: isLocaleOnlyUpdate, profileWithLocale: profileWithLocale
        };
        if (cfg && cfg.exportOnly) return api;

        // ---- page wiring (claude.ai MAIN world) -------------------------------------
        try {
            if (typeof window === 'undefined' || window.top !== window) return;
            if (location.hostname !== 'claude.ai') return;
            if (window.__claudeRtlHebrewUi) return;
            Object.defineProperty(window, '__claudeRtlHebrewUi', { value: true });
        } catch (_) { return; }
        var mode = normalizeMode(cfg && cfg.mode);

        // For an RTL interface language claude.ai sets <html dir="rtl">, which moves the
        // sidebar to the right whatever the app locale is. With the window layout option
        // on, that one assignment is ignored; everything that mirrors follows it.
        function keepLayoutLtr() {
            var proto = window.HTMLElement.prototype;
            var dir = Object.getOwnPropertyDescriptor(proto, 'dir');
            if (!dir || !dir.set || !dir.configurable) return;
            Object.defineProperty(proto, 'dir', {
                configurable: true, enumerable: dir.enumerable, get: dir.get,
                set: function (v) {
                    if (v === 'rtl' && this === document.documentElement) return;
                    dir.set.call(this, v);
                }
            });
            function addCss() {
                if (!document.head) return false;
                var s = document.createElement('style');
                s.id = 'claude-rtl-ltr-layout';
                s.textContent = ltrLayoutCss();
                document.head.prepend(s); // first, so its layer is the weakest
                return true;
            }
            if (!addCss()) {
                var mo = new MutationObserver(function () { if (addCss()) mo.disconnect(); });
                mo.observe(document, { childList: true, subtree: true });
            }
        }
        try { if (cfg && cfg.keepLtr) keepLayoutLtr(); } catch (_) {}
        if (mode === 'off' || typeof window.fetch !== 'function') return;

        var store = null;
        try { store = window.localStorage; } catch (_) {}
        function lsGet(k) { try { return store ? store.getItem(k) : null; } catch (_) { return null; } }

        try {
            if (store) {
                var plan = planLocaleStorage(mode, {
                    'claude-rtl-patch:hebrew-ui-applied': lsGet(LS_APPLIED),
                    'spa:locale': lsGet(SPA_LOCALE), 'spa:locale-source': lsGet(SPA_SOURCE)
                }, cfg.applyId);
                Object.keys(plan.set).forEach(function (k) { store.setItem(k, plan.set[k]); });
                plan.remove.forEach(function (k) { store.removeItem(k); });
            }
        } catch (_) {}

        function catalogs() {
            try {
                var m = document.querySelector('meta[name="i18n-catalogs"]');
                return m ? parseCatalogLocales(m.getAttribute('data-i18n-catalogs') || '') : null;
            } catch (_) { return null; }
        }

        function rewrite(text) {
            return rewriteBootstrapText(text, { catalogs: catalogs(), localChoice: lsGet(SPA_LOCALE) });
        }

        var nativeFetch = window.fetch;
        function patchResponse(resp) {
            try {
                if (!resp || !resp.ok) return resp;
                var type = resp.headers.get('content-type') || '';
                if (type && !/json/i.test(type)) return resp;
                return resp.clone().text().then(function (text) {
                    var r = rewrite(text);
                    if (!r.changed) return resp;
                    var h = new Headers(resp.headers);
                    h.delete('content-length');
                    h.delete('content-encoding');
                    var out = new Response(r.text, { status: resp.status, statusText: resp.statusText, headers: h });
                    try {
                        Object.defineProperty(out, 'url', { value: resp.url });
                        Object.defineProperty(out, 'redirected', { value: resp.redirected });
                    } catch (_) {}
                    return out;
                }, function () { return resp; });
            } catch (_) { return resp; }
        }

        function reqUrl(input) {
            try {
                if (typeof input === 'string') return input;
                if (input instanceof URL) return input.href;
                if (input && typeof input.url === 'string') return input.url;
            } catch (_) {}
            return '';
        }
        function reqMethod(input, init) {
            try { return String((init && init.method) || (input && typeof input === 'object' && input.method) || 'GET').toUpperCase(); }
            catch (_) { return 'GET'; }
        }

        function hebrewAvailable() {
            var c = catalogs();
            return c === null || c.indexOf(LOCALE) >= 0;
        }

        // Sends the picker's "save Hebrew" request (see isLocaleOnlyUpdate) and, only if
        // the server refuses the value (400/422), answers it in the page instead. Any
        // other result, or trouble reading the profile, reaches the app as it is.
        function answerLocaleUpdate(self, args, url, init) {
            return nativeFetch.apply(self, args).then(function (refused) {
                if (refused.status !== 400 && refused.status !== 422) return refused;
                var keep = function () { return refused; };
                try {
                    var h = new Headers(init.headers || undefined);
                    h.delete('content-type');
                    return nativeFetch.call(self, url, { method: 'GET', headers: h, credentials: init.credentials || 'same-origin' })
                        .then(function (res) { return res.ok ? res.text() : null; })
                        .then(function (text) {
                            var body = text === null ? null : profileWithLocale(text);
                            return body === null ? refused
                                : new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
                        }).catch(keep);
                } catch (_) { return refused; }
            });
        }

        var wrapped = function fetch(input, init) {
            try {
                if (init && typeof init.body === 'string' && isLocaleOnlyUpdate(reqMethod(input, init), init.body) &&
                        isProfileUrl(reqUrl(input), location.href) && hebrewAvailable()) {
                    return answerLocaleUpdate(this, arguments, reqUrl(input), init);
                }
            } catch (_) {}
            var p = nativeFetch.apply(this, arguments);
            try {
                if (reqMethod(input, init) === 'GET' && isBootstrapUrl(reqUrl(input), location.href)) {
                    return p.then(patchResponse);
                }
            } catch (_) {}
            return p;
        };
        try { Object.defineProperty(wrapped, 'toString', { value: function () { return nativeFetch.toString(); } }); } catch (_) {}
        window.fetch = wrapped;
    }
    /*HEBREW-UI-END*/

    // No module.exports here on purpose: this text is also prepended to main-process
    // CommonJS chunks, whose exports must never be touched. The unit tests evaluate
    // the function between the HEBREW-UI markers instead.
    try {
        if (typeof window === 'undefined' || typeof require !== 'function') return;
        if (window.__claudeRtlHebrewUiPreload) return; // once per window, like the RTL payload
        window.__claudeRtlHebrewUiPreload = true;
        if (window.top !== window || location.hostname !== 'claude.ai') return;
        var cfg = { mode: '__HEBREW_UI_MODE__', keepLtr: '__HEBREW_UI_KEEP_LTR__' === 'on', applyId: '__HEBREW_UI_APPLY_ID__' };
        if (cfg.mode.indexOf('__') === 0) return; // unreplaced placeholder: stay off
        var electron = require('electron');
        if (process.contextIsolated === false) { claudeHebrewUi(cfg); return; }
        if (electron.contextBridge && typeof electron.contextBridge.executeInMainWorld === 'function') {
            electron.contextBridge.executeInMainWorld({ func: claudeHebrewUi, args: [cfg] });
        } else if (electron.webFrame) {
            electron.webFrame.executeJavaScript('(' + claudeHebrewUi.toString() + ')(' + JSON.stringify(cfg) + ')');
        }
    } catch (e) { try { console.error('[Claude Hebrew UI]', e); } catch (_) {} }
})();
