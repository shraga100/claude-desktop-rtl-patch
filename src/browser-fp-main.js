// Browser Fingerprint Main Process Patch
// Fixes the User-Agent, sec-ch-ua headers, accept-language, and permission
// defaults for the preview browser sessions (persist:launch-preview-*).
//
// Root cause: the app's UA cleanup function exists and works, but the condition
// that invokes it checks includes(" Electron/") which never matches because
// productName is "Claude" (UA has "Claude/" instead of "Electron/").
//
// Optional feature: enabled via -FixBrowserFingerprint switch in patch.ps1.
// When disabled this code is not injected at all.
;(function(){
    try {
        if (global.__claudeBrowserFpPatched) return;
        global.__claudeBrowserFpPatched = true;

        var electron = require('electron');
        var app = electron.app;

        function cleanUA(ua) {
            if (!ua) return ua;
            return ua
                .replace(/\s(?!(?:Mozilla|AppleWebKit|Chrome|Safari)\/)[^\s/()]+\/[^\s()]+/g, '')
                .replace(/\sMSIX$/, '');
        }

        function extractChromeVersion(ua) {
            var m = ua && ua.match(/Chrome\/(\d+)/);
            return m ? m[1] : '156';
        }

        var patchedSessions = new WeakSet();

        app.on('session-created', function(ses) {
            if (patchedSessions.has(ses)) return;
            patchedSessions.add(ses);

            var storagePath = ses.storagePath || '';
            if (!storagePath.includes('launch-preview')) return;

            var ua = ses.getUserAgent();
            if (!ua || (!ua.includes(' Claude/') && !ua.includes(' MSIX'))) return;

            var cleanedUA = cleanUA(ua);
            var chromeVer = extractChromeVersion(ua);
            ses.setUserAgent(cleanedUA);

            ses.webRequest.onBeforeSendHeaders(function(details, callback) {
                var headers = details.requestHeaders;

                if (headers['sec-ch-ua'] || headers['Sec-Ch-Ua']) {
                    var key = headers['sec-ch-ua'] ? 'sec-ch-ua' : 'Sec-Ch-Ua';
                    var val = headers[key];
                    if (val && !val.includes('Google Chrome')) {
                        headers[key] = '"Chromium";v="' + chromeVer +
                            '", "Not.A/Brand";v="24", "Google Chrome";v="' + chromeVer + '"';
                    }
                }

                var fvlKey = headers['sec-ch-ua-full-version-list'] ? 'sec-ch-ua-full-version-list' :
                             headers['Sec-Ch-Ua-Full-Version-List'] ? 'Sec-Ch-Ua-Full-Version-List' : null;
                if (fvlKey) {
                    var fvl = headers[fvlKey];
                    if (fvl && !fvl.includes('Google Chrome')) {
                        var fullVer = ua.match(/Chrome\/([\d.]+)/);
                        var fv = fullVer ? fullVer[1] : chromeVer + '.0.0.0';
                        headers[fvlKey] = '"Chromium";v="' + fv +
                            '", "Not.A/Brand";v="24.0.0.0", "Google Chrome";v="' + fv + '"';
                    }
                }

                var alKey = headers['accept-language'] ? 'accept-language' :
                            headers['Accept-Language'] ? 'Accept-Language' : null;
                if (alKey) {
                    var al = headers[alKey];
                    if (al && !/;q=/.test(al)) {
                        var langs = al.split(',').map(function(l) { return l.trim(); });
                        if (langs.length <= 2) {
                            headers[alKey] = langs[0] + ',en-US;q=0.9,en;q=0.8';
                        }
                    }
                }

                var uaKey = headers['user-agent'] ? 'user-agent' :
                            headers['User-Agent'] ? 'User-Agent' : null;
                if (uaKey && headers[uaKey]) {
                    var h = headers[uaKey];
                    if (h.includes(' Claude/') || h.includes(' MSIX')) {
                        headers[uaKey] = cleanUA(h);
                    }
                }

                callback({ requestHeaders: headers });
            });

            ses.setPermissionCheckHandler(function(webContents, permission, requestingOrigin, details) {
                return false;
            });

            ses.setPermissionRequestHandler(function(webContents, permission, callback) {
                callback(false);
            });
        });

    } catch (e) { try { console.error('[Claude Browser FP Main]', e); } catch (_) {} }
})();
