// Browser Fingerprint Renderer Patch
// Fixes client-side fingerprint signals in Claude Desktop's built-in browser
// (the preview browser) to match a real Chrome browser. This helps pass
// anti-bot checks (e.g. Cloudflare Turnstile) that fingerprint the browser.
//
// Optional feature: enabled via -FixBrowserFingerprint switch in patch.ps1.
// When disabled, the placeholder '__BROWSER_FP_ENABLED__' stays as-is and
// the guard at the top bails out immediately.
;(function(){
    'use strict';
    if (typeof document === 'undefined') return;
    var ENABLED = '__BROWSER_FP_ENABLED__';
    if (ENABLED.indexOf('__') === 0) return; // feature not enabled
    if (window.__claudeBrowserFpInit) return;
    window.__claudeBrowserFpInit = true;
    try {
        // --- 1. Fix window.chrome ---
        // Real Chrome exposes loadTimes, csi, app. Electron leaves it empty {}.
        if (window.chrome && !window.chrome.loadTimes) {
            var startTime = Date.now() / 1000;

            window.chrome.loadTimes = function() {
                return {
                    commitLoadTime: startTime,
                    connectionInfo: 'h2',
                    finishDocumentLoadTime: startTime + 0.1,
                    finishLoadTime: startTime + 0.2,
                    firstPaintAfterLoadTime: 0,
                    firstPaintTime: startTime + 0.05,
                    navigationType: 'Other',
                    npnNegotiatedProtocol: 'h2',
                    requestTime: startTime - 0.01,
                    startLoadTime: startTime,
                    wasAlternateProtocolAvailable: false,
                    wasFetchedViaSpdy: true,
                    wasNpnNegotiated: true
                };
            };

            window.chrome.csi = function() {
                return {
                    onloadT: startTime * 1000 + 200,
                    pageT: performance.now(),
                    startE: startTime * 1000,
                    tran: 15
                };
            };

            if (!window.chrome.app) {
                window.chrome.app = {
                    isInstalled: false,
                    InstallState: { DISABLED: 'disabled', INSTALLED: 'installed', NOT_INSTALLED: 'not_installed' },
                    RunningState: { CANNOT_RUN: 'cannot_run', READY_TO_RUN: 'ready_to_run', RUNNING: 'running' },
                    getDetails: function() { return null; },
                    getIsInstalled: function() { return false; },
                    installState: function(cb) { if (cb) cb('not_installed'); },
                    runningState: function() { return 'cannot_run'; }
                };
            }
        }

        // --- 2. Fix navigator.userAgentData.brands ---
        // Electron/Chromium reports only "Chromium" and "Not:A-Brand".
        // Real Chrome adds "Google Chrome". Override the entire object.
        if (navigator.userAgentData) {
            var origUAD = navigator.userAgentData;
            var chromeVer = '156';
            var ua = navigator.userAgent;
            var m = ua.match(/Chrome\/(\d+)/);
            if (m) chromeVer = m[1];

            var fullChromeVer = chromeVer + '.0.0.0';
            var m2 = ua.match(/Chrome\/([\d.]+)/);
            if (m2) fullChromeVer = m2[1];

            var fixedBrands = [
                { brand: 'Chromium', version: chromeVer },
                { brand: 'Not.A/Brand', version: '24' },
                { brand: 'Google Chrome', version: chromeVer }
            ];

            var fixedFullVersionList = [
                { brand: 'Chromium', version: fullChromeVer },
                { brand: 'Not.A/Brand', version: '24.0.0.0' },
                { brand: 'Google Chrome', version: fullChromeVer }
            ];

            var uadProxy = {
                get brands() { return fixedBrands; },
                get mobile() { return origUAD.mobile; },
                get platform() { return origUAD.platform; },
                getHighEntropyValues: function(hints) {
                    return origUAD.getHighEntropyValues(hints).then(function(vals) {
                        vals.brands = fixedBrands;
                        if (vals.fullVersionList) {
                            vals.fullVersionList = fixedFullVersionList;
                        }
                        return vals;
                    });
                },
                toJSON: function() {
                    return { brands: fixedBrands, mobile: origUAD.mobile, platform: origUAD.platform };
                }
            };

            try {
                Object.defineProperty(navigator, 'userAgentData', {
                    get: function() { return uadProxy; },
                    configurable: true
                });
            } catch(e) {}
        }

        // --- 3. Fix screen dimensions ---
        // Electron viewport emulation sets screen.width/height to 0.
        var screenOverrides = {
            width: 1920, height: 1080,
            availWidth: 1920, availHeight: 1032
        };

        try {
            if (screen.width === 0) {
                Object.keys(screenOverrides).forEach(function(prop) {
                    try {
                        Object.defineProperty(screen, prop, {
                            get: function() { return screenOverrides[prop]; },
                            configurable: true
                        });
                    } catch(e) {}
                });
            }
        } catch(e) {}

        // --- 4. Fix window.outerWidth / outerHeight ---
        // Electron sets these to 0 or equal to inner dims in viewport-emulated
        // webContents. In a real browser, outer > inner (window chrome adds ~177px).
        try {
            if (window.outerWidth === 0 || window.outerWidth === window.innerWidth) {
                Object.defineProperty(window, 'outerWidth', {
                    get: function() {
                        return screen.availWidth || window.innerWidth || 1280;
                    },
                    configurable: true
                });
            }
            if (window.outerHeight === 0 || window.outerHeight <= window.innerHeight) {
                Object.defineProperty(window, 'outerHeight', {
                    get: function() {
                        return screen.availHeight || ((window.innerHeight || 600) + 177);
                    },
                    configurable: true
                });
            }
        } catch(e) {}

        // --- 5. Fix devicePixelRatio ---
        // Electron viewport emulation forces DPR to 1. Most modern displays are 1.25-2.0.
        try {
            if (window.devicePixelRatio === 1) {
                var origScreenWidth = Object.getOwnPropertyDescriptor(Screen.prototype, 'width');
                var isEmulated = !origScreenWidth || screen.width === 0 ||
                    screen.width === screenOverrides.width;
                if (isEmulated) {
                    Object.defineProperty(window, 'devicePixelRatio', {
                        get: function() { return 1.5; },
                        configurable: true
                    });
                }
            }
        } catch(e) {}

        // --- 6. Fix navigator.permissions.query ---
        // Electron returns 'denied' for everything. Chrome returns 'prompt'.
        if (navigator.permissions && navigator.permissions.query) {
            var origQuery = navigator.permissions.query.bind(navigator.permissions);
            navigator.permissions.query = function(desc) {
                return origQuery(desc).then(function(result) {
                    if (result.state === 'denied') {
                        try {
                            Object.defineProperty(result, 'state', {
                                get: function() {
                                    if (desc.name === 'clipboard-write') return 'granted';
                                    return 'prompt';
                                },
                                configurable: true
                            });
                        } catch(e) {}
                    }
                    return result;
                });
            };
        }

        // --- 7. Fix Notification.permission ---
        // Electron: 'denied'. Chrome (no user action): 'default'.
        if (typeof Notification !== 'undefined') {
            try {
                Object.defineProperty(Notification, 'permission', {
                    get: function() { return 'default'; },
                    configurable: true
                });
            } catch(e) {}
        }

        // --- 8. Fix document.hasFocus() ---
        // The preview browser is often not focused. Override to return true.
        try {
            document.hasFocus = function() {
                return !document.hidden;
            };
        } catch(e) {}

        // --- 9. Fix navigator.languages ---
        // Electron: ["he","en-US"]. Chrome: ["he","en-US","en"].
        try {
            var langs = navigator.languages ? Array.from(navigator.languages) : ['en-US'];
            var last = langs[langs.length - 1];
            if (last && last.includes('-')) {
                var base = last.split('-')[0];
                if (langs.indexOf(base) === -1) {
                    langs.push(base);
                    Object.defineProperty(navigator, 'languages', {
                        get: function() { return Object.freeze(langs); },
                        configurable: true
                    });
                }
            }
        } catch(e) {}

    } catch (e) { try { console.error('[Claude Browser FP Renderer]', e); } catch (_) {} }
})();
