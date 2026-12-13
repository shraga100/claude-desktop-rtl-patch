// rtl-core.js -- pure, DOM-free RTL detection logic.
//
// SHARED SOURCE OF TRUTH for both products: the Claude Desktop patch and the Chrome
// extension (extension/). Each build inlines this file, followed by shared/rtl-dom.js,
// at the __RTL_SHARED__ marker of its own wrapper:
//   - tools/build-payload.ps1 into src/rtl-payload.js, then into patch.ps1 (the
//     module.exports guard at the bottom is stripped);
//   - extension/tools/build.mjs into extension/src/rtl.js (the guard is kept, so
//     extension/test/dist.check.js can run the unit tests on the minified build).
// test/rtl-core.test.js and test/rtl-text.test.js require it directly.
// Keep it DOM-free, and ASCII-only: patch.ps1 embeds it in a here-string that
// PowerShell 5.1 reads in the ANSI code page.
'use strict';

// Strong-RTL code-point ranges, [lo, hi] inclusive. Covers living RTL scripts plus
// common historic/astral ones and the explicit RTL bidi controls (RLM/RLE/RLO/RLI),
// matching claude.ai's native detector. Tested against code points (codePointAt),
// not UTF-16 code units, so astral blocks like Adlam work.
var RTL_RANGES = [
    [0x0590, 0x05FF], // Hebrew
    [0x0600, 0x06FF], // Arabic
    [0x0700, 0x074F], // Syriac
    [0x0750, 0x077F], // Arabic Supplement
    [0x0780, 0x07BF], // Thaana
    [0x07C0, 0x07FF], // NKo
    [0x0800, 0x083F], // Samaritan
    [0x0840, 0x085F], // Mandaic
    [0x0860, 0x086F], // Syriac Supplement
    [0x0870, 0x089F], // Arabic Extended-B
    [0x08A0, 0x08FF], // Arabic Extended-A
    [0x200F, 0x200F], // Right-to-Left Mark (RLM)
    [0x202B, 0x202B], // Right-to-Left Embedding (RLE)
    [0x202E, 0x202E], // Right-to-Left Override (RLO)
    [0x2067, 0x2067], // Right-to-Left Isolate (RLI)
    [0xFB1D, 0xFB4F], // Hebrew presentation forms
    [0xFB50, 0xFDFF], // Arabic presentation forms-A
    [0xFE70, 0xFEFE], // Arabic presentation forms-B (FEFF is the BOM, not a letter)
    [0x10800, 0x1083F], // Cypriot Syllabary block (incl. early RTL scripts)
    [0x10840, 0x1085F], // Imperial Aramaic
    [0x10A00, 0x10A5F], // Kharoshthi
    [0x10E60, 0x10E7F], // Rumi Numeral Symbols
    [0x1E800, 0x1E8DF], // Mende Kikakui
    [0x1E900, 0x1E95F], // Adlam
    [0x1EE00, 0x1EEFF]  // Arabic Mathematical Alphabetic Symbols
];

function isRTL(cp) {
    for (var i = 0; i < RTL_RANGES.length; i++) {
        if (cp >= RTL_RANGES[i][0] && cp <= RTL_RANGES[i][1]) return true;
    }
    return false;
}

function hasRTL(text) {
    if (!text) return false;
    for (var i = 0; i < text.length;) {
        var cp = text.codePointAt(i);
        if (isRTL(cp)) return true;
        i += cp > 0xFFFF ? 2 : 1;
    }
    return false;
}

// Direction of the first strong character: 'rtl', 'ltr', or null (no strong char).
function firstStrong(text) {
    if (!text) return null;
    for (var i = 0; i < text.length;) {
        var cp = text.codePointAt(i);
        if (isRTL(cp)) return 'rtl';
        // ASCII Latin letters are strong-LTR.
        if ((cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A)) return 'ltr';
        i += cp > 0xFFFF ? 2 : 1;
    }
    return null;
}

// A Latin token with a digit or an underscore (mod_bcg729, G.729A, MP3, node_modules)
// is a name, not a word of English prose: its letters would outvote a Hebrew sentence
// that only mentions it. Matched as whole tokens, then tested: one pattern for "a token
// holding a digit" backtracks quadratically on a long token without one.
var LATIN_TOKEN = /[\w.\-]+/g;
var CODE_WORD = /[\d_]/;

