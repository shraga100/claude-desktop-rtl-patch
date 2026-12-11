// Dedicated worker: page-level overrides do not reach this scope, so a mismatch
// with the page is a classic tell. Also fetches once, so its request headers are logged.
(async function () {
  var s = {};
  try {
    s.userAgent = navigator.userAgent;
    s.platform = navigator.platform;
    s.languages = navigator.languages;
    s.language = navigator.language;
    s.hardwareConcurrency = navigator.hardwareConcurrency;
    s.deviceMemory = navigator.deviceMemory;
    if (navigator.userAgentData) {
      s.brands = navigator.userAgentData.brands;
      s.mobile = navigator.userAgentData.mobile;
      s.uadPlatform = navigator.userAgentData.platform;
      try {
        s.highEntropy = await navigator.userAgentData.getHighEntropyValues(['architecture', 'bitness', 'model',
          'platformVersion', 'uaFullVersion', 'fullVersionList', 'wow64', 'formFactors']);
      } catch (e) { s.highEntropyError = String(e); }
    } else { s.userAgentData = null; }
    s.timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    s.locale = Intl.DateTimeFormat().resolvedOptions().locale;
    if (navigator.permissions) {
      try { s.notificationsQuery = (await navigator.permissions.query({ name: 'notifications' })).state; } catch (e) { s.notificationsQuery = 'error: ' + e.message; }
    }
    s.gpu = !!navigator.gpu;
    await fetch('/sub/data?run=__RUN__&kind=worker-fetch').catch(function () {});
  } catch (e) { s.error = String(e); }
  postMessage(s);
})();
