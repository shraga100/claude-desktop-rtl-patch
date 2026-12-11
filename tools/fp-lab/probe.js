// fp-lab collector: everything a page script can read about the browser, plus the
// consistency checks anti-bot scripts use to spot a spoofed one. Posts the result
// to /collect; the server stores it next to the request headers.
(async function () {
  'use strict';
  var RUN = window.FP_RUN;
  var out = { collectedAt: new Date().toISOString(), href: location.href };
  var statusEl = document.getElementById('status');

  function safe(fn) { try { var v = fn(); return v === undefined ? '(undefined)' : v; } catch (e) { return 'ERROR: ' + (e && e.message || e); } }
  async function safeA(fn) { try { var v = await fn(); return v === undefined ? '(undefined)' : v; } catch (e) { return 'ERROR: ' + (e && e.message || e); } }
  function withTimeout(p, ms) { return Promise.race([p, new Promise(function (r) { setTimeout(function () { r('TIMEOUT'); }, ms); })]); }
  async function sha(str) {
    var buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(str));
    return Array.from(new Uint8Array(buf)).map(function (b) { return b.toString(16).padStart(2, '0'); }).join('').slice(0, 32);
  }

  // ---- navigator -------------------------------------------------------------
  var n = navigator;
  out.navigator = {
    userAgent: safe(function () { return n.userAgent; }),
    appVersion: safe(function () { return n.appVersion; }),
    appName: safe(function () { return n.appName; }),
    appCodeName: safe(function () { return n.appCodeName; }),
    platform: safe(function () { return n.platform; }),
    vendor: safe(function () { return n.vendor; }),
    vendorSub: safe(function () { return n.vendorSub; }),
    product: safe(function () { return n.product; }),
    productSub: safe(function () { return n.productSub; }),
    language: safe(function () { return n.language; }),
    languages: safe(function () { return Array.from(n.languages); }),
    hardwareConcurrency: safe(function () { return n.hardwareConcurrency; }),
    deviceMemory: safe(function () { return n.deviceMemory; }),
    maxTouchPoints: safe(function () { return n.maxTouchPoints; }),
    cookieEnabled: safe(function () { return n.cookieEnabled; }),
    doNotTrack: safe(function () { return n.doNotTrack; }),
    globalPrivacyControl: safe(function () { return n.globalPrivacyControl; }),
    webdriver: safe(function () { return n.webdriver; }),
    pdfViewerEnabled: safe(function () { return n.pdfViewerEnabled; }),
    onLine: safe(function () { return n.onLine; }),
    javaEnabled: safe(function () { return n.javaEnabled(); }),
    plugins: safe(function () { return Array.from(n.plugins).map(function (p) { return { name: p.name, filename: p.filename, description: p.description, mimes: Array.from(p).map(function (m) { return m.type; }) }; }); }),
    mimeTypes: safe(function () { return Array.from(n.mimeTypes).map(function (m) { return m.type + ' (' + m.suffixes + ')'; }); }),
    connection: safe(function () { var c = n.connection; return c ? { effectiveType: c.effectiveType, rtt: c.rtt, downlink: c.downlink, saveData: c.saveData, type: c.type } : null; }),
    apis: safe(function () {
      return ['bluetooth', 'usb', 'hid', 'serial', 'xr', 'gpu', 'share', 'canShare', 'contacts', 'wakeLock', 'getBattery',
        'presentation', 'credentials', 'scheduling', 'ink', 'windowControlsOverlay', 'keyboard', 'locks', 'mediaSession',
        'storage', 'storageBuckets', 'clipboard', 'managed', 'login', 'userActivation', 'virtualKeyboard', 'setAppBadge',
        'getInstalledRelatedApps', 'requestMIDIAccess', 'requestMediaKeySystemAccess', 'registerProtocolHandler',
        'getGamepads', 'vibrate', 'sendBeacon', 'serviceWorker', 'mediaCapabilities', 'mediaDevices', 'permissions', 'geolocation',
        'deprecatedRunAdAuctionEnforcesKAnonymity', 'runAdAuction', 'joinAdInterestGroup', 'protectedAudience']
        .filter(function (k) { return k in n; });
    })
  };
  if (n.userAgentData) {
    out.navigator.userAgentData = {
      brands: safe(function () { return n.userAgentData.brands; }),
      mobile: safe(function () { return n.userAgentData.mobile; }),
      platform: safe(function () { return n.userAgentData.platform; }),
      toJSON: safe(function () { return n.userAgentData.toJSON(); }),
      highEntropy: await safeA(function () {
        return n.userAgentData.getHighEntropyValues(['architecture', 'bitness', 'brands', 'formFactors', 'fullVersionList',
          'mobile', 'model', 'platform', 'platformVersion', 'uaFullVersion', 'wow64']);
      })
    };
  } else { out.navigator.userAgentData = null; }

  // ---- what is patched, and how it looks ------------------------------------
  function describe(obj, prop) {
    var owner = obj, depth = 0, d;
    while (owner && !(d = Object.getOwnPropertyDescriptor(owner, prop))) { owner = Object.getPrototypeOf(owner); depth++; }
    if (!d) return 'missing';
    var fn = d.get || d.value;
    var src = typeof fn === 'function' ? safe(function () { return Function.prototype.toString.call(fn); }) : null;
    return {
      definedOn: depth === 0 ? 'instance' : (owner && owner.constructor ? owner.constructor.name + '.prototype' : 'depth ' + depth),
      kind: d.get ? 'getter' : (typeof d.value === 'function' ? 'function' : 'value'),
      native: src ? /\{\s*\[native code\]\s*\}$/.test(src) : null,
      name: typeof fn === 'function' ? fn.name : null,
      length: typeof fn === 'function' ? fn.length : null,
      src: src && !/\[native code\]/.test(src) ? String(src).slice(0, 160) : undefined,
      enumerable: d.enumerable, configurable: d.configurable
    };
  }
  out.integrity = {
    navigatorOwnProps: Object.getOwnPropertyNames(n),
    navigator: {},
    screen: {},
    window: {},
    other: {}
  };
  ['userAgent', 'appVersion', 'platform', 'languages', 'language', 'userAgentData', 'hardwareConcurrency', 'deviceMemory',
   'webdriver', 'plugins', 'mimeTypes', 'permissions', 'vendor', 'maxTouchPoints', 'pdfViewerEnabled']
    .forEach(function (p) { out.integrity.navigator[p] = describe(n, p); });
  ['width', 'height', 'availWidth', 'availHeight', 'colorDepth', 'pixelDepth', 'availLeft', 'availTop']
    .forEach(function (p) { out.integrity.screen[p] = describe(screen, p); });
  ['outerWidth', 'outerHeight', 'innerWidth', 'innerHeight', 'devicePixelRatio', 'screenX', 'screenY', 'chrome']
    .forEach(function (p) { out.integrity.window[p] = describe(window, p); });
  out.integrity.other = {
    'permissions.query': n.permissions ? describe(n.permissions, 'query') : null,
    'document.hasFocus': describe(document, 'hasFocus'),
    'Notification.permission': typeof Notification !== 'undefined' ? describe(Notification, 'permission') : null,
    'userAgentData.brands': n.userAgentData ? describe(n.userAgentData, 'brands') : null,
    'userAgentData.getHighEntropyValues': n.userAgentData ? describe(n.userAgentData, 'getHighEntropyValues') : null,
    'chrome.loadTimes': window.chrome && window.chrome.loadTimes ? describe(window.chrome, 'loadTimes') : null,
    'chrome.csi': window.chrome && window.chrome.csi ? describe(window.chrome, 'csi') : null,
    'Function.prototype.toString': describe(Function.prototype, 'toString'),
    toStringOfToString: safe(function () { return Function.prototype.toString.call(Function.prototype.toString); }),
    userAgentDataProto: n.userAgentData ? safe(function () { return Object.prototype.toString.call(n.userAgentData) + ' / ' + Object.getPrototypeOf(n.userAgentData).constructor.name; }) : null,
    userAgentDataIsProxyLike: n.userAgentData ? safe(function () { return Object.getPrototypeOf(n.userAgentData) === (window.NavigatorUAData && NavigatorUAData.prototype); }) : null
  };

  // ---- window.chrome and Electron leaks --------------------------------------
  out.chrome = safe(function () {
    var c = window.chrome;
    if (!c) return null;
    var r = { keys: Object.keys(c).sort(), ownNames: Object.getOwnPropertyNames(c).sort() };
    ['loadTimes', 'csi', 'app', 'runtime', 'webstore'].forEach(function (k) { r[k] = typeof c[k]; });
    if (c.app) r.appKeys = Object.keys(c.app).sort();
    if (c.app && typeof c.app.getDetails === 'function') r.appGetDetails = safe(function () { return c.app.getDetails(); });
    if (c.app) r.appIsInstalled = safe(function () { return c.app.isInstalled; });
    if (typeof c.loadTimes === 'function') r.loadTimesKeys = safe(function () { return Object.keys(c.loadTimes()).sort(); });
    if (typeof c.csi === 'function') r.csiKeys = safe(function () { return Object.keys(c.csi()).sort(); });
    if (c.runtime) r.runtimeKeys = Object.keys(c.runtime).sort();
    return r;
  });
  out.electronLeaks = {
    process: typeof window.process, require: typeof window.require, module: typeof window.module,
    global: typeof window.global, Buffer: typeof window.Buffer, electron: typeof window.electron,
    ipcRenderer: typeof window.ipcRenderer, uaHasElectron: /Electron/i.test(n.userAgent),
    uaHasClaude: /Claude/i.test(n.userAgent),
    suspiciousGlobals: Object.getOwnPropertyNames(window).filter(function (k) { return /^(__|cdc_|\$cdc|_selenium|webdriver|domAutomation|electron|claude)/i.test(k); })
  };

  // ---- screen / window / document ---------------------------------------------
  out.screen = safe(function () {
    return { width: screen.width, height: screen.height, availWidth: screen.availWidth, availHeight: screen.availHeight,
      availLeft: screen.availLeft, availTop: screen.availTop, colorDepth: screen.colorDepth, pixelDepth: screen.pixelDepth,
      orientation: screen.orientation && screen.orientation.type, isExtended: screen.isExtended };
  });
  out.window = safe(function () {
    return { innerWidth: innerWidth, innerHeight: innerHeight, outerWidth: outerWidth, outerHeight: outerHeight,
      screenX: screenX, screenY: screenY, devicePixelRatio: devicePixelRatio,
      visualViewportScale: window.visualViewport && visualViewport.scale,
      historyLength: history.length, isSecureContext: isSecureContext, crossOriginIsolated: crossOriginIsolated,
      frameElement: window.frameElement === null ? null : 'set', top: window.top === window,
      openerType: typeof window.opener, nameLen: window.name.length };
  });
  out.document = safe(function () {
    return { hasFocus: document.hasFocus(), visibilityState: document.visibilityState, hidden: document.hidden,
      referrer: document.referrer, characterSet: document.characterSet, compatMode: document.compatMode,
      cookie: document.cookie.replace(/fp_run=[\w-]+/, 'fp_run=<id>'), wasDiscarded: document.wasDiscarded,
      prerendering: document.prerendering };
  });
  out.media = safe(function () {
    var q = {};
    ['(prefers-color-scheme: dark)', '(prefers-reduced-motion: reduce)', '(prefers-contrast: more)', '(forced-colors: active)',
     '(pointer: fine)', '(pointer: coarse)', '(any-pointer: coarse)', '(hover: hover)', '(any-hover: hover)',
     '(display-mode: browser)', '(display-mode: standalone)', '(color-gamut: srgb)', '(color-gamut: p3)', '(dynamic-range: high)',
     '(inverted-colors: inverted)', '(prefers-reduced-transparency: reduce)', '(scripting: enabled)', '(update: fast)']
      .forEach(function (m) { q[m] = matchMedia(m).matches; });
    return q;
  });

  // ---- locale / time ------------------------------------------------------------
  out.intl = safe(function () {
    var o = Intl.DateTimeFormat().resolvedOptions();
    var d = new Date(2026, 11, 11, 15, 5, 9);
    return { dateTime: o, timezoneOffset: new Date().getTimezoneOffset(),
      numberLocale: Intl.NumberFormat().resolvedOptions().locale, collator: Intl.Collator().resolvedOptions().locale,
      sampleDate: d.toLocaleString(), sampleNumber: (1234567.891).toLocaleString(), dateToString: d.toString() };
  });

  // ---- permissions / notifications -------------------------------------------------
  out.permissions = {};
  if (n.permissions) {
    var names = ['geolocation', 'notifications', 'push', 'camera', 'microphone', 'clipboard-read', 'clipboard-write',
      'persistent-storage', 'midi', 'background-sync', 'background-fetch', 'accelerometer', 'gyroscope', 'magnetometer',
      'ambient-light-sensor', 'screen-wake-lock', 'local-fonts', 'storage-access', 'top-level-storage-access',
      'window-management', 'idle-detection', 'payment-handler', 'periodic-background-sync', 'display-capture',
      'nfc', 'system-wake-lock', 'speaker-selection', 'captured-surface-control', 'keyboard-lock', 'pointer-lock'];
    for (var i = 0; i < names.length; i++) {
      out.permissions[names[i]] = await safeA(function () {
        var nm = names[i];
        return n.permissions.query(nm === 'push' ? { name: nm, userVisibleOnly: true } : { name: nm }).then(function (s) { return s.state; });
      });
    }
  }
  out.notification = safe(function () { return typeof Notification === 'undefined' ? null : { permission: Notification.permission, maxActions: Notification.maxActions }; });

  // ---- rendering: canvas / webgl / audio / fonts -----------------------------------
  out.canvas = await safeA(async function () {
    var c = document.createElement('canvas'); c.width = 280; c.height = 60;
    var x = c.getContext('2d');
    x.textBaseline = 'top'; x.font = '16px Arial'; x.fillStyle = '#f60'; x.fillRect(100, 1, 62, 20);
    x.fillStyle = '#069'; x.fillText('fp-lab שלום 😃 Cwm fjord', 2, 15);
    x.fillStyle = 'rgba(102, 204, 0, 0.7)'; x.fillText('fp-lab שלום 😃 Cwm fjord', 4, 17);
    x.globalCompositeOperation = 'multiply'; x.fillStyle = 'rgb(255,0,255)'; x.beginPath(); x.arc(50, 50, 50, 0, Math.PI * 2); x.fill();
    var url = c.toDataURL();
    var again = c.toDataURL();
    return { hash: await sha(url), stableAcrossReads: url === again, length: url.length };
  });
  out.webgl = safe(function () {
    function info(type) {
      var c = document.createElement('canvas'); var g = c.getContext(type);
      if (!g) return null;
      var dbg = g.getExtension('WEBGL_debug_renderer_info');
      var r = { vendor: g.getParameter(g.VENDOR), renderer: g.getParameter(g.RENDERER), version: g.getParameter(g.VERSION),
        shadingLanguage: g.getParameter(g.SHADING_LANGUAGE_VERSION),
        unmaskedVendor: dbg ? g.getParameter(dbg.UNMASKED_VENDOR_WEBGL) : null,
        unmaskedRenderer: dbg ? g.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : null,
        maxTextureSize: g.getParameter(g.MAX_TEXTURE_SIZE), maxViewportDims: Array.from(g.getParameter(g.MAX_VIEWPORT_DIMS)),
        maxRenderbufferSize: g.getParameter(g.MAX_RENDERBUFFER_SIZE), maxVertexAttribs: g.getParameter(g.MAX_VERTEX_ATTRIBS),
        aliasedLineWidthRange: Array.from(g.getParameter(g.ALIASED_LINE_WIDTH_RANGE)),
        antialias: g.getContextAttributes().antialias,
        extensions: (g.getSupportedExtensions() || []).slice().sort() };
      return r;
    }
    return { webgl: info('webgl'), webgl2: info('webgl2') };
  });
  out.webgpu = await safeA(async function () {
    if (!n.gpu) return null;
    var a = await withTimeout(n.gpu.requestAdapter(), 3000);
    if (!a || a === 'TIMEOUT') return a;
    var i = a.info || {};
    return { vendor: i.vendor, architecture: i.architecture, device: i.device, description: i.description,
      features: Array.from(a.features || []).sort(), fallback: a.isFallbackAdapter };
  });
  out.audio = await safeA(async function () {
    var Ctx = window.OfflineAudioContext || window.webkitOfflineAudioContext;
    var ctx = new Ctx(1, 44100, 44100);
    var osc = ctx.createOscillator(); osc.type = 'triangle'; osc.frequency.value = 10000;
    var comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -50; comp.knee.value = 40; comp.ratio.value = 12; comp.attack.value = 0; comp.release.value = 0.25;
    osc.connect(comp); comp.connect(ctx.destination); osc.start(0);
    var buf = await ctx.startRendering();
    var data = buf.getChannelData(0), sum = 0;
    for (var k = 4500; k < 5000; k++) sum += Math.abs(data[k]);
    var live = window.AudioContext ? new AudioContext() : null;
    var r = { offlineSum: sum, sampleRate: live && live.sampleRate, baseLatency: live && live.baseLatency,
      maxChannels: live && live.destination.maxChannelCount, state: live && live.state };
    if (live) live.close();
    return r;
  });
  out.fonts = safe(function () {
    var list = ['Arial', 'Arial Black', 'Calibri', 'Cambria', 'Candara', 'Comic Sans MS', 'Consolas', 'Constantia', 'Corbel',
      'Courier New', 'David', 'Ebrima', 'Franklin Gothic Medium', 'Gabriola', 'Gadugi', 'Georgia', 'Heebo', 'Impact',
      'Ink Free', 'Javanese Text', 'Leelawadee UI', 'Lucida Console', 'Lucida Sans Unicode', 'Malgun Gothic', 'Marlett',
      'Microsoft Himalaya', 'Microsoft JhengHei', 'Microsoft Sans Serif', 'Microsoft YaHei', 'Miriam', 'MS Gothic',
      'Myanmar Text', 'Narkisim', 'Nirmala UI', 'Palatino Linotype', 'Rubik', 'Assistant', 'Segoe Print', 'Segoe Script',
      'Segoe UI', 'Segoe UI Emoji', 'Segoe UI Variable', 'SimSun', 'Sitka Text', 'Sylfaen', 'Symbol', 'Tahoma',
      'Times New Roman', 'Trebuchet MS', 'Vazirmatn', 'Verdana', 'Webdings', 'Wingdings', 'Yu Gothic', 'Noto Sans', 'Roboto'];
    var span = document.createElement('span');
    span.style.cssText = 'position:absolute;left:-9999px;font-size:72px;visibility:hidden';
    span.textContent = 'mmmmmmmmmmlli אבג';
    document.body.appendChild(span);
    var base = {};
    ['monospace', 'serif', 'sans-serif'].forEach(function (b) { span.style.fontFamily = b; base[b] = span.offsetWidth + 'x' + span.offsetHeight; });
    var found = list.filter(function (f) {
      return ['monospace', 'serif', 'sans-serif'].some(function (b) {
        span.style.fontFamily = "'" + f + "'," + b; return (span.offsetWidth + 'x' + span.offsetHeight) !== base[b];
      });
    });
    document.body.removeChild(span);
    return { detected: found, baseline: base };
  });
  out.voices = await safeA(async function () {
    if (!window.speechSynthesis) return null;
    var v = speechSynthesis.getVoices();
    if (!v.length) {
      await withTimeout(new Promise(function (r) { speechSynthesis.onvoiceschanged = r; }), 1500);
      v = speechSynthesis.getVoices();
    }
    return v.map(function (x) { return x.name + ' | ' + x.lang + (x.localService ? '' : ' (remote)') + (x.default ? ' (default)' : ''); });
  });
  out.mediaDevices = await safeA(async function () {
    if (!n.mediaDevices || !n.mediaDevices.enumerateDevices) return null;
    var d = await n.mediaDevices.enumerateDevices();
    var c = {}; d.forEach(function (x) { c[x.kind] = (c[x.kind] || 0) + 1; });
    return { counts: c, labelsVisible: d.some(function (x) { return !!x.label; }) };
  });
  out.storage = await safeA(async function () {
    var e = n.storage && n.storage.estimate ? await n.storage.estimate() : null;
    return { quotaGB: e ? Math.round(e.quota / 1e9) : null, persisted: n.storage && n.storage.persisted ? await n.storage.persisted() : null,
      indexedDB: !!window.indexedDB, localStorage: safe(function () { return !!window.localStorage; }), caches: !!window.caches };
  });
  out.battery = await safeA(async function () { return n.getBattery ? Object.keys(Object.getPrototypeOf(await n.getBattery())).length >= 0 : null; });
  out.misc = {
    perfNowGranularity: safe(function () { var a = performance.now(), b; do { b = performance.now(); } while (b === a); return +(b - a).toFixed(4); }),
    errorStackFormat: safe(function () { return String(new Error('x').stack).split('\n')[0]; }),
    evalToStringLength: safe(function () { return eval.toString().length; }),
    jsHeapLimitMB: safe(function () { return performance.memory ? Math.round(performance.memory.jsHeapSizeLimit / 1048576) : null; }),
    sharedArrayBuffer: typeof SharedArrayBuffer,
    webAssembly: typeof WebAssembly,
    features: ['showOpenFilePicker', 'queryLocalFonts', 'documentPictureInPicture', 'EyeDropper', 'launchQueue', 'Sanitizer',
      'BarcodeDetector', 'FaceDetector', 'TextDetector', 'Translator', 'LanguageDetector', 'Summarizer', 'ai', 'LanguageModel',
      'PaymentRequest', 'PublicKeyCredential', 'IdentityCredential', 'HTMLPortalElement', 'Scheduler', 'TrustedTypes', 'trustedTypes',
      'CookieStore', 'cookieStore', 'NavigateEvent', 'navigation', 'SpeechRecognition', 'webkitSpeechRecognition', 'Fence',
      'SharedStorage', 'sharedStorage', 'fence', 'CSSFontFeatureValuesRule', 'ViewTransition', 'chromeos']
      .filter(function (k) { return k in window; })
  };

  // ---- same document seen from an iframe and a worker -----------------------------
  out.consistency = {};
  out.consistency.blankIframe = safe(function () {
    var f = document.createElement('iframe'); f.style.display = 'none'; document.body.appendChild(f);
    var w = f.contentWindow, nn = w.navigator;
    var r = { userAgent: nn.userAgent, brands: nn.userAgentData ? nn.userAgentData.brands : null, languages: Array.from(nn.languages),
      hardwareConcurrency: nn.hardwareConcurrency, chromeKeys: w.chrome ? Object.keys(w.chrome).sort() : null,
      loadTimes: w.chrome ? typeof w.chrome.loadTimes : null, devicePixelRatio: w.devicePixelRatio,
      screen: [w.screen.width, w.screen.height], outer: [w.outerWidth, w.outerHeight],
      notification: w.Notification ? w.Notification.permission : null, hasFocus: w.document.hasFocus(),
      webdriver: nn.webdriver, permissionsQueryNative: /\[native code\]/.test(Function.prototype.toString.call(nn.permissions.query)) };
    document.body.removeChild(f);
    return r;
  });
  out.consistency.srcIframe = await safeA(function () {
    return withTimeout(new Promise(function (resolve) {
      window.addEventListener('message', function h(e) { if (e.data && e.data.fpFrame) { window.removeEventListener('message', h); resolve(e.data.fpFrame); } });
      var f = document.createElement('iframe'); f.style.display = 'none';
      f.src = '/sub/frame.html?run=' + RUN + '&kind=iframe'; document.body.appendChild(f);
    }), 4000);
  });
  out.consistency.worker = await safeA(function () {
    return withTimeout(new Promise(function (resolve) {
      var w = new Worker('/sub/worker.js?run=' + RUN + '&kind=worker');
      w.onmessage = function (e) { resolve(e.data); w.terminate(); };
      w.onerror = function (e) { resolve('worker error: ' + e.message); };
    }), 5000);
  });
  await safeA(function () { return fetch('/sub/data?run=' + RUN + '&kind=fetch').then(function (r) { return r.text(); }); });
  await safeA(function () {
    return new Promise(function (resolve) {
      var x = new XMLHttpRequest(); x.open('GET', '/sub/data?run=' + RUN + '&kind=xhr'); x.onloadend = resolve; x.send();
    });
  });

  // ---- report ----------------------------------------------------------------------
  out.subScriptRan = !!window.__subScript;
  document.getElementById('out').textContent = JSON.stringify(out, null, 2);
  try {
    var r = await fetch('/collect?run=' + RUN, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(out) });
    var j = await r.json();
    statusEl.textContent = 'saved: ' + j.file;
    document.title = 'fp-lab: saved';
  } catch (e) {
    statusEl.textContent = 'save failed: ' + e;
    document.title = 'fp-lab: save failed';
  }
})();
