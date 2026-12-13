/*
 * Claude Hebrew Unlock — text direction fixes (ISOLATED world, top frame of claude.ai).
 *
 * claude.ai directs every paragraph, heading, quote, list and table itself, by the FIRST
 * strong letter. So a Hebrew block that opens with a Latin word or a URL, a list whose
 * first item does, and a table whose first header does, all come out left to right.
 * This script corrects only those blocks. Ported from claude-desktop-rtl-patch
 * (src/rtl-core.js, src/rtl-payload.js); the measurements behind it are in that project's
 * docs/rtl-relevance-report.md and in docs/rtl-comparison.md here.
 *
 * Rules: a block Claude already made RTL is never touched; only attributes are written,
 * never text or nodes (React owns them); editors, code and math are left alone.
 * The styles for the attributes are in rtl.css.
 *
 * Switched by chrome.storage.local "rtlFix" (default on), live, without a reload, and
 * independent of the interface language mode.
 *
 * Like main-world.js: pure helpers first (exported for the Node tests), then the wiring.
 */
(function () {
  'use strict';

  // ---------------------------------------------------------------------------
  // 1. Pure helpers
  // ---------------------------------------------------------------------------

  // Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan, Mandaic, the explicit RTL bidi
  // controls (RLM, RLE, RLO, RLI), the presentation forms, and the astral RTL blocks.
  const RTL_CHAR = /[֐-ࣿ‏‫‮⁧יִ-﷿ﹰ-﻾\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]/u;
  const RTL_CHARS = new RegExp(RTL_CHAR.source, 'gu');
  const LATIN_CHARS = /[A-Za-z]/g;
  const STRONG_CHAR = new RegExp(`[A-Za-z]|${RTL_CHAR.source}`, 'u');

  // Above this share of RTL letters, a block that opens in Latin still reads RTL; an
  // English sentence quoting a Hebrew word stays LTR. Once RTL, a block is kept until
  // well below it, so text that is still streaming in does not swing back and forth.
  const RTL_SHARE = 0.4;
  const RTL_SHARE_KEEP = 0.25;

  const hasRTL = (text) => RTL_CHAR.test(text || '');

  /** Direction of the first strong letter: 'rtl', 'ltr', or null when there is none. */
  function firstStrong(text) {
    const m = STRONG_CHAR.exec(text || '');
    if (!m) return null;
    return RTL_CHAR.test(m[0]) ? 'rtl' : 'ltr';
  }

  // A Latin token with a digit or an underscore (mod_bcg729, G.729A, MP3, node_modules) is
  // a name, not a word of English prose: its letters would outvote a Hebrew sentence that
  // only mentions it.
  const CODE_WORD = /[\w.-]*[\d_][\w.-]*/g;

  /** Share of RTL letters among all RTL and Latin letters, 0..1. Names do not vote. */
  function rtlShare(text) {
    const r = ((text || '').match(RTL_CHARS) || []).length;
    const l = ((text || '').replace(CODE_WORD, '').match(LATIN_CHARS) || []).length;
    return r + l ? r / (r + l) : 0;
  }

  /** Drop file names, URLs, paths and `code`, so "foo.js <Hebrew>" still reads as Hebrew. */
  function stripLeadingLTR(text) {
    return text
      .replace(/^\s*[\w.-]+\.\w{1,5}\s*/, '')
      .replace(/https?:\/\/\S+/g, '')
      .replace(/[\w.-]+[/\\][\w.\-/\\]+/g, '')
      .replace(/`[^`]+`/g, '');
  }

  /**
   * The direction a block should have, judged by its whole text: 'rtl', 'ltr', or null
   * (no letters). `isRtlNow`: this script already made the block RTL.
   */
  function textDir(text, isRtlNow) {
    const first = firstStrong(text);
    if (first !== 'ltr' || !hasRTL(text)) return first;
    if (firstStrong(stripLeadingLTR(text)) === 'rtl') return 'rtl';
    return rtlShare(text) > (isRtlNow ? RTL_SHARE_KEEP : RTL_SHARE) ? 'rtl' : 'ltr';
  }

  /** Whether some lines read RTL and others LTR, each judged like a whole block. */
  function hasMixedLines(text) {
    const dirs = text.split('\n').map((line) => textDir(line));
    return dirs.includes('rtl') && dirs.includes('ltr');
  }

  /**
   * A table cell counts as RTL if it contains any RTL letter: headers often open with a
   * Latin term and still belong to a Hebrew column. Cells without letters do not vote.
   */
  function cellDir(text) {
    return hasRTL(text) ? 'rtl' : firstStrong(text);
  }

  function majorityDir(dirs) {
    const r = dirs.filter((d) => d === 'rtl').length;
    const l = dirs.filter((d) => d === 'ltr').length;
    if (r === l) return null;
    return r > l ? 'rtl' : 'ltr';
  }

  /** 'rtl' to flip the columns, null to leave the table. Headers win, then the first column. */
  function tableDirFromCells(headerDirs, firstColDirs) {
    if (headerDirs[0] === 'rtl' && firstColDirs[0] === 'rtl') return 'rtl';
    const side = majorityDir(headerDirs) || majorityDir(firstColDirs);
    return side === 'rtl' ? 'rtl' : null;
  }

  if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
      hasRTL, firstStrong, rtlShare, stripLeadingLTR, textDir, hasMixedLines,
      cellDir, majorityDir, tableDirFromCells,
    };
  }

  // ---------------------------------------------------------------------------
  // 2. Browser wiring
  // ---------------------------------------------------------------------------

  if (typeof document === 'undefined' || typeof chrome === 'undefined' || !chrome.storage) return;

  const MANAGED = 'data-chu-rtl'; // a dir this script set; holds the value it replaced
  const INNER = 'data-chu-inner'; // a list item or cell that reads against its list / table
  const SPLIT = 'data-chu-split'; // a block whose lines each pick their own direction

  const BLOCKS = 'p,h1,h2,h3,h4,h5,h6,blockquote,dt,dd,summary,figcaption';
  const LISTS = 'ul,ol';
  const CONTAINERS = `${BLOCKS},${LISTS},table`;
  const ALL = `${CONTAINERS},span,div,a,button,label`;
  const SKIP = '[contenteditable="true"],[contenteditable=""],[contenteditable="plaintext-only"],' +
    '.ProseMirror,[role="textbox"],pre,code,.katex,svg,script,style';

  function stamp(el) {
    if (el.getAttribute('dir') === 'rtl') return;
    el.setAttribute(MANAGED, el.getAttribute('dir') || '');
    el.setAttribute('dir', 'rtl');
  }

  function unstamp(el) {
    if (!el.hasAttribute(MANAGED)) return;
    const was = el.getAttribute(MANAGED);
    el.removeAttribute(MANAGED);
    if (was) el.setAttribute('dir', was);
    else el.removeAttribute('dir');
  }

  /** Already RTL, and not because of us: Claude got it right. */
  function isNativeRtl(el) {
    if (el.hasAttribute(MANAGED)) return false;
    const dir = el.getAttribute('dir');
    if (dir === 'rtl' || dir === 'ltr') return dir === 'rtl';
    return getComputedStyle(el).direction === 'rtl';
  }

  /** The nearest dir around an element, ignoring the page-wide one on <html> / <body>. */
  function dirHost(el) {
    const host = el.parentElement && el.parentElement.closest('[dir]');
    return host && host !== document.documentElement && host !== document.body ? host : null;
  }

  /**
   * Text that counts for direction: no code, math or nested lists, and no inline span with
   * its own dir (the source chips, "github", are <span dir="auto">): the browser isolates
   * those from the block's direction, so they must not vote either.
   */
  function proseText(el) {
    let out = '';
    for (const n of el.childNodes) {
      if (n.nodeType === 3) out += n.nodeValue;
      else if (n.nodeType !== 1) continue;
      else if (n.tagName === 'BR') out += '\n';
      else if (!n.matches('code,pre,ul,ol,.katex,span[dir]')) out += proseText(n);
    }
    return out;
  }

  /** The block right before (else after) a list reads RTL: the list belongs to it. */
  function besideRtl(el) {
    const near = el.previousElementSibling || el.nextElementSibling;
    return !!near && getComputedStyle(near).direction === 'rtl';
  }

  function fixBlock(el) {
    if (isNativeRtl(el)) return;
    // A quote sides with its first paragraph, as in Claude's own rule.
    const quote = el.tagName === 'BLOCKQUOTE';
    const text = proseText((quote && el.firstElementChild) || el);
    // Lines in both scripts: no single direction is right, so each line picks its own.
    if (!quote && text.includes('\n') && hasRTL(text) && hasMixedLines(text)) {
      unstamp(el);
      if (!el.hasAttribute(SPLIT)) el.setAttribute(SPLIT, '');
      return;
    }
    el.removeAttribute(SPLIT);
    if (textDir(text, el.hasAttribute(MANAGED)) === 'rtl') stamp(el);
    else unstamp(el);
  }

  /** An item or cell keeps its bullet / column side; only the order inside it changes. */
  function setInner(el, dir) {
    const now = el.getAttribute(INNER);
    if (now && dir && now.startsWith(dir)) return;
    el.removeAttribute(INNER);
    // "-start": no explicit alignment ("|:-:|"), so hold it to the column's side.
    if (dir) el.setAttribute(INNER, dir + (getComputedStyle(el).textAlign === 'start' ? '-start' : ''));
  }

  function fixList(el) {
    if (isNativeRtl(el)) return;
    const items = [...el.children].filter((c) => c.tagName === 'LI');
    const was = el.hasAttribute(MANAGED);
    const dirs = items.map((li) => textDir(proseText(li), was));
    let side = majorityDir(dirs);
    // A tie keeps what we had, or follows the RTL list or the RTL heading / paragraph
    // around this one.
    if (!side && (was || el.parentElement.closest(`[${MANAGED}]`) || besideRtl(el))) side = 'rtl';
    const rtl = side === 'rtl' && dirs.includes('rtl');
    if (rtl) stamp(el);
    else unstamp(el);
    items.forEach((li, i) => setInner(li, rtl && dirs[i] === 'ltr' ? 'ltr' : null));
  }

  function fixTable(table) {
    if (isNativeRtl(table)) return;
    const rows = [...table.rows];
    if (!rows.length) return;
    const dirOf = (cell) => (cell ? cellDir(proseText(cell)) : null);
    const header = [...rows[0].cells].map(dirOf);
    const firstCol = rows.slice(1).map((r) => dirOf(r.cells[0]));
    const side = tableDirFromCells(header, firstCol) || 'ltr';
    if (side === 'rtl') stamp(table);
    else unstamp(table);
    for (const row of rows) {
      for (const cell of row.cells) {
        const d = textDir(proseText(cell));
        setInner(cell, d && d !== side ? d : null);
      }
    }
  }

  /** The few labels Claude leaves without any dir. Text-only, so no icon can change sides. */
  function fixLeaf(el) {
    if (el.childElementCount || !hasRTL(el.textContent)) {
      unstamp(el);
      return;
    }
    if (dirHost(el) || (el.hasAttribute('dir') && !el.hasAttribute(MANAGED)) || isNativeRtl(el)) return;
    if (textDir(el.textContent) === 'rtl') stamp(el);
    else unstamp(el);
  }

  // Claude stamps a dir on every block and list of real content, and on the box around
  // each table. Without one it is interface (the sidebar is a <ul> too), and flipping that
  // would move icons and menus, so there only plain text is corrected.
  function fixOne(el) {
    if (!el.isConnected || el.closest(SKIP)) return;
    if (el.matches('table')) {
      if (dirHost(el)) fixTable(el);
    } else if (el.hasAttribute('dir') && el.matches(LISTS)) fixList(el);
    else if (el.hasAttribute('dir') && el.matches(BLOCKS)) fixBlock(el);
    else if (!el.matches(LISTS)) fixLeaf(el);
  }

  // Observer callbacks run before the browser paints, so fixing right here (no timer)
  // means a streamed block is never shown in the wrong direction first.
  function onMutations(records) {
    const todo = new Set();
    const add = (el) => {
      if (el.matches(ALL)) todo.add(el);
      // The text also decides for every block, list and table around it.
      for (let up = el.closest(CONTAINERS); up; up = up.parentElement && up.parentElement.closest(CONTAINERS)) {
        todo.add(up);
      }
    };
    for (const r of records) {
      const host = r.target.nodeType === 1 ? r.target : r.target.parentElement;
      if (!host || host.closest(SKIP)) continue; // typing: drop editor records right away
      // Our own writes never get here (see takeRecords below), so this is Claude's: if it
      // now says RTL itself, the block is Claude's again.
      if (r.type === 'attributes' && host.getAttribute('dir') === 'rtl') host.removeAttribute(MANAGED);
      add(host);
      for (const n of r.addedNodes) {
        if (n.nodeType !== 1) continue;
        add(n);
        for (const d of n.querySelectorAll(ALL)) todo.add(d);
      }
    }
    fixAll(todo);
  }

  let observer = null;

  function fixAll(elements) {
    for (const el of elements) {
      try {
        fixOne(el);
      } catch {
        /* never break the page over one element */
      }
    }
    if (observer) observer.takeRecords(); // forget the attributes just written
  }

  function start() {
    if (observer || !document.body) return;
    observer = new MutationObserver(onMutations);
    observer.observe(document.body, {
      childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['dir'],
    });
    fixAll(document.querySelectorAll(ALL));
  }

  function stop() {
    if (!observer) return;
    observer.disconnect();
    observer = null;
    document.querySelectorAll(`[${MANAGED}]`).forEach(unstamp);
    for (const attr of [INNER, SPLIT]) {
      document.querySelectorAll(`[${attr}]`).forEach((el) => el.removeAttribute(attr));
    }
  }

  const apply = (value) => (value === false ? stop() : start());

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