// Share of RTL letters among all letters (RTL + Latin), 0..1; 0 when there are none.
// Names (CODE_WORD) do not vote.
function rtlShare(text) {
    if (!text) return 0;
    var r = 0, l = 0, i, cp;
    for (i = 0; i < text.length;) {
        cp = text.codePointAt(i);
        if (isRTL(cp)) r++;
        i += cp > 0xFFFF ? 2 : 1;
    }
    var prose = text.replace(LATIN_TOKEN, function (w) { return CODE_WORD.test(w) ? '' : w; });
    for (i = 0; i < prose.length; i++) {
        cp = prose.charCodeAt(i);
        if ((cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A)) l++;
    }
    return r + l ? r / (r + l) : 0;
}

// Above this share a block that opens in Latin still reads RTL: an English sentence
// quoting a Hebrew word stays LTR. Same threshold as claude.ai's own (still switched
// off) letter-ratio rule. Once RTL, a block is kept until well below it, so text that
// is still streaming in does not swing back and forth.
var RTL_SHARE = 0.4;
var RTL_SHARE_KEEP = 0.25;

// Remove leading LTR-only noise (filenames, URLs, paths, backtick-code) so a Hebrew
// sentence that starts with "foo.js" still detects as RTL.
function stripLeadingLTR(text) {
    return text
        .replace(/^[\s]*(?:[\w.\-]+\.[\w]{1,5})\s*/g, '')
        .replace(/https?:\/\/\S+/g, '')
        .replace(/[\w.\-]+[\/\\][\w.\-\/\\]+/g, '')
        .replace(/`[^`]+`/g, '');
}

// Direction a block should have, judged by the whole text rather than its first
// letter: 'rtl', 'ltr', or null (no strong characters). Claude's own rule is
// first-strong, so "React <Hebrew sentence>" comes out LTR there. isRtlNow: the block
// was already judged RTL.
function textDir(text, isRtlNow) {
    var d = firstStrong(text);
    if (d !== 'ltr' || !hasRTL(text)) return d;
    if (firstStrong(stripLeadingLTR(text)) === 'rtl') return 'rtl';
    return rtlShare(text) > (isRtlNow ? RTL_SHARE_KEEP : RTL_SHARE) ? 'rtl' : 'ltr';
}

// Whether some lines read RTL and others LTR. Judged like whole blocks, so a Hebrew
// line that merely opens in Latin ("React <Hebrew>") does not count as an LTR one.
function hasMixedLines(text) {
    var dirs = text.split('\n').map(function(line) { return textDir(line); });
    return dirs.indexOf('rtl') !== -1 && dirs.indexOf('ltr') !== -1;
}

// Classify a table cell's direction. A cell is RTL if it *contains* any RTL char
// (header labels often start with a Latin term yet belong to a Hebrew column, so
// first-strong is too weak here). Neutral cells return null so they don't sway
// the majority.
function cellDir(text) {
    if (hasRTL(text)) return 'rtl';
    if (firstStrong(text) === 'ltr') return 'ltr';
    return null;
}

// Decide a table's column direction from header / first-column cell dirs (each an
// array of 'rtl'|'ltr'|null). Header wins; first column is the tie-breaker.
// Returns 'rtl' (flip columns) or null (leave LTR).
function tableDirFromCells(headerDirs, firstColDirs) {
    // First header is the semantic key column: if it and the first data cell are
    // both RTL, it's a Hebrew table regardless of Latin names in later headers.
    if (headerDirs && headerDirs[0] === 'rtl' &&
            firstColDirs && firstColDirs[0] === 'rtl') return 'rtl';
    var h = majorityDir(headerDirs || []);
    if (h === 'rtl') return 'rtl';
    if (h === 'ltr') return null;
    var c = majorityDir(firstColDirs || []);
    return c === 'rtl' ? 'rtl' : null;
}

function majorityDir(dirs) {
    var r = 0, l = 0;
    for (var i = 0; i < dirs.length; i++) {
        if (dirs[i] === 'rtl') r++;
        else if (dirs[i] === 'ltr') l++;
    }
    if (r > l) return 'rtl';
    if (l > r) return 'ltr';
    return null;
}

if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
        RTL_RANGES: RTL_RANGES,
        isRTL: isRTL,
        hasMixedLines: hasMixedLines,
        hasRTL: hasRTL,
        firstStrong: firstStrong,
        rtlShare: rtlShare,
        stripLeadingLTR: stripLeadingLTR,
        textDir: textDir,
        cellDir: cellDir,
        tableDirFromCells: tableDirFromCells,
        majorityDir: majorityDir
    };
}
