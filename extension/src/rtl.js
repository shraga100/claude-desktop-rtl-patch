/*
 * Claude Hebrew Unlock — text direction fixes (ISOLATED world, top frame of claude.ai).
 *
 * The fix itself is shared with claude-desktop-rtl-patch, the Claude Desktop patch in
 * the root of this repository: ../shared/rtl-core.js (which blocks to turn RTL) and
 * ../shared/rtl-dom.js (applying it to claude.ai, and its CSS). tools/build.mjs inlines
 * both at the marker below, so this file only runs from the build (dist/extension).
 * The measurements behind the rules are in docs/rtl-relevance-report.md at the root
 * and in docs/rtl-comparison.md here.
 *
 * This wrapper only switches the fix on and off: chrome.storage.local "rtlFix"
 * (default on), live, without a reload, and independent of the interface language mode.
 */
(function () {
  'use strict';

  /*__RTL_SHARED__*/

  // The detection core, for test/dist.check.js (the shared file's own export is cut
  // off when it is inlined).
  if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
      hasRTL, firstStrong, rtlShare, stripLeadingLTR, textDir, hasMixedLines,
      cellDir, majorityDir, tableDirFromCells,
    };
  }

  if (typeof document === 'undefined' || typeof chrome === 'undefined' || !chrome.storage) return;

  const fixer = createRtlFixer({
    managed: 'data-chu-rtl', // a dir this script set; holds the value it replaced
    inner: 'data-chu-inner', // a list item or cell that reads against its list / table
    split: 'data-chu-split', // a block whose lines each pick their own direction
    styleId: 'claude-hebrew-unlock-rtl',
  });

  const apply = (value) => (value === false ? fixer.stop() : fixer.start());

  async function init() {
    let enabled;
    try {
      ({ rtlFix: enabled } = await chrome.storage.local.get('rtlFix'));
    } catch (err) {
      console.debug('[claude-hebrew-unlock] rtl setting unavailable', err);
    }
    if (document.readyState === 'loading') {
      await new Promise((done) => document.addEventListener('DOMContentLoaded', done, { once: true }));
    }
    apply(enabled);
    chrome.storage.onChanged.addListener((changes, area) => {
      if (area === 'local' && changes.rtlFix) apply(changes.rtlFix.newValue);
    });
  }

  init();
})();
