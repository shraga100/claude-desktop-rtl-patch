// Browser Fingerprint Main Process Patch
// Makes the built-in preview browser (the launch-preview-* sessions) look like a
// real Chrome of the same Chromium version, consistently in every place a site
// can look: the page, its iframes and workers, and the HTTP headers.
//
// Layers, from the most native to the fallback:
// 1. Session level (always): the reduced Chrome User-Agent and the language list,
//    via session.setUserAgent(ua, languages), so navigator.languages and
//    Accept-Language agree everywhere.
// 2. DevTools protocol (when possible): Emulation.setUserAgentOverride with full
//    userAgentMetadata, so Chromium itself reports the "Google Chrome" brand in
//    navigator.userAgentData, in sec-ch-ua headers (navigations included), in
//    iframes and in workers; plus the page fix script on every new document.
//    The app's browser tools own this tab's debugger: we never hold it while
//    they want it (see manageDebugger).
// 3. Header hook: corrects or adds the low-entropy sec-ch-ua headers when the
//    protocol layer is not active.
// 4. Session preload (fp-preload.js): renderer-side signals Chromium has no
//    switch for (window.chrome, permission states, screen fallbacks), applied
//    in the page's main world with native-looking functions.
//
// Scope rules (each one exists because the app relies on the opposite):
// - Only sessions the app creates through session.fromPartition() with a
//   launch-preview-* partition are touched; never the default session, whose
//   onBeforeSendHeaders handler adds the app's own headers to claude.ai requests.
// - Electron keeps ONE onBeforeSendHeaders listener per session, so the app's
//   listener is composed with ours instead of being replaced.
// - The preload is written by the elevated patch.ps1 into the admin-only
//   %ProgramData%\ClaudeRtlPatch and is loaded only if its SHA-256 matches the
//   value patch.ps1 splices in below.
//
// Optional feature: enabled via -FixBrowserFingerprint on in patch.ps1.
// When disabled this code is not injected at all.
;(function(){
    try {
        if (global.__claudeBrowserFpPatched) return;
        global.__claudeBrowserFpPatched = true;

        var fs = require('fs');
        var path = require('path');
        var crypto = require('crypto');
        var electron = require('electron');
        var app = electron.app;

        var DEBUG = process.env.CLAUDE_FP_DEBUG === '1';
        function fpLog(msg) {
            if (!DEBUG) return;
            try {
                fs.appendFileSync(path.join(app.getPath('userData'), 'fp-debug.log'),
                    new Date().toISOString() + ' ' + msg + '\n');
            } catch (_) {}
        }
        function noop() {}

        var FIRST_PARTY = ['claude.ai', 'claude.com', 'claude.app', 'claude.site',
            'claudeusercontent.com', 'claudemcpcontent.com',
            'anthropic.com', 'anthropic.dev', 'ant.dev'];

        // Hostname of an http(s) URL outside the app's own domains, else null.
        function externalHost(url) {
            try {
                var u = new URL(url);
                if (u.protocol !== 'http:' && u.protocol !== 'https:') return null;
                var h = u.hostname.toLowerCase();
                for (var i = 0; i < FIRST_PARTY.length; i++) {
                    var d = FIRST_PARTY[i];
                    if (h === d || h.slice(-(d.length + 1)) === '.' + d) return null;
                }
                return h;
            } catch (_) { return null; }
        }

        // Chrome sends client hints only to secure contexts (https, localhost).
        function secureContext(url) {
            try {
                var u = new URL(url);
                return u.protocol === 'https:' || u.protocol === 'wss:' ||
                    u.hostname === 'localhost' || u.hostname === '127.0.0.1' || u.hostname === '[::1]' ||
                    /\.localhost$/.test(u.hostname);
            } catch (_) { return false; }
        }

        function isPreviewPartition(name) {
            return typeof name === 'string' && name.replace(/^persist:/, '').indexOf('launch-preview-') === 0;
        }

        // ---- identity: what a real Chrome of this Chromium version reports --------
        var FULL_VERSION = String(process.versions.chrome || '156.0.0.0');
        var MAJOR = FULL_VERSION.split('.')[0];

        // Chromium's GREASE brand list (components/embedder_support/user_agent_utils.cc):
        // seeded by the major version, so a real Chrome 156 sends exactly this.
        function greasedBrands(major, full) {
            var seed = parseInt(major, 10) || 0;
            var chars = [' ', '(', ':', '-', '.', '/', ')', ';', '=', '?', '_'];
            var grease = 'Not' + chars[seed % chars.length] + 'A' + chars[(seed + 1) % chars.length] + 'Brand';
            var gv = ['8', '99', '24'][seed % 3];
            var orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
            var order = orders[seed % 6];
            function build(gVer, ver) {
                var list = [];
                list[order[0]] = { brand: grease, version: gVer };
                list[order[1]] = { brand: 'Chromium', version: ver };
                list[order[2]] = { brand: 'Google Chrome', version: ver };
                return list;
            }
            return { brands: build(gv, major), fullVersionList: build(gv + '.0.0.0', full) };
        }
        var BRANDS = greasedBrands(MAJOR, FULL_VERSION);

        function headerBrands(list) {
            return list.map(function(b) { return '"' + b.brand + '";v="' + b.version + '"'; }).join(', ');
        }

        // Chrome freezes the UA string's version to <major>.0.0.0 (UA reduction).
        function chromeUA(ua) {
            var base = ua || ('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/' + MAJOR + '.0.0.0 Safari/537.36');
            base = base.replace(/\s(?!(?:Mozilla|AppleWebKit|Chrome|Safari)\/)[^\s/()]+\/[^\s()]+/g, '').replace(/\sMSIX$/, '');
            return base.replace(/Chrome\/[\d.]+/, 'Chrome/' + MAJOR + '.0.0.0');
        }

        // Windows platform version as Chromium computes it (UniversalApiContract).
        var platformVersionCache = null;
        function platformVersion() {
            if (platformVersionCache) return platformVersionCache;
            platformVersionCache = '15.0.0';
            try {
                var out = require('child_process').execFileSync('reg', ['query',
                    'HKLM\\SOFTWARE\\Microsoft\\WindowsRuntime\\WellKnownContracts',
                    '/v', 'Windows.Foundation.UniversalApiContract'], { encoding: 'utf8', windowsHide: true, timeout: 3000 });
                var m = /0x([0-9a-f]+)/i.exec(out);
                if (m) { var v = parseInt(m[1], 16); platformVersionCache = (v >>> 16) + '.' + (v & 0xffff) + '.0'; }
            } catch (e) { fpLog('platform version unavailable: ' + e); }
            return platformVersionCache;
        }

        function uaMetadata() {
            return {
                brands: BRANDS.brands, fullVersionList: BRANDS.fullVersionList, fullVersion: FULL_VERSION,
                platform: 'Windows', platformVersion: platformVersion(),
                architecture: process.arch === 'arm64' ? 'arm' : 'x86',
                model: '', mobile: false, bitness: process.arch === 'ia32' ? '32' : '64', wow64: false,
                formFactors: ['Desktop']
            };
        }

        // The language list Electron itself gives every renderer (the app locale,
        // then the OS languages). Workers keep that native list even where no fix
        // reaches them, so the page, its frames, workers and Accept-Language all
        // use exactly this one.
        function languages() {
            var list = [];
            function add(t) {
                if (!t) return;
                t = String(t).replace(/_/g, '-');
                if (!list.some(function(x) { return x.toLowerCase() === t.toLowerCase(); })) list.push(t);
            }
            try { add(app.getLocale()); } catch (_) {}
            try { (app.getPreferredSystemLanguages ? app.getPreferredSystemLanguages() : []).forEach(add); } catch (_) {}
            return list.length ? list : ['en-US'];
        }

        var identity = null; // computed on first use (app is ready by then)
        function getIdentity(sessionUA) {
            if (!identity) {
                identity = { ua: chromeUA(sessionUA), langs: languages() };
                fpLog('identity: ' + identity.ua + ' | ' + identity.langs.join(','));
            }
            return identity;
        }

        function overrideParams() {
            return { userAgent: identity.ua, acceptLanguage: identity.langs.join(','), platform: 'Win32', userAgentMetadata: uaMetadata() };
        }

        // ---- page script: the preload's function, also handed to CDP ------------
        var PRELOAD_SHA256 = '__BROWSER_FP_PRELOAD_SHA256__';
        var preloadPath = null, pageFnSource = null;
        try {
            if (PRELOAD_SHA256.indexOf('__') !== 0 && process.env.ProgramData) {
                var p = path.join(process.env.ProgramData, 'ClaudeRtlPatch', 'fp-preload.js');
                var bytes = fs.readFileSync(p);
                if (crypto.createHash('sha256').update(bytes).digest('hex') === PRELOAD_SHA256) {
                    preloadPath = p;
                    var text = bytes.toString('utf8');
                    var a = text.indexOf('/*FP-BEGIN*/'), b = text.indexOf('/*FP-END*/');
                    if (a !== -1 && b > a) pageFnSource = text.slice(a + 12, b);
                } else fpLog('preload hash mismatch; renderer fix disabled');
            }
        } catch (e) { fpLog('preload unavailable: ' + (e && e.code || e)); }

        function screenConfig() {
            try {
                var d = electron.screen.getPrimaryDisplay();
                return { scaleFactor: d.scaleFactor, width: d.bounds.width, height: d.bounds.height,
                    availWidth: d.workArea.width, availHeight: d.workArea.height };
            } catch (_) { return null; }
        }

        function pageConfig() {
            return { brands: BRANDS.brands, fullVersionList: BRANDS.fullVersionList, languages: identity ? identity.langs : null,
                screen: screenConfig() };
        }

        function pageScript() {
            return pageFnSource ? '(function(){' + pageFnSource + '\nclaudeBrowserFp(' + JSON.stringify(pageConfig()) + ');})();' : null;
        }

        var previewSessions = new WeakSet();

        // The preload asks for its configuration; only preview pages get one.
        try {
            electron.ipcMain.on('claude-browser-fp:config', function(ev) {
                try {
                    var ses = ev.sender && ev.sender.session;
                    var url = ev.senderFrame ? ev.senderFrame.url : ev.sender.getURL();
                    ev.returnValue = ses && previewSessions.has(ses) && externalHost(url) ? pageConfig() : null;
                } catch (_) { ev.returnValue = null; }
            });
        } catch (e) { fpLog('ipc handler failed: ' + e); }

        // ---- headers ---------------------------------------------------------------
        function headerKey(headers, name) {
            var keys = Object.keys(headers);
            for (var i = 0; i < keys.length; i++) if (keys[i].toLowerCase() === name) return keys[i];
            return null;
        }

        function fixHeaders(headers, url) {
            var k = headerKey(headers, 'sec-ch-ua');
            if (k) {
                if (headers[k].indexOf('Google Chrome') === -1) headers[k] = headerBrands(BRANDS.brands);
            } else if (secureContext(url)) {
                headers['sec-ch-ua'] = headerBrands(BRANDS.brands);
                if (!headerKey(headers, 'sec-ch-ua-mobile')) headers['sec-ch-ua-mobile'] = '?0';
                if (!headerKey(headers, 'sec-ch-ua-platform')) headers['sec-ch-ua-platform'] = '"Windows"';
            }
            k = headerKey(headers, 'sec-ch-ua-full-version-list');
            if (k && headers[k].indexOf('Google Chrome') === -1) headers[k] = headerBrands(BRANDS.fullVersionList);
            k = headerKey(headers, 'user-agent');
            if (k && identity && /Electron\/|Claude\/| MSIX|Chrome\/\d+\.(?!0\.0\.0)/.test(headers[k])) headers[k] = identity.ua;
            return headers;
        }

        function escapeRe(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }

        // Chromium URL match pattern -> RegExp, or null when unsupported.
        function patternToRegExp(p) {
            if (p === '<all_urls>') return /^(?:https?|wss?|ftp|file):/i;
            var m = /^(\*|[a-z][a-z0-9+.-]*):\/\/([^/]*)(\/.*)?$/i.exec(p);
            if (!m) return null;
            var scheme = m[1] === '*' ? '(?:https?|wss?)' : escapeRe(m[1]);
            var host = m[2];
            var hostRe = host === '*' ? '[^/]*'
                : host.indexOf('*.') === 0 ? '(?:[^/]*\\.)?' + escapeRe(host.slice(2)) + '(?::\\d+)?'
                : escapeRe(host) + '(?::\\d+)?';
            var pathRe = (m[3] || '/').split('*').map(escapeRe).join('.*');
            return new RegExp('^' + scheme + '://' + hostRe + pathRe + '$', 'i');
        }

        function makeMatcher(filter) {
            var urls = (filter.urls || []).map(patternToRegExp);
            var excl = (filter.excludeUrls || []).map(patternToRegExp);
            if (urls.indexOf(null) !== -1 || excl.indexOf(null) !== -1) return null;
            var types = filter.types && filter.types.length ? filter.types : null;
            return function(d) {
                if (types && types.indexOf(d.resourceType) === -1) return false;
                if (urls.length && !urls.some(function(r) { return r.test(d.url); })) return false;
                return !excl.some(function(r) { return r.test(d.url); });
            };
        }

        // Owns the session's single onBeforeSendHeaders slot: the app's listener
        // (with its own filter) runs first, then our header fixes on its result.
        function hookBeforeSendHeaders(ses) {
            var wr = ses.webRequest;
            if (!wr || typeof wr.onBeforeSendHeaders !== 'function') return;
            var orig = wr.onBeforeSendHeaders.bind(wr);
            var appListener = null, appMatch = null;

            function register() {
                orig(function(details, callback) {
                    function finish(res) {
                        var out = res || {};
                        if (out.cancel || out.redirectURL || !externalHost(details.url)) { callback(out); return; }
                        var base = out.requestHeaders || details.requestHeaders || {};
                        var headers = fixHeaders(Object.assign({}, base), details.url);
                        callback(Object.assign({}, out, { requestHeaders: headers }));
                    }
                    if (appListener && (!appMatch || appMatch(details))) {
                        try { appListener(details, finish); } catch (e) { fpLog('app listener threw: ' + e); finish(null); }
                    } else {
                        finish(null);
                    }
                });
            }

            wr.onBeforeSendHeaders = function(a, b) {
                var filter = (typeof a === 'function' || a == null) ? null : a;
                var listener = typeof a === 'function' ? a : (typeof b === 'function' ? b : null);
                var matcher = null;
                if (filter && listener) {
                    matcher = makeMatcher(filter);
                    if (!matcher) {
                        fpLog('unsupported webRequest filter; app listener takes over');
                        return orig.apply(null, arguments);
                    }
                }
                appListener = listener;
                appMatch = matcher;
                register();
            };
            register();
        }

        // ---- DevTools protocol ----------------------------------------------------
        // The app's browser tools attach this tab's debugger themselves and, when it
        // is already attached, skip part of their own setup. So: we attach only while
        // nobody else holds it, report "not attached" while we do, step aside the
        // moment the app attaches (then apply the override through its session), and
        // turn the app's own "clear the user agent override" into our desktop one.
        var managed = new WeakSet();
        function withTimeout(p, ms) {
            return Promise.race([p, new Promise(function(r) { setTimeout(r, ms); })]);
        }
        function manageDebugger(wc) {
            var dbg;
            try { dbg = wc.debugger; } catch (_) { return; }
            if (!dbg || managed.has(dbg)) return;
            managed.add(dbg);

            var realAttach = dbg.attach.bind(dbg);
            var realDetach = dbg.detach.bind(dbg);
            var realIsAttached = dbg.isAttached.bind(dbg);
            var realSend = dbg.sendCommand.bind(dbg);
            var ours = false;
            var parked = false; // the app detached us on purpose for this page

            function send(method, params, sessionId) {
                try { return Promise.resolve(realSend(method, params || {}, sessionId)).catch(function(e) { fpLog(method + ' failed: ' + (e && e.message || e)); }); }
                catch (e) { fpLog(method + ' threw: ' + e); return Promise.resolve(); }
            }

            // Override + page script for one target (the tab itself or a child).
            function prepare(sessionId, type) {
                var jobs = [], src = pageScript();
                if (type === 'worker' || type === 'shared_worker' || type === 'service_worker') {
                    // A worker has no "new document": it runs the fix once, before its
                    // own script when it is still waiting for us.
                    jobs.push(send('Network.setUserAgentOverride', overrideParams(), sessionId));
                    if (src) jobs.push(send('Runtime.evaluate', { expression: src }, sessionId));
                } else {
                    jobs.push(send('Emulation.setUserAgentOverride', overrideParams(), sessionId));
                    if (src) jobs.push(send('Page.addScriptToEvaluateOnNewDocument', { source: src }, sessionId));
                }
                return Promise.all(jobs);
            }

            var attempts = [];
            function ourAttach() {
                if (parked || ours || wc.isDestroyed() || realIsAttached()) return;
                var url = wc.getURL();
                if (url && url !== 'about:blank' && !externalHost(url)) return;
                // Something keeps detaching us (e.g. DevTools): stop trying for a while.
                var now = Date.now();
                attempts = attempts.filter(function(t) { return now - t < 10000; });
                if (attempts.length >= 3) { fpLog('debugger: giving up on ' + wc.id + ' for now'); return; }
                attempts.push(now);
                try { realAttach('1.3'); } catch (e) { fpLog('attach failed: ' + e); return; }
                ours = true;
                prepare(undefined, 'page');
                send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
                fpLog('debugger: ours on ' + wc.id);
            }

            function stepAside() {
                if (!ours) return;
                ours = false;
                try { realDetach(); } catch (_) {}
            }

            dbg.on('message', function(ev, method, params, sessionId) {
                if (method !== 'Target.attachedToTarget' || !params || !params.sessionId) return;
                var child = params.sessionId, type = params.targetInfo && params.targetInfo.type;
                if (!ours) { prepare(child, type); return; } // the app's session: best effort
                var resume = function() { send('Runtime.runIfWaitingForDebugger', {}, child); };
                var nested = type === 'iframe' || type === 'page'
                    ? send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true }, child) : null;
                // A paused child must never stay paused: resume after 1s at the latest.
                withTimeout(Promise.all([prepare(child, type), nested]), 1000).then(resume, resume);
            });
            dbg.on('detach', function() {
                if (ours) { ours = false; setTimeout(ourAttach, 0); }
            });

            dbg.isAttached = function() { return ours ? false : realIsAttached(); };
            dbg.attach = function(version) {
                stepAside();
                var r = realAttach(version);
                parked = false;
                prepare(undefined, 'page');
                fpLog('debugger: app attached on ' + wc.id);
                return r;
            };
            dbg.detach = function() {
                if (ours) { stepAside(); parked = true; return; } // the app's "not on this page"
                var r = realDetach();
                setTimeout(ourAttach, 0);
                return r;
            };
            dbg.sendCommand = function(method, params) {
                var args = Array.prototype.slice.call(arguments);
                if (method === 'Emulation.setUserAgentOverride' && params && params.userAgent === '' && identity) {
                    args[1] = overrideParams(); // the app clears mobile emulation: back to desktop Chrome
                }
                return realSend.apply(null, args);
            };

            wc.on('did-start-navigation', function(navEv, legacyUrl, legacyInPlace, legacyIsMain) {
                var isMain = navEv && typeof navEv.isMainFrame === 'boolean' ? navEv.isMainFrame : legacyIsMain;
                if (!isMain) return;
                var url = (navEv && navEv.url) || legacyUrl;
                if (externalHost(url)) { parked = false; ourAttach(); }
                else if (ours && /^https?:/i.test(url)) stepAside(); // the app's own pages: hands off
            });
            setTimeout(ourAttach, 0);
        }

        // ---- wiring --------------------------------------------------------------
        function markPreview(ses, partition) {
            if (!ses || previewSessions.has(ses)) return;
            previewSessions.add(ses);
            var id = getIdentity(ses.getUserAgent());
            ses.setUserAgent(id.ua, id.langs.join(','));
            hookBeforeSendHeaders(ses);
            if (preloadPath) {
                try {
                    if (typeof ses.registerPreloadScript === 'function') {
                        ses.registerPreloadScript({ type: 'frame', id: 'claude-browser-fp', filePath: preloadPath });
                    } else if (typeof ses.setPreloads === 'function') {
                        ses.setPreloads(ses.getPreloads().concat([preloadPath]));
                    }
                } catch (e) { fpLog('preload registration failed: ' + e); }
            }
            fpLog('patched preview session ' + partition + ' (preload: ' + !!preloadPath + ')');
        }

        // The app creates every preview session through fromPartition(); wrapping it
        // marks the session before the app installs its own handlers on it.
        var sessionModule = electron.session;
        var origFromPartition = sessionModule.fromPartition;
        sessionModule.fromPartition = function(partition) {
            var ses = origFromPartition.apply(this, arguments);
            if (isPreviewPartition(partition)) {
                try { markPreview(ses, partition); } catch (e) { fpLog('markPreview failed: ' + e); }
            }
            return ses;
        };

        app.on('web-contents-created', function(ev, wc) {
            var ses;
            try { ses = wc.session; } catch (_) { return; }
            if (!ses || !previewSessions.has(ses)) return;
            try { if (identity && wc.getUserAgent() !== identity.ua) wc.setUserAgent(identity.ua); } catch (_) {}
            try { manageDebugger(wc); } catch (e) { fpLog('manageDebugger failed: ' + e); }
        });

        fpLog('browser fingerprint fix loaded (preload: ' + !!preloadPath + ', page script: ' + !!pageFnSource + ')');
    } catch (e) { try { console.error('[Claude Browser FP Main]', e); } catch (_) {} }
})();
