// Hebrew (or Arabic) interface (optional, -HebrewUi menu|auto; the language comes
// from -AssistLanguage or the patcher window: cfg.locale 'he' or 'ar').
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
        // The pure helpers shared with the Chrome extension (shared/hebrew-ui-core.js:
        // parseCatalogLocales, isBootstrapUrl, isReleasedList, addLocaleToFeatures,
        // findFeatures, rewriteBootstrapText, isProfileUrl, isLocaleOnlyUpdate,
        // profileWithLocale), inlined here by tools/build-payload.ps1. Inside this
        // function, because the function is serialized into the page.
        /*__HEBREW_UI_SHARED__*/

        // The interface language to unlock: 'he' (default) or 'ar'. Arabic has its own
        // full catalog too, is refused by the server the same way, and is RTL as well.
        var LOCALE = cfg && cfg.locale === 'ar' ? 'ar' : HEBREW_LOCALE;
        var LS_APPLIED = 'claude-rtl-patch:hebrew-ui-applied';
        var LS_PREV = 'claude-rtl-patch:hebrew-ui-prev';
        var LS_CHOICE = 'claude-rtl-patch:hebrew-ui-choice';
        var SPA_LOCALE = 'spa:locale';
        var SPA_SOURCE = 'spa:locale-source';

        // ---- pure helpers of this product (unit-tested) ---------------------------
        function normalizeMode(m) { return m === 'auto' || m === 'menu' ? m : 'off'; }

        // The language of a locale-only profile save (the language picker), or null.
        function localeOfUpdate(method, bodyText) {
            var m = String(method || '').toUpperCase();
            if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return null;
            var body;
            try { body = JSON.parse(bodyText); } catch (e) { return null; }
            if (!body || typeof body !== 'object' || Array.isArray(body)) return null;
            var keys = Object.keys(body);
            if (keys.length !== 1 || keys[0] !== 'locale' || typeof body.locale !== 'string') return null;
            return /^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,2}$/.test(body.locale) ? body.locale : null;
        }

        // localStorage writes before claude.ai's first-paint script picks a locale.
        // "auto" switches to Hebrew ONCE per activation (applyId; remembering the
        // previous choice); after that the user's own pick in the language menu is
        // respected, until the option is turned off and on again.
        //
        // LS_CHOICE is the last language the user picked while the patch ran (a save
        // from the picker, or that one "auto" switch). A Hebrew choice lives only in
        // spa:locale (the server refuses "he"), and a run without the patch -- the
        // first seconds or minutes after a Claude update, before the watcher patches
        // it again -- puts the account's language back there. So when the last pick
        // was Hebrew and spa:locale is not, Hebrew is put back; a user who picked
        // another language keeps it. Installs from before LS_CHOICE record a current
        // Hebrew choice the first time.
        function planLocaleStorage(mode, ls, applyId) {
            var id = applyId && String(applyId).indexOf('__') !== 0 ? String(applyId) : '1';
            var plan = { set: {}, remove: [] };
            function get(k) { return ls && typeof ls[k] === 'string' ? ls[k] : null; }
            if (mode !== 'auto' && mode !== 'menu') return plan;
            if (mode === 'auto' && get(LS_APPLIED) !== id) {
                plan.set[LS_PREV] = JSON.stringify({ locale: get(SPA_LOCALE), source: get(SPA_SOURCE) });
                plan.set[LS_APPLIED] = id;
                plan.set[LS_CHOICE] = LOCALE;
                plan.set[SPA_LOCALE] = LOCALE;
                plan.set[SPA_SOURCE] = 'user_choice';
                return plan;
            }
            var choice = get(LS_CHOICE);
            if (choice === null && get(SPA_LOCALE) === LOCALE) {
                plan.set[LS_CHOICE] = LOCALE;
            } else if (choice === LOCALE && get(SPA_LOCALE) !== LOCALE) {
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
            var H = ':root:lang(' + LOCALE + ') ';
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

        var api = {
            LOCALE: LOCALE, LS_APPLIED: LS_APPLIED, LS_PREV: LS_PREV, LS_CHOICE: LS_CHOICE, SPA_LOCALE: SPA_LOCALE, SPA_SOURCE: SPA_SOURCE,
            normalizeMode: normalizeMode, localeOfUpdate: localeOfUpdate, parseCatalogLocales: parseCatalogLocales, isBootstrapUrl: isBootstrapUrl,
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
                    'claude-rtl-patch:hebrew-ui-choice': lsGet(LS_CHOICE),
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
            return rewriteBootstrapText(text, { locale: LOCALE, catalogLocales: catalogs(), forceAccountLocale: lsGet(SPA_LOCALE) === LOCALE });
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
                            var body = text === null ? null : profileWithLocale(text, LOCALE);
                            return body === null ? refused
                                : new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
                        }).catch(keep);
                } catch (_) { return refused; }
            });
        }

        // A language the picker saved successfully becomes the user's last pick.
        function rememberPick(locale) {
            return function (res) {
                try { if (res && res.ok && store) store.setItem(LS_CHOICE, locale); } catch (_) {}
                return res;
            };
        }

        var wrapped = function fetch(input, init) {
            var picked = null;
            try {
                if (init && typeof init.body === 'string' && isProfileUrl(reqUrl(input), location.href)) {
                    picked = localeOfUpdate(reqMethod(input, init), init.body);
                }
                if (picked && isLocaleOnlyUpdate(reqMethod(input, init), init.body, LOCALE) && hebrewAvailable()) {
                    return answerLocaleUpdate(this, arguments, reqUrl(input), init).then(rememberPick(picked));
                }
            } catch (_) {}
            var p = nativeFetch.apply(this, arguments);
            try { if (picked) return p.then(rememberPick(picked)); } catch (_) {}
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
    // the function between the HEBREW-UI markers instead, with shared/ inlined.
    try {
        if (typeof window === 'undefined' || typeof require !== 'function') return;
        if (window.__claudeRtlHebrewUiPreload) return; // once per window, like the RTL payload
        window.__claudeRtlHebrewUiPreload = true;
        if (window.top !== window || location.hostname !== 'claude.ai') return;
        var cfg = { mode: '__HEBREW_UI_MODE__', locale: '__HEBREW_UI_LOCALE__', keepLtr: '__HEBREW_UI_KEEP_LTR__' === 'on', applyId: '__HEBREW_UI_APPLY_ID__' };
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
