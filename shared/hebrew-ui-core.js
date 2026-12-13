// hebrew-ui-core.js -- pure helpers for unlocking Claude's own Hebrew interface,
// shared by the Claude Desktop patch (src/hebrew-ui.js) and the Chrome extension
// (extension/src/main-world.js).
//
// claude.ai already ships Anthropic's own Hebrew UI catalog (/i18n/s/he.json); only
// the language picker leaves it out. The picker offers the base locales plus the
// GrowthBook "released" list that arrives in GET /edge-api/bootstrap/<org>/app_start.
// These helpers find that list and add "he" to it, and recognise the picker's request
// that saves the choice (PUT /api/account_profile {"locale":"he"}), which the server
// refuses. What each product does with them (modes, localStorage, answering that
// request) stays in its own wrapper: the two behave differently on purpose.
//
// Each build inlines this file at the __HEBREW_UI_SHARED__ marker of its wrapper,
// without the module.exports guard at the bottom (tools/shared-inline.cjs). In the
// Desktop patch the wrapper is a function that is serialized into the page's main
// world, so everything here must stay self-contained: no outside names.
// Keep it DOM-free and ASCII-only (see shared/rtl-core.js).
'use strict';

var HEBREW_LOCALE = 'he';
var BOOTSTRAP_PATH = /^\/edge-api\/bootstrap\/[^\/]+\/app_start$/;
var PROFILE_PATH = '/api/account_profile';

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
    } catch (e) { return false; }
}

// A "released locales" list always carries the base locales.
function isReleasedList(v) {
    if (!Array.isArray(v) || v.indexOf('en-US') < 0 || v.indexOf('de-DE') < 0) return false;
    for (var i = 0; i < v.length; i++) if (typeof v[i] !== 'string') return false;
    return true;
}

// Adds the locale to every "released" list of the GrowthBook features: defaultValue,
// rule force values and rule variations, so a targeting rule cannot hide it again, and
// `value`: since 2026-12 the bootstrap may carry features already evaluated, as
// { value, on, off, source, ruleId }, with no defaultValue or rules at all.
// Returns { found, changed }: how many lists there were, and how many it changed.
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
        visit(f.value);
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

// The GrowthBook features object of the bootstrap payload, or null.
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

// Rewrites the app_start bootstrap JSON text.
//   opts.locale              the locale to unlock (default "he")
//   opts.catalogLocales      locales the page has catalogs for; if given and the
//                            locale is not among them, nothing changes
//   opts.forceAccountLocale  also replace an explicit account locale (top-level
//                            `locale` string), so the browser's Hebrew choice wins
// Returns { text, changed, reason }; text is the original when nothing changed.
function rewriteBootstrapText(text, opts) {
    opts = opts || {};
    var locale = opts.locale || HEBREW_LOCALE;
    function same(reason) { return { text: text, changed: false, reason: reason }; }
    if (typeof text !== 'string' || text.indexOf('"released"') < 0) return same('no-released');
    if (Array.isArray(opts.catalogLocales) && opts.catalogLocales.indexOf(locale) < 0) return same('no-catalog');
    var payload;
    try { payload = JSON.parse(text); } catch (e) { return same('bad-json'); }
    var r = addLocaleToFeatures(findFeatures(payload), locale);
    if (!r.found) return same('no-feature');
    var localeChanged = false;
    if (opts.forceAccountLocale && typeof payload.locale === 'string' && payload.locale !== locale) {
        payload.locale = locale;
        localeChanged = true;
    }
    if (!r.changed && !localeChanged) return same('already');
    return { text: JSON.stringify(payload), changed: true, reason: 'ok' };
}

function isProfileUrl(url, base) {
    try {
        var u = new URL(String(url), base || 'https://claude.ai/');
        return u.hostname === 'claude.ai' && u.pathname === PROFILE_PATH;
    } catch (e) { return false; }
}

// True for a profile update that sets the locale to `locale` (default "he") and
// nothing else: the language picker's save request.
function isLocaleOnlyUpdate(method, bodyText, locale) {
    var m = String(method || '').toUpperCase();
    if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return false;
    var body;
    try { body = JSON.parse(bodyText); } catch (e) { return false; }
    if (!body || typeof body !== 'object' || Array.isArray(body)) return false;
    var keys = Object.keys(body);
    return keys.length === 1 && keys[0] === 'locale' && body.locale === (locale || HEBREW_LOCALE);
}

// The profile JSON with `locale` (default "he"), or null if it is not a JSON object.
function profileWithLocale(text, locale) {
    try {
        var p = JSON.parse(text);
        if (!p || typeof p !== 'object' || Array.isArray(p)) return null;
        p.locale = locale || HEBREW_LOCALE;
        return JSON.stringify(p);
    } catch (e) { return null; }
}

if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
        HEBREW_LOCALE: HEBREW_LOCALE,
        parseCatalogLocales: parseCatalogLocales,
        isBootstrapUrl: isBootstrapUrl,
        isReleasedList: isReleasedList,
        addLocaleToFeatures: addLocaleToFeatures,
        findFeatures: findFeatures,
        rewriteBootstrapText: rewriteBootstrapText,
        isProfileUrl: isProfileUrl,
        isLocaleOnlyUpdate: isLocaleOnlyUpdate,
        profileWithLocale: profileWithLocale
    };
}
