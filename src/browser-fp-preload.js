// Browser Fingerprint Preload
// Registered by browser-fp-main.js on the preview browser sessions only. Runs as
// a session preload (isolated world): it asks the main process for this page's
// configuration and hands the fix to the page's MAIN world before any page
// script runs. The main process also feeds the same function (between the
// FP-BEGIN/FP-END markers) to iframes and workers over the DevTools protocol.
//
// Rules the fix follows, because anti-bot scripts check exactly these:
// - A value is replaced only when Electron's own value is wrong (or missing);
//   a correct native value is never shadowed.
// - A replacement sits where Chrome defines the original (prototype or
//   instance), keeps its name, length and flags, and reads as native code.
// - Nothing new is visible on the page (no marker globals).
//
// Written by patch.ps1 to %ProgramData%\ClaudeRtlPatch\fp-preload.js (admin-only
// folder); the main process loads it only when its SHA-256 matches.
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1.
;(function () {
    'use strict';

    /*FP-BEGIN*/
    function claudeBrowserFp(cfg) {
        'use strict';
        try {
            // self.origin, not location: an about:blank frame or a worker carries
            // its creator's origin, and a site checks those realms too.
            var org = String(self.origin);
            if (!/^https?:\/\//.test(org)) return;
            var host = new URL(org).hostname.toLowerCase();
            var firstParty = ['claude.ai', 'claude.com', 'claude.app', 'claude.site',
                'claudeusercontent.com', 'claudemcpcontent.com',
                'anthropic.com', 'anthropic.dev', 'ant.dev'];
            for (var i = 0; i < firstParty.length; i++) {
                var d = firstParty[i];
                if (host === d || host.slice(-(d.length + 1)) === '.' + d) return;
            }
        } catch (_) { return; }
        cfg = cfg || {};
        var W = typeof window !== 'undefined' ? window : null;
        var G = W || self;
        // Once per realm. Electron's window.chrome has no loadTimes, so its presence
        // means the preload or the protocol layer got here first.
        if (W && W.chrome && typeof W.chrome.loadTimes === 'function') return;

        // ---- native-looking replacements ----------------------------------------
        var natives = new WeakMap();
        var origToString = Function.prototype.toString;
        // A function from another frame is shown by that frame's own toString (which
        // may be patched too), as Chrome would show it.
        function show(fn) {
            if (natives.has(fn)) return natives.get(fn);
            try {
                var own = Object.getPrototypeOf(fn);
                var ts = own && own !== Function.prototype && own.toString;
                if (typeof ts === 'function' && ts !== fakeToString) return ts.call(fn);
            } catch (_) {}
            return origToString.call(fn);
        }
        var fakeToString = ({ toString() { return typeof this === 'function' ? show(this) : origToString.call(this); } }).toString;
        function nat(fn, name) { natives.set(fn, 'function ' + (name ? name + '() ' : '() ') + '{ [native code] }'); return fn; }
        nat(fakeToString, 'toString');
        try { Object.defineProperty(Function.prototype, 'toString', { value: fakeToString, writable: true, enumerable: false, configurable: true }); } catch (_) {}

        // fix(nativeValue) runs after the native getter, so a wrong receiver still
        // throws "Illegal invocation" exactly as in Chrome.
        function replaceGetter(obj, prop, fix) {
            var d = obj && Object.getOwnPropertyDescriptor(obj, prop);
            if (!d || !d.get) return false;
            var orig = d.get;
            var g = Object.getOwnPropertyDescriptor({ get [prop]() { return fix.call(this, orig.call(this)); } }, prop).get;
            nat(g, 'get ' + prop);
            Object.defineProperty(obj, prop, { get: g, set: d.set, enumerable: d.enumerable, configurable: d.configurable });
            return true;
        }
        function replaceMethod(obj, prop, makeFn) {
            var d = obj && Object.getOwnPropertyDescriptor(obj, prop);
            if (!d || typeof d.value !== 'function') return false;
            var impl = makeFn(d.value);
            var f = ({ [prop]() { return impl.apply(this, arguments); } })[prop];
            try { Object.defineProperty(f, 'length', { value: d.value.length, configurable: true }); } catch (_) {}
            nat(f, prop);
            Object.defineProperty(obj, prop, { value: f, writable: d.writable, enumerable: d.enumerable, configurable: d.configurable });
            return true;
        }

        try {
            // 1. window.chrome: Chrome exposes loadTimes, csi and app; Electron does not.
            if (W && W.chrome) {
                var perf = W.performance;
                var nav = function () { try { return perf.getEntriesByType('navigation')[0] || {}; } catch (_) { return {}; } };
                var origin = function () { return (perf.timeOrigin || Date.now()) / 1000; };
                var paintAt = function () {
                    try { var p = perf.getEntriesByName('first-paint')[0]; return p ? origin() + p.startTime / 1000 : 0; } catch (_) { return 0; }
                };
                var loadTimes = [() => {
                    var n = nav(), o = origin(), proto = n.nextHopProtocol || 'http/1.1';
                    var spdy = proto === 'h2' || proto === 'h3';
                    return {
                        requestTime: o + (n.requestStart || 0) / 1000, startLoadTime: o + (n.startTime || 0) / 1000,
                        commitLoadTime: o + (n.responseStart || 0) / 1000,
                        finishDocumentLoadTime: n.domContentLoadedEventEnd ? o + n.domContentLoadedEventEnd / 1000 : 0,
                        finishLoadTime: n.loadEventEnd ? o + n.loadEventEnd / 1000 : 0,
                        firstPaintTime: paintAt(), firstPaintAfterLoadTime: 0,
                        navigationType: n.type === 'reload' ? 'Reload' : (n.type === 'back_forward' ? 'BackForward' : 'Other'),
                        wasFetchedViaSpdy: spdy, wasNpnNegotiated: spdy, npnNegotiatedProtocol: spdy ? proto : 'unknown',
                        wasAlternateProtocolAvailable: false, connectionInfo: proto
                    };
                }][0];
                var csi = [() => {
                    var n = nav(), o = perf.timeOrigin || Date.now();
                    return { startE: Math.round(o), onloadT: Math.round(o + (n.loadEventEnd || perf.now())), pageT: perf.now(), tran: 15 };
                }][0];
                W.chrome.loadTimes = nat(loadTimes, '');
                W.chrome.csi = nat(csi, '');
                if (!W.chrome.app) {
                    var appObj = {
                        isInstalled: false,
                        InstallState: { DISABLED: 'disabled', INSTALLED: 'installed', NOT_INSTALLED: 'not_installed' },
                        RunningState: { CANNOT_RUN: 'cannot_run', READY_TO_RUN: 'ready_to_run', RUNNING: 'running' },
                        getDetails() { return null; },
                        getIsInstalled() { return false; },
                        installState(cb) { if (typeof cb === 'function') cb('not_installed'); },
                        runningState() { return 'cannot_run'; }
                    };
                    ['getDetails', 'getIsInstalled', 'installState', 'runningState'].forEach(function (k) { nat(appObj[k], k); });
                    W.chrome.app = appObj;
                }
            }

            // 2. navigator.userAgentData: only when the protocol layer did not already
            //    make Chromium report the Google Chrome brand.
            var UAD = G.NavigatorUAData && G.NavigatorUAData.prototype;
            var nativeBrands = [];
            try { nativeBrands = G.navigator.userAgentData ? G.navigator.userAgentData.brands : []; } catch (_) {}
            var hasChrome = nativeBrands.some(function (b) { return b.brand === 'Google Chrome'; });
            if (UAD && cfg.brands && !hasChrome) {
                var copy = function (list) { return Object.freeze(list.map(function (b) { return { brand: b.brand, version: b.version }; })); };
                var brands = copy(cfg.brands);
                replaceGetter(UAD, 'brands', function () { return brands; });
                replaceMethod(UAD, 'getHighEntropyValues', function (orig) {
                    return function (hints) {
                        return orig.call(this, hints).then(function (v) {
                            v.brands = copy(cfg.brands);
                            if (v.fullVersionList && cfg.fullVersionList) v.fullVersionList = copy(cfg.fullVersionList);
                            return v;
                        });
                    };
                });
                replaceMethod(UAD, 'toJSON', function (orig) {
                    return function () { var v = orig.call(this); v.brands = copy(cfg.brands); return v; };
                });
            }

            // 3. navigator.languages: normally set natively per session; this only
            //    covers a realm where that did not take.
            if (cfg.languages && cfg.languages.length) {
                var current = [];
                try { current = Array.from(G.navigator.languages); } catch (_) {}
                if (current.join(',') !== cfg.languages.join(',')) {
                    var langs = Object.freeze(cfg.languages.slice());
                    var NavP = Object.getPrototypeOf(G.navigator);
                    replaceGetter(NavP, 'languages', function () { return langs; });
                    replaceGetter(NavP, 'language', function () { return langs[0]; });
                }
            }

            // 4. Permission states: Electron answers "denied" with no permission
            //    handler; Chrome's defaults are "prompt" or, for these, as listed.
            var CHROME_DEFAULT = {
                'clipboard-write': 'granted', 'background-sync': 'granted', 'background-fetch': 'granted',
                'accelerometer': 'granted', 'gyroscope': 'granted', 'magnetometer': 'granted',
                'screen-wake-lock': 'granted', 'storage-access': 'granted', 'payment-handler': 'granted',
                'keyboard-lock': 'granted', 'pointer-lock': 'granted', 'periodic-background-sync': 'denied'
            };
            var PermP = G.Permissions && G.Permissions.prototype;
            var StatusP = G.PermissionStatus && G.PermissionStatus.prototype;
            if (PermP && StatusP) {
                var forced = new WeakMap();
                replaceGetter(StatusP, 'state', function (v) { return forced.has(this) ? forced.get(this) : v; });
                replaceMethod(PermP, 'query', function (orig) {
                    return function (desc) {
                        return orig.call(this, desc).then(function (status) {
                            try {
                                var name = desc && desc.name;
                                if (status && status.state === 'denied') {
                                    var want = CHROME_DEFAULT[name] || 'prompt';
                                    if (want !== 'denied') forced.set(status, want);
                                }
                            } catch (_) {}
                            return status;
                        });
                    };
                });
            }

            // 5. Notification.permission: "default" before any decision, not "denied".
            if (G.Notification) {
                replaceGetter(G.Notification, 'permission', function (v) { return v === 'denied' ? 'default' : v; });
            }

            if (W) {
                var sc = cfg.screen || null;
                // 6. screen: Electron can report 0 while the pane is hidden or not laid
                //    out yet; then the real display's size stands in.
                if (sc && W.screen.width === 0 && W.Screen) {
                    ['width', 'height', 'availWidth', 'availHeight'].forEach(function (p) {
                        replaceGetter(W.Screen.prototype, p, function (v) { return v || sc[p] || 0; });
                    });
                }
                // 7. outerWidth / outerHeight: same, never below the viewport.
                if (W.outerWidth === 0 || W.outerHeight === 0) {
                    replaceGetter(W, 'outerWidth', function (v) {
                        return v > 0 ? v : Math.max(W.innerWidth, (sc && sc.availWidth) || W.innerWidth);
                    });
                    replaceGetter(W, 'outerHeight', function (v) {
                        if (v > 0) return v;
                        var avail = (sc && sc.availHeight) || (W.innerHeight + 85);
                        return Math.max(W.innerHeight, Math.min(avail, W.innerHeight + 85));
                    });
                }
                // 8. devicePixelRatio: 1 while not laid out; the display's real scale.
                if (sc && sc.scaleFactor && sc.scaleFactor !== 1 && W.devicePixelRatio === 1) {
                    replaceGetter(W, 'devicePixelRatio', function (v) { return v === 1 ? sc.scaleFactor : v; });
                }
                // 9. document.hasFocus: the pane is rarely focused while visible. Top
                //    frame only: an iframe is unfocused in Chrome too.
                if (W.Document && W === W.top) {
                    replaceMethod(W.Document.prototype, 'hasFocus', function (orig) {
                        return function () { return orig.call(this) || this.visibilityState === 'visible'; };
                    });
                }
            }
        } catch (e) { try { console.error('[Claude FP]', e); } catch (_) {} }
    }
    /*FP-END*/

    try {
        var electron = require('electron');
        var cfg = null;
        try { cfg = electron.ipcRenderer.sendSync('claude-browser-fp:config'); } catch (_) {}
        if (!cfg) return; // not a preview page the main process vouches for
        if (process.contextIsolated === false) { claudeBrowserFp(cfg); return; }
        if (electron.contextBridge && typeof electron.contextBridge.executeInMainWorld === 'function') {
            electron.contextBridge.executeInMainWorld({ func: claudeBrowserFp, args: [cfg] });
        } else if (electron.webFrame) {
            electron.webFrame.executeJavaScript('(' + claudeBrowserFp.toString() + ')(' + JSON.stringify(cfg) + ')');
        }
    } catch (e) { try { console.error('[Claude FP preload]', e); } catch (_) {} }
})();
