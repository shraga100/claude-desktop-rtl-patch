<#
.SYNOPSIS
    Claude Desktop Smart RTL Patcher & Service Fixer
.DESCRIPTION
    Injects smart RTL support into Claude Desktop without breaking English/Code.
    Handles ASAR repackaging, executable hash patching, and cowork-svc binary certificate swapping.
    Strictly uses PURE BYTE-ARRAY manipulation matching the original Python script.
#>
param(
    [switch]$Auto,
    [string]$TrustedPubKey,
    [Alias('ArabicScriptFont')]
    [string]$CustomFont,
    [string]$CustomFontScope,
    [Alias('BrowserFP')]
    [string]$FixBrowserFingerprint,
    [Alias('EnglishLocale')]
    [string]$ForceEnglishLocale,
    [Alias('RtlText')]
    [string]$Rtl,
    [Alias('Hebrew')]
    [string]$HebrewUi,
    [Alias('CodeHebrew')]
    [string]$ClaudeCodeHebrew
)

# Env-var fallback for `irm | iex` invocations where param binding is not possible.
if (-not $Auto -and $env:CLAUDE_RTL_AUTO -eq '1') { $Auto = $true }
if (-not $CustomFont -and $env:CLAUDE_RTL_CUSTOM_FONT) { $CustomFont = $env:CLAUDE_RTL_CUSTOM_FONT }
if (-not $CustomFont -and $env:CLAUDE_RTL_ARABIC_FONT) { $CustomFont = $env:CLAUDE_RTL_ARABIC_FONT }
if (-not $CustomFontScope -and $env:CLAUDE_RTL_CUSTOM_FONT_SCOPE) { $CustomFontScope = $env:CLAUDE_RTL_CUSTOM_FONT_SCOPE }
if (-not $FixBrowserFingerprint -and $env:CLAUDE_RTL_BROWSER_FP) { $FixBrowserFingerprint = $env:CLAUDE_RTL_BROWSER_FP }
if (-not $ForceEnglishLocale -and $env:CLAUDE_RTL_FORCE_EN_LOCALE) { $ForceEnglishLocale = $env:CLAUDE_RTL_FORCE_EN_LOCALE }
if (-not $Rtl -and $env:CLAUDE_RTL_TEXT) { $Rtl = $env:CLAUDE_RTL_TEXT }
if (-not $HebrewUi -and $env:CLAUDE_RTL_HEBREW_UI) { $HebrewUi = $env:CLAUDE_RTL_HEBREW_UI }
if (-not $ClaudeCodeHebrew -and $env:CLAUDE_RTL_CLAUDE_CODE_HEBREW) { $ClaudeCodeHebrew = $env:CLAUDE_RTL_CLAUDE_CODE_HEBREW }

# Passed as a PARAMETER, not an env var: env vars don't survive the UAC elevation
# boundary. Mirror it into the env var the rest of the script reads.
if ($TrustedPubKey) { $env:CLAUDE_RTL_TRUSTED_PUBKEY = $TrustedPubKey }

# -----------------------------------------------------------------------------
# AUTO-ELEVATION: Request Administrator Privileges Automatically
# Supports both file execution and irm|iex piped execution
# -----------------------------------------------------------------------------
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin) {
    Write-Host "Requesting Administrator privileges..." -ForegroundColor Yellow
    # -CustomFont/-CustomFontScope would be lost across the update.ps1/install.ps1
    # delegation (parameters aren't forwarded and env vars don't survive the UAC
    # boundary), so stage them in HKCU -- shared with the elevated same-user child,
    # which consumes and deletes them. HKCU is standard-user-writable, so the staged
    # values are treated as UNTRUSTED and sanitized before they touch the payload.
    if ($CustomFont -or $CustomFontScope -or $FixBrowserFingerprint -or $ForceEnglishLocale -or $Rtl -or $HebrewUi -or $ClaudeCodeHebrew) {
        try {
            New-Item -Path 'HKCU:\Software\ClaudeRtlPatch' -Force | Out-Null
            if ($CustomFont)      { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'CustomFontPending' -Value $CustomFont }
            if ($CustomFontScope) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'CustomFontScopePending' -Value $CustomFontScope }
            if ($FixBrowserFingerprint) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'BrowserFpPending' -Value $FixBrowserFingerprint }
            if ($ForceEnglishLocale) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'ForceEnLocalePending' -Value $ForceEnglishLocale }
            if ($Rtl) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'RtlPending' -Value $Rtl }
            if ($HebrewUi) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'HebrewUiPending' -Value $HebrewUi }
            if ($ClaudeCodeHebrew) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'ClaudeCodeHebrewPending' -Value $ClaudeCodeHebrew }
        } catch {
            Write-Host "Could not stage -CustomFont for the elevated run: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    # Prefer the local verified-update helper (written admin-only at install time):
    # it verifies patch.ps1 against the pinned pubkey before elevation. Falling back
    # to the unsigned install.ps1 is acceptable only for first-time bootstrap.
    $LocalUpdate = Join-Path $env:ProgramData "ClaudeRtlPatch\update.ps1"
    if (Test-Path $LocalUpdate) {
        if ($Auto) { $env:CLAUDE_RTL_AUTO = '1' }
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $LocalUpdate
        Exit
    }
    # First-install bootstrap: no local pin yet. TOFU on install.ps1 (same exposure
    # as `irm install.ps1 | iex`). PS 5.1 defaults to TLS 1.0; GitHub needs 1.2+.
    try {
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
    $InstallUrl = "https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1"
    if ($Auto) { $env:CLAUDE_RTL_AUTO = '1' }
    Invoke-Expression (Invoke-RestMethod $InstallUrl)
    Exit
}

# -----------------------------------------------------------------------------
# GLOBAL SETTINGS & RTL JS PAYLOAD
# -----------------------------------------------------------------------------
$ErrorActionPreference = "Stop"
Import-Module Microsoft.PowerShell.Security -ErrorAction SilentlyContinue

# Pinned npm package for the rare fuse fallback only (C4 mitigation). Bump by hand
# after reviewing the upstream changelog -- never 'latest'. The ASAR itself is
# patched by the embedded $ASAR_HELPER_CODE, with no npm involved.
$script:FusesPackage = '@electron/fuses@2.1.1'
# Minimum Node for the ASAR helper and the pinned fuse package (engines.node
# >=22.12.0). Keep in sync when bumping; drives the "upgrade Node" error message.
$script:MinNodeVersion = '22.12.0'

# Exact JS logic from r.js
$RTL_INJECTION_CODE = @'
// --- CLAUDE RTL PATCH START ---
;(function() {
    'use strict';
    if (typeof document === 'undefined') return;
    // Once-per-window guard. The payload is prepended to EVERY renderer chunk and a
    // window loads many; without this each would register its own observer/listener.
    if (window.__claudeRtlInit) return;
    window.__claudeRtlInit = true;
    try {
        var WRITING_SEL = '[data-testid="chat-input"]';

        // Never mutate DOM a live editor owns (issue #33): ProseMirror reverts foreign
        // mutations, re-firing our observer into an infinite loop. WRITING_SEL alone is
        // brittle (the testid can change), so we detect editors by their nature. Not a
        // bare [contenteditable]: that matches contenteditable="false" widgets too.
        var EDITOR_SEL = WRITING_SEL + ', [contenteditable="true"], [contenteditable=""], [contenteditable="plaintext-only"], .ProseMirror, [role="textbox"]';

        // --- NATIVE RTL INTEROP (claude.ai "alluvium" renderer) ---
        // claude.ai stamps dir="rtl|ltr" on markdown blocks natively (first-strong over
        // the first 80 chars incl. inline code/URLs; lists by first item, tables by first
        // header cell). Cells, list items, user messages, inputs and UI chrome get none.
        //
        // Ownership rule: every dir the patch sets carries MANAGED_FLAG. A dir WITHOUT it
        // is native and is NEVER removed or reset (React re-stamps on each re-render;
        // fighting it garbles the page). The patch overrides native dir only via the
        // code-aware confident layers, and freely fills the gaps native leaves.
        var MANAGED_FLAG = 'data-rtl-managed';
        var NATIVE_DIR_SEL = '[dir]:not([' + MANAGED_FLAG + '])';
        // Streaming markdown host: frontier blocks re-render continuously, so structural
        // work (math islands) waits for quiet.
        var STREAM_HOST_SEL = '[data-alluvium]';

        // Optional custom text font (issue #39). patch.ps1 splices a sanitized,
        // locally-installed family name over the placeholder at patch time ('' = off),
        // plus a scope: 'arabic' | 'hebrew' | 'all' (which glyphs the font covers).
        // The guards keep unreplaced placeholders from leaking into live values.
        var CUSTOM_FONT = '__RTL_CUSTOM_FONT__';
        if (CUSTOM_FONT.indexOf('__') === 0) CUSTOM_FONT = '';
        var CUSTOM_FONT_SCOPE = '__RTL_CUSTOM_FONT_SCOPE__';
        if (CUSTOM_FONT_SCOPE.indexOf('__') === 0) CUSTOM_FONT_SCOPE = 'arabic';
        // 'off' (patch.ps1 -Rtl off): only the custom font is applied, and text
        // direction is left to Claude. Anything else, unreplaced included, is on.
        var RTL_TEXT = '__RTL_TEXT_MODE__' !== 'off';

        function isNativeDir(el) {
            return el.hasAttribute('dir') && !el.hasAttribute(MANAGED_FLAG);
        }

        // True when el sits under a native-dir'd ancestor (or is one). <html>/<body> are
        // excluded: on a Hebrew-locale OS claude.ai stamps dir="rtl" on the ROOT (a
        // page-wide default), and treating that as native ownership no-ops every guard.
        function inNativeDirSubtree(el) {
            var host = el.closest ? el.closest(NATIVE_DIR_SEL) : null;
            return !!(host && host !== document.documentElement && host !== document.body);
        }

        function stampDir(el, dir) {
            el.setAttribute(MANAGED_FLAG, '1');
            el.dir = dir;
            el.style.direction = dir;
        }

        function unstampDir(el) {
            if (el.hasAttribute('dir')) el.removeAttribute('dir');
            el.removeAttribute(MANAGED_FLAG);
            el.style.direction = '';
        }

        // --- PURE DETECTION CORE (inlined from src/rtl-core.js by build-payload.ps1) ---
        // rtl-core.js -- pure, DOM-free RTL/LaTeX detection logic.
//
// SOURCE OF TRUTH for the detection engine. tools/build-payload.ps1 inlines this
// file into the injected IIFE inside patch.ps1 (stripping the module.exports guard
// at the bottom); test/rtl-core.test.js requires it directly. Keep it DOM-free.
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
    [0xFE70, 0xFEFF], // Arabic presentation forms-B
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

// Majority script: strong-RTL code points vs Latin letters. Last-resort tie-breaker
// when first-strong says LTR but RTL characters exist -- an English sentence quoting
// a Hebrew word stays LTR; a Hebrew paragraph opening with a Latin run flips RTL.
function rtlMajority(text) {
    if (!text) return false;
    var r = 0, l = 0;
    for (var i = 0; i < text.length;) {
        var cp = text.codePointAt(i);
        if (isRTL(cp)) r++;
        else if ((cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A)) l++;
        i += cp > 0xFFFF ? 2 : 1;
    }
    return r > l;
}

// Remove leading LTR-only noise (filenames, URLs, paths, backtick-code) so a Hebrew
// sentence that starts with "foo.js" still detects as RTL.
function stripLeadingLTR(text) {
    return text
        .replace(/^[\s]*(?:[\w.\-]+\.[\w]{1,5})\s*/g, '')
        .replace(/https?:\/\/\S+/g, '')
        .replace(/[\w.\-]+[\/\\][\w.\-\/\\]+/g, '')
        .replace(/`[^`]+`/g, '');
}

// A "$...$" body is math only with a real LaTeX signal (currency guard: "$5.99" stays text).
var LATEX_SIGNAL = /[\\^_{}]|\b(?:frac|sqrt|sum|prod|int|lim|infty|cdot|times|div|leq|geq|neq|approx|partial|nabla|alpha|beta|gamma|delta|theta|lambda|mu|pi|sigma|omega|matrix|begin|end|left|right|text|mathbb|mathcal|vec|hat|bar|overline|underline)\b/;

function hasLatexSignal(body) {
    return LATEX_SIGNAL.test(body);
}

// Find math regions as [start, end) index pairs. Unambiguous delimiters
// ($$...$$, \[...\], \(...\)) always count; single $...$ only with a LaTeX signal
// and only outside already-claimed regions.
function findLatexRanges(text) {
    var ranges = [];
    if (!text) return ranges;

    function claim(re, requireSignal, bodyStart, bodyEnd) {
        var m;
        re.lastIndex = 0;
        while ((m = re.exec(text)) !== null) {
            var start = m.index;
            var end = m.index + m[0].length;
            if (overlaps(start, end)) continue;
            if (requireSignal) {
                var body = m[0].slice(bodyStart, m[0].length - bodyEnd);
                if (!hasLatexSignal(body)) continue;
            }
            ranges.push([start, end]);
        }
    }
    function overlaps(s, e) {
        for (var i = 0; i < ranges.length; i++) {
            if (s < ranges[i][1] && e > ranges[i][0]) return true;
        }
        return false;
    }

    // Claim the unambiguous, greedier delimiters first.
    claim(/\$\$[\s\S]+?\$\$/g, false, 0, 0);
    claim(/\\\[[\s\S]+?\\\]/g, false, 0, 0);
    claim(/\\\([\s\S]+?\\\)/g, false, 0, 0);
    claim(/\$[^$\n]+?\$/g, true, 1, 1); // single $...$: no newline, must carry a LaTeX signal

    ranges.sort(function (a, b) { return a[0] - b[0]; });
    return ranges;
}

// --- BARE NUMERIC / ARITHMETIC ISOLATION ---
// Claude often writes arithmetic without LaTeX delimiters ("2 + 3 = 5"); inside an
// RTL paragraph the bidi algorithm mirrors it to "5 = 3 + 2". findMathRanges marks
// such runs so the DOM can isolate them LTR.
//
// Operator characters proving a run is a genuine expression. Built with
// String.fromCharCode so the SOURCE stays pure ASCII (patch.ps1 is BOM-less and
// PowerShell 5.1 corrupts non-ASCII source bytes); '-' is escaped for the regex
// class. Codes: U+00D7 U+00F7 U+00B1 U+2212 U+2264 U+2265 U+2260 U+2248 U+2192
// U+00B7 U+2022 U+2219 U+2217 U+22C5 U+221A.
var MATH_OP_CHARS = '+\\-*/=<>%' + String.fromCharCode(
    0xD7, 0xF7, 0xB1, 0x2212, 0x2264, 0x2265, 0x2260,
    0x2248, 0x2192, 0xB7, 0x2022, 0x2219, 0x2217, 0x22C5, 0x221A);
var MATH_OP_RE  = new RegExp('[' + MATH_OP_CHARS + ']');
var MATH_DIGIT_RE = /[0-9]/;
// A token is "mathy" when built only from digits and math punctuation/operators, OR
// it is a single Latin variable letter (x, y, n). Multi-letter Latin tokens (words,
// "3D", "4K") break a run and keep prose out of the island.
var MATH_TOKEN_RE = new RegExp('^(?:[0-9.,:;()\\[\\]{}|' + MATH_OP_CHARS + ']+|[A-Za-z])$');

function isMathyToken(tok) {
    return !!tok && MATH_TOKEN_RE.test(tok);
}

// A token may BOUND a run only if it carries an operand (a digit or single Latin
// variable letter). Pure operator/punctuation tokens sit inside but never bound it.
function isOperandToken(tok) {
    return MATH_DIGIT_RE.test(tok) || /^[A-Za-z]$/.test(tok);
}

// Find bare numeric/arithmetic runs as [start, end) pairs. A run must be
// whitespace/line delimited, operand-bounded, and contain a digit AND an operator.
// Lone numbers, "$5", Hebrew-glued constructs, dates/IPs, and "1." list markers are
// left alone.
function findMathRanges(text) {
    var ranges = [];
    if (!text || !MATH_OP_RE.test(text) || !MATH_DIGIT_RE.test(text)) return ranges;

    // Scan line by line so a run never spans a newline (each line is its own bidi
    // paragraph). `base` is the absolute offset of the current line.
    var base = 0;
    var lines = text.split('\n');
    for (var li = 0; li < lines.length; li++) {
        scanLine(lines[li], base);
        base += lines[li].length + 1; // +1 for the '\n' removed by split
    }
    return ranges;

    function scanLine(line, off) {
        var toks = [];
        var re = /\S+/g;
        var m;
        while ((m = re.exec(line)) !== null) {
            toks.push({ v: m[0], start: m.index, end: m.index + m[0].length });
        }
        var i = 0;
        while (i < toks.length) {
            if (!isMathyToken(toks[i].v)) { i++; continue; }
            var j = i;
            while (j + 1 < toks.length && isMathyToken(toks[j + 1].v)) j++;
            // Trim non-operand tokens off both ends so the run is operand-bounded.
            var a = i, b = j;
            while (a <= b && !isOperandToken(toks[a].v)) a++;
            while (b >= a && !isOperandToken(toks[b].v)) b--;
            if (a <= b) {
                var s = off + toks[a].start;
                var e = off + toks[b].end;
                // Drop sentence punctuation clinging to the ends.
                while (e > s && '.,:;'.indexOf(text.charAt(e - 1)) !== -1) e--;
                while (e > s && ',:;'.indexOf(text.charAt(s)) !== -1) s++;
                var sub = text.slice(s, e);
                if (e - s >= 2 && MATH_DIGIT_RE.test(sub) && MATH_OP_RE.test(sub)) {
                    ranges.push([s, e]);
                }
            }
            i = j + 1;
        }
    }
}

// Split text into alternating {type:'text'|'math', value} segments. 'math' covers
// LaTeX islands and bare arithmetic; the DOM layer isolates both LTR. LaTeX wins
// when the two overlap.
function segmentText(text) {
    var segs = [];
    if (!text) return segs;
    var ranges = findLatexRanges(text);
    var numeric = findMathRanges(text);
    for (var n = 0; n < numeric.length; n++) {
        var ns = numeric[n][0], ne = numeric[n][1], clash = false;
        for (var c = 0; c < ranges.length; c++) {
            if (ns < ranges[c][1] && ne > ranges[c][0]) { clash = true; break; }
        }
        if (!clash) ranges.push(numeric[n]);
    }
    if (!ranges.length) {
        segs.push({ type: 'text', value: text });
        return segs;
    }
    ranges.sort(function (a, b) { return a[0] - b[0]; });
    var pos = 0;
    for (var i = 0; i < ranges.length; i++) {
        if (ranges[i][0] > pos) {
            segs.push({ type: 'text', value: text.slice(pos, ranges[i][0]) });
        }
        segs.push({ type: 'math', value: text.slice(ranges[i][0], ranges[i][1]) });
        pos = ranges[i][1];
    }
    if (pos < text.length) segs.push({ type: 'text', value: text.slice(pos) });
    return segs;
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
        // --- END PURE DETECTION CORE ---

        // Text of an element excluding <code>/<pre> children.
        function textWithoutCode(el) {
            var out = '';
            var nodes = el.childNodes;
            for (var i = 0; i < nodes.length; i++) {
                var n = nodes[i];
                if (n.nodeType === 3) { out += n.textContent; }
                else if (n.nodeType === 1 && n.tagName !== 'CODE' && n.tagName !== 'PRE') {
                    out += textWithoutCode(n);
                }
            }
            return out;
        }

        // --- PER-LINE DIRECTIONAL SPLITTING ---
        // A paragraph with <br>/newline separators may carry multiple lines in different
        // scripts; forcing one dir mangles the disagreeing lines. We defer to
        // unicode-bidi:plaintext and flag data-rtl-split so later passes skip it.
        var RTL_SPLIT_FLAG = 'data-rtl-split';
        var BR_OR_NL_SPLIT = /(<br\s*\/?>|\n)/i;

        function hasMultiScriptLines(el) {
            var src = el.textContent;
            if (!src) return false;
            if (!/[a-zA-Z]{2,}/.test(src)) return false;
            if (!hasRTL(src)) return false;
            return BR_OR_NL_SPLIT.test(el.innerHTML) || src.indexOf('\n') !== -1;
        }

        function splitToDirectionalSpans(el) {
            if (el.hasAttribute(RTL_SPLIT_FLAG)) return;
            // No DOM rewriting -- assigning innerHTML broke React reconciliation. Defer to
            // unicode-bidi:plaintext: each line (a bidi paragraph) auto-picks its direction
            // from first-strong. Only a patch-owned dir may be removed; a native dir stays
            // (plaintext neutralizes it anyway).
            el.setAttribute(RTL_SPLIT_FLAG, '1');
            if (!isNativeDir(el)) unstampDir(el);
            el.style.direction = '';
            el.style.textAlign = 'start';
            el.style.unicodeBidi = 'plaintext';
        }

        // If RTL is inherited via a parent CSS class (not an explicit dir on the element),
        // removing dir alone won't free it -- pin direction=ltr. Never touches a native dir.
        function resetDirOrPinLTR(el) {
            if (isNativeDir(el)) return;
            if (window.getComputedStyle(el).direction === 'rtl') {
                stampDir(el, 'ltr');
                return;
            }
            unstampDir(el);
        }

        // --- HYBRID DIRECTION DETECTION ---

        // For DOM elements (output): 3-layer detection.
        function detectElDir(el) {
            var full = el.textContent || '';
            if (!hasRTL(full)) return null;

            // Layer 1: first-strong on text excluding <code> children.
            var noCode = textWithoutCode(el);
            var d = firstStrong(noCode);
            if (d === 'rtl') return 'rtl';

            // Layer 2: strip leading filenames/URLs, then first-strong.
            var stripped = stripLeadingLTR(noCode);
            d = firstStrong(stripped);
            if (d === 'rtl') return 'rtl';

            // Layer 3: RTL chars exist but first-strong still says LTR after stripping --
            // majority script decides.
            return rtlMajority(noCode) ? 'rtl' : null;
        }

        // Majority first-strong over a list's items: confident enough to overrule a native
        // list dir (which is judged by the FIRST item only).
        function listConfidentDir(el) {
            var dirs = [];
            for (var i = 0; i < el.children.length; i++) {
                var li = el.children[i];
                if (li.tagName !== 'LI') continue;
                var t = textWithoutCode(li);
                var d = firstStrong(t);
                if (d !== 'rtl') d = firstStrong(stripLeadingLTR(t)) || d;
                dirs.push(d || null);
            }
            return majorityDir(dirs);
        }

        // For plain text (input box, dialogs without DOM structure).
        function detectTextDir(text) {
            if (!text || !text.trim()) return null;
            var d = firstStrong(text);
            if (d === 'rtl') return 'rtl';
            if (!hasRTL(text)) return 'ltr';

            var stripped = stripLeadingLTR(text);
            d = firstStrong(stripped);
            if (d === 'rtl') return 'rtl';

            return rtlMajority(text) ? 'rtl' : 'ltr';
        }

        // --- ELEMENT PROCESSING ---

        // querySelectorAll that INCLUDES root itself if it matches.
        function qsa(root, sel) {
            var base = root.querySelectorAll ? root : document;
            var els = Array.from(base.querySelectorAll(sel));
            if (root.matches && root.matches(sel)) els.unshift(root);
            return els;
        }

        function forceCodeLTR(root) {
            // Inside editors the stylesheet already pins pre/code/katex LTR; stamping here
            // would fight ProseMirror (issue #33).
            qsa(root, 'pre, .code-block__code, .relative.group\\/copy').forEach(function(b) {
                if (b.closest(EDITOR_SEL)) return;
                stampDir(b, 'ltr'); b.style.textAlign = 'left'; b.style.unicodeBidi = 'embed';
            });
            qsa(root, 'code').forEach(function(c) {
                if (c.closest(EDITOR_SEL)) return;
                if (!c.closest('pre') && !c.closest('.code-block__code')) stampDir(c, 'ltr');
            });
            qsa(root, '.katex, .katex-display, mjx-container').forEach(function(m) {
                if (m.closest(EDITOR_SEL)) return;
                m.style.unicodeBidi = 'isolate'; m.style.direction = 'ltr';
            });
        }

        // --- RAW LaTeX + BARE-ARITHMETIC ISOLATION ---
        // Claude Desktop (Windows) shows raw "$...$" text, and inside an RTL paragraph the
        // neutral $ \ { } chars scramble formulas while bare arithmetic gets mirrored. We
        // isolate each math segment (per segmentText) in its own ltr/isolate span via
        // replaceChild -- never innerHTML -- to stay gentle on React, flagging islands so
        // we never re-wrap during streaming.
        var ISLAND_FLAG = 'data-rtl-island';

        // While a stream host is actively mutating, replaceChild is clobbered each tick.
        // Islands there wait for a quiet window; the observer schedules a catch-up pass.
        var lastStreamMut = 0;
        var STREAM_QUIET_MS = 500;

        function inActiveStream(el) {
            if (!el.closest || !el.closest(STREAM_HOST_SEL)) return false;
            return (Date.now() - lastStreamMut) < STREAM_QUIET_MS;
        }

        function isolateMath(root) {
            if (typeof document.createTreeWalker !== 'function') return;
            var host = (root && root.nodeType === 1) ? root : document.body;
            if (!host) return;
            var walker = document.createTreeWalker(host, NodeFilter.SHOW_TEXT, {
                acceptNode: function(node) {
                    var v = node.nodeValue;
                    if (!v) return NodeFilter.FILTER_REJECT;
                    // Cheap pre-filter: a LaTeX hint ($ or \) OR a numeric hint (digit AND operator).
                    var hasTex = v.indexOf('$') !== -1 || v.indexOf('\\') !== -1;
                    var hasNum = MATH_DIGIT_RE.test(v) && MATH_OP_RE.test(v);
                    if (!hasTex && !hasNum) return NodeFilter.FILTER_REJECT;
                    var p = node.parentElement;
                    if (!p) return NodeFilter.FILTER_REJECT;
                    if (p.tagName === 'SCRIPT' || p.tagName === 'STYLE') return NodeFilter.FILTER_REJECT;
                    // EDITOR_SEL (not WRITING_SEL): replaceChild on a text node the user is
                    // typing into ignited the issue #33 freeze loop.
                    if (p.closest('pre, code, .code-block__code, [' + ISLAND_FLAG + '], ' + EDITOR_SEL)) return NodeFilter.FILTER_REJECT;
                    if (inActiveStream(p)) return NodeFilter.FILTER_REJECT; // defer to settle pass
                    return NodeFilter.FILTER_ACCEPT;
                }
            });
            // Collect first -- mutating during the walk invalidates the walker.
            var targets = [];
            var n;
            while ((n = walker.nextNode())) targets.push(n);
            targets.forEach(function(textNode) {
                var segs = segmentText(textNode.nodeValue);
                var hasMath = segs.some(function(s) { return s.type === 'math'; });
                if (!hasMath) return;
                var frag = document.createDocumentFragment();
                segs.forEach(function(s) {
                    if (s.type === 'math') {
                        var span = document.createElement('span');
                        span.setAttribute(ISLAND_FLAG, '1');
                        span.style.unicodeBidi = 'isolate';
                        span.style.direction = 'ltr';
                        span.textContent = s.value;
                        frag.appendChild(span);
                    } else {
                        frag.appendChild(document.createTextNode(s.value));
                    }
                });
                if (textNode.parentNode) textNode.parentNode.replaceChild(frag, textNode);
            });
        }

        // --- TABLE COLUMN ORDERING ---
        // A Hebrew table should read RTL (first column on the right). Per-cell direction is
        // handled by processText; here we only flip column order via dir="rtl" on a stable
        // <table>, and only once confident it's a Hebrew table.
        var TABLE_FLAG = 'data-rtl-table';

        function processTables(root) {
            qsa(root, 'table').forEach(function(t) {
                if (t.getAttribute(TABLE_FLAG) === 'rtl') return;
                if (t.closest(EDITOR_SEL)) return;
                // Native flip: claude.ai stamps dir on the table's wrapper div. If columns
                // already flow RTL under a native dir, adopt it -- only per-cell work remains.
                if (inNativeDirSubtree(t) && getComputedStyle(t).direction === 'rtl') {
                    t.setAttribute(TABLE_FLAG, 'rtl');
                    return;
                }
                var headerCells = Array.from(t.querySelectorAll('thead th'));
                if (!headerCells.length) {
                    var firstRow = t.querySelector('tr');
                    if (firstRow) headerCells = Array.from(firstRow.querySelectorAll('th, td'));
                }
                var headerDirs = headerCells.map(function(c) { return cellDir(c.textContent || ''); });
                var rows = Array.from(t.querySelectorAll('tbody tr'));
                if (!rows.length) rows = Array.from(t.querySelectorAll('tr')).slice(1);
                var firstColDirs = rows.map(function(r) {
                    var cell = r.querySelector('th, td');
                    return cell ? cellDir(cell.textContent || '') : null;
                });
                if (tableDirFromCells(headerDirs, firstColDirs) === 'rtl') {
                    // Native missed this one -- flip the <table> itself (stamped, never the wrapper).
                    t.setAttribute(TABLE_FLAG, 'rtl');
                    stampDir(t, 'rtl');
                }
            });
        }

        function processText(root) {
            // Standard text elements
            qsa(root, 'p, li, h1, h2, h3, h4, h5, h6, blockquote, td, th, summary, label, dt, dd').forEach(function(el) {
                if (el.closest(EDITOR_SEL) || el.closest('pre') || el.closest('.code-block__code')) return;
                if (el.hasAttribute(RTL_SPLIT_FLAG)) return;
                if (isNativeDir(el)) {
                    // Native already directed this block. Add only what native cannot
                    // express; never remove or downgrade its dir. Multi-script lines first,
                    // for either native dir: native gives the whole block one dir, so a
                    // Hebrew quote whose first line is a Latin marker renders backwards.
                    if (hasRTL(el.textContent || '') && hasMultiScriptLines(el)) {
                        splitToDirectionalSpans(el);
                    } else if (el.getAttribute('dir') !== 'rtl' &&
                               detectElDir(el) === 'rtl') {
                        // Disagreement (code-prefixed or Latin-first Hebrew): override.
                        stampDir(el, 'rtl');
                    }
                    if (el.getAttribute('dir') === 'rtl' && el.tagName === 'LI') {
                        el.style.listStylePosition = 'inside';
                    }
                    return;
                }
                var dir = detectElDir(el);
                if (dir) {
                    if (dir === 'rtl' && hasMultiScriptLines(el)) {
                        splitToDirectionalSpans(el);
                        return;
                    }
                    stampDir(el, dir);
                    if (el.tagName === 'LI') {
                        el.style.listStylePosition = (dir === 'rtl') ? 'inside' : '';
                        var parentList = el.closest('ul, ol');
                        if (parentList && dir === 'rtl' && !parentList.hasAttribute('dir')) {
                            stampDir(parentList, 'rtl');
                            var pl = getComputedStyle(parentList).paddingLeft;
                            if (parseFloat(pl) > 0) { parentList.style.paddingRight = pl; parentList.style.paddingLeft = '0'; }
                        }
                    }
                } else {
                    resetDirOrPinLTR(el);
                    if (el.tagName === 'LI') el.style.listStylePosition = '';
                }
            });

            // Lists
            qsa(root, 'ul, ol').forEach(function(el) {
                if (el.closest(EDITOR_SEL) || el.closest('pre')) return;
                if (isNativeDir(el)) {
                    // Native judges a list by its FIRST item only. Overrule ltr only on a
                    // confident majority of item dirs.
                    if (el.getAttribute('dir') !== 'rtl' &&
                            listConfidentDir(el) === 'rtl') {
                        stampDir(el, 'rtl');
                        var npl = getComputedStyle(el).paddingLeft;
                        if (parseFloat(npl) > 0) { el.style.paddingRight = npl; el.style.paddingLeft = '0'; }
                    }
                    return;
                }
                var dir = detectElDir(el);
                if (dir === 'rtl') {
                    stampDir(el, 'rtl');
                    var pl = getComputedStyle(el).paddingLeft;
                    if (parseFloat(pl) > 0) { el.style.paddingRight = pl; el.style.paddingLeft = '0'; }
                } else {
                    resetDirOrPinLTR(el);
                    el.style.paddingRight = ''; el.style.paddingLeft = '';
                }
            });
        }

        // Universal: process ANY leaf text container (dialogs, tooltips, etc.)
        function processContainers(root) {
            qsa(root, 'div, span, button, a, label').forEach(function(el) {
                if (el.closest('pre') || el.closest('code') || el.closest(EDITOR_SEL)) return;
                // A subtree under native dir control is native's problem space: its inline
                // spans are React-owned and the block dir already resolves them.
                if (inNativeDirSubtree(el)) return;
                if (el.hasAttribute(RTL_SPLIT_FLAG)) return;
                if (el.hasAttribute(ISLAND_FLAG)) return;
                var parent = el.parentElement;
                if (parent && parent.hasAttribute(RTL_SPLIT_FLAG)) return;
                if (el.querySelector('p, div, ul, ol, h1, h2, h3, h4, h5, h6, pre, table')) return;
                if (/^(P|LI|H[1-6]|BLOCKQUOTE|TD|TH|UL|OL)$/.test(el.tagName)) return;
                var text = (el.textContent || '').trim();
                if (text.length < 2) return;
                if (hasRTL(text)) {
                    if (hasMultiScriptLines(el)) {
                        splitToDirectionalSpans(el);
                    } else {
                        stampDir(el, detectTextDir(text) || 'rtl');
                        el.style.textAlign = 'start';
                    }
                } else if (el.hasAttribute('dir')) {
                    unstampDir(el);
                    el.style.textAlign = '';
                }
            });
        }

        function processInput() {
            document.querySelectorAll(WRITING_SEL).forEach(function(input) {
                var text = input.textContent || input.innerText || '';
                var dir = detectTextDir(text);
                if (dir === 'rtl') {
                    input.style.direction = 'rtl'; input.style.textAlign = 'right'; input.style.paddingRight = '25px';
                } else {
                    input.style.direction = 'ltr'; input.style.textAlign = 'left'; input.style.paddingRight = '';
                }
            });
        }

        function processAll() {
            isolateMath(document.body);
            processText(document);
            processContainers(document.body);
            processTables(document.body);
            processInput();
            forceCodeLTR(document.body);
        }

        function injectStyles() {
            if (document.getElementById('claude-rtl-styles')) return;
            var s = document.createElement('style');
            s.id = 'claude-rtl-styles';
            s.textContent = [
                'p:not([dir]),li:not([dir]),h1:not([dir]),h2:not([dir]),h3:not([dir]),h4:not([dir]),h5:not([dir]),h6:not([dir]),blockquote:not([dir]),td:not([dir]),th:not([dir]),summary:not([dir]),label:not([dir]),legend:not([dir]),dt:not([dir]),dd:not([dir]),figcaption:not([dir]),caption:not([dir]){unicode-bidi:plaintext!important;text-align:start!important}',
                'pre,.code-block__code,.relative.group\\/copy{unicode-bidi:embed!important;direction:ltr!important;text-align:left!important}',
                'code{unicode-bidi:isolate!important;direction:ltr!important}',
                // Raw LaTeX islands and rendered math are isolated LTR units.
                '[data-rtl-island]{unicode-bidi:isolate!important;direction:ltr!important}',
                '.katex,.katex-display,mjx-container{unicode-bidi:isolate!important;direction:ltr!important}',
                // Hebrew tables: flip column order; cells keep their own direction.
                'table[dir="rtl"]{direction:rtl!important}',
                // Scoped to patch-owned dirs: native-dir'd blocks have their own layout
                // children (word-fade spans) that a blanket plaintext rule disturbs.
                '[data-rtl-managed][dir]{text-align:start!important}[data-rtl-managed][dir="rtl"]{direction:rtl!important}[data-rtl-managed][dir="ltr"]{direction:ltr!important}',
                '[data-rtl-managed][dir]>*:not([dir]):not(pre):not(code):not(.code-block__code){unicode-bidi:plaintext;text-align:start}',
                // RTL: flip sidebar truncation gradient to fade the LEFT edge (issue #7).
                '[dir="rtl"][class*="mask-image:linear-gradient(to_right"]{-webkit-mask-image:linear-gradient(to left,hsl(var(--always-black)) 85%,transparent 99%)!important;mask-image:linear-gradient(to left,hsl(var(--always-black)) 85%,transparent 99%)!important}',
                '.group:hover [dir="rtl"][class*="mask-image:linear-gradient(to_right"],.group:focus-within [dir="rtl"][class*="mask-image:linear-gradient(to_right"],[data-menu-open="true"] [dir="rtl"][class*="mask-image:linear-gradient(to_right"]{-webkit-mask-image:linear-gradient(to left,hsl(var(--always-black)) 60%,transparent 78%)!important;mask-image:linear-gradient(to left,hsl(var(--always-black)) 60%,transparent 78%)!important}'
            ].join('');
            document.head.appendChild(s);
        }

        // Route glyphs in CUSTOM_FONT_SCOPE to CUSTOM_FONT without touching any other
        // script. @font-face + local() (+ unicode-range for the script-limited scopes)
        // defines a scoped family that silently no-ops when the font isn't installed.
        // To win over claude.ai's own stacks WITHOUT overriding its font variables
        // (fragile; the reason PR #19's approach was rejected), every same-origin
        // font-family declaration is re-declared verbatim in a shadow stylesheet with
        // the scoped family prepended -- appended last so source order settles the
        // tie. Idempotent; re-run as the SPA's split CSS chunks arrive.
        function injectCustomFont() {
            if (!CUSTOM_FONT || !document.head || !document.body) return;
            var FAM = 'claude-rtl-custom';
            var RANGES = {
                arabic: 'U+0600-06FF,U+0750-077F,U+08A0-08FF,U+FB50-FDFF,U+FE70-FEFF',
                hebrew: 'U+0590-05FF,U+FB1D-FB4F'
            };
            // 'all' (or anything unknown) -> no unicode-range: the face covers every
            // glyph the font supplies; glyphs it lacks fall through to the next family.
            var range = RANGES[CUSTOM_FONT_SCOPE] || '';
            var css = [];

            // Weight-specific faces via full + PostScript names (the static-TTF naming
            // convention Vazirmatn and most families follow). A missing name just makes
            // local() fail and the browser synthesize from the closest weight.
            [['', 'Regular', '400'], [' Medium', 'Medium', '500'],
             [' SemiBold', 'SemiBold', '600'], [' Bold', 'Bold', '700']].forEach(function(w) {
                css.push('@font-face{font-family:"' + FAM + '";src:local("' + CUSTOM_FONT + w[0] +
                    '"),local("' + CUSTOM_FONT + '-' + w[1] + '");font-weight:' + w[2] +
                    (range ? ';unicode-range:' + range : '') + '}');
            });

            // Baseline for text that gets its stack purely by inheritance from <body>.
            // Strip our own family before re-reading, or re-runs would stack it up.
            var base = '';
            try { base = getComputedStyle(document.body).fontFamily || ''; } catch (e) {}
            base = base.replace(new RegExp('^\\s*["\']?' + FAM + '["\']?\\s*,\\s*'), '');
            if (base && !/mono/i.test(base)) css.push('body{font-family:"' + FAM + '",' + base + '}');

            function scanRules(rules, prefix, suffix) {
                for (var i = 0; i < rules.length; i++) {
                    var r = rules[i];
                    if (r.type === 1 && r.selectorText && r.style) {
                        var ff = r.style.getPropertyValue('font-family');
                        if (!ff || ff.indexOf(FAM) !== -1) continue;
                        var bang = r.style.getPropertyPriority('font-family') ? ' !important' : '';
                        // A mono stack must stay mono even for Arabic glyphs inside
                        // code; icon/math faces map codepoints privately; CSS-wide
                        // keywords can't take a prefix. These are still re-declared
                        // VERBATIM, in place: every font-family rule is copied in its
                        // original order, so a prefixed copy of an earlier rule can't
                        // overtake a later mono rule it used to lose to
                        // (e.g. class="font-claude-response font-mono").
                        var keep = /mono|icon|katex|emoji|math/i.test(ff) ||
                            /^\s*(inherit|initial|unset|revert|revert-layer)\s*$/i.test(ff);
                        css.push(prefix + r.selectorText + '{font-family:' + (keep ? '' : '"' + FAM + '",') + ff + bang + '}' + suffix);
                    } else if (r.cssRules && r.cssRules.length) {
                        // claude.ai (Tailwind v4) keeps nearly every font-family inside
                        // @layer base/components/utilities. Re-entering the same named
                        // layer keeps each copy in its original cascade layer; anonymous
                        // layers can't be re-entered and are skipped.
                        var at = '';
                        if (typeof CSSLayerBlockRule !== 'undefined' && r instanceof CSSLayerBlockRule) {
                            if (r.name) at = '@layer ' + r.name;
                        } else if (typeof CSSScopeRule !== 'undefined' && r instanceof CSSScopeRule) {
                            // A prelude-less @scope is bound to its <style>'s parent;
                            // a copy in our sheet would widen it to the whole page.
                            if (r.start) at = '@scope (' + r.start + ')' + (r.end ? ' to (' + r.end + ')' : '');
                        } else if (typeof CSSContainerRule !== 'undefined' && r instanceof CSSContainerRule) {
                            at = '@container ' + r.conditionText;
                        } else if (r.type === 12) {
                            at = '@supports ' + r.conditionText;
                        } else if (r.type === 4) {
                            at = '@media ' + r.conditionText;
                        }
                        if (at) scanRules(r.cssRules, prefix + at + '{', '}' + suffix);
                    }
                }
            }
            for (var si = 0; si < document.styleSheets.length; si++) {
                var sheet = document.styleSheets[si];
                if (sheet.ownerNode && sheet.ownerNode.id === 'claude-rtl-custom-font') continue;
                var rules;
                try { rules = sheet.cssRules; } catch (e) { continue; } // cross-origin
                if (rules) scanRules(rules, '', '');
            }

            var text = css.join('');
            var el = document.getElementById('claude-rtl-custom-font');
            if (!el) {
                el = document.createElement('style');
                el.id = 'claude-rtl-custom-font';
            }
            // (Re-)append so the shadow sheet stays behind late-loaded chunk CSS. It goes
            // after <body>, not into <head>: claude.ai loads its CSS via <link>s inside
            // <body>, which would otherwise follow us in document order and win ties.
            var root = document.documentElement;
            if (el.textContent !== text || el.parentNode !== root || el.nextSibling) {
                el.textContent = text;
                root.appendChild(el);
            }
        }

        function init() {
            if (RTL_TEXT) injectStyles();
            if (CUSTOM_FONT) {
                injectCustomFont();
                // The SPA's stylesheets stream in after DOMContentLoaded; re-scan on a
                // tapering schedule instead of observing (cheap, self-terminating).
                [1500, 4000, 10000, 25000].forEach(function(d) { setTimeout(injectCustomFont, d); });
                if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
                    document.fonts.ready.then(function() { injectCustomFont(); });
                }
            }
            if (!RTL_TEXT) return;
            processAll();

            // Input box live direction switching
            document.addEventListener('input', function(e) {
                var t = e.target;
                if (!t || !(t.tagName === 'TEXTAREA' || t.tagName === 'INPUT' || t.isContentEditable)) return;
                var text = t.textContent || t.innerText || t.value || '';
                var dir = detectTextDir(text);
                if (dir === 'rtl') {
                    t.style.direction = 'rtl'; t.style.textAlign = 'right'; t.style.paddingRight = '25px';
                } else {
                    t.style.direction = 'ltr'; t.style.textAlign = 'left'; t.style.paddingRight = '';
                }
            }, true);

            // Watch DOM changes (throttle, not debounce -- process DURING streaming)
            var pendingMuts = [];

            // Structural loop-breaker (issue #33): a freeze loop needs "editor mutation ->
            // schedule -> write into editor -> editor mutation". Dropping editor-internal
            // records at intake cuts that chain at its first link.
            function mutInsideEditor(m) {
                var t = m.target;
                var el = (t && t.nodeType === 1) ? t : (t ? t.parentElement : null);
                return !!(el && el.closest && el.closest(EDITOR_SEL));
            }

            function mutInsideStream(m) {
                var t = m.target;
                var el = (t && t.nodeType === 1) ? t : (t ? t.parentElement : null);
                return !!(el && el.closest && el.closest(STREAM_HOST_SEL));
            }

            // One-shot settle pass: after a stream host goes quiet, run the deferred math
            // isolation over it (islands skipped mid-stream).
            var settleTimer = null;
            function scheduleStreamSettle() {
                lastStreamMut = Date.now();
                if (settleTimer) clearTimeout(settleTimer);
                settleTimer = setTimeout(function() {
                    settleTimer = null;
                    document.querySelectorAll(STREAM_HOST_SEL).forEach(function(h) {
                        isolateMath(h);
                    });
                }, STREAM_QUIET_MS + 100);
            }

            var obs = new MutationObserver(function(muts) {
                var relevant = [];
                var touchedStream = false;
                for (var i = 0; i < muts.length; i++) {
                    var m = muts[i];
                    if (m.addedNodes.length === 0 && m.type !== 'characterData') continue;
                    if (mutInsideEditor(m)) continue;
                    if (!touchedStream && mutInsideStream(m)) touchedStream = true;
                    relevant.push(m);
                }
                if (touchedStream) scheduleStreamSettle();
                if (!relevant.length) return;
                for (var j = 0; j < relevant.length; j++) pendingMuts.push(relevant[j]);
                if (window._rtlT) return; // throttle: already scheduled
                window._rtlT = setTimeout(function() {
                    window._rtlT = null;
                    var toProcess = pendingMuts;
                    pendingMuts = [];
                    var roots = new Set();
                    toProcess.forEach(function(m) {
                        m.addedNodes.forEach(function(n) { if (n.nodeType === 1) roots.add(n); });
                        if (m.type === 'characterData' && m.target.parentElement) roots.add(m.target.parentElement);
                    });
                    var expanded = new Set(roots);
                    roots.forEach(function(r) {
                        if (!r.closest) return;
                        var txt = r.closest('p, li, h1, h2, h3, h4, h5, h6, blockquote, td, th, summary, label, dt, dd');
                        if (txt) expanded.add(txt);
                        var list = r.closest('ul, ol');
                        if (list) expanded.add(list);
                        var tbl = r.closest('table');
                        if (tbl) expanded.add(tbl);
                    });
                    roots = expanded;
                    if (roots.size > 0 && roots.size <= 30) {
                        roots.forEach(function(r) {
                            isolateMath(r);
                            processText(r);
                            processContainers(r);
                            processTables(r);
                            forceCodeLTR(r);
                        });
                        processInput();
                    } else {
                        processAll();
                    }
                }, 50);
            });
            obs.observe(document.body, { childList: true, subtree: true, characterData: true });
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', init);
        } else { init(); }
    } catch(e) { console.error('[Claude RTL]', e); }
})();
// --- CLAUDE RTL PATCH END ---

// --- CLAUDE PATCH WELCOME BANNER START ---
;(function() {
    'use strict';
    try {
        if (typeof document === 'undefined' || typeof localStorage === 'undefined') return;
        var FLAG_KEY = 'claude-rtl-patch-welcomed';
        // Tie the banner to the Claude version in the UA, so it shows once per
        // release (the saved flag stops matching) with no manual bump.
        var versionMatch = (navigator.userAgent || '').match(/Claude\/([\d.]+)/);
        var VERSION = versionMatch ? versionMatch[1] : '0';
        if (localStorage.getItem(FLAG_KEY) === VERSION) return;

        function show() {
            if (!document.body || document.getElementById('claude-rtl-welcome-banner')) return;
            var bar = document.createElement('div');
            bar.id = 'claude-rtl-welcome-banner';
            bar.dir = 'rtl';
            bar.style.cssText = [
                'position:fixed', 'top:12px', 'left:50%',
                'transform:translateX(-50%)',
                'z-index:2147483647',
                'background:#1f1f1f', 'color:#fff',
                'border:1px solid #3a3a3a', 'border-radius:10px',
                'padding:10px 14px', 'font:14px/1.4 system-ui,sans-serif',
                'box-shadow:0 6px 20px rgba(0,0,0,.4)',
                'display:flex', 'gap:12px', 'align-items:center',
                'max-width:560px'
            ].join(';');
            bar.innerHTML =
                '<span style="font-size:18px">\u2713</span>' +
                '<span style="flex:1">\u05d4\u05e4\u05d0\u05d8\u05e5\' \u05d4\u05d5\u05d7\u05dc \u05d1\u05d4\u05e6\u05dc\u05d7\u05d4 \u2014 \u05ea\u05de\u05d9\u05db\u05ea RTL \u05d5\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05e4\u05ea\u05d5\u05e8\u05d9 \u05d4\u05d7\u05dc\u05d5\u05df \u05e4\u05e2\u05d9\u05dc\u05d9\u05dd.</span>' +
                '<button id="claude-rtl-banner-close" style="background:transparent;color:#aaa;border:0;font-size:20px;cursor:pointer;padding:0 4px" aria-label="close">\u00d7</button>';
            document.body.appendChild(bar);

            function dismiss() {
                localStorage.setItem(FLAG_KEY, VERSION);
                bar.remove();
                document.removeEventListener('click', dismiss, true);
            }
            document.addEventListener('click', dismiss, true);
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', show);
        } else { show(); }
    } catch(e) { console.error('[Claude Welcome Banner]', e); }
})();
// --- CLAUDE PATCH WELCOME BANNER END ---
'@

# Main-process snippet (NOT renderer): forces Chromium's UI direction to LTR, fixing
# the native preview window jumping left and title-bar control placement on RTL OS
# locales (Chromium otherwise draws native child windows with WS_EX_LAYOUTRTL).
# Injected at the top of the main entry (index.pre.js) before app 'ready'. Kept tiny
# and DOM-free to avoid interfering with MCP startup (#14).
$MAIN_INJECTION_CODE = @'
// --- CLAUDE RTL MAIN PATCH START ---
;(function(){
    try {
        if (global.__claudeRtlMainPatched) return;
        global.__claudeRtlMainPatched = true;
        var app = require('electron').app;
        if (app && app.commandLine && typeof app.commandLine.appendSwitch === 'function') {
            app.commandLine.appendSwitch('force-ui-direction', 'ltr');
        }
    } catch (e) { try { console.error('[Claude RTL Main]', e); } catch (_) {} }
})();
// --- CLAUDE RTL MAIN PATCH END ---
'@

# OPTIONAL ENGLISH APP LOCALE
# Claude 19+ mirrors its window frame (title bar, sidebar, header) on Windows when
# navigator.language is an RTL language, even though no RTL UI translation exists
# and the in-app language is English. Pinning the app locale to an English one
# (it drives navigator.language and Accept-Language) keeps the layout LTR. Only
# locales Chromium ships a .pak for take effect, so en-IL maps to en-GB (same
# day/month order and 24h clock). Must run before app ready, like the
# force-ui-direction switch.
$FORCE_EN_LOCALE_MAIN_CODE = @'
// --- CLAUDE FORCE EN LOCALE START ---
;(function(){
    try {
        if (global.__claudeForceEnLocale) return;
        global.__claudeForceEnLocale = true;
        var LOCALE = '__FORCE_EN_LOCALE__';
        if (LOCALE.indexOf('__') === 0) LOCALE = 'en-US';
        var app = require('electron').app;
        if (app && app.commandLine && typeof app.commandLine.appendSwitch === 'function' &&
                !app.commandLine.hasSwitch('lang')) {
            app.commandLine.appendSwitch('lang', LOCALE);
        }
    } catch (e) { try { console.error('[Claude Force EN Locale]', e); } catch (_) {} }
})();
// --- CLAUDE FORCE EN LOCALE END ---
'@

# OPTIONAL HEBREW INTERFACE
# claude.ai ships Anthropic's own Hebrew UI catalog but leaves "he" out of the
# language menu. This renderer snippet adds it (and in 'auto' mode switches the
# interface to Hebrew once) from the page's MAIN world. Source: src/hebrew-ui.js,
# spliced in by tools/build-payload.ps1. Appended to the renderer payload; the
# mode placeholder is replaced at patch time.
$HEBREW_UI_CODE = @'
// --- CLAUDE HEBREW UI START ---
// Hebrew interface (optional, -HebrewUi menu|auto).
// claude.ai already ships Anthropic's own Hebrew UI catalog (/i18n/s/he.json) and
// lists "he" as an RTL locale; only the language picker leaves it out. The picker
// offers the base locales plus GrowthBook dynamic config "witty_scone_main"
// ("released"), which arrives in GET /edge-api/bootstrap/<org>/app_start. This
// adds "he" to that list in the page's MAIN world, so Hebrew can be picked, and
// in "auto" mode switches the interface to Hebrew once. No translation is shipped.
//
// The server refuses "he" as the account locale (PUT /api/account_profile -> 400),
// and the picker only switches when that save succeeds. So that one request (a
// locale-only change to "he") is answered in the page: the profile is read (GET)
// and handed back with locale "he"; nothing is written to the account. The choice
// lives in claude.ai's localStorage (spa:locale). While it is Hebrew, the account
// locale in the bootstrap is reported as "he" too, or the app would switch back to
// the account's language on load.
//
// Prepended to the renderer bundles with the RTL payload. Only the claude.ai top
// frame of a preload with require('electron') acts; everywhere else this is a no-op.
// On any doubt the original response is handed back untouched (English stays).
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1.
;(function () {
    'use strict';

    /*HEBREW-UI-BEGIN*/
    function claudeHebrewUi(cfg) {
        'use strict';
        var LOCALE = 'he';
        var LS_APPLIED = 'claude-rtl-patch:hebrew-ui-applied';
        var LS_PREV = 'claude-rtl-patch:hebrew-ui-prev';
        var SPA_LOCALE = 'spa:locale';
        var SPA_SOURCE = 'spa:locale-source';
        var BOOTSTRAP_PATH = /^\/edge-api\/bootstrap\/[^\/]+\/app_start$/;
        var PROFILE_PATH = '/api/account_profile';

        // ---- pure helpers (unit-tested) ------------------------------------------
        function normalizeMode(m) { return m === 'auto' || m === 'menu' ? m : 'off'; }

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
            } catch (_) { return false; }
        }

        // A "released locales" list always carries the base locales.
        function isReleasedList(v) {
            if (!Array.isArray(v) || v.indexOf('en-US') < 0 || v.indexOf('de-DE') < 0) return false;
            for (var i = 0; i < v.length; i++) if (typeof v[i] !== 'string') return false;
            return true;
        }

        // Adds the locale to every "released" list: defaultValue, rule force values
        // and rule variations, so a targeting rule cannot hide it again.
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

        // opts: { catalogs: [..] | null, localChoice: 'he'|other|null }.
        // Returns { text, changed, reason }; text is the original when unchanged.
        function rewriteBootstrapText(text, opts) {
            opts = opts || {};
            function same(reason) { return { text: text, changed: false, reason: reason }; }
            if (typeof text !== 'string' || text.indexOf('"released"') < 0) return same('no-released');
            if (Array.isArray(opts.catalogs) && opts.catalogs.indexOf(LOCALE) < 0) return same('no-catalog');
            var payload;
            try { payload = JSON.parse(text); } catch (_) { return same('bad-json'); }
            var r = addLocaleToFeatures(findFeatures(payload), LOCALE);
            if (!r.found) return same('no-feature');
            var localeChanged = false;
            if (opts.localChoice === LOCALE && typeof payload.locale === 'string' && payload.locale !== LOCALE) {
                payload.locale = LOCALE;
                localeChanged = true;
            }
            if (!r.changed && !localeChanged) return same('already');
            return { text: JSON.stringify(payload), changed: true, reason: 'ok' };
        }

        // localStorage writes before claude.ai's first-paint script picks a locale.
        // "auto" switches to Hebrew ONCE (remembering the previous choice); after
        // that the user's own pick in the language menu is respected.
        function planLocaleStorage(mode, ls) {
            var plan = { set: {}, remove: [] };
            function get(k) { return ls && typeof ls[k] === 'string' ? ls[k] : null; }
            if (mode === 'auto' && get(LS_APPLIED) !== '1') {
                plan.set[LS_PREV] = JSON.stringify({ locale: get(SPA_LOCALE), source: get(SPA_SOURCE) });
                plan.set[LS_APPLIED] = '1';
                plan.set[SPA_LOCALE] = LOCALE;
                plan.set[SPA_SOURCE] = 'user_choice';
            }
            return plan;
        }

        function isProfileUrl(url, base) {
            try {
                var u = new URL(String(url), base || 'https://claude.ai/');
                return u.hostname === 'claude.ai' && u.pathname === PROFILE_PATH;
            } catch (_) { return false; }
        }

        // True for a profile update that sets the locale to Hebrew and nothing else.
        function isLocaleOnlyUpdate(method, bodyText) {
            var m = String(method || '').toUpperCase();
            if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return false;
            var body;
            try { body = JSON.parse(bodyText); } catch (_) { return false; }
            if (!body || typeof body !== 'object' || Array.isArray(body)) return false;
            var keys = Object.keys(body);
            return keys.length === 1 && keys[0] === 'locale' && body.locale === LOCALE;
        }

        // The profile JSON with locale "he", or null if it is not a JSON object.
        function profileWithLocale(text) {
            try {
                var p = JSON.parse(text);
                if (!p || typeof p !== 'object' || Array.isArray(p)) return null;
                p.locale = LOCALE;
                return JSON.stringify(p);
            } catch (_) { return null; }
        }

        var api = {
            LOCALE: LOCALE, LS_APPLIED: LS_APPLIED, LS_PREV: LS_PREV, SPA_LOCALE: SPA_LOCALE, SPA_SOURCE: SPA_SOURCE,
            normalizeMode: normalizeMode, parseCatalogLocales: parseCatalogLocales, isBootstrapUrl: isBootstrapUrl,
            isReleasedList: isReleasedList, addLocaleToFeatures: addLocaleToFeatures, findFeatures: findFeatures,
            rewriteBootstrapText: rewriteBootstrapText, planLocaleStorage: planLocaleStorage,
            isProfileUrl: isProfileUrl, isLocaleOnlyUpdate: isLocaleOnlyUpdate, profileWithLocale: profileWithLocale
        };
        if (cfg && cfg.exportOnly) return api;

        // ---- page wiring (claude.ai MAIN world) -------------------------------------
        try {
            if (typeof window === 'undefined' || window.top !== window) return;
            if (location.hostname !== 'claude.ai' || typeof window.fetch !== 'function') return;
            if (window.__claudeRtlHebrewUi) return;
            Object.defineProperty(window, '__claudeRtlHebrewUi', { value: true });
        } catch (_) { return; }
        var mode = normalizeMode(cfg && cfg.mode);
        if (mode === 'off') return;

        var store = null;
        try { store = window.localStorage; } catch (_) {}
        function lsGet(k) { try { return store ? store.getItem(k) : null; } catch (_) { return null; } }

        try {
            if (store) {
                var plan = planLocaleStorage(mode, {
                    'claude-rtl-patch:hebrew-ui-applied': lsGet(LS_APPLIED),
                    'spa:locale': lsGet(SPA_LOCALE), 'spa:locale-source': lsGet(SPA_SOURCE)
                });
                Object.keys(plan.set).forEach(function (k) { store.setItem(k, plan.set[k]); });
                plan.remove.forEach(function (k) { store.removeItem(k); });
            }
        } catch (_) {}

        function catalogs() {
            try {
                var m = document.querySelector('meta[name="i18n-catalogs"]');
                return m ? parseCatalogLocales(m.getAttribute('data-i18n-catalogs') || '') : null;
            } catch (_) { return null; }
        }

        function rewrite(text) {
            return rewriteBootstrapText(text, { catalogs: catalogs(), localChoice: lsGet(SPA_LOCALE) });
        }

        var nativeFetch = window.fetch;
        function patchResponse(resp) {
            try {
                if (!resp || !resp.ok) return resp;
                var type = resp.headers.get('content-type') || '';
                if (type && !/json/i.test(type)) return resp;
                return resp.clone().text().then(function (text) {
                    var r = rewrite(text);
                    if (!r.changed) return resp;
                    var h = new Headers(resp.headers);
                    h.delete('content-length');
                    h.delete('content-encoding');
                    var out = new Response(r.text, { status: resp.status, statusText: resp.statusText, headers: h });
                    try {
                        Object.defineProperty(out, 'url', { value: resp.url });
                        Object.defineProperty(out, 'redirected', { value: resp.redirected });
                    } catch (_) {}
                    return out;
                }, function () { return resp; });
            } catch (_) { return resp; }
        }

        function reqUrl(input) {
            try {
                if (typeof input === 'string') return input;
                if (input instanceof URL) return input.href;
                if (input && typeof input.url === 'string') return input.url;
            } catch (_) {}
            return '';
        }
        function reqMethod(input, init) {
            try { return String((init && init.method) || (input && typeof input === 'object' && input.method) || 'GET').toUpperCase(); }
            catch (_) { return 'GET'; }
        }

        function hebrewAvailable() {
            var c = catalogs();
            return c === null || c.indexOf(LOCALE) >= 0;
        }

        // Answers the picker's "save Hebrew" request in the page (see isLocaleOnlyUpdate);
        // on any trouble the real request goes out and the app reports its own error.
        function answerLocaleUpdate(self, args, url, init) {
            var real = function () { return nativeFetch.apply(self, args); };
            try {
                var h = new Headers(init.headers || undefined);
                h.delete('content-type');
                return nativeFetch.call(self, url, { method: 'GET', headers: h, credentials: init.credentials || 'same-origin' })
                    .then(function (res) {
                        if (!res.ok) return real();
                        return res.text().then(function (text) {
                            var body = profileWithLocale(text);
                            return body === null ? real()
                                : new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
                        });
                    }, real);
            } catch (_) { return real(); }
        }

        var wrapped = function fetch(input, init) {
            try {
                if (init && typeof init.body === 'string' && isLocaleOnlyUpdate(reqMethod(input, init), init.body) &&
                        isProfileUrl(reqUrl(input), location.href) && hebrewAvailable()) {
                    return answerLocaleUpdate(this, arguments, reqUrl(input), init);
                }
            } catch (_) {}
            var p = nativeFetch.apply(this, arguments);
            try {
                if (reqMethod(input, init) === 'GET' && isBootstrapUrl(reqUrl(input), location.href)) {
                    return p.then(patchResponse);
                }
            } catch (_) {}
            return p;
        };
        try { Object.defineProperty(wrapped, 'toString', { value: function () { return nativeFetch.toString(); } }); } catch (_) {}
        window.fetch = wrapped;
    }
    /*HEBREW-UI-END*/

    // No module.exports here on purpose: this text is also prepended to main-process
    // CommonJS chunks, whose exports must never be touched. The unit tests evaluate
    // the function between the HEBREW-UI markers instead.
    try {
        if (typeof window === 'undefined' || typeof require !== 'function') return;
        if (window.__claudeRtlHebrewUiPreload) return; // once per window, like the RTL payload
        window.__claudeRtlHebrewUiPreload = true;
        if (window.top !== window || location.hostname !== 'claude.ai') return;
        var cfg = { mode: '__HEBREW_UI_MODE__' };
        if (cfg.mode.indexOf('__') === 0) return; // unreplaced placeholder: stay off
        var electron = require('electron');
        if (process.contextIsolated === false) { claudeHebrewUi(cfg); return; }
        if (electron.contextBridge && typeof electron.contextBridge.executeInMainWorld === 'function') {
            electron.contextBridge.executeInMainWorld({ func: claudeHebrewUi, args: [cfg] });
        } else if (electron.webFrame) {
            electron.webFrame.executeJavaScript('(' + claudeHebrewUi.toString() + ')(' + JSON.stringify(cfg) + ')');
        }
    } catch (e) { try { console.error('[Claude Hebrew UI]', e); } catch (_) {} }
})();
// --- CLAUDE HEBREW UI END ---
'@

# OPTIONAL BROWSER FINGERPRINT FIX
# Preview-session preload: fixes window.chrome, userAgentData, screen, DPR,
# permissions, Notification.permission, hasFocus, navigator.languages in the
# page's main world. Written to $RtlStateDir\fp-preload.js (admin-only) at patch
# time; the main payload loads it only if its SHA-256 matches. Source:
# src/browser-fp-preload.js, spliced in by tools/build-payload.ps1.
$BROWSER_FP_PRELOAD_CODE = @'
// --- CLAUDE BROWSER FP PRELOAD START ---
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
// --- CLAUDE BROWSER FP PRELOAD END ---
'@

# Main-process side: scopes the fix to launch-preview sessions, cleans the
# User-Agent, fixes sec-ch-ua / accept-language, registers the preload.
# Source: src/browser-fp-main.js, spliced in by tools/build-payload.ps1.
$BROWSER_FP_MAIN_CODE = @'
// --- CLAUDE BROWSER FP MAIN START ---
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
// --- CLAUDE BROWSER FP MAIN END ---
'@

# OPTIONAL CLAUDE CODE IN HEBREW
# Installs/removes the Hebrew hooks, output style and CLAUDE.md rules in the
# user's Claude Code config folder. Source: src/claude-code-hebrew.cjs, spliced
# in by tools/build-payload.ps1; run with node.exe from the admin-only state dir.
$CLAUDE_CODE_HEBREW_HELPER = @'
// --- CLAUDE CODE HEBREW HELPER START ---
'use strict';
// Optional "Claude Code in Hebrew" (patch.ps1 -ClaudeCodeHebrew, menu option F).
// Installs into / removes from a Claude Code config folder (normally ~\.claude):
//   hooks\claude-rtl-hebrew.cjs          the hook script, run by the same node.exe
//                                        the patch uses (no Python needed)
//   settings.json                        four hook entries running it, plus
//                                        "language" / "outputStyle" when not set
//   output-styles\claude-rtl-hebrew.md   the "hebrew" output style
//   CLAUDE.md                            a marked section with the language rules
// Everything it adds is recognizable (the hook file name, the CLAUDE.md markers)
// or recorded in a manifest kept in the patch's admin-only state folder, so
// "remove" takes away exactly that and nothing the user wrote.
// It never takes over an existing setup: other Hebrew hooks, another "hebrew"
// output style or an existing language section in CLAUDE.md are left in place
// and reported, and values the user already set are never changed.
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1.

const fs = require('fs');
const path = require('path');

const HOOK_FILE = 'claude-rtl-hebrew.cjs';
// The first version of this option ran a PowerShell hook; replaced on install.
const OLD_HOOK_FILE = 'claude-rtl-hebrew.ps1';
const STYLE_FILE = 'claude-rtl-hebrew.md';
const STYLE_NAME = 'hebrew';
const LANGUAGE = 'hebrew';
const MD_START = '<!-- claude-rtl-patch:hebrew START. Managed by the Claude RTL patch (option F); changes here are replaced. -->';
const MD_END = '<!-- claude-rtl-patch:hebrew END -->';
// [event, mode argument, matcher]
const EVENTS = [
    ['SessionStart', 'session', 'startup|resume|compact|clear'],
    ['UserPromptSubmit', 'prompt', null],
    ['PostToolUse', 'post', null],
    ['Stop', 'stop', null]
];
// A heading "# <language>" in Hebrew: someone already wrote language rules.
const LANGUAGE_HEADING = /^#{1,6}[ \t]*\u05e9\u05e4\u05d4[ \t]*$/m;

function isLink(p) {
    try { return fs.lstatSync(p).isSymbolicLink(); } catch (_) { return false; }
}

// The elevated patcher writes into a folder the user can change, so it refuses
// to follow a link (symlink or junction) anywhere on the way to a file it writes.
function assertNoLinks(paths) {
    for (const p of paths) {
        if (isLink(p)) throw new Error('refusing to follow a link at ' + p);
    }
}

function readText(p) {
    try { return fs.readFileSync(p, 'utf8').replace(/^\ufeff/, ''); } catch (e) {
        if (e.code === 'ENOENT') return null;
        throw e;
    }
}

function writeAtomic(p, text, bom) {
    const tmp = p + '.claude-rtl-tmp';
    fs.writeFileSync(tmp, (bom ? '\ufeff' : '') + text, 'utf8');
    fs.renameSync(tmp, p);
}

function removeFile(p) {
    try { fs.unlinkSync(p); return true; } catch (e) {
        if (e.code === 'ENOENT') return false;
        throw e;
    }
}

// Both paths absolute and quoted, with forward slashes: the command works the
// same whether Claude Code runs it through Git Bash or cmd.exe, and does not
// depend on node being on the PATH Claude Code sees.
function hookCommand(dir, mode, nodePath) {
    const slash = (s) => s.replace(/\\/g, '/');
    return '"' + slash(nodePath) + '" "' + slash(path.join(dir, 'hooks', HOOK_FILE)) + '" ' + mode;
}

function isOurs(hook) {
    return !!(hook && typeof hook.command === 'string' && /claude-rtl-hebrew\.(cjs|ps1)\b/.test(hook.command));
}

// Commands of other hooks that look like a Hebrew-language setup of their own.
function foreignHebrewHooks(settings) {
    const found = [];
    const hooks = settings && settings.hooks;
    if (!hooks || typeof hooks !== 'object') return found;
    for (const event of Object.keys(hooks)) {
        for (const group of Array.isArray(hooks[event]) ? hooks[event] : []) {
            for (const h of (group && Array.isArray(group.hooks)) ? group.hooks : []) {
                if (h && typeof h.command === 'string' && /hebrew/i.test(h.command) && !isOurs(h)) found.push(h.command);
            }
        }
    }
    return found;
}

// Removes our hook entries and the groups they leave empty; returns how many
// were removed. prune also drops events (and "hooks") left empty; without it
// they stay, so a re-install puts our entries back in the same place.
function stripOurHooks(settings, prune) {
    let removed = 0;
    const hooks = settings.hooks;
    if (!hooks || typeof hooks !== 'object') return 0;
    for (const event of Object.keys(hooks)) {
        if (!Array.isArray(hooks[event])) continue;
        const kept = [];
        for (const group of hooks[event]) {
            if (group && Array.isArray(group.hooks)) {
                const rest = group.hooks.filter(h => !isOurs(h));
                removed += group.hooks.length - rest.length;
                if (rest.length === 0 && group.hooks.length > 0) continue;
                group.hooks = rest;
            }
            kept.push(group);
        }
        if (kept.length || !prune) hooks[event] = kept; else delete hooks[event];
    }
    if (prune && Object.keys(hooks).length === 0) delete settings.hooks;
    return removed;
}

function addOurHooks(settings, dir, nodePath) {
    if (!settings.hooks || typeof settings.hooks !== 'object' || Array.isArray(settings.hooks)) settings.hooks = {};
    for (const [event, mode, matcher] of EVENTS) {
        const group = {};
        if (matcher) group.matcher = matcher;
        group.hooks = [{ type: 'command', command: hookCommand(dir, mode, nodePath), timeout: 15 }];
        if (!Array.isArray(settings.hooks[event])) settings.hooks[event] = [];
        settings.hooks[event].push(group);
    }
}

function detectIndent(text) {
    const m = /\n([ \t]+)"/.exec(text || '');
    return m ? m[1] : 2;
}

// Another output style file (not ours) that declares the name "hebrew".
function foreignStyle(stylesDir) {
    let names;
    try { names = fs.readdirSync(stylesDir); } catch (_) { return null; }
    for (const n of names) {
        if (n === STYLE_FILE || !/\.md$/i.test(n)) continue;
        const text = readText(path.join(stylesDir, n)) || '';
        const fm = /^---\r?\n([\s\S]*?)\r?\n---/.exec(text);
        if (fm && /^name:[ \t]*["']?hebrew["']?[ \t]*$/im.test(fm[1])) return n;
    }
    return null;
}

function stripSection(text) {
    const a = text.indexOf(MD_START);
    if (a === -1) return null;
    const b = text.indexOf(MD_END, a);
    if (b === -1) return null;
    const before = text.slice(0, a).replace(/(\r?\n)+$/, '');
    const after = text.slice(b + MD_END.length).replace(/^(\r?\n)+/, '');
    if (!before) return after;
    if (!after) return before + (/\r\n/.test(text) ? '\r\n' : '\n');
    return before + (/\r\n/.test(text) ? '\r\n\r\n' : '\n\n') + after;
}

function loadManifest(file) {
    try { return JSON.parse(fs.readFileSync(file, 'utf8')) || {}; } catch (_) { return {}; }
}

function saveManifest(file, all) {
    fs.writeFileSync(file, JSON.stringify(all, null, 2) + '\n', 'utf8');
}

function paths(dir) {
    return {
        dir,
        hooksDir: path.join(dir, 'hooks'),
        hookFile: path.join(dir, 'hooks', HOOK_FILE),
        oldHookFile: path.join(dir, 'hooks', OLD_HOOK_FILE),
        stylesDir: path.join(dir, 'output-styles'),
        styleFile: path.join(dir, 'output-styles', STYLE_FILE),
        settings: path.join(dir, 'settings.json'),
        claudeMd: path.join(dir, 'CLAUDE.md')
    };
}

function install(dir, files, manifestFile, nodePath) {
    const p = paths(path.resolve(dir));
    const report = { action: 'install', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (typeof nodePath !== 'string' || !path.isAbsolute(nodePath)) throw new Error('the absolute path of node.exe is required');
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir, p.styleFile, p.settings, p.claudeMd]);

    // Read and validate everything before writing anything.
    const settingsText = readText(p.settings);
    let settings = {};
    if (settingsText !== null && settingsText.trim()) {
        try { settings = JSON.parse(settingsText); } catch (e) {
            throw new Error(p.settings + ' is not valid JSON (' + e.message + '); fix it and apply again');
        }
        if (!settings || typeof settings !== 'object' || Array.isArray(settings)) throw new Error(p.settings + ' is not a JSON object');
    }
    const mdText = readText(p.claudeMd);
    const all = loadManifest(manifestFile);
    const key = p.dir.toLowerCase();
    const mine = Object.assign({ language: false, outputStyle: false, createdClaudeMd: false, createdSettings: false }, all[key] || {});

    fs.mkdirSync(p.dir, { recursive: true });
    fs.mkdirSync(p.hooksDir, { recursive: true });
    fs.mkdirSync(p.stylesDir, { recursive: true });
    assertNoLinks([p.hooksDir, p.stylesDir]);

    writeAtomic(p.hookFile, files.hook, false);
    removeFile(p.oldHookFile);

    // settings.json
    const original = JSON.stringify(settings);
    stripOurHooks(settings, false);
    const foreign = foreignHebrewHooks(settings);
    if (foreign.length) {
        stripOurHooks(settings, true);   // drop events our old entries left empty
        report.hooks = 'skipped';
        report.notes.push('Hebrew hooks of your own are already set (' + foreign[0] + '); not adding a second set.');
    } else {
        addOurHooks(settings, p.dir, nodePath);
        report.hooks = 'installed';
    }
    if (settings.language === undefined) { settings.language = LANGUAGE; mine.language = true; report.language = 'set'; }
    else report.language = settings.language === LANGUAGE ? 'already' : 'kept';
    if (settings.outputStyle === undefined) { settings.outputStyle = STYLE_NAME; mine.outputStyle = true; report.outputStyleSetting = 'set'; }
    else report.outputStyleSetting = settings.outputStyle === STYLE_NAME ? 'already' : 'kept';
    if (JSON.stringify(settings) !== original) {
        const backup = p.settings + '.before-claude-rtl';
        if (settingsText !== null && !fs.existsSync(backup)) fs.writeFileSync(backup, settingsText, 'utf8');
        if (settingsText === null) mine.createdSettings = true;
        writeAtomic(p.settings, JSON.stringify(settings, null, detectIndent(settingsText)) + '\n', false);
    }

    // Output style
    const otherStyle = foreignStyle(p.stylesDir);
    if (otherStyle) {
        removeFile(p.styleFile);
        report.outputStyle = 'skipped';
        report.notes.push('An output style named "hebrew" already exists (' + otherStyle + '); using it.');
    } else {
        writeAtomic(p.styleFile, files.outputStyle, false);
        report.outputStyle = 'installed';
    }

    // CLAUDE.md
    const crlf = mdText !== null && /\r\n/.test(mdText);
    const block = (MD_START + '\n' + files.claudeMd.replace(/\s+$/, '') + '\n' + MD_END + '\n');
    const blockEol = crlf ? block.replace(/\n/g, '\r\n') : block;
    const stripped = mdText === null ? null : stripSection(mdText);
    if (stripped !== null) {
        const nl = crlf ? '\r\n' : '\n';
        writeAtomic(p.claudeMd, (stripped.replace(/(\r?\n)+$/, '') ? stripped.replace(/(\r?\n)+$/, '') + nl + nl : '') + blockEol, false);
        report.claudeMd = 'updated';
    } else if (mdText !== null && LANGUAGE_HEADING.test(mdText)) {
        report.claudeMd = 'skipped';
        report.notes.push('CLAUDE.md already has a language section; left as is.');
    } else if (mdText === null || !mdText.trim()) {
        writeAtomic(p.claudeMd, blockEol, false);
        if (mdText === null) mine.createdClaudeMd = true;
        report.claudeMd = 'installed';
    } else {
        const nl = crlf ? '\r\n' : '\n';
        writeAtomic(p.claudeMd, mdText.replace(/(\r?\n)+$/, '') + nl + nl + blockEol, false);
        report.claudeMd = 'installed';
    }

    all[key] = mine;
    saveManifest(manifestFile, all);
    return report;
}

function remove(dir, manifestFile) {
    const p = paths(path.resolve(dir));
    const report = { action: 'remove', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (!fs.existsSync(p.dir)) { report.hooks = report.outputStyle = report.claudeMd = 'absent'; return report; }
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir, p.styleFile, p.settings, p.claudeMd]);
    const all = loadManifest(manifestFile);
    const key = p.dir.toLowerCase();
    const mine = all[key] || {};

    const settingsText = readText(p.settings);
    if (settingsText !== null && settingsText.trim()) {
        let settings = null;
        try { settings = JSON.parse(settingsText); } catch (e) {
            report.notes.push(p.settings + ' is not valid JSON; its hook entries were left in place.');
        }
        if (settings && typeof settings === 'object' && !Array.isArray(settings)) {
            const n = stripOurHooks(settings, true);
            report.hooks = n ? 'removed' : 'absent';
            if (mine.language && settings.language === LANGUAGE) { delete settings.language; report.language = 'removed'; }
            if (mine.outputStyle && settings.outputStyle === STYLE_NAME) { delete settings.outputStyle; report.outputStyleSetting = 'removed'; }
            if (mine.createdSettings && Object.keys(settings).length === 0) removeFile(p.settings);
            else if (JSON.stringify(settings) !== JSON.stringify(JSON.parse(settingsText))) {
                writeAtomic(p.settings, JSON.stringify(settings, null, detectIndent(settingsText)) + '\n', false);
            }
        }
    } else {
        report.hooks = 'absent';
    }

    removeFile(p.hookFile);
    removeFile(p.oldHookFile);
    report.outputStyle = removeFile(p.styleFile) ? 'removed' : 'absent';

    const mdText = readText(p.claudeMd);
    const stripped = mdText === null ? null : stripSection(mdText);
    if (stripped === null) {
        report.claudeMd = 'absent';
    } else if (!stripped.trim() && mine.createdClaudeMd) {
        removeFile(p.claudeMd);
        report.claudeMd = 'removed';
    } else {
        writeAtomic(p.claudeMd, stripped, false);
        report.claudeMd = 'removed';
    }

    delete all[key];
    saveManifest(manifestFile, all);
    return report;
}

function asciiJson(value) {
    return JSON.stringify(value).replace(/[\u007f-\uffff]/g, c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
}

module.exports = { install, remove, hookCommand, foreignHebrewHooks, stripOurHooks, stripSection, MD_START, MD_END, HOOK_FILE, STYLE_FILE };

if (require.main === module) {
    // Usage: node claude-code-hebrew.cjs install <claudeDir> <files.json> <manifest.json> <node.exe>
    //        node claude-code-hebrew.cjs remove  <claudeDir> <manifest.json>
    const [action, dir, a, b, c] = process.argv.slice(2);
    try {
        let report;
        if (action === 'install' && dir && a && b && c) report = install(dir, JSON.parse(fs.readFileSync(a, 'utf8')), b, c);
        else if (action === 'remove' && dir && a) report = remove(dir, a);
        else throw new Error('usage: claude-code-hebrew.cjs install <dir> <files.json> <manifest.json> <node.exe> | remove <dir> <manifest.json>');
        report.ok = true;
        process.stdout.write(asciiJson(report) + '\n');
    } catch (e) {
        process.stdout.write(asciiJson({ ok: false, error: String(e && e.message || e) }) + '\n');
        process.exitCode = 1;
    }
}
// --- CLAUDE CODE HEBREW HELPER END ---
'@

# The files it installs, as ASCII-escaped JSON (hook script, output style,
# CLAUDE.md section). Sources: src/claude-code-hebrew/*, spliced in by
# tools/build-payload.ps1.
$CLAUDE_CODE_HEBREW_FILES = @'
// --- CLAUDE CODE HEBREW FILES START ---
{
 "hook": "'use strict';\n// claude-rtl-hebrew.cjs -- Claude Code hook that keeps the text Claude shows the\n// user in Hebrew (installed by the Claude RTL patch, option F / -ClaudeCodeHebrew).\n// Runs on the node.exe the patch itself uses; starts in a few hundredths of a\n// second, so it can run after every tool call.\n//\n// One script for four hook events; the first argument says which:\n//   session  SessionStart      the Hebrew reminder (after a compaction, also a note\n//                              that the summary being English changes nothing)\n//   prompt   UserPromptSubmit  the reminder (plus a note when the message itself is\n//                              mostly English: a pasted text or another session's brief)\n//   post     PostToolUse       a warning quoting the last line Claude wrote if it was\n//                              English, otherwise a short reminder every 4th tool call\n//   stop     Stop              blocks a final answer written mostly in English and\n//                              asks for it again in Hebrew (once per turn, never a loop)\n//\n// Writes ASCII-only JSON, so no console code page can garble the Hebrew. Never\n// fails loudly: any error means no output and exit code 0.\n\nconst fs = require('fs');\nconst os = require('os');\nconst path = require('path');\n\nconst MIN_LATIN = 25;          // fewer Latin letters than this = not worth checking\nconst MAX_LATIN_SHARE = 0.5;   // Latin share of all letters above which the text counts as English\nconst REMIND_EVERY = 4;        // post: the routine reminder goes out on every Nth tool call\nconst TAIL_BYTES = 400000;\n\nconst REMINDER = '\u05d7\u05d5\u05d1\u05d4 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05ea \u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4: \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05d1\u05d9\u05df \u05d4\u05db\u05dc\u05d9\u05dd, ' +\n    '\u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05d4\u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05e9\u05de\u05d5\u05ea \u05e9\u05dc\u05d1\u05d9 \u05d4\u05de\u05e9\u05d9\u05de\u05d4, \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05d5\u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u2014 \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4, ' +\n    '\u05d2\u05dd \u05db\u05e9\u05d4\u05e4\u05dc\u05d8 \u05e9\u05dc \u05d4\u05db\u05dc\u05d9\u05dd \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.';\n// A conversation that opens in English tends to stay English, reminders or not.\nconst ENGLISH_PROMPT_NOTE = '\u05e9\u05d9\u05dd \u05dc\u05d1: \u05d4\u05d4\u05d5\u05d3\u05e2\u05d4 \u05d4\u05d6\u05d5 \u05db\u05ea\u05d5\u05d1\u05d4 \u05d1\u05e8\u05d5\u05d1\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05db\u05e0\u05e8\u05d0\u05d4 \u05d4\u05e0\u05d7\u05d9\u05d4 \u05e9\u05db\u05ea\u05d1 \u05e1\u05e9\u05df \u05d0\u05d7\u05e8 \u05d0\u05d5 \u05d8\u05e7\u05e1\u05d8 \u05de\u05d5\u05d3\u05d1\u05e7. ' +\n    '\u05d6\u05d5 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05e2\u05e0\u05d5\u05ea \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea: \u05db\u05d1\u05e8 \u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05ea\u05db\u05ea\u05d5\u05d1, \u05d5\u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05d0\u05d7\u05e8\u05d9\u05d4, \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.';\n// The summary a compaction writes is English.\nconst COMPACT_NOTE = '\u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05e9\u05dc \u05d4\u05e9\u05d9\u05d7\u05d4 \u05e2\u05d3 \u05db\u05d4 \u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05db\u05d9 \u05db\u05da \u05e0\u05d5\u05e6\u05e8 \u05d1\u05d3\u05d7\u05d9\u05e1\u05d4. \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05de\u05e9\u05e0\u05d4 \u05d0\u05ea \u05e9\u05e4\u05ea \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea: ' +\n    '\u05d4\u05de\u05e9\u05da \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.';\nconst POST_REMINDER = '\u05ea\u05d6\u05db\u05d5\u05e8\u05ea: \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 (\u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea, \u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05ea\u05e9\u05d5\u05d1\u05d4 \u05e1\u05d5\u05e4\u05d9\u05ea) \u2014 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.';\n\nfunction clean(text) {\n    return text\n        .replace(/```[\\s\\S]*?```/g, ' ')          // code blocks\n        .replace(/`[^`]*`/g, ' ')                  // inline code\n        .replace(/\\]\\([^)]*\\)/g, ']')              // link targets\n        .replace(/https?:\\/\\/\\S+/g, ' ')           // URLs\n        .replace(/\\S*[\\/\\\\._:=#@$<>{}]\\S*/g, ' ')  // paths, files, identifiers\n        .replace(/\\b[A-Z0-9_]{2,}\\b/g, ' ');       // ALLCAPS / acronyms\n}\n\nfunction isEnglish(text) {\n    if (typeof text !== 'string' || !text) return false;\n    const t = clean(text);\n    const heb = (t.match(/[\\u0590-\\u05ff]/g) || []).length;\n    const lat = (t.match(/[A-Za-z]/g) || []).length;\n    return lat >= MIN_LATIN && lat / Math.max(1, heb + lat) > MAX_LATIN_SHARE;\n}\n\nfunction isRealUserMessage(content) {\n    if (typeof content === 'string') return true;\n    return Array.isArray(content) && content.some(b => b && b.type === 'text');\n}\n\n// The last text Claude wrote in the current turn, read from the end of the\n// transcript only (fast on huge transcripts), walking backwards until the\n// user's last real message.\nfunction lastAssistantText(file) {\n    if (typeof file !== 'string' || !file) return null;\n    let fd;\n    try { fd = fs.openSync(file, 'r'); } catch (_) { return null; }\n    let data, cut;\n    try {\n        const size = fs.fstatSync(fd).size;\n        const start = Math.max(0, size - TAIL_BYTES);\n        const buf = Buffer.alloc(size - start);\n        let read = 0;\n        while (read < buf.length) {\n            const n = fs.readSync(fd, buf, read, buf.length - read, start + read);\n            if (n <= 0) break;\n            read += n;\n        }\n        data = buf.subarray(0, read).toString('utf8');\n        cut = start > 0;\n    } finally { fs.closeSync(fd); }\n    const lines = data.split('\\n');\n    const first = cut ? 1 : 0;   // a cut first line is not JSON\n    for (let i = lines.length - 1; i >= first; i--) {\n        const line = lines[i];\n        if (!/\"type\"\\s*:\\s*\"(user|assistant)\"/.test(line)) continue;\n        let row;\n        try { row = JSON.parse(line); } catch (_) { continue; }\n        const content = row && row.message && row.message.content;\n        if (row.type === 'user') {\n            if (isRealUserMessage(content)) return null;\n        } else if (row.type === 'assistant' && Array.isArray(content)) {\n            const texts = content.filter(b => b && b.type === 'text' && typeof b.text === 'string' && b.text.trim());\n            if (texts.length) return texts[texts.length - 1].text;\n        }\n    }\n    return null;\n}\n\n// Tool calls per session, in a small file under %TEMP%. Returns the new count.\nfunction bumpCounter(sessionId) {\n    const sid = String(sessionId || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 80) || 'default';\n    const dir = path.join(os.tmpdir(), 'claude-rtl-hebrew-hook');\n    const file = path.join(dir, sid + '.count');\n    let n = 0;\n    try { n = parseInt(fs.readFileSync(file, 'ascii').trim(), 10) || 0; } catch (_) { n = 0; }\n    n++;\n    try {\n        fs.mkdirSync(dir, { recursive: true });\n        fs.writeFileSync(file, String(n), 'ascii');\n    } catch (_) { }\n    return n;\n}\n\nfunction firstLine(text, max) {\n    return text.trim().split(/\\r?\\n/)[0].slice(0, max);\n}\n\nfunction asciiJson(value) {\n    return JSON.stringify(value).replace(/[\\u007f-\\uffff]/g, c => '\\\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));\n}\n\n// Returns the hook's JSON output for this input, or null for none.\nfunction respond(mode, data) {\n    if (mode === 'prompt' || mode === 'session') {\n        let msg = REMINDER;\n        if (mode === 'prompt' && isEnglish(data.prompt)) msg += ' ' + ENGLISH_PROMPT_NOTE;\n        else if (mode === 'session' && data.source === 'compact') msg += ' ' + COMPACT_NOTE;\n        const hookEventName = mode === 'prompt' ? 'UserPromptSubmit' : 'SessionStart';\n        return { hookSpecificOutput: { hookEventName, additionalContext: msg } };\n    }\n    if (mode === 'post') {\n        let last = null;\n        try { last = lastAssistantText(data.transcript_path); } catch (_) { last = null; }\n        let msg;\n        if (last && isEnglish(last)) {\n            msg = '\u05d0\u05d6\u05d4\u05e8\u05d4: \u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4 \u05e9\u05db\u05ea\u05d1\u05ea \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d9\u05e6\u05d0\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\"' + firstLine(last, 80) +\n                '\"). \u05de\u05e2\u05db\u05e9\u05d9\u05d5 \u05db\u05ea\u05d5\u05d1 \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3.';\n        } else if (bumpCounter(data.session_id) % REMIND_EVERY === 0) {\n            msg = POST_REMINDER;\n        } else {\n            return null;\n        }\n        return { hookSpecificOutput: { hookEventName: 'PostToolUse', additionalContext: msg } };\n    }\n    // Stop: already blocked once in this turn -> let it end.\n    if (data.stop_hook_active) return null;\n    // Only the final answer: lines from mid-turn were already shown and are\n    // handled by the post mode.\n    let final = data.last_assistant_message;\n    if (!(typeof final === 'string' && final.trim())) {\n        try { final = lastAssistantText(data.transcript_path); } catch (_) { final = null; }\n    }\n    if (!final || !isEnglish(final)) return null;\n    return {\n        decision: 'block',\n        reason: '\u05d1\u05d3\u05d9\u05e7\u05ea \u05e9\u05e4\u05d4 \u05e0\u05db\u05e9\u05dc\u05d4: \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05e9\u05db\u05ea\u05d1\u05ea \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d9\u05e6\u05d0\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\"' + firstLine(final, 120) +\n            '\"). \u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05d3\u05d5\u05e8\u05e9 \u05e9\u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05d2\u05dc\u05d5\u05d9 \u2014 \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d5\u05ea\u05e9\u05d5\u05d1\u05d4 \u05e1\u05d5\u05e4\u05d9\u05ea \u2014 \u05d9\u05d4\u05d9\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. ' +\n            '\u05db\u05ea\u05d5\u05d1 \u05e2\u05db\u05e9\u05d9\u05d5 \u05d0\u05ea \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05de\u05d7\u05d3\u05e9, \u05db\u05d5\u05dc\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea (\u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05db\u05de\u05d5 \u05e9\u05d4\u05dd), ' +\n            '\u05d1\u05dc\u05d9 \u05dc\u05d4\u05e8\u05d9\u05e5 \u05e9\u05d5\u05d1 \u05db\u05dc\u05d9\u05dd.'\n    };\n}\n\nmodule.exports = { respond, isEnglish, lastAssistantText };\n\nif (require.main === module) {\n    const mode = process.argv[2] || 'stop';\n    const chunks = [];\n    process.stdin.on('data', c => chunks.push(c));\n    process.stdin.on('error', () => {});\n    process.stdin.on('end', () => {\n        try {\n            const raw = Buffer.concat(chunks).toString('utf8').replace(/^\\ufeff/, '');\n            if (!raw.trim()) return;\n            const out = respond(mode, JSON.parse(raw) || {});\n            if (out) process.stdout.write(asciiJson(out));\n        } catch (_) { }\n    });\n}\n",
 "outputStyle": "---\nname: hebrew\ndescription: \u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05db\u05d5\u05dc\u05dc \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d5\u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea\nkeep-coding-instructions: true\n---\n\n# \u05e9\u05e4\u05d4: \u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3\n\n\u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 \u05e0\u05db\u05ea\u05d1 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d5\u05e8 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4:\n- \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea \u05d5\u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05d1\u05e1\u05d5\u05e3 \u05db\u05dc \u05ea\u05d5\u05e8.\n- \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05e9\u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05d1\u05d9\u05df \u05e7\u05e8\u05d9\u05d0\u05d5\u05ea \u05dc\u05db\u05dc\u05d9\u05dd \u2014 \u05d2\u05dd \u05d0\u05d7\u05e8\u05d9 \u05e4\u05dc\u05d8 \u05d0\u05e8\u05d5\u05da \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05de\u05db\u05dc\u05d9, \u05de\u05e7\u05d5\u05d1\u05e5 \u05d0\u05d5 \u05de\u05d3\u05e3 \u05d0\u05d9\u05e0\u05d8\u05e8\u05e0\u05d8.\n- \u05d4\u05ea\u05d9\u05d0\u05d5\u05e8 \u05d4\u05e7\u05e6\u05e8 \u05e9\u05dc \u05db\u05dc \u05e4\u05e7\u05d5\u05d3\u05d4, \u05e9\u05de\u05d5\u05ea \u05e9\u05dc\u05d1\u05d9 \u05d4\u05de\u05e9\u05d9\u05de\u05d4, \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd, \u05d4\u05e9\u05d0\u05dc\u05d5\u05ea \u05d5\u05d4\u05db\u05e4\u05ea\u05d5\u05e8\u05d9\u05dd.\n\n\u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8: \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd, \u05e0\u05ea\u05d9\u05d1\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05d8\u05db\u05e0\u05d9\u05d9\u05dd.\n\n\u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05e9\u05d0\u05ea\u05d4 \u05db\u05d5\u05ea\u05d1 \u05dc\u05de\u05e9\u05ea\u05de\u05e9, \u05d1\u05d3\u05d5\u05e7 \u05e9\u05d4\u05d9\u05d0 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. \u05e4\u05dc\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05de\u05d4\u05db\u05dc\u05d9\u05dd \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05e2\u05d1\u05d5\u05e8 \u05dc\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea.\n",
 "claudeMd": "# \u05e9\u05e4\u05d4\n\n\u05db\u05ea\u05d5\u05d1 \u05ea\u05de\u05d9\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05ea \u05db\u05dc \u05de\u05d4 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4:\n- \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05db\u05d5\u05dc\u05dc \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05d1\u05e1\u05d5\u05e3 \u05db\u05dc \u05ea\u05d5\u05e8.\n- \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05e9\u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05d1\u05d9\u05df \u05e7\u05e8\u05d9\u05d0\u05d5\u05ea \u05dc\u05db\u05dc\u05d9\u05dd, \u05d1\u05d0\u05de\u05e6\u05e2 \u05d4\u05de\u05e9\u05d9\u05de\u05d4. \u05db\u05d0\u05df \u05d4\u05d2\u05dc\u05d9\u05e9\u05d4 \u05dc\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea\n  \u05d4\u05db\u05d9 \u05e0\u05e4\u05d5\u05e6\u05d4: \u05d4\u05df \u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05de\u05d9\u05d3 \u05d0\u05d7\u05e8\u05d9 \u05e4\u05dc\u05d8 \u05e9\u05dc \u05db\u05dc\u05d9\u05dd, \u05e7\u05d1\u05e6\u05d9\u05dd \u05d0\u05d5 \u05d3\u05e4\u05d9 \u05d0\u05d9\u05e0\u05d8\u05e8\u05e0\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e4\u05dc\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea\n  \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05db\u05d6\u05d5, \u05d5\u05d3\u05d0 \u05e9\u05d4\u05d9\u05d0 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.\n- \u05e9\u05de\u05d5\u05ea \u05d4\u05e9\u05dc\u05d1\u05d9\u05dd \u05d1\u05e8\u05e9\u05d9\u05de\u05ea \u05d4\u05de\u05e9\u05d9\u05de\u05d5\u05ea.\n- \u05d4\u05ea\u05d9\u05d0\u05d5\u05e8 \u05d4\u05e7\u05e6\u05e8 \u05e9\u05de\u05d5\u05e6\u05d2 \u05dc\u05db\u05dc \u05e4\u05e7\u05d5\u05d3\u05d4 (\u05d4\u05e9\u05d3\u05d4 description).\n- \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05d1\u05e1\u05d5\u05e3 \u05d4\u05ea\u05d5\u05e8: \u05d4\u05e1\u05d9\u05db\u05d5\u05dd, \u05d4\u05e9\u05d0\u05dc\u05d4 \u05d5\u05ea\u05d5\u05d5\u05d9\u05d5\u05ea \u05d4\u05db\u05e4\u05ea\u05d5\u05e8\u05d9\u05dd.\n- \u05db\u05dc \u05e9\u05d0\u05dc\u05d4 \u05d0\u05d5 \u05d7\u05dc\u05d5\u05df \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e2\u05d5\u05e0\u05d4 \u05e2\u05dc\u05d9\u05d5 \u05d1\u05dc\u05d7\u05d9\u05e6\u05d4 \u05e2\u05dc \u05d0\u05e4\u05e9\u05e8\u05d5\u05ea.\n\n\u05d6\u05d4 \u05ea\u05e7\u05e3 \u05dc\u05db\u05dc \u05d0\u05d5\u05e8\u05da \u05d4\u05e1\u05e9\u05df, \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05dc \u05db\u05dc \u05ea\u05d5\u05e8 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4, \u05d2\u05dd \u05d1\u05e1\u05e9\u05e0\u05d9\u05dd \u05d0\u05e8\u05d5\u05db\u05d9\u05dd, \u05d0\u05d7\u05e8\u05d9\n\u05d3\u05d7\u05d9\u05e1\u05ea \u05d4\u05e7\u05e9\u05e8 \u05d5\u05d0\u05d7\u05e8\u05d9 \u05d7\u05d9\u05d3\u05d5\u05e9 \u05e1\u05e9\u05df \u05e9\u05e0\u05e7\u05d8\u05e2. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05d8\u05db\u05e0\u05d9\u05d9\u05dd\n\u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.\n\n## \u05d4\u05e0\u05d7\u05d9\u05d5\u05ea \u05dc\u05e1\u05e9\u05e0\u05d9\u05dd \u05d7\u05d3\u05e9\u05d9\u05dd\n\n\u05db\u05e9\u05d0\u05ea\u05d4 \u05e4\u05d5\u05ea\u05d7 \u05e1\u05e9\u05df \u05d7\u05d3\u05e9 (start_session, hand_off_to_session) \u05d0\u05d5 \u05de\u05e2\u05d1\u05d9\u05e8 \u05de\u05e9\u05d9\u05de\u05d4 \u05dc\u05e1\u05e9\u05df \u05d0\u05d7\u05e8\n(SendMessage), \u05e4\u05ea\u05d7 \u05d0\u05ea \u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05d1\u05e9\u05d5\u05e8\u05d4 \u05d4\u05d6\u05d5, \u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05d3\u05d1\u05e8 \u05d0\u05d7\u05e8:\n\n\u05db\u05ea\u05d5\u05d1 \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea, \u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05e1\u05d9\u05db\u05d5\u05dd. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.\n\n\u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05d4\u05d9\u05d0 \u05d4\u05d4\u05d5\u05d3\u05e2\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05d4\u05e1\u05e9\u05df \u05d4\u05d7\u05d3\u05e9 \u05e8\u05d5\u05d0\u05d4. \u05d0\u05dd \u05d4\u05d9\u05d0 \u05db\u05d5\u05dc\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05d4\u05d5\u05d0 \u05db\u05d5\u05ea\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05db\u05d1\u05e8\n\u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4, \u05d5\u05de\u05de\u05e9\u05d9\u05da \u05db\u05da \u05d2\u05dd \u05de\u05d5\u05dc \u05ea\u05d6\u05db\u05d5\u05e8\u05d5\u05ea. \u05d0\u05ea \u05e9\u05d0\u05e8 \u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05de\u05d5\u05ea\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea.\n"
}
// --- CLAUDE CODE HEBREW FILES END ---
'@

# Direct ASAR patcher (source: src/asar-patch.cjs, spliced in by
# tools/build-payload.ps1). Run with node.exe from the ACL-locked state dir: edits
# only the injected JS entries and keeps app.asar.unpacked entries external.
$ASAR_HELPER_CODE = @'
// --- CLAUDE RTL ASAR HELPER START ---
'use strict';

// Direct ASAR patcher, embedded in patch.ps1 (tools/build-payload.ps1) and run by
// the elevated installer with the system node.exe. Only the JS entries that get
// the RTL payload are rewritten; every other packed file is streamed across
// unchanged -- no extraction, no npm, no network. Unpacked entries (native
// modules living in app.asar.unpacked) keep their header records verbatim, so
// they stay external, unlike an extract + repack round trip.
//
// Integrity records are verified on the source, recomputed for edited files and
// re-verified on the finished output. The destination is created exclusively and
// deleted on any failure, so the caller either gets a verified archive or nothing.
//
// KEEP THIS FILE ASCII-ONLY: it is embedded in patch.ps1, which PowerShell 5.1
// reads with the ANSI code page.

const fs = require('node:fs');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');

const RENDERER_MARKER = 'CLAUDE RTL PATCH START';
const MAIN_MARKER = 'CLAUDE RTL MAIN PATCH START';
const BUILD_DIR = '.vite/build/';
const DEFAULT_MAIN = '.vite/build/index.pre.js';
// Node-side bundles with no DOM: the renderer payload must never reach them (#14).
const SKIP = new Set(['index.js', 'directMcpHost.js', 'nodeHost.js',
    'shellPathWorker.js', 'transcriptSearchWorker.js']);
const MAX_HEADER = 10 * 1024 * 1024; // same cap as Compute-AsarHash in patch.ps1
const CHUNK = 4 * 1024 * 1024;
// A leading "use strict"; must stay the first statement (#36).
const STRICT_RE = /^\s*("use strict"|'use strict')\s*;/;

const sha256 = buf => crypto.createHash('sha256').update(buf).digest('hex');
const align4 = n => Math.ceil(n / 4) * 4;
const leaf = key => key.slice(key.lastIndexOf('/') + 1);

function readAt(fd, length, position) {
    const buf = Buffer.alloc(length);
    for (let done = 0; done < length;) {
        const n = fs.readSync(fd, buf, done, length - done, position + done);
        if (n === 0) throw new Error('Unexpected end of archive');
        done += n;
    }
    return buf;
}

function writeAll(fd, buf) {
    for (let done = 0; done < buf.length;) {
        const n = fs.writeSync(fd, buf, done, buf.length - done);
        if (n === 0) throw new Error('Short write');
        done += n;
    }
}

// Pickle layout: [4][headerSize][headerSize - 4][jsonSize][json, padded to 4].
function readArchive(fd) {
    const size = fs.fstatSync(fd).size;
    if (size < 16) throw new Error('Not an ASAR archive');
    const pre = readAt(fd, 16, 0);
    const headerSize = pre.readUInt32LE(4);
    const jsonSize = pre.readUInt32LE(12);
    if (pre.readUInt32LE(0) !== 4 || jsonSize === 0 || jsonSize > MAX_HEADER ||
        headerSize !== 8 + align4(jsonSize) || pre.readUInt32LE(8) !== headerSize - 4 ||
        8 + headerSize > size) {
        throw new Error('Invalid ASAR header');
    }
    const header = JSON.parse(readAt(fd, jsonSize, 16).toString('utf8'));
    const dataStart = 8 + headerSize;
    const files = [];   // packed entries only
    const unpacked = [];

    (function walk(dir, prefix, depth) {
        if (depth > 64 || !dir || typeof dir.files !== 'object' || dir.files === null || Array.isArray(dir.files)) {
            throw new Error('Invalid ASAR directory: ' + (prefix || '/'));
        }
        for (const name of Object.keys(dir.files)) {
            const entry = dir.files[name];
            const key = prefix + name;
            if (!name || name.includes('/') || !entry || typeof entry !== 'object') {
                throw new Error('Invalid ASAR entry: ' + key);
            }
            if ('files' in entry) { walk(entry, key + '/', depth + 1); continue; }
            if ('link' in entry) continue; // header-only; kept verbatim
            if (!Number.isSafeInteger(entry.size) || entry.size < 0) throw new Error('Invalid size: ' + key);
            if (entry.unpacked) { unpacked.push(key); continue; }
            if (typeof entry.offset !== 'string' || !/^\d+$/.test(entry.offset)) throw new Error('Invalid offset: ' + key);
            const offset = Number(entry.offset);
            if (!Number.isSafeInteger(offset) || dataStart + offset + entry.size > size) {
                throw new Error('Entry out of bounds: ' + key);
            }
            const ig = entry.integrity;
            if (ig !== undefined && (!ig || ig.algorithm !== 'SHA256' || typeof ig.hash !== 'string' ||
                !Number.isSafeInteger(ig.blockSize) || ig.blockSize < 1 || ig.blockSize > 64 * 1024 * 1024 ||
                !Array.isArray(ig.blocks))) {
                throw new Error('Unsupported integrity record: ' + key);
            }
            files.push({ key, entry, offset, size: entry.size });
        }
    })(header, '', 0);

    // Ranges may repeat (deduplicated content) but must not partially overlap.
    const byOffset = files.slice().sort((a, b) => a.offset - b.offset || a.size - b.size);
    for (let i = 1; i < byOffset.length; i++) {
        const prev = byOffset[i - 1], cur = byOffset[i];
        const sameRange = cur.offset === prev.offset && cur.size === prev.size;
        if (!sameRange && cur.offset < prev.offset + prev.size) throw new Error('Overlapping entries: ' + cur.key);
    }
    return { header, files: byOffset, unpacked, dataStart };
}

function integrityOf(buf, blockSize) {
    const blocks = [];
    for (let i = 0; i < buf.length; i += blockSize) blocks.push(sha256(buf.subarray(i, i + blockSize)));
    if (buf.length === 0) blocks.push(sha256(buf));
    return { algorithm: 'SHA256', hash: sha256(buf), blockSize, blocks };
}

function verifyArchive(fd, archive) {
    for (const f of archive.files) {
        const ig = f.entry.integrity;
        if (!ig) continue;
        const whole = crypto.createHash('sha256');
        const blocks = [];
        for (let i = 0; i < f.size; i += ig.blockSize) {
            const buf = readAt(fd, Math.min(ig.blockSize, f.size - i), archive.dataStart + f.offset + i);
            whole.update(buf);
            blocks.push(sha256(buf));
        }
        if (f.size === 0) blocks.push(sha256(Buffer.alloc(0)));
        // @electron/asar 3.x also records a trailing empty-block hash when the size is
        // an exact multiple of blockSize; Electron accepts both forms, so do we.
        const EMPTY = sha256(Buffer.alloc(0));
        if (f.size > 0 && f.size % ig.blockSize === 0 && ig.blocks.length === blocks.length + 1 &&
            ig.blocks[blocks.length] === EMPTY) blocks.push(EMPTY);
        if (whole.digest('hex') !== ig.hash || blocks.length !== ig.blocks.length ||
            blocks.some((b, i) => b !== ig.blocks[i])) {
            throw new Error('Integrity mismatch: ' + f.key);
        }
    }
}

function encodeHeader(header) {
    const json = Buffer.from(JSON.stringify(header), 'utf8');
    if (json.length > MAX_HEADER) throw new Error('ASAR header too large');
    const buf = Buffer.alloc(16 + align4(json.length)); // zero padding
    buf.writeUInt32LE(4, 0);
    buf.writeUInt32LE(buf.length - 8, 4);
    buf.writeUInt32LE(buf.length - 12, 8);
    buf.writeUInt32LE(json.length, 12);
    json.copy(buf, 16);
    return buf;
}

// Inserts the payload after a leading "use strict"; (or prepends it). Returns null
// when the file already carries the marker.
function inject(code, payload, marker) {
    if (code.includes(marker)) return null;
    const m = STRICT_RE.exec(code);
    return m ? m[0] + '\n' + payload + '\n' + code.slice(m[0].length) : payload + '\n' + code;
}

// Decodes strict UTF-8 (a leading BOM is dropped, as the old extract/rewrite flow
// did). Returns null for bytes that would not survive a round trip, so such a file
// is left untouched rather than silently mangled.
function decodeUtf8(buf) {
    const body = buf[0] === 0xEF && buf[1] === 0xBB && buf[2] === 0xBF ? buf.subarray(3) : buf;
    const text = body.toString('utf8');
    return Buffer.from(text, 'utf8').equals(body) ? text : null;
}

function syntaxError(code, isModule) {
    const r = spawnSync(process.execPath, ['--check', '--input-type=' + (isModule ? 'module' : 'commonjs')],
        { input: code, encoding: 'utf8', windowsHide: true, timeout: 120000 });
    if (r.error) return r.error.message;
    return r.status === 0 ? null : (r.stderr || '').trim().split('\n').slice(0, 6).join(' | ') || 'exit ' + r.status;
}

// What the optional browser fingerprint fix assumes about Claude's own code. The
// fix fails safe when one of these stops being true (it just does less), so
// patch.ps1 warns instead, and a Claude update that breaks one is noticed.
// - previewSessions: the built-in browser's sessions are made by
//   session.fromPartition() with a "launch-preview-" partition name.
// - uaReset: Claude's browser tools end mobile emulation with
//   Emulation.setUserAgentOverride {userAgent:""}, which the fix turns back into
//   its desktop override. 'unused' (no override at all) is fine too.
function checkAssumptions(buffers) {
    const has = (b, s) => b.includes(s, 0, 'latin1');
    const previewSessions = buffers.some(b => has(b, 'launch-preview-') && has(b, 'fromPartition('));
    const overriding = buffers.filter(b => has(b, 'Emulation.setUserAgentOverride'));
    const uaReset = overriding.length === 0 ? 'unused'
        : overriding.some(b => has(b, '{userAgent:""}')) ? 'ok' : 'changed';
    return { previewSessions, uaReset };
}

function patchArchive(source, dest, rendererPayload, mainPayload) {
    const started = Date.now();
    const report = {
        ok: true, mainEntry: DEFAULT_MAIN, main: 'missing',
        injected: [], alreadyPatched: [], skipped: [], notUtf8: [], unpacked: [],
        files: 0, bytes: 0, seconds: 0, assumptions: null
    };
    const src = fs.openSync(source, 'r');
    let out = null;
    let created = false;
    try {
        const archive = readArchive(src);
        verifyArchive(src, archive);
        report.files = archive.files.length + archive.unpacked.length;
        const read = f => readAt(src, f.size, archive.dataStart + f.offset);

        let isModule = false;
        const pkg = archive.files.find(f => f.key === 'package.json');
        if (pkg) {
            try {
                const meta = JSON.parse(read(pkg).toString('utf8'));
                if (typeof meta.main === 'string' && meta.main) {
                    report.mainEntry = meta.main.replace(/\\/g, '/').replace(/^(\.\/)+/, '');
                }
                isModule = meta.type === 'module';
            } catch (e) { /* keep the default entry */ }
        }

        report.unpacked = archive.unpacked.filter(k => k.startsWith(BUILD_DIR) && k.endsWith('.js'));
        report.assumptions = checkAssumptions(archive.files
            .filter(f => f.key.startsWith(BUILD_DIR) && f.key.endsWith('.js')).map(read));
        const edits = new Map();
        for (const f of archive.files) {
            if (!f.key.startsWith(BUILD_DIR) || !f.key.endsWith('.js')) continue;
            if (SKIP.has(leaf(f.key))) { report.skipped.push(f.key); continue; }
            const isMain = f.key === report.mainEntry;
            // An empty payload means that half is off (e.g. -Rtl off with no font):
            // leave those files byte-for-byte untouched.
            if (!(isMain ? mainPayload : rendererPayload)) {
                if (isMain) report.main = 'none';
                continue;
            }
            const text = decodeUtf8(read(f));
            if (text === null) { report.notUtf8.push(f.key); continue; }
            const patched = isMain ? inject(text, mainPayload, MAIN_MARKER) : inject(text, rendererPayload, RENDERER_MARKER);
            if (patched === null) {
                if (isMain) report.main = 'already'; else report.alreadyPatched.push(f.key);
                continue;
            }
            if (isMain) {
                // A syntax error in the entry keeps Claude from starting at all, and no
                // try/catch can guard a parse error -- refuse before writing anything.
                const err = syntaxError(patched, isModule);
                if (err) throw new Error('Patched main entry ' + f.key + ' fails node --check: ' + err);
                report.main = 'injected';
            } else {
                report.injected.push(f.key);
            }
            edits.set(f.key, Buffer.from(patched, 'utf8'));
        }

        // New layout: original offset order, edited files resized, repeated ranges of
        // unedited content still shared.
        const writes = [];
        const shared = new Map();
        let offset = 0;
        for (const f of archive.files) {
            const edited = edits.get(f.key);
            const range = f.offset + ':' + f.size;
            if (!edited && shared.has(range)) { f.entry.offset = shared.get(range); continue; }
            f.entry.offset = String(offset);
            if (edited) {
                f.entry.size = edited.length;
                if (f.entry.integrity) f.entry.integrity = integrityOf(edited, f.entry.integrity.blockSize);
            } else {
                shared.set(range, f.entry.offset);
            }
            writes.push({ f, edited });
            offset += edited ? edited.length : f.size;
        }

        out = fs.openSync(dest, 'wx'); // never overwrite or follow an existing path
        created = true;
        writeAll(out, encodeHeader(archive.header));
        for (const { f, edited } of writes) {
            if (edited) { writeAll(out, edited); continue; }
            for (let i = 0; i < f.size; i += CHUNK) {
                writeAll(out, readAt(src, Math.min(CHUNK, f.size - i), archive.dataStart + f.offset + i));
            }
        }
        fs.fsyncSync(out);
        fs.closeSync(out);
        out = null;

        const check = fs.openSync(dest, 'r');
        try {
            const result = readArchive(check);
            verifyArchive(check, result);
            if (result.files.length + result.unpacked.length !== report.files) throw new Error('Entry count changed');
            report.bytes = fs.fstatSync(check).size;
        } finally { fs.closeSync(check); }

        report.seconds = (Date.now() - started) / 1000;
        return report;
    } catch (e) {
        if (out !== null) { try { fs.closeSync(out); } catch (_) { /* already closed */ } }
        if (created) { try { fs.unlinkSync(dest); } catch (_) { /* best effort */ } }
        throw e;
    } finally {
        fs.closeSync(src);
    }
}

// patch.ps1 decodes stdout with the console code page, so keep the JSON pure ASCII.
function asciiJson(value) {
    return JSON.stringify(value).replace(/[\u007f-\uffff]/g, c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));
}

module.exports = { patchArchive, checkAssumptions, readArchive, verifyArchive, encodeHeader, integrityOf, inject, decodeUtf8 };

if (require.main === module) {
    // Usage: node asar-patch.cjs <source.asar> <dest.asar> <renderer-payload.js> <main-payload.js>
    // Prints exactly one JSON line: the report, or { ok: false, error }.
    let result;
    try {
        const [source, dest, rendererFile, mainFile] = process.argv.slice(2);
        if (!mainFile) throw new Error('usage: asar-patch.cjs <source> <dest> <renderer.js> <main.js>');
        result = patchArchive(source, dest, fs.readFileSync(rendererFile, 'utf8'), fs.readFileSync(mainFile, 'utf8'));
    } catch (e) {
        result = { ok: false, error: String(e && e.message || e) };
        process.exitCode = 1;
    }
    process.stdout.write(asciiJson(result) + '\n');
}
// --- CLAUDE RTL ASAR HELPER END ---
'@

# -----------------------------------------------------------------------------
# HELPER FUNCTIONS
# -----------------------------------------------------------------------------
# Persistent log -- captures every patch run (incl. silent auto-update runs).
$global:PatchLogFile = Join-Path $env:ProgramData "ClaudeRtlPatch\patch.log"

function Write-LogToFile($level, $msg) {
    try {
        $dir = Split-Path -Parent $global:PatchLogFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        # Rotate at 1 MB to keep the file readable. One generation of history is enough.
        if ((Test-Path $global:PatchLogFile) -and (Get-Item $global:PatchLogFile).Length -gt 1MB) {
            Move-Item $global:PatchLogFile "$global:PatchLogFile.old" -Force
        }
        "$([DateTime]::Now.ToString('o'))  [$level] $msg" |
            Out-File -Append -FilePath $global:PatchLogFile -Encoding UTF8
    } catch {}
}

function Write-Log($msg)     { Write-Host "  [*] $msg" -ForegroundColor Cyan;    Write-LogToFile 'INFO' $msg }
function Write-Step($msg)    { Write-Host "`n$([char]0x25BA) $msg" -ForegroundColor Magenta;   Write-LogToFile 'STEP' $msg }
function Write-Success($msg) { Write-Host "  [+] $msg" -ForegroundColor Green;   Write-LogToFile 'OK'   $msg }
function Write-Warn($msg)    { Write-Host "  [!] $msg" -ForegroundColor Yellow;  Write-LogToFile 'WARN' $msg }

# File offset where a PE's Authenticode signature (the security data directory)
# begins, or the file length when there is none or the headers look wrong (#48).
# The security entry holds a FILE offset, not an RVA.
function Get-PeSecurityDirOffset([byte[]]$Bytes) {
    if ($Bytes -eq $null) { return 0 }
    $len = $Bytes.Length
    try {
        if ($len -lt 0x40 -or $Bytes[0] -ne 0x4D -or $Bytes[1] -ne 0x5A) { return $len }
        $pe = [BitConverter]::ToInt32($Bytes, 0x3C)
        if ($pe -le 0 -or ($pe + 24 + 2) -gt $len) { return $len }
        if ($Bytes[$pe] -ne 0x50 -or $Bytes[$pe+1] -ne 0x45 -or $Bytes[$pe+2] -ne 0 -or $Bytes[$pe+3] -ne 0) { return $len }
        $magic = [BitConverter]::ToUInt16($Bytes, $pe + 24)
        if ($magic -eq 0x20b)     { $dd = $pe + 24 + 112 }
        elseif ($magic -eq 0x10b) { $dd = $pe + 24 + 96 }
        else { return $len }
        $entry = $dd + 4 * 8
        if (($entry + 8) -gt $len) { return $len }
        $off  = [long][BitConverter]::ToUInt32($Bytes, $entry)
        $size = [long][BitConverter]::ToUInt32($Bytes, $entry + 4)
        if ($off -le 0 -or $size -le 0 -or ($off + $size) -gt $len) { return $len }
        return [int]$off
    } catch {
        return $len
    }
}

# Pure Binary Search equivalent to Python's bytearray.find().
function Find-Bytes([byte[]]$Haystack, [byte[]]$Needle, [int]$StartIndex = 0) {
    # Fast path: convert both arrays to byte-preserving ISO-8859-1 strings and delegate
    # to native String.IndexOf, replacing a slow byte-by-byte PowerShell loop.
    if ($Needle -eq $null -or $Needle.Length -eq 0 -or $Haystack -eq $null -or $Haystack.Length -lt $Needle.Length) { return -1 }
    if ($StartIndex -lt 0) { $StartIndex = 0 }
    if ($StartIndex -gt ($Haystack.Length - $Needle.Length)) { return -1 }
    $enc = [System.Text.Encoding]::GetEncoding(28591)  # ISO-8859-1 / Latin-1, byte-preserving
    $hayStr = $enc.GetString($Haystack)
    $needleStr = $enc.GetString($Needle)
    return $hayStr.IndexOf($needleStr, $StartIndex, [System.StringComparison]::Ordinal)
}

# Finds EVERY occurrence of $Needle, emitting percentage progress as it sweeps. Beats
# looping Find-Bytes on two counts: it can tick "% scanned" between chunks, and it
# converts each byte to a string once instead of re-converting the whole array per
# match. Chunks overlap by ($Needle.Length - 1) so a boundary-straddling needle is
# still found; matches are counted only in their primary region, never twice.
function Find-AllBytesWithProgress {
    param(
        [byte[]]$Haystack,
        [byte[]]$Needle,
        [scriptblock]$OnProgress,
        [int]$ChunkSize = 16777216   # 16 MB
    )
    $indices = New-Object System.Collections.Generic.List[int]
    if ($null -eq $Needle -or $Needle.Length -eq 0 -or $null -eq $Haystack -or $Haystack.Length -lt $Needle.Length) {
        return $indices
    }
    $enc       = [System.Text.Encoding]::GetEncoding(28591)  # ISO-8859-1, byte-preserving
    $needleStr = $enc.GetString($Needle)
    $overlap   = $Needle.Length - 1
    $total     = $Haystack.Length
    $pos       = 0
    while ($pos -lt $total) {
        $len     = [Math]::Min($ChunkSize + $overlap, $total - $pos)
        $chunk   = $enc.GetString($Haystack, $pos, $len)
        $from    = 0
        while ($true) {
            $rel = $chunk.IndexOf($needleStr, $from, [System.StringComparison]::Ordinal)
            if ($rel -eq -1) { break }
            # Accept only matches starting in the primary region [0, ChunkSize); a match
            # in the trailing overlap is counted by the next chunk instead.
            if ($rel -ge $ChunkSize) { break }
            $indices.Add($pos + $rel)
            $from = $rel + $Needle.Length
        }
        $pos += $ChunkSize
        if ($OnProgress) {
            $pct = [Math]::Min(100, [int](100.0 * $pos / $total))
            & $OnProgress $pct
        }
    }
    return $indices
}

# -----------------------------------------------------------------------------
# AUTO-UPDATE STATE: shared with the watcher Scheduled Task
# -----------------------------------------------------------------------------
$global:RtlStateDir  = Join-Path $env:ProgramData "ClaudeRtlPatch"
$global:RtlStateFile = Join-Path $global:RtlStateDir "state.json"
$global:RtlTaskName  = "ClaudeRtlPatchWatcher"

# -----------------------------------------------------------------------------
# OPTIONAL CUSTOM TEXT FONT (issue #39)
# -----------------------------------------------------------------------------
$script:CustomFontFile     = Join-Path $global:RtlStateDir 'custom-font.txt'
$script:CustomFontLegacy   = Join-Path $global:RtlStateDir 'arabic-font.txt'
$script:CustomFontStageKey = 'HKCU:\Software\ClaudeRtlPatch'
# Letters/digits/spaces/hyphens only, max 63 chars: admits every real family name
# while excluding quotes, backslashes and braces, so the name spliced into the JS
# payload cannot escape the string literal it lands in.
$script:CustomFontNameRe   = '^[A-Za-z0-9][A-Za-z0-9 \-]{0,62}$'
# The scope is spliced into the payload too, so it gets the same whitelisting.
$script:CustomFontScopeRe  = '^(all|arabic|hebrew)$'
$script:CustomFontScopeDesc = @{ all = 'all text'; arabic = 'Arabic/Persian text only'; hebrew = 'Hebrew text only' }

function Get-CustomFontConfig {
    # Persisted config: line 1 = family name, line 2 = scope. The v1 file
    # (arabic-font.txt, name only, implicit arabic scope) is migrated on read.
    if (-not (Test-Path $script:CustomFontFile) -and (Test-Path $script:CustomFontLegacy)) {
        try {
            $legacy = ([System.IO.File]::ReadAllText($script:CustomFontLegacy)).Trim()
            if ($legacy -match $script:CustomFontNameRe) { Save-CustomFontConfig $legacy 'arabic' }
            Remove-Item -LiteralPath $script:CustomFontLegacy -Force -ErrorAction SilentlyContinue
        } catch { }
    }
    $cfg = @{ Name = ''; Scope = '' }
    if (Test-Path $script:CustomFontFile) {
        try {
            $lines = @([System.IO.File]::ReadAllLines($script:CustomFontFile))
            if ($lines.Count -ge 1 -and $lines[0].Trim() -match $script:CustomFontNameRe)  { $cfg.Name  = $lines[0].Trim() }
            if ($lines.Count -ge 2 -and $lines[1].Trim() -imatch $script:CustomFontScopeRe) { $cfg.Scope = $lines[1].Trim().ToLowerInvariant() }
            if (-not $cfg.Name) { Write-Warn "Persisted custom-font config is invalid; ignoring it." }
        } catch { }
    }
    return $cfg
}

function Save-CustomFontConfig([string]$name, [string]$scope) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:CustomFontFile, "$name`n$scope", [System.Text.UTF8Encoding]::new($false))
}

# Resolves the custom font for this run: explicit -CustomFont/-CustomFontScope beat
# values staged in HKCU by a pre-elevation invocation, which beat the per-machine
# config persisted in the protected state dir (what keeps the choice across auto
# re-patches after Claude updates). 'none' clears the persisted config. Returns
# @{ Name; Scope } with Name = '' when the feature is off. Every source --
# including the persisted file -- is validated before use.
function Resolve-CustomFont {
    $name  = $script:CustomFont
    $scope = $script:CustomFontScope
    $src   = '-CustomFont parameter'

    if (-not $name) {
        try {
            $name = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'CustomFontPending' -ErrorAction Stop).CustomFontPending
            $src  = 'pre-elevation staged request'
        } catch { $name = $null }
    }
    if (-not $scope) {
        try {
            $scope = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'CustomFontScopePending' -ErrorAction Stop).CustomFontScopePending
        } catch { $scope = $null }
    }
    # Consume the stage unconditionally so a stale (or hostile) HKCU value can't
    # flip a later auto re-patch run.
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'CustomFontPending', 'CustomFontScopePending' -ErrorAction SilentlyContinue

    if ($scope) {
        if ($scope -imatch $script:CustomFontScopeRe) { $scope = $scope.ToLowerInvariant() }
        else {
            Write-Warn "Ignoring font scope '$scope': must be 'all', 'arabic' or 'hebrew'."
            $scope = $null
        }
    }

    $saved = Get-CustomFontConfig

    if ($name) {
        if ($name -ieq 'none') {
            Remove-Item -LiteralPath $script:CustomFontFile -Force -ErrorAction SilentlyContinue
            Write-Log "Custom font disabled ('none'); persisted config cleared."
            return @{ Name = ''; Scope = 'arabic' }
        }
        if ($name -notmatch $script:CustomFontNameRe) {
            Write-Warn "Ignoring custom font '$name' ($src): only letters, digits, spaces and hyphens are allowed (max 63 chars)."
            $name = $null
        }
    }

    $isNew = [bool]$name -or [bool]$scope
    if (-not $name)  { $name  = $saved.Name }
    if (-not $scope) { $scope = if ($saved.Scope) { $saved.Scope } else { 'arabic' } }
    if (-not $name)  { return @{ Name = ''; Scope = $scope } }

    if ($isNew) {
        try {
            Save-CustomFontConfig $name $scope
            Write-Log "Custom font '$name' (scope: $scope, $src) persisted for future re-patches."
        } catch {
            Write-Warn "Could not persist the custom font choice: $($_.Exception.Message)"
        }
    }
    return @{ Name = $name; Scope = $scope }
}

# Interactive menu flow for the same setting (no flag or env var needed): shows the
# current choice, validates and persists a new one, and offers to re-apply the
# patch immediately (the font only takes effect at injection time).
function Set-CustomFontMenu {
    Write-Host "`n--- Custom Text Font (optional) ---" -ForegroundColor Cyan
    $cfg = Get-CustomFontConfig
    if ($cfg.Name) {
        $curScope = if ($cfg.Scope) { $cfg.Scope } else { 'arabic' }
        Write-Host "Current: $($cfg.Name)  (applies to: $($script:CustomFontScopeDesc[$curScope]))" -ForegroundColor Green
    } else {
        Write-Host "Current: (none - system default fonts)" -ForegroundColor DarkGray
    }
    Write-Host ""
    Write-Host "Renders Claude's text in a font of your choice -- all text, Hebrew only,"
    Write-Host "or Arabic/Persian only. The font must already be installed on this machine."
    Write-Host "E.g. Vazirmatn, the de-facto standard for Persian text:"
    Write-Host "  https://github.com/rastikerdar/vazirmatn/releases" -ForegroundColor Cyan
    Write-Host ""

    # Loop until the name is valid AND looks installed (or the user insists):
    # with the font absent the injected CSS local() never activates, so an
    # uninstalled name is almost always a typo. 'y' overrides for the rare
    # family GDI+ can't see, or an install-the-font-later flow.
    while ($true) {
        $answer = Read-Host "Font family name (e.g. Vazirmatn) / 'none' to disable / Enter to cancel"
        if (-not $answer) { Write-Host "No change."; return }
        $answer = $answer.Trim()

        if ($answer -ieq 'none') {
            Remove-Item -LiteralPath $script:CustomFontFile -Force -ErrorAction SilentlyContinue
            Write-Success "Custom font disabled."
            return
        }
        if ($answer -notmatch $script:CustomFontNameRe) {
            Write-Warn "Invalid name: only letters, digits, spaces and hyphens are allowed (max 63 chars). Try again."
            continue
        }

        # GDI+ sees per-user and machine fonts; weight-suffixed GDI families
        # ("X SemiBold") make this a prefix match. If the check itself fails,
        # give the name the benefit of the doubt.
        $installed = $true
        try {
            Add-Type -AssemblyName System.Drawing -ErrorAction Stop
            $fams = (New-Object System.Drawing.Text.InstalledFontCollection).Families
            $installed = [bool]($fams | Where-Object { $_.Name -ieq $answer -or $_.Name -like "$answer *" })
        } catch { }
        if (-not $installed) {
            Write-Warn "'$answer' does not appear to be installed for this user."
            $anyway = Read-Host "Use it anyway? The font won't show until you install it (y/N)"
            if ($anyway -ne 'y' -and $anyway -ne 'Y') { continue }
        }
        break
    }

    Write-Host ""
    Write-Host "Apply the font to which text?"
    Write-Host "  1. Arabic/Persian text only"
    Write-Host "  2. Hebrew text only"
    Write-Host "  3. All text"
    $defNum = switch ($cfg.Scope) { 'hebrew' { '2' } 'all' { '3' } default { '1' } }
    $scope = $null
    while (-not $scope) {
        $pick = Read-Host "Scope (1/2/3) [Enter = $defNum]"
        if (-not $pick) { $pick = $defNum }
        $scope = switch ($pick.Trim()) {
            '1' { 'arabic' } '2' { 'hebrew' } '3' { 'all' }
            default { $null }
        }
        if (-not $scope) { Write-Warn "Please answer 1, 2 or 3." }
    }

    try {
        Save-CustomFontConfig $answer $scope
        Write-Success "Saved: $answer ($($script:CustomFontScopeDesc[$scope]))"
    } catch {
        Write-Warn "Could not save the choice: $($_.Exception.Message)"
        return
    }

}

# OPTIONAL BROWSER FINGERPRINT FIX
# -----------------------------------------------------------------------------
# Makes the built-in preview browser's fingerprint match a real Chrome browser.
# Helps pass anti-bot checks (e.g. Cloudflare Turnstile) that detect Electron.
$script:BrowserFpFile = Join-Path $global:RtlStateDir 'browser-fp.txt'

function Get-BrowserFpConfig {
    if (Test-Path $script:BrowserFpFile) {
        try {
            $val = ([System.IO.File]::ReadAllText($script:BrowserFpFile)).Trim().ToLowerInvariant()
            if ($val -eq 'on' -or $val -eq 'off') { return $val }
        } catch { }
    }
    return 'off'
}

function Save-BrowserFpConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:BrowserFpFile, $state, [System.Text.UTF8Encoding]::new($false))
}

function Resolve-BrowserFp {
    $val = $script:FixBrowserFingerprint
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'BrowserFpPending' -ErrorAction Stop).BrowserFpPending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'BrowserFpPending' -ErrorAction SilentlyContinue

    if ($val) {
        $val = $val.Trim().ToLowerInvariant()
        if ($val -eq 'on' -or $val -eq 'true' -or $val -eq '1' -or $val -eq 'yes') {
            Save-BrowserFpConfig 'on'
            Write-Log 'Browser fingerprint fix enabled and persisted for future re-patches.'
            return 'on'
        }
        if ($val -eq 'off' -or $val -eq 'false' -or $val -eq '0' -or $val -eq 'no' -or $val -eq 'none') {
            Save-BrowserFpConfig 'off'
            Write-Log 'Browser fingerprint fix disabled; persisted config cleared.'
            return 'off'
        }
        Write-Warn "Ignoring -FixBrowserFingerprint '$val': must be 'on' or 'off'."
    }

    return Get-BrowserFpConfig
}

$script:BrowserFpPreloadFile = Join-Path $global:RtlStateDir 'fp-preload.js'

# Writes the preview-session preload into the locked state dir and returns its
# SHA-256 (lowercase hex), which the main payload checks before loading it.
# Returns $null (fix runs without the renderer part) if the file can't be
# written safely; never throws, so it can't roll back the rest of the patch.
function Write-BrowserFpPreload {
    try {
        if (-not (Protect-RtlStateDir)) { Write-Warn 'Browser fingerprint preload skipped: state dir not secured.'; return $null }
        Remove-PlantedFile $script:BrowserFpPreloadFile
        if (Test-Path -LiteralPath $script:BrowserFpPreloadFile) {
            Write-Warn 'Browser fingerprint preload skipped: could not replace the existing file.'
            return $null
        }
        $bytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($BROWSER_FP_PRELOAD_CODE)
        [System.IO.File]::WriteAllBytes($script:BrowserFpPreloadFile, $bytes)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $hash = $sha.ComputeHash($bytes) } finally { $sha.Dispose() }
        Write-Log "Browser fingerprint preload written to $($script:BrowserFpPreloadFile)"
        return (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
    } catch {
        Write-Warn "Browser fingerprint preload skipped: $($_.Exception.Message)"
        return $null
    }
}

function Remove-BrowserFpPreload {
    try {
        if (Test-Path -LiteralPath $script:BrowserFpPreloadFile) {
            Remove-Item -LiteralPath $script:BrowserFpPreloadFile -Force -ErrorAction Stop
            Write-Log 'Browser fingerprint preload removed.'
        }
    } catch {
        Write-Warn "Could not remove $($script:BrowserFpPreloadFile): $($_.Exception.Message)"
    }
}

# RTL TEXT FIX (on by default)
# -----------------------------------------------------------------------------
# The core feature: Hebrew/Arabic text direction in chats. 'off' leaves text
# direction to Claude, so the other options (font, layout, fingerprint) can be
# applied on their own.
$script:RtlFile = Join-Path $global:RtlStateDir 'rtl.txt'

function ConvertTo-OnOff([string]$val) {
    if (-not $val) { return $null }
    switch ($val.Trim().ToLowerInvariant()) {
        { $_ -in 'on', 'true', '1', 'yes' } { return 'on' }
        { $_ -in 'off', 'false', '0', 'no', 'none' } { return 'off' }
    }
    return $null
}

function Get-RtlConfig {
    if (Test-Path $script:RtlFile) {
        try {
            $state = ConvertTo-OnOff ([System.IO.File]::ReadAllText($script:RtlFile))
            if ($state) { return $state }
        } catch { }
    }
    return 'on'
}

function Save-RtlConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:RtlFile, $state, [System.Text.UTF8Encoding]::new($false))
}

function Resolve-Rtl {
    $val = $script:Rtl
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'RtlPending' -ErrorAction Stop).RtlPending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'RtlPending' -ErrorAction SilentlyContinue

    if ($val) {
        $state = ConvertTo-OnOff $val
        if ($state) {
            Save-RtlConfig $state
            Write-Log "RTL text fix set to '$state' and persisted for future re-patches."
            return $state
        }
        Write-Warn "Ignoring -Rtl '$val': must be 'on' or 'off'."
    }
    return Get-RtlConfig
}

# OPTIONAL ENGLISH APP LOCALE
# -----------------------------------------------------------------------------
# Keeps Claude's window layout LTR on Windows set to an RTL language (see
# $FORCE_EN_LOCALE_MAIN_CODE). Off by default. State: 'off', 'en-GB' or 'en-US'.
$script:ForceEnLocaleFile = Join-Path $global:RtlStateDir 'force-en-locale.txt'

# Maps a user value to 'off' / 'en-GB' / 'en-US', or $null if unrecognized.
# 'on' means en-GB: of the English locales Chromium ships, it is the closest to
# en-IL (day/month order, 24h clock).
function ConvertTo-ForceEnLocaleState([string]$val) {
    if (-not $val) { return $null }
    switch ($val.Trim().ToLowerInvariant()) {
        { $_ -in 'on', 'true', '1', 'yes', 'en-gb', 'en_gb', 'en-il', 'en_il' } { return 'en-GB' }
        { $_ -in 'en-us', 'en_us' } { return 'en-US' }
        { $_ -in 'off', 'false', '0', 'no', 'none' } { return 'off' }
    }
    return $null
}

function Get-ForceEnLocaleConfig {
    if (Test-Path $script:ForceEnLocaleFile) {
        try {
            $state = ConvertTo-ForceEnLocaleState ([System.IO.File]::ReadAllText($script:ForceEnLocaleFile))
            if ($state) { return $state }
        } catch { }
    }
    return 'off'
}

function Save-ForceEnLocaleConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:ForceEnLocaleFile, $state, [System.Text.UTF8Encoding]::new($false))
}

function Resolve-ForceEnLocale {
    $val = $script:ForceEnglishLocale
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'ForceEnLocalePending' -ErrorAction Stop).ForceEnLocalePending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'ForceEnLocalePending' -ErrorAction SilentlyContinue

    if ($val) {
        $state = ConvertTo-ForceEnLocaleState $val
        if ($state) {
            Save-ForceEnLocaleConfig $state
            if ($state -eq 'off') { Write-Log 'English app locale disabled; persisted config cleared.' }
            else { Write-Log "English app locale set to $state and persisted for future re-patches." }
            return $state
        }
        Write-Warn "Ignoring -ForceEnglishLocale '$val': must be on, off, en-GB or en-US."
    }

    return Get-ForceEnLocaleConfig
}

function Set-ForceEnLocaleMenu {
    Write-Host "`n--- English App Locale (optional) ---" -ForegroundColor Cyan
    $current = Get-ForceEnLocaleConfig
    if ($current -eq 'off') {
        Write-Host "Current: OFF  (app locale follows Windows)" -ForegroundColor DarkGray
    } else {
        Write-Host "Current: ON  (app locale pinned to $current)" -ForegroundColor Green
    }
    Write-Host ""
    Write-Host "Claude 19 and later mirrors its window layout (title bar, sidebar,"
    Write-Host "header) when Windows is set to an RTL language such as Hebrew, even"
    Write-Host "with Claude's interface language set to English. Pinning Claude's app"
    Write-Host "locale to English keeps the layout left-to-right."
    Write-Host ""
    Write-Host "Side effects: sites (including the built-in browser) are sent that"
    Write-Host "locale as Accept-Language, and dates/numbers in the app use its formats."
    Write-Host "Hebrew/Arabic text direction inside chats is not affected."
    Write-Host ""
    Write-Host "  1. en-GB  -- 11/12/2026, 15:05 (closest to Israeli English, en-IL)"
    Write-Host "  2. en-US  -- 12/11/26, 3:05 PM"
    Write-Host "  3. Off    -- follow Windows (layout may be mirrored)"
    Write-Host "  Enter     -- no change"
    $pick = Read-Host "Choose 1-3"
    $state = switch ($pick) { '1' { 'en-GB' } '2' { 'en-US' } '3' { 'off' } default { $null } }
    if (-not $state -or $state -eq $current) {
        Write-Host 'No change.' -ForegroundColor DarkGray
        return
    }
    Save-ForceEnLocaleConfig $state
    if ($state -eq 'off') { Write-Success 'English app locale disabled.' }
    else { Write-Success "English app locale set to $state." }

}

# OPTIONAL HEBREW INTERFACE
# -----------------------------------------------------------------------------
# Unlocks Anthropic's own Hebrew translation of the Claude interface (see
# $HEBREW_UI_CODE). Off by default. State: 'off', 'menu' (Hebrew is listed in
# Claude's language menu) or 'auto' (also switches the interface to Hebrew once;
# picking another language in that menu afterwards is respected).
$script:HebrewUiFile = Join-Path $global:RtlStateDir 'hebrew-ui.txt'

# Maps a user value to 'off' / 'menu' / 'auto', or $null if unrecognized.
function ConvertTo-HebrewUiState([string]$val) {
    if (-not $val) { return $null }
    switch ($val.Trim().ToLowerInvariant()) {
        { $_ -in 'auto', 'on', 'true', '1', 'yes', 'he' } { return 'auto' }
        { $_ -in 'menu', 'list', 'picker' } { return 'menu' }
        { $_ -in 'off', 'false', '0', 'no', 'none' } { return 'off' }
    }
    return $null
}

function Get-HebrewUiConfig {
    if (Test-Path $script:HebrewUiFile) {
        try {
            $state = ConvertTo-HebrewUiState ([System.IO.File]::ReadAllText($script:HebrewUiFile))
            if ($state) { return $state }
        } catch { }
    }
    return 'off'
}

function Save-HebrewUiConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:HebrewUiFile, $state, [System.Text.UTF8Encoding]::new($false))
}

function Resolve-HebrewUi {
    $val = $script:HebrewUi
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'HebrewUiPending' -ErrorAction Stop).HebrewUiPending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'HebrewUiPending' -ErrorAction SilentlyContinue

    if ($val) {
        $state = ConvertTo-HebrewUiState $val
        if ($state) {
            Save-HebrewUiConfig $state
            Write-Log "Hebrew interface set to '$state' and persisted for future re-patches."
            return $state
        }
        Write-Warn "Ignoring -HebrewUi '$val': must be auto, menu or off."
    }
    return Get-HebrewUiConfig
}

function Set-HebrewUiMenu {
    Write-Host "`n--- Hebrew Interface (optional) ---" -ForegroundColor Cyan
    $current = Get-HebrewUiConfig
    $label = @{ off = 'OFF'; menu = 'ON (Hebrew in the language menu)'; auto = 'ON (switch to Hebrew)' }
    Write-Host "Current: $($label[$current])" -ForegroundColor $(if ($current -eq 'off') { 'DarkGray' } else { 'Green' })
    Write-Host ""
    Write-Host "Claude already has a full Hebrew translation of its interface, made by"
    Write-Host "Anthropic, but hides it from the language menu. This option unlocks it:"
    Write-Host "menus, settings, buttons and the Code tab in Hebrew, laid out right-to-left."
    Write-Host ""
    Write-Host "Good to know:"
    Write-Host "  - The choice is kept on this computer. Claude's servers do not accept"
    Write-Host "    Hebrew as an account language, so other devices stay as they are."
    Write-Host "  - To go back to English, pick English in Claude's language menu"
    Write-Host "    (profile menu -> Language), or turn this option off and re-apply."
    Write-Host "  - The app's own menus (File, Edit, View...) and tray menu stay English."
    Write-Host ""
    Write-Host "  1. Switch to Hebrew  -- turns the interface Hebrew right away (once)"
    Write-Host "  2. Menu only         -- adds Hebrew to the language menu; you pick it"
    Write-Host "  3. Off"
    Write-Host "  Enter                -- no change"
    $pick = Read-Host "Choose 1-3"
    $state = switch ($pick) { '1' { 'auto' } '2' { 'menu' } '3' { 'off' } default { $null } }
    if (-not $state -or $state -eq $current) {
        Write-Host 'No change.' -ForegroundColor DarkGray
        return
    }
    Save-HebrewUiConfig $state
    Write-Success "Hebrew interface set to: $($label[$state])."
    if ($state -ne 'off' -and (Get-ForceEnLocaleConfig) -ne 'off') {
        Write-Warn "Option C (window layout left-to-right) is on. The Hebrew interface still works,"
        Write-Warn "but you may want C off so the window frame follows the Hebrew layout."
    }
}

# OPTIONAL CLAUDE CODE IN HEBREW
# -----------------------------------------------------------------------------
# Keeps Claude Code (the Code tab, or claude in a terminal) writing to the user
# in Hebrew: hooks, an output style and CLAUDE.md rules in the user's ~\.claude.
# Nothing in Claude Desktop changes, so it is applied even when every other
# option is off. Off by default. State: 'on' / 'off'.
$script:ClaudeCodeHebrewFile = Join-Path $global:RtlStateDir 'claude-code-hebrew.txt'
# What the helper added per config folder, so a removal takes away only that.
$script:ClaudeCodeHebrewManifest = Join-Path $global:RtlStateDir 'claude-code-hebrew.json'

function Get-ClaudeCodeHebrewConfig {
    if (Test-Path $script:ClaudeCodeHebrewFile) {
        try {
            $state = ConvertTo-OnOff ([System.IO.File]::ReadAllText($script:ClaudeCodeHebrewFile))
            if ($state) { return $state }
        } catch { }
    }
    return 'off'
}

function Save-ClaudeCodeHebrewConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:ClaudeCodeHebrewFile, $state, [System.Text.UTF8Encoding]::new($false))
}

function Resolve-ClaudeCodeHebrew {
    $val = $script:ClaudeCodeHebrew
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'ClaudeCodeHebrewPending' -ErrorAction Stop).ClaudeCodeHebrewPending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'ClaudeCodeHebrewPending' -ErrorAction SilentlyContinue

    if ($val) {
        $state = ConvertTo-OnOff $val
        if ($state) {
            Save-ClaudeCodeHebrewConfig $state
            Write-Log "Claude Code in Hebrew set to '$state' and persisted for future re-patches."
            return $state
        }
        Write-Warn "Ignoring -ClaudeCodeHebrew '$val': must be 'on' or 'off'."
    }
    return Get-ClaudeCodeHebrewConfig
}

# The Claude Code config folder of the person who uses Claude: <profile>\.claude.
# The profile path comes from Windows, never from the (user-controlled)
# environment; with a separate admin account (#34) it is the console user's.
function Get-ClaudeCodeConfigDir {
    $consoleUser = Get-MismatchedConsoleUser
    $userHome = $null
    try {
        $sid = if ($consoleUser) {
            (New-Object System.Security.Principal.NTAccount($consoleUser)).Translate([System.Security.Principal.SecurityIdentifier]).Value
        } else { [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
        $userHome = (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" -ErrorAction Stop | Select-Object -First 1).LocalPath
    } catch { $userHome = $null }
    if (-not $userHome -and -not $consoleUser) { $userHome = [Environment]::GetFolderPath('UserProfile') }
    if (-not $userHome -or -not (Test-Path -LiteralPath $userHome -PathType Container)) { return $null }
    return (Join-Path $userHome '.claude')
}

# Installs ('on') or removes ('off') the setup. Best effort: never throws, so it
# can neither stop nor roll back the rest of the patch. Returns $true if it ran.
function Sync-ClaudeCodeHebrew([string]$State) {
    $work = $null
    try {
        $dir = Get-ClaudeCodeConfigDir
        if (-not $dir) { Write-Warn 'Claude Code in Hebrew: your user folder was not found; skipped.'; return $false }
        if ($State -ne 'on') {
            # Nothing to remove unless an earlier run installed something here.
            $known = $false
            try {
                $m = [System.IO.File]::ReadAllText($script:ClaudeCodeHebrewManifest) | ConvertFrom-Json
                $known = [bool]($m.PSObject.Properties.Name -contains $dir.ToLowerInvariant())
            } catch { }
            if (-not $known) { return $false }
        }
        $node = $script:NodeExe
        if (-not $node) { $node = (Resolve-NodeExe).Path }
        if (-not $node) { Write-Warn 'Claude Code in Hebrew: Node.js was not found; skipped.'; return $false }
        if (-not (Protect-RtlStateDir)) { Write-Warn 'Claude Code in Hebrew: state dir not secured; skipped.'; return $false }

        $work = Join-Path $global:RtlStateDir ('work-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $work -ErrorAction Stop | Out-Null
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        $helper = Join-Path $work 'claude-code-hebrew.cjs'
        [System.IO.File]::WriteAllText($helper, $CLAUDE_CODE_HEBREW_HELPER, $utf8NoBom)
        if ($State -eq 'on') {
            # The JSON is everything between the first line (START marker) and the
            # last (END marker); the markers are not spelled out here, since
            # tools/build-payload.ps1 splices between them.
            $lines = $CLAUDE_CODE_HEBREW_FILES -split "`r?`n"
            $filesJson = Join-Path $work 'files.json'
            [System.IO.File]::WriteAllText($filesJson, ($lines[1..($lines.Count - 2)] -join "`n"), $utf8NoBom)
            # The hooks run on this same node.exe (absolute path, so not on whatever
            # PATH Claude Code sees); re-applying the patch refreshes it.
            $out = @(& $node $helper install $dir $filesJson $script:ClaudeCodeHebrewManifest $node)
        } else {
            $out = @(& $node $helper remove $dir $script:ClaudeCodeHebrewManifest)
        }
        $report = $null
        try { $report = ($out | Select-Object -Last 1) | ConvertFrom-Json } catch { }
        if (-not $report -or -not $report.ok) {
            $why = if ($report -and $report.error) { $report.error } else { ($out -join ' ') }
            Write-Warn "Claude Code in Hebrew: $why"
            return $false
        }
        foreach ($n in @($report.notes)) { if ($n) { Write-Log "Claude Code in Hebrew: $n" } }
        if ($State -eq 'on') {
            Write-Success ("Claude Code in Hebrew set up in $dir (hooks: $($report.hooks), output style: " +
                "$($report.outputStyle), CLAUDE.md: $($report.claudeMd)). New Claude Code sessions pick it up.")
        } else {
            Write-Success "Claude Code in Hebrew removed from $dir."
        }
        return $true
    } catch {
        Write-Warn "Claude Code in Hebrew: $($_.Exception.Message)"
        return $false
    } finally {
        if ($work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# -----------------------------------------------------------------------------
# TRUST-ANCHOR DIRECTORY HARDENING
# The auto-update chain reads a pinned pubkey and EXECUTES update.ps1/watcher.ps1
# from $RtlStateDir WITH ELEVATION. Default ProgramData ACLs let standard users
# pre-plant these files (or the dir as a junction) and survive a content-only
# rewrite -- a local privilege escalation. Lock the dir to an explicit,
# non-inherited ACL (Administrators/SYSTEM full, Users read+execute) and
# delete-then-recreate each sensitive file so a planted owner/ACL can't survive.
function Protect-RtlStateDir {
    # Returns $true ONLY if the dir is a real folder owned by Administrators, with
    # inheritance disabled and no Users write. Callers MUST fail closed on $false:
    # writing an elevated-executed script or the pubkey pin into an unverified
    # directory is the exact escalation this guards against.
    $dir = $global:RtlStateDir
    try {
        # A reparse point here is always an attack (redirects the elevated writes to
        # an attacker target). Drop the link only (never touches its target).
        if (Test-Path $dir) {
            $existing = Get-Item -LiteralPath $dir -Force
            if ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                Write-Warn "State dir '$dir' is a reparse point -- removing planted junction/symlink."
                [System.IO.Directory]::Delete($dir, $false)
            }
        }
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }

        # Reclaim OWNERSHIP FIRST (takeown -- Set-Acl can't, as it never enables
        # SeTakeOwnership), then icacls strips inherited/planted ACEs and installs
        # an explicit ACL by SID (correct on localized Windows). cmd /c isolates stderr.
        cmd.exe /c "takeown /F `"$dir`" /A >nul 2>&1"
        cmd.exe /c "icacls `"$dir`" /inheritance:r /grant:r `"*S-1-5-32-544:(OI)(CI)F`" `"*S-1-5-18:(OI)(CI)F`" `"*S-1-5-32-545:(OI)(CI)RX`" >nul 2>&1"

        # VERIFY and FAIL CLOSED: re-read state from disk (never trust tool exit
        # codes) and reject anything an attacker could still control.
        $chk = Get-Item -LiteralPath $dir -Force
        if ($chk.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            Write-Warn "State dir '$dir' is still a reparse point after cleanup -- refusing to trust it."
            return $false
        }
        $acl = Get-Acl -LiteralPath $dir
        $ownerSid = $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        if ($ownerSid -ne 'S-1-5-32-544' -and $ownerSid -ne 'S-1-5-18') {
            Write-Warn "State dir '$dir' owner is $ownerSid (not Administrators/SYSTEM) -- refusing to trust it."
            return $false
        }
        if (-not $acl.AreAccessRulesProtected) {
            Write-Warn "State dir '$dir' still inherits ACEs (inheritance not disabled) -- refusing to trust it."
            return $false
        }
        $usersWrite = $acl.Access | Where-Object {
            $_.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow -and
            ($_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value -eq 'S-1-5-32-545') -and
            ($_.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::Write)
        }
        if ($usersWrite) {
            Write-Warn "State dir '$dir' still grants Users write access -- refusing to trust it."
            return $false
        }
        return $true
    } catch {
        Write-Warn "Protect-RtlStateDir failed: $($_.Exception.Message)"
        return $false
    }
}

# Deletes any existing (possibly pre-planted) file so the caller's fresh write
# inherits the locked directory ACL. Call AFTER Protect-RtlStateDir locks the dir.
function Remove-PlantedFile([string]$Path) {
    try {
        if (Test-Path -LiteralPath $Path) {
            Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
        }
    } catch {
        Write-Warn "Could not remove existing '$([System.IO.Path]::GetFileName($Path))' before rewrite: $($_.Exception.Message)"
    }
}

function Get-ClaudeVersionFromPath {
    param([string]$Path)
    if (-not $Path) { return $null }
    $leaf = Split-Path -Leaf $Path
    if ($leaf -match '^Claude_(\d+(?:\.\d+){1,3})_') {
        try { return [Version]$matches[1] } catch { return $null }
    }
    # Path may also be the inner app dir; walk up one level.
    $parent = Split-Path -Parent $Path
    if ($parent) {
        $leaf2 = Split-Path -Leaf $parent
        if ($leaf2 -match '^Claude_(\d+(?:\.\d+){1,3})_') {
            try { return [Version]$matches[1] } catch { return $null }
        }
    }
    return $null
}

function Save-PatchState {
    param([Parameter(Mandatory)][string]$InstallPath)
    try {
        if (-not (Protect-RtlStateDir)) {
            Write-Warn "State dir could not be secured; not recording patch state (auto-update will stay disabled)."
            return
        }
        $ver = Get-ClaudeVersionFromPath -Path $InstallPath
        $state = [ordered]@{
            patchedVersion     = if ($ver) { $ver.ToString() } else { $null }
            patchedInstallPath = $InstallPath
            patchedAt          = (Get-Date).ToUniversalTime().ToString("o")
        }
        Remove-PlantedFile $global:RtlStateFile
        $state | ConvertTo-Json | Set-Content -Path $global:RtlStateFile -Encoding UTF8
        Write-Log "Patch state recorded at $global:RtlStateFile (version: $($state.patchedVersion))"
        Clear-AutoPatchFailure
    } catch {
        Write-Warn "Failed to save patch state: $($_.Exception.Message)"
    }
}

# --- Auto re-patch backoff (#48) ---------------------------------------------------
# A failed auto re-patch leaves state.json on the old version, and the rollback
# relaunches Claude, so the watcher re-fires on the next claude.exe start: Claude was
# killed and re-patched every ~90 s, forever. Installed watchers can't be changed
# from here (watcher.ps1 is only rewritten when the task is installed), but they all
# skip a run while last-action.txt is less than 90 s old -- and a FUTURE timestamp
# reads as negative age, so writing one pauses them until then, with no watcher change.

# Pause after the Nth consecutive failure for the same Claude version. The first
# failure keeps the normal 90 s throttle so a transient error (a locked file) gets a
# quick second try.
function Get-AutoPatchPause([int]$Count) {
    if ($Count -le 1) { return [TimeSpan]::Zero }
    if ($Count -eq 2) { return [TimeSpan]::FromHours(1) }
    if ($Count -eq 3) { return [TimeSpan]::FromHours(6) }
    return [TimeSpan]::FromHours(24)
}

function Get-AutoPatchFailureFile { return (Join-Path $global:RtlStateDir 'auto-failures.json') }

# Every last-action.txt an installed watcher may read: the ProgramData one, and the
# per-user fallback an unelevated watcher uses (#34) -- only if it already exists.
function Get-WatcherThrottleFiles {
    $files = @(Join-Path $global:RtlStateDir 'last-action.txt')
    if ($env:LOCALAPPDATA) {
        $userFile = Join-Path (Join-Path $env:LOCALAPPDATA 'ClaudeRtlPatch') 'last-action.txt'
        if (Test-Path -LiteralPath $userFile) { $files += $userFile }
    }
    return $files
}

function Register-AutoPatchFailure([string]$Reason) {
    if (-not $Auto) { return }
    if ($script:AutoFailureRecorded) { return }
    $script:AutoFailureRecorded = $true
    # A concurrent run holding the install mutex is not a failure of the patch.
    if ($Reason -like 'Another Claude RTL patch run is already in progress*') { return }
    try {
        if (-not (Protect-RtlStateDir)) {
            Write-Warn "State dir could not be secured; auto re-patch failure not recorded."
            return
        }
        $ver = $null
        try { $ver = Get-ClaudeVersionFromPath -Path (Find-ClaudeDir) } catch { }
        $verStr = if ($ver) { $ver.ToString() } else { 'unknown' }

        $failFile = Get-AutoPatchFailureFile
        $count = 1
        if (Test-Path -LiteralPath $failFile) {
            try {
                $prev = Get-Content -LiteralPath $failFile -Raw | ConvertFrom-Json
                if ($prev.version -eq $verStr -and $prev.count) { $count = [int]$prev.count + 1 }
            } catch { }
        }

        $pause = Get-AutoPatchPause $count
        $until = if ($pause -gt [TimeSpan]::Zero) { (Get-Date).Add($pause) } else { $null }
        $msg = if ($Reason) { $Reason } else { '' }
        if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) }
        $record = [ordered]@{
            version      = $verStr
            count        = $count
            lastError    = $msg
            lastFailedAt = (Get-Date).ToUniversalTime().ToString('o')
            pausedUntil  = if ($until) { $until.ToUniversalTime().ToString('o') } else { $null }
        }
        Remove-PlantedFile $failFile
        $record | ConvertTo-Json | Set-Content -Path $failFile -Encoding UTF8

        Write-Warn "Auto re-patch failed $count time(s) in a row for Claude v$verStr."
        if ($until) {
            foreach ($f in Get-WatcherThrottleFiles) {
                try {
                    if ($f.StartsWith($global:RtlStateDir, [StringComparison]::OrdinalIgnoreCase)) { Remove-PlantedFile $f }
                    $until.ToString('o') | Set-Content -Path $f -Encoding UTF8
                } catch {
                    Write-Warn "Could not write the watcher pause to ${f}: $($_.Exception.Message)"
                }
            }
            Write-Warn "Auto re-patch is paused until $($until.ToString('yyyy-MM-dd HH:mm')) so Claude isn't closed again and again."
        } else {
            Write-Warn "The watcher will retry once on the next Claude launch; repeated failures pause it (1h, 6h, then 24h)."
        }
        Write-Warn "To retry now: run patch.ps1 and choose option 1."
    } catch {
        Write-Warn "Could not record the auto re-patch failure: $($_.Exception.Message)"
    }
}

# After a successful patch (manual or auto): forget past failures and lift any pause.
function Clear-AutoPatchFailure {
    try {
        $failFile = Get-AutoPatchFailureFile
        if (Test-Path -LiteralPath $failFile) {
            Remove-Item -LiteralPath $failFile -Force -ErrorAction Stop
            Write-Log "Cleared the auto re-patch failure record."
        }
        foreach ($f in Get-WatcherThrottleFiles) {
            if (-not (Test-Path -LiteralPath $f)) { continue }
            try {
                $t = [DateTime]::Parse((Get-Content -LiteralPath $f -Raw).Trim())
                if ($t -gt (Get-Date)) {
                    if ($f.StartsWith($global:RtlStateDir, [StringComparison]::OrdinalIgnoreCase)) { Remove-PlantedFile $f }
                    (Get-Date).ToString('o') | Set-Content -Path $f -Encoding UTF8
                    Write-Log "Lifted the auto re-patch pause ($f)."
                }
            } catch { }
        }
    } catch {
        Write-Warn "Could not clear the auto re-patch failure record: $($_.Exception.Message)"
    }
}

function Save-TrustedPubkey {
    # Pins the maintainer's full PUBLIC KEY blob to disk. The auto-update watcher
    # verifies patch.ps1.sig directly against it and never executes install.ps1
    # (unsigned), so a compromised repo can't ship a payload around an untouched
    # pubkey. The value arrives via the CLAUDE_RTL_TRUSTED_PUBKEY env var (not a
    # fresh download) to avoid a TOCTOU race between verification and pin.
    try {
        $pubB64 = $env:CLAUDE_RTL_TRUSTED_PUBKEY
        if (-not $pubB64) {
            Write-Warn "No CLAUDE_RTL_TRUSTED_PUBKEY env var; trusted-pubkey.b64 will not be written."
            Write-Warn "(Auto-update watcher will refuse to run without it -- this is the safe default.)"
            return
        }

        # Validate the blob before pinning; a corrupt env var would break updates.
        try {
            $pubJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($pubB64))
            $pubObj  = $pubJson | ConvertFrom-Json
            $null = [Convert]::FromBase64String($pubObj.Modulus)
            $null = [Convert]::FromBase64String($pubObj.Exponent)
        } catch {
            Write-Warn "Trusted pubkey from env var failed to parse ($($_.Exception.Message)). Refusing to pin."
            return
        }

        if (-not (Protect-RtlStateDir)) {
            Write-Warn "State dir could not be secured; refusing to pin the trusted pubkey."
            return
        }
        $pinPath = Join-Path $global:RtlStateDir 'trusted-pubkey.b64'
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        Remove-PlantedFile $pinPath
        [IO.File]::WriteAllText($pinPath, $pubB64, $utf8NoBom)

        # Log a fingerprint for out-of-band cross-checking, without exposing the key blob.
        $sha = [System.Security.Cryptography.SHA256]::Create().ComputeHash([Convert]::FromBase64String($pubB64))
        $fp  = ([BitConverter]::ToString($sha)).Replace('-', '').ToLower()
        Write-Log "Trusted pubkey pinned at $pinPath (sha256=$fp)"

        # Clean up the legacy V1 fingerprint-only file (no longer read).
        $legacyFpr = Join-Path $global:RtlStateDir 'trusted-pubkey.fpr'
        if (Test-Path $legacyFpr) {
            Remove-Item $legacyFpr -Force -ErrorAction SilentlyContinue
            Write-Log "Removed legacy V1 pin file: trusted-pubkey.fpr"
        }
    } catch {
        Write-Warn "Save-TrustedPubkey failed: $($_.Exception.Message)"
    }
}

function Save-UpdateScript {
    # Local helper (ProgramData\ClaudeRtlPatch\update.ps1) for the desktop "Update
    # Claude RTL" shortcut. Mirrors the watcher's verify-then-elevate flow against
    # the pinned pubkey, so the only trusted network artifact is patch.ps1 + its sig
    # (never the unsigned install.ps1). Protect-RtlStateDir locks the dir so this
    # elevated-executed helper can't be pre-planted or rewritten by a standard user.
    try {
        if (-not (Protect-RtlStateDir)) {
            Write-Warn "State dir could not be secured; refusing to write the verified-update helper."
            return
        }
        $updatePath = Join-Path $global:RtlStateDir 'update.ps1'

        # Single-quoted here-string: $ signs are preserved literally for runtime evaluation.
        $updateBody = @'
# Claude RTL Patch -- verified local updater.
#
# Loaded by the desktop "Update Claude RTL" shortcut. Uses the pubkey pinned
# at install time to verify patch.ps1 against the maintainer's offline private
# key, then elevates via UAC. install.ps1 is intentionally NOT used here --
# a compromised GitHub repo cannot influence this path.
$ErrorActionPreference = "Continue"
try {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

$stateDir      = Join-Path $env:ProgramData "ClaudeRtlPatch"
$pubkeyPinFile = Join-Path $stateDir "trusted-pubkey.b64"
$repoBase      = "https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main"
$patchUrl      = "$repoBase/patch.ps1"
$sigUrl        = "$repoBase/patch.ps1.sig"

function Pause-ThenExit($code) {
    Write-Host ""
    Write-Host "Press Enter to close this window..." -ForegroundColor DarkGray
    $null = Read-Host
    Exit $code
}

Write-Host ""
Write-Host "=======================================================" -ForegroundColor Cyan
Write-Host "  Claude RTL Patch -- verified update                  " -ForegroundColor Cyan
Write-Host "=======================================================" -ForegroundColor Cyan
Write-Host ""

if (-not (Test-Path $pubkeyPinFile)) {
    Write-Host "No pinned pubkey at $pubkeyPinFile." -ForegroundColor Red
    Write-Host "This computer has not bootstrapped a trust anchor yet." -ForegroundColor Yellow
    Write-Host "Run the manual installer once to fix this:" -ForegroundColor Yellow
    Write-Host "  irm https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1 | iex" -ForegroundColor Cyan
    Pause-ThenExit 1
}

try {
    $pubB64 = (Get-Content $pubkeyPinFile -Raw).Trim()
    if (-not $pubB64) { throw "Pinned pubkey file is empty." }
    $pubJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($pubB64))
    $pubObj  = $pubJson | ConvertFrom-Json
    $params = New-Object System.Security.Cryptography.RSAParameters
    $params.Modulus  = [Convert]::FromBase64String($pubObj.Modulus)
    $params.Exponent = [Convert]::FromBase64String($pubObj.Exponent)
    $rsa = [System.Security.Cryptography.RSA]::Create()
    $rsa.ImportParameters($params)
} catch {
    Write-Host "Pinned pubkey is unreadable: $($_.Exception.Message)" -ForegroundColor Red
    Pause-ThenExit 1
}

Write-Host "Downloading patch.ps1 + signature..." -ForegroundColor Gray
try {
    $wc = New-Object System.Net.WebClient
    $patchBytes = $wc.DownloadData($patchUrl)
    $sigB64     = $wc.DownloadString($sigUrl).Trim()
} catch {
    Write-Host "Network error: $($_.Exception.Message)" -ForegroundColor Red
    Pause-ThenExit 1
}

try {
    $sigBytes = [Convert]::FromBase64String($sigB64)
} catch {
    Write-Host "Downloaded signature is not valid base64. Aborting." -ForegroundColor Red
    Pause-ThenExit 1
}

$valid = $rsa.VerifyData($patchBytes, $sigBytes,
    [System.Security.Cryptography.HashAlgorithmName]::SHA256,
    [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)

if (-not $valid) {
    Write-Host ""
    Write-Host "================================================================" -ForegroundColor Red
    Write-Host "  SIGNATURE VERIFICATION FAILED -- REFUSING TO RUN patch.ps1     " -ForegroundColor Red
    Write-Host "================================================================" -ForegroundColor Red
    Write-Host ""
    Write-Host "patch.ps1 does not match the pinned maintainer key." -ForegroundColor Yellow
    Write-Host "Possible causes:" -ForegroundColor Yellow
    Write-Host "  * The GitHub repository was compromised." -ForegroundColor Yellow
    Write-Host "  * The maintainer rotated keys (requires a manual re-install)." -ForegroundColor Yellow
    Write-Host "  * A proxy is intercepting traffic." -ForegroundColor Yellow
    Pause-ThenExit 1
}

# Strip incoming BOM, re-add UTF-8 BOM on write (PS 5.1 needs it to parse patch.ps1).
$tmpFile = Join-Path $env:TEMP "claude_rtl_patch.ps1"
$content = [System.Text.Encoding]::UTF8.GetString($patchBytes)
if ($content.Length -gt 0 -and $content[0] -eq [char]0xFEFF) { $content = $content.Substring(1) }
[System.IO.File]::WriteAllText($tmpFile, $content, [System.Text.UTF8Encoding]::new($true))

Write-Host "Patch verified ($($patchBytes.Length) bytes). Elevating..." -ForegroundColor Green

# Pass the pubkey as a -TrustedPubKey PARAMETER (env vars don't survive the UAC
# boundary) so the child's Save-TrustedPubkey sees the same anchor. AUTO=1 runs
# Install-Patch directly instead of the menu.
$env:CLAUDE_RTL_AUTO = '1'

# Elevate via UAC. Auto mode pauses on Read-Host at the end so the log is readable.
Start-Process -FilePath "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
    -Verb RunAs `
    -ArgumentList @(
        '-NoProfile','-ExecutionPolicy','Bypass',
        '-File',$tmpFile,'-Auto','-TrustedPubKey',$pubB64
    )
'@

        # PS 5.1 needs UTF-8 with BOM to parse Unicode text correctly.
        Remove-PlantedFile $updatePath
        [System.IO.File]::WriteAllText($updatePath, $updateBody, [System.Text.UTF8Encoding]::new($true))
        Write-Log "Verified-update helper written to $updatePath"
    } catch {
        Write-Warn "Save-UpdateScript failed: $($_.Exception.Message)"
    }
}

# Picks one package from candidates that match '*Claude*' (#45): the direct-download
# package is named exactly 'Claude'; any other match (e.g. a separately listed Store
# package) is used only when that one is absent. One candidate -> returned as-is.
function Select-ClaudePackage {
    param($Packages)
    $all = @($Packages | Where-Object { $_ })
    if ($all.Count -eq 0) { return $null }
    $pick = $all | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1
    if (-not $pick) { $pick = $all[0] }
    if ($all.Count -gt 1) {
        $list = ($all | ForEach-Object { "$($_.Name) $($_.Version)" }) -join ', '
        Write-Log "Multiple Claude packages found ($list); using $($pick.Name) $($pick.Version)."
    }
    return $pick
}

function Find-ClaudeDir {
    $pkg = Select-ClaudePackage (Get-AppxPackage | Where-Object { $_.Name -like '*Claude*' -and $_.InstallLocation -like '*WindowsApps*' })
    if (-not $pkg) {
        # UAC elevation can switch identity: elevating with a separate admin account
        # hides Claude registered to the invoking user (#34). -AllUsers (needs admin,
        # which we have) recovers it.
        Try {
            # SilentlyContinue: orphaned packages from deleted profiles emit per-entry
            # errors that would abort the pipeline under ErrorActionPreference = Stop.
            $pkg = Select-ClaudePackage (Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like '*Claude*' -and $_.InstallLocation -like '*WindowsApps*' -and (Test-Path $_.InstallLocation) } |
                Sort-Object -Property { [version]$_.Version } -Descending)
            if ($pkg) { Write-Log "Claude package found via -AllUsers fallback (registered to another user account)." }
            else      { Write-Log "-AllUsers fallback ran but found no Claude package either." }
        } Catch {
            Write-Log "Get-AppxPackage -AllUsers fallback failed: $($_.Exception.Message)"
        }
    }
    if ($pkg) { return $pkg.InstallLocation }

    $squirrelPath = Join-Path $env:LOCALAPPDATA "AnthropicClaude"
    if (Test-Path $squirrelPath) {
        Write-Warn "A legacy (Squirrel-based) Claude installation was detected at: $squirrelPath"
        Write-Warn "This version is not supported by the RTL patch."
        Write-Warn "Please uninstall it and install the latest version from: https://claude.ai/download"
        return $null
    }

    return $null
}

# A Claude update can be downloaded (staged) while Claude runs; Windows registers it
# only after the app and its service close. Find-ClaudeDir ran before the stop, so
# it can name the old folder, and patching that is wasted: the next launch runs the
# new version unpatched. Returns the newest staged Claude newer than $ClaudeDir as
# { Version, Dir, FullName }, or $null. A WindowsApps folder name is the package
# full name (Claude_<version>_<arch>__<publisherId>).
function Find-StagedClaudeUpdate {
    param([string]$ClaudeDir)
    $curVer = Get-ClaudeVersionFromPath $ClaudeDir
    if (-not $curVer) { return $null }
    if ((Split-Path -Leaf $ClaudeDir) -notmatch '^Claude_[\d.]+_(.+)$') { return $null }
    $suffix = $matches[1]
    $found = @()
    try {
        $found += @(Get-AppxPackage -AllUsers -Name 'Claude' -ErrorAction SilentlyContinue |
            Where-Object { $_.InstallLocation -and ((Split-Path -Leaf $_.InstallLocation) -like "Claude_*_$suffix") } |
            ForEach-Object { [pscustomobject]@{ Version = [version]$_.Version; Dir = $_.InstallLocation; FullName = $_.PackageFullName } })
    } catch { }
    try {
        # Fallback when the package API does not list staged packages.
        $found += @(Get-ChildItem -LiteralPath (Split-Path -Parent $ClaudeDir) -Directory -Filter "Claude_*_$suffix" -ErrorAction SilentlyContinue |
            ForEach-Object {
                $v = Get-ClaudeVersionFromPath $_.FullName
                if ($v) { [pscustomobject]@{ Version = $v; Dir = $_.FullName; FullName = $_.Name } }
            })
    } catch { }
    $newer = @($found | Where-Object { $_.Version -gt $curVer -and (Test-Path (Join-Path $_.Dir 'app\resources\app.asar')) } |
        Sort-Object Version -Descending)
    if ($newer.Count -eq 0) { return $null }
    return $newer[0]
}

# Called right after Stop-ClaudeServices. With no staged update, returns $ClaudeDir.
# Otherwise waits for Windows to register the update (asking it to after a few
# seconds) and returns the new folder; if that never happens, throws before
# anything is changed.
function Resolve-PendingClaudeUpdate {
    param([string]$ClaudeDir, [int]$TimeoutSeconds = 30)
    $staged = Find-StagedClaudeUpdate $ClaudeDir
    if (-not $staged) { return $ClaudeDir }
    Write-Warn ("A Claude update ($($staged.Version)) is downloaded but not installed yet " +
        "(installed: $(Get-ClaudeVersionFromPath $ClaudeDir)). Waiting for Windows to finish it...")
    $tried = $false
    for ($i = 0; $i -lt $TimeoutSeconds; $i++) {
        $dir = Find-ClaudeDir
        if ($dir -and $dir -ne $ClaudeDir -and (Get-ClaudeVersionFromPath $dir) -ge $staged.Version) {
            Write-Success "Claude updated to $(Get-ClaudeVersionFromPath $dir); patching that version."
            return $dir
        }
        if (-not $tried -and $i -ge 5) {
            $tried = $true
            # Registration is per user: never register it to a separate admin account (#34).
            if (-not (Get-MismatchedConsoleUser)) {
                try {
                    Write-Log "Asking Windows to install the downloaded update ($($staged.FullName))..."
                    Add-AppxPackage -RegisterByFamilyName -MainPackage $staged.FullName -ErrorAction Stop
                } catch { Write-Log "Installing the downloaded update failed: $($_.Exception.Message)" }
            }
        }
        Start-Sleep -Seconds 1
    }
    throw ("A Claude update ($($staged.Version)) is downloaded but Windows has not installed it yet, so a " +
        "patch now would be lost at the next launch. Open Claude Desktop once (it finishes the update), " +
        "close it, then run the patch again. Nothing was changed.")
}

# Detects the #34 identity-mismatch: elevation with a separate admin account whose
# identity doesn't own the Claude registration. Returns the console user's DOMAIN\name
# only when BOTH hold: (a) its SID differs from ours (SID compare, since name strings
# can differ for the same account), and (b) Claude is NOT registered to our identity.
# $null otherwise (incl. RDP/service sessions).
function Get-MismatchedConsoleUser {
    Try {
        $consoleUser = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).UserName
        if (-not $consoleUser) { return $null }
        $consoleSid = (New-Object System.Security.Principal.NTAccount($consoleUser)).Translate([System.Security.Principal.SecurityIdentifier]).Value
        if ($consoleSid -eq [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value) { return $null }
        $mine = Get-AppxPackage | Where-Object { $_.Name -like '*Claude*' -and $_.InstallLocation -like '*WindowsApps*' } | Select-Object -First 1
        if ($mine) { return $null }
        return $consoleUser
    } Catch { return $null }
}

function Stop-ClaudeServices {
    Write-Step "Halting Claude processes and services..."

    # The app first, then its background service: stopping the service under a
    # running app pulls the backend out from under it.
    $all = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
    # claude.exe is also the Claude Code CLI. Stop the desktop app (WindowsApps)
    # and the CLI copies it runs (...\claude-code\...); leave a standalone CLI
    # (e.g. ~\.local\bin\claude.exe) running. Unreadable path: stop it.
    $procs = @($all | Where-Object { -not $_.Path -or $_.Path -match '\\WindowsApps\\|\\claude-code\\' })
    $kept = $all.Count - $procs.Count
    if ($kept -gt 0) { Write-Log "Leaving $kept standalone Claude Code CLI process(es) running." }
    if ($procs) {
        Write-Log "Killing $($procs.Count) 'claude' process(es)..."
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    $wmiSvc = Get-WmiObject Win32_Service | Where-Object { $_.PathName -match "cowork-svc" }
    if ($wmiSvc) {
        Write-Log "Stopping service: $($wmiSvc.Name) (State: $($wmiSvc.State))"
        Stop-Service -Name $wmiSvc.Name -Force -ErrorAction SilentlyContinue
        
        # Wait for service to actually stop
        $timeout = 10
        for ($w = 0; $w -lt $timeout; $w++) {
            $state = (Get-Service -Name $wmiSvc.Name -ErrorAction SilentlyContinue).Status
            if ($state -eq 'Stopped' -or -not $state) { break }
            Start-Sleep -Seconds 1
        }
        Write-Log "Service state after stop: $((Get-Service -Name $wmiSvc.Name -ErrorAction SilentlyContinue).Status)"
    } else {
        Write-Log "No cowork-svc Windows service found."
    }

    # A cowork-svc the service manager didn't stop (or one started outside it).
    $svcProcs = @(Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue)
    if ($svcProcs) {
        Write-Log "Killing $($svcProcs.Count) 'cowork-svc' process(es)..."
        $svcProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    Start-Sleep -Seconds 2
    $remaining = Get-Process -Name "cowork-svc" -ErrorAction SilentlyContinue
    if ($remaining) {
        Write-Warn "cowork-svc still running after kill! Waiting 5 more seconds..."
        Start-Sleep -Seconds 5
        Stop-Process -Name "cowork-svc" -Force -ErrorAction SilentlyContinue
    }
    
    Write-Success "Processes and services halted."
}

function Test-FileLock([string]$Path, [string]$Access = 'Write') {
    <#
    .SYNOPSIS
        Returns $true if the file can't be opened for the requested $Access, else $false.
    .PARAMETER Access
        'Read' for read-only ops (e.g. backups); 'Write' for writes (default). The probe
        must match the real op EXACTLY. It mirrors WriteAllBytes/ReadAllBytes sharing
        (FileAccess + FileShare.Read, FileMode.Open non-destructive). FileShare.Read (not
        ReadWrite) is deliberate: WriteAllBytes uses FileShare.Read, so a looser probe
        could pass while the real write fails. A stricter FileShare.None probe caused the
        issue #15 false-positive (AV read-share handle read as LOCKED).
    #>
    if (-not (Test-Path $Path)) { return $false }
    try {
        $fs = [System.IO.File]::Open($Path, 'Open', $Access, 'Read')
        $fs.Close()
        return $false
    } catch {
        return $true
    }
}

function Wait-FileUnlock([string]$Path, [int]$TimeoutSeconds = 20, [string]$Access = 'Write') {
    <#
    .SYNOPSIS
        Waits until a file can be opened for the requested $Access, or throws after timeout.
    #>
    if (-not (Test-Path $Path)) { return }
    for ($w = 0; $w -lt $TimeoutSeconds; $w++) {
        if (-not (Test-FileLock $Path $Access)) {
            Write-Log "File unlocked: $(Split-Path $Path -Leaf)"
            return
        }
        if ($w -eq 0) { Write-Log "Waiting for file lock release: $(Split-Path $Path -Leaf)..." }
        Start-Sleep -Seconds 1
    }
    throw "File '$(Split-Path $Path -Leaf)' is still locked after ${TimeoutSeconds}s. A process may still be using it. Try rebooting and running again."
}

function Get-FileHolders([string]$Path) {
    # Best-effort: list processes whose loaded modules include the given file.
    # Used only for diagnostic output on backup failure.
    try {
        $procs = Get-Process -ErrorAction SilentlyContinue
        $holders = @()
        foreach ($p in $procs) {
            try {
                if ($p.Modules | Where-Object { $_.FileName -ieq $Path }) {
                    $holders += "$($p.Name)($($p.Id))"
                }
            } catch { }
        }
        return ($holders | Select-Object -Unique)
    } catch { return @() }
}

# Windows Restart Manager: authoritative list of processes/services holding a file
# open (unlike Get-FileHolders, which misses services and module-less handles).
# Advisory only -- names holders in preflight errors.
$script:RmLockTypeLoaded = $false
function Initialize-RmLockType {
    if ($script:RmLockTypeLoaded) { return $true }
    try {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class RmLock {
    [StructLayout(LayoutKind.Sequential)]
    struct RM_UNIQUE_PROCESS { public int dwProcessId; public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime; }
    const int CCH_RM_MAX_APP_NAME = 255;
    const int CCH_RM_MAX_SVC_NAME = 63;
    enum RM_APP_TYPE { RmUnknownApp=0, RmMainWindow=1, RmOtherWindow=2, RmService=3, RmExplorer=4, RmConsole=5, RmCritical=1000 }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct RM_PROCESS_INFO {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_APP_NAME + 1)] public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_SVC_NAME + 1)] public string strServiceShortName;
        public RM_APP_TYPE ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
    }
    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);
    [DllImport("rstrtmgr.dll")]
    static extern int RmEndSession(uint pSessionHandle);
    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames, uint nApplications, [In] RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);
    [DllImport("rstrtmgr.dll")]
    static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded, ref uint pnProcInfo, [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);
    public static List<string> GetLockers(string path) {
        var result = new List<string>();
        uint handle; string key = Guid.NewGuid().ToString();
        int res = RmStartSession(out handle, 0, key);
        if (res != 0) throw new Exception("RmStartSession failed: " + res);
        try {
            string[] resources = new string[] { path };
            res = RmRegisterResources(handle, (uint)resources.Length, resources, 0, null, 0, null);
            if (res != 0) throw new Exception("RmRegisterResources failed: " + res);
            uint needed = 0, count = 0, reason = 0;
            res = RmGetList(handle, out needed, ref count, null, ref reason);
            if (res == 234 /*ERROR_MORE_DATA*/) {
                var info = new RM_PROCESS_INFO[needed];
                count = needed;
                res = RmGetList(handle, out needed, ref count, info, ref reason);
                if (res != 0) throw new Exception("RmGetList(2) failed: " + res);
                for (int i = 0; i < count; i++)
                    result.Add(info[i].strAppName + " (PID " + info[i].Process.dwProcessId + ", type " + info[i].ApplicationType + ")");
            } else if (res != 0) {
                throw new Exception("RmGetList(1) failed: " + res);
            }
        } finally { RmEndSession(handle); }
        return result;
    }
}
'@
        $script:RmLockTypeLoaded = $true
        return $true
    } catch {
        # A repeat Add-Type of the same type throws "already exists" -- treat as success;
        # any other failure degrades to no holder list (advisory).
        if ("$($_.Exception.Message)" -match 'already') { $script:RmLockTypeLoaded = $true; return $true }
        Write-Log "Restart Manager unavailable (holder names will be omitted): $($_.Exception.Message)"
        return $false
    }
}

function Get-FileLockers([string]$Path) {
    # Returns @("AppName (PID n, type RmService)", ...) or @(). Never throws.
    try {
        if (-not (Initialize-RmLockType)) { return @() }
        if (-not (Test-Path -LiteralPath $Path)) { return @() }
        return [RmLock]::GetLockers($Path)
    } catch {
        return @()
    }
}

function Get-FileWriteStatus([string]$Path) {
    <#
    .SYNOPSIS
        Single-shot classification of a file's writability, for preflight messaging.
        Status: MISSING (file absent) | OK (writable) | DENIED (ACL) | LOCKED (sharing).
        On DENIED/LOCKED also resolves the holding process(es) via Restart Manager.
    #>
    $name = Split-Path $Path -Leaf
    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Path = $Path; Name = $name; Status = 'MISSING'; Holders = @() }
    }
    try {
        # Match WriteAllBytes exactly: FileAccess.Write + FileShare.Read, FileMode.Open
        # (non-destructive). See Test-FileLock notes.
        $fs = [System.IO.File]::Open($Path, 'Open', 'Write', 'Read')
        $fs.Close()
        return [pscustomobject]@{ Path = $Path; Name = $name; Status = 'OK'; Holders = @() }
    } catch [System.UnauthorizedAccessException] {
        return [pscustomobject]@{ Path = $Path; Name = $name; Status = 'DENIED'; Holders = (Get-FileLockers $Path) }
    } catch {
        # IOException (sharing violation) and anything else: treat as locked.
        return [pscustomobject]@{ Path = $Path; Name = $name; Status = 'LOCKED'; Holders = (Get-FileLockers $Path) }
    }
}

function Assert-PatchWritable {
    <#
    .SYNOPSIS
        PREFLIGHT: before touching ANY content, verify every write target is writable and
        abort cleanly (install untouched) rather than bricking halfway.
    .NOTES
        - Runs AFTER Stop-ClaudeServices + Take-Ownership (before that the binaries look
          falsely "locked").
        - Bounded wait per target (like Wait-FileUnlock), so it can never block a machine
          the current code would succeed on.
        - Directory checks are WARN-ONLY. Runs before any content change, so worst case is
          "refuses to run", never a corrupted file.
    #>
    param(
        [Parameter(Mandatory)][string[]]$WriteTargets,
        [string[]]$DirTargets = @(),
        [int]$TimeoutSeconds = 15
    )
    Write-Step "Preflight: verifying all patch targets are writable..."

    $blocked = @()
    foreach ($t in $WriteTargets) {
        if (-not (Test-Path -LiteralPath $t)) { continue }   # absent target = nothing to write yet
        $unlocked = $false
        for ($w = 0; $w -lt $TimeoutSeconds; $w++) {
            if (-not (Test-FileLock $t 'Write')) { $unlocked = $true; break }
            if ($w -eq 0) { Write-Log "Preflight waiting on $(Split-Path $t -Leaf)..." }
            Start-Sleep -Seconds 1
        }
        if ($unlocked) {
            Write-Success "Writable: $(Split-Path $t -Leaf)"
        } else {
            $blocked += (Get-FileWriteStatus $t)
        }
    }

    # Directory writability (new .bak/.new files land here) -- WARN ONLY, never aborts.
    foreach ($d in $DirTargets) {
        try {
            if (-not (Test-Path -LiteralPath $d)) { continue }
            $probe = Join-Path $d ("rtl-preflight-{0}.tmp" -f ([guid]::NewGuid().ToString('N')))
            [System.IO.File]::WriteAllText($probe, 'x')
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        } catch {
            Write-Warn "Directory may not be writable (continuing anyway): $d -- $($_.Exception.Message)"
        }
    }

    if ($blocked.Count -gt 0) {
        $lines = foreach ($b in $blocked) {
            $h = if ($b.Holders -and $b.Holders.Count -gt 0) { " -- held by: " + ($b.Holders -join '; ') } else { "" }
            "    [$($b.Status)] $($b.Name)$h"
        }
        throw @"
Preflight failed -- the patch was stopped BEFORE modifying anything (your install is untouched).
These file(s) are not writable right now:
$($lines -join "`n")

How to fix:
  * Reboot and, WITHOUT opening Claude, run the patch again (a scanner/indexer can hold a file right after boot).
  * Temporarily disable real-time antivirus, then re-run.
  * If it persists, reinstall Claude:  Get-AppxPackage *Claude* | Remove-AppxPackage  then reinstall from https://claude.ai/download
"@
    }

    Write-Success "Preflight passed -- all patch targets are writable."
}

function Test-FileValid([string]$Path, [string]$Type) {
    <#
    .SYNOPSIS
        Validates a file is structurally well-formed for its type. $true/$false; never
        throws on a missing/malformed file (callers decide how to react).
    .PARAMETER Type
        'asar' -- parsable Electron ASAR header (Compute-AsarHash succeeds).
        'pe'   -- Windows PE binary: 'MZ' signature and size >= 1 MB.
    #>
    if (-not (Test-Path $Path)) { return $false }
    try {
        $size = (Get-Item -LiteralPath $Path -ErrorAction Stop).Length
        if ($size -lt 16) { return $false }

        switch ($Type) {
            'asar' {
                # Compute-AsarHash reads the 4-byte JSON-size at offset 12 and the JSON blob.
                # If the file is truncated or not an ASAR, ReadUInt32/ReadBytes throws.
                $null = Compute-AsarHash $Path
                return $true
            }
            'pe' {
                if ($size -lt 1048576) { return $false }
                $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
                try {
                    $b0 = $fs.ReadByte()
                    $b1 = $fs.ReadByte()
                    return ($b0 -eq 0x4D -and $b1 -eq 0x5A)  # 'M','Z'
                } finally { $fs.Close() }
            }
            default { return ($size -gt 0) }
        }
    } catch {
        return $false
    }
}

function Copy-FileSafe([string]$Source, [string]$Dest, [string]$ValidateAs) {
    <#
    .SYNOPSIS
        Atomic file copy with validation: writes "<Dest>.tmp", verifies it matches the
        source (length + optional type check), then renames to <Dest>. On any failure the
        temp is removed and <Dest> is left untouched.
    .PARAMETER ValidateAs
        Optional 'asar' or 'pe'. Test-FileValid runs on the temp before rename; omit to skip.
    .NOTES
        - Falls back to byte-level read/write if Copy-Item fails (issue #4 SCM-locked binary).
        - Source is validated too: a corrupted source must not become a corrupted backup.
    #>
    if (-not (Test-Path -LiteralPath $Source)) {
        throw "Copy-FileSafe: source '$Source' does not exist."
    }

    if ($ValidateAs) {
        if (-not (Test-FileValid -Path $Source -Type $ValidateAs)) {
            throw "Source file '$(Split-Path $Source -Leaf)' failed integrity check ($ValidateAs). Refusing to create a corrupted backup. Reinstall Claude with: Get-AppxPackage *Claude* | Remove-AppxPackage; then reinstall."
        }
    }

    $tmpDest = "$Dest.tmp"
    if (Test-Path -LiteralPath $tmpDest) {
        Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
    }

    $copied = $false
    try {
        Copy-Item -LiteralPath $Source -Destination $tmpDest -Force -ErrorAction Stop
        $copied = $true
    } catch {
        Write-Log "Copy-Item failed for $(Split-Path $Dest -Leaf): $($_.Exception.Message). Trying byte-level fallback..."
    }

    if (-not $copied) {
        try {
            $bytes = [System.IO.File]::ReadAllBytes($Source)
            [System.IO.File]::WriteAllBytes($tmpDest, $bytes)
            Write-Log "Byte-level copy succeeded for $(Split-Path $Dest -Leaf)"
        } catch {
            if (Test-Path -LiteralPath $tmpDest) { Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue }
            $holders = Get-FileHolders -Path $Source
            if ($holders -and $holders.Count -gt 0) {
                Write-Warn "Processes holding $(Split-Path $Source -Leaf): $($holders -join ', ')"
            }
            throw "Failed to back up '$(Split-Path $Source -Leaf)' to '$(Split-Path $Dest -Leaf)': $($_.Exception.Message)"
        }
    }

    # Verify size matches the source -- primary defense against truncated copies.
    try {
        $srcLen = (Get-Item -LiteralPath $Source -ErrorAction Stop).Length
        $tmpLen = (Get-Item -LiteralPath $tmpDest -ErrorAction Stop).Length
    } catch {
        if (Test-Path -LiteralPath $tmpDest) { Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue }
        throw "Copy-FileSafe: failed to stat copy target: $($_.Exception.Message)"
    }
    if ($srcLen -ne $tmpLen) {
        Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
        throw "Copy-FileSafe: size mismatch for '$(Split-Path $Dest -Leaf)' (source=$srcLen, copy=$tmpLen). Aborting."
    }

    if ($ValidateAs) {
        if (-not (Test-FileValid -Path $tmpDest -Type $ValidateAs)) {
            Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
            throw "Copy-FileSafe: copy of '$(Split-Path $Dest -Leaf)' failed integrity check ($ValidateAs). Aborting."
        }
    }

    Move-Item -LiteralPath $tmpDest -Destination $Dest -Force
}

function Start-ClaudeServices {
    Write-Step "Restarting Claude background service..."
    $Started = $false

    # Force-stop and re-kill any lingering process before Start-Service, so the
    # service can't pick up the old binary still mapped in memory.
    $wmiSvc = Get-WmiObject Win32_Service | Where-Object { $_.PathName -match "cowork-svc" }
    if ($wmiSvc) {
        $svcName = $wmiSvc.Name
        $currentState = (Get-Service -Name $svcName -ErrorAction SilentlyContinue).Status
        
        if ($currentState -ne 'Stopped') {
            Write-Log "Service is '$currentState' - forcing stop before restart..."
            Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
            $stopTimeout = 10
            for ($w = 0; $w -lt $stopTimeout; $w++) {
                if ((Get-Service -Name $svcName -ErrorAction SilentlyContinue).Status -eq 'Stopped') { break }
                Start-Sleep -Seconds 1
            }
        }

        Stop-Process -Name "cowork-svc" -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2

        Write-Log "Starting service: $svcName"
        Try {
            Start-Service -Name $svcName -ErrorAction Stop
            
            # Wait up to 15 seconds for Running state
            $timeout = 15
            for ($w = 0; $w -lt $timeout; $w++) {
                $status = (Get-Service -Name $svcName).Status
                if ($status -eq 'Running') {
                    $Started = $true
                    break
                }
                Start-Sleep -Seconds 1
            }
            if ($Started) {
                Write-Success "Service '$svcName' is running (fresh binary loaded)."
            } else {
                Write-Warn "Service '$svcName' state: $status after ${timeout}s."
            }
        } Catch {
            Write-Warn "Could not start service: $($_.Exception.Message)"
        }
    } else {
        Write-Warn "cowork-svc service not found via WMI."
    }

    Write-Log "Launching Claude Desktop..."
    Try {
        $pkg = Select-ClaudePackage (Get-AppxPackage | Where-Object { $_.Name -like '*Claude*' })
        if ($pkg) {
            $appId = "$($pkg.PackageFamilyName)!Claude"
            Start-Process "shell:AppsFolder\$appId" -ErrorAction Stop
            Write-Success "Claude Desktop launched."
        } else {
            # Elevated identity may differ from Claude's owning account (#34); app
            # activation is per-user, so launching from here isn't possible then.
            Write-Warn "Claude isn't registered to this (elevated) account -- or isn't installed."
            Write-Log "Please start Claude manually from the Start Menu."
        }
    } Catch {
        Write-Warn "Could not launch Claude Desktop: $($_.Exception.Message)"
        Write-Log "Please start Claude manually from the Start Menu."
    }
}

function Take-Ownership($Path) {
    Write-Log "Requesting permissions for: $Path"
    cmd.exe /c "takeown /F `"$Path`" /R /D Y >nul 2>&1"
    cmd.exe /c "icacls `"$Path`" /grant `"*S-1-5-32-544:(OI)(CI)F`" /T /Q >nul 2>&1"
}

function Remove-StaleRtlCerts {
    <#
    .SYNOPSIS
        Removes every 'Claude_RTL_SelfSigned' certificate from LocalMachine\Root and
        LocalMachine\My except -KeepThumbprint (#45). Each run trusts a new cert, and
        before this only restore/rollback removed the old ones, so one piled up per
        Claude update. Any private key still linked is destroyed first. Never throws:
        a failed sweep must not fail (or roll back) an otherwise good patch.
    #>
    param([Parameter(Mandatory)][string]$KeepThumbprint)

    foreach ($storeName in @('Root', 'My')) {
        $st = $null
        try {
            $st = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, "LocalMachine")
            $st.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
            $stale = @($st.Certificates | Where-Object {
                $_.FriendlyName -eq 'Claude_RTL_SelfSigned' -and $_.Thumbprint -ne $KeepThumbprint
            })
            $removed = 0
            foreach ($old in $stale) {
                try {
                    # Old entries usually keep only a dangling key link (the key was wiped
                    # at patch time): HasPrivateKey stays True but the key can't be opened.
                    # Remove-CertPrivateKey can do nothing with those except log a failure
                    # per cert, so call it only when a key can actually be opened.
                    $usableKey = $false
                    if ($old.HasPrivateKey) {
                        try { if ([System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($old)) { $usableKey = $true } } catch {}
                        if (-not $usableKey) {
                            try { if ([System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($old)) { $usableKey = $true } } catch {}
                        }
                    }
                    if ($usableKey) { $null = Remove-CertPrivateKey -Cert $old }
                    $st.Remove($old)
                    $removed++
                } catch {
                    Write-Log "Could not remove old certificate $($old.Thumbprint) from ${storeName}: $($_.Exception.Message)"
                }
            }
            if ($removed -gt 0) {
                Write-Success "Removed $removed old Claude_RTL_SelfSigned certificate(s) from LocalMachine\$storeName."
            }
        } catch {
            Write-Warn "Could not sweep old certificates from LocalMachine\${storeName}: $($_.Exception.Message)"
        } finally {
            if ($st) { $st.Close() }
        }
    }
}

function Remove-CertPrivateKey {
    <#
    .SYNOPSIS
        Destroys a certificate's private key and VERIFIES it is gone. Handles RSA *and*
        ECDSA, over CNG or legacy CSP. Matters because the patch's cert may be ECDSA
        (smaller-hole fallback), and an RSA-only wipe would leak the ECDSA key while its
        public cert stays machine-trusted in Root -- a reusable code-signing key.
    .OUTPUTS
        [bool] $true only when no private key remains (verified, or none to begin with);
        $false when a key may still exist or removal can't be confirmed.
    #>
    param([Parameter(Mandatory)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Cert)

    if (-not $Cert.HasPrivateKey) { return $true }

    # Capture the CNG container name BEFORE deletion (for the fallback delete and the
    # post-delete existence check). Legacy CSP keys don't expose it this way ($null).
    $container = $null
    try {
        $probe = $null
        try { $probe = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Cert) } catch {}
        if (-not $probe) { try { $probe = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($Cert) } catch {} }
        if ($probe -is [System.Security.Cryptography.RSACng])   { $container = $probe.Key.UniqueName }
        elseif ($probe -is [System.Security.Cryptography.ECDsaCng]) { $container = $probe.Key.UniqueName }
    } catch {}

    # Typed deletion: RSA (CNG or legacy CSP) or ECDSA (always CNG).
    $deleted = $false
    try {
        $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($Cert)
        if ($rsa -is [System.Security.Cryptography.RSACng]) {
            $rsa.Key.Delete(); $deleted = $true
        } elseif ($rsa -is [System.Security.Cryptography.RSACryptoServiceProvider]) {
            $rsa.PersistKeyInCsp = $false; $rsa.Clear(); $deleted = $true
        } else {
            $ec = [System.Security.Cryptography.X509Certificates.ECDsaCertificateExtensions]::GetECDsaPrivateKey($Cert)
            if ($ec -is [System.Security.Cryptography.ECDsaCng]) {
                $ec.Key.Delete(); $deleted = $true
            }
        }
    } catch {
        Write-Log "Remove-CertPrivateKey: typed delete threw ($($_.Exception.Message)); trying CngKey fallback."
    }

    # Fallback: open the container by name and delete it directly (typed path didn't
    # match a known provider type, but we hold the container name).
    if (-not $deleted -and $container) {
        try {
            $prov = [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider
            $opts = [System.Security.Cryptography.CngKeyOpenOptions]::MachineKey
            if ([System.Security.Cryptography.CngKey]::Exists($container, $prov, $opts)) {
                $ck = [System.Security.Cryptography.CngKey]::Open($container, $prov, $opts)
                $ck.Delete(); $deleted = $true
            }
        } catch {
            Write-Log "Remove-CertPrivateKey: CngKey fallback threw: $($_.Exception.Message)"
        }
    }

    # Verify: if we know the container, it MUST no longer exist -- lets the caller fail
    # loudly instead of trusting a delete that silently no-op'd.
    if ($container) {
        try {
            $prov = [System.Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider
            $opts = [System.Security.Cryptography.CngKeyOpenOptions]::MachineKey
            if ([System.Security.Cryptography.CngKey]::Exists($container, $prov, $opts)) {
                Write-Log "Remove-CertPrivateKey: key container '$container' still exists after delete attempt."
                return $false
            }
            return $true
        } catch {
            # Exists() throwing isn't proof the key survived; fall back to the $deleted signal.
        }
    }
    return $deleted
}

function Compute-AsarHash($AsarPath) {
    $fs = [System.IO.File]::OpenRead($AsarPath)
    $br = New-Object System.IO.BinaryReader($fs)
    $fs.Seek(12, [System.IO.SeekOrigin]::Begin) | Out-Null
    $jsonSize = $br.ReadUInt32()
    if ($jsonSize -le 0 -or $jsonSize -gt 10485760) {
        $fs.Close()
        throw "Abnormal ASAR header size: $jsonSize"
    }
    $jsonBytes = $br.ReadBytes($jsonSize)
    $fs.Close()

    $jsonStr = [System.Text.Encoding]::UTF8.GetString($jsonBytes)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($jsonStr))
    $hashStr = [BitConverter]::ToString($hashBytes).Replace("-", "").ToLower()
    return $hashStr
}

# -----------------------------------------------------------------------------
# Alternative bypass path when the byte-level hash replacement can't locate the asar
# hash inside claude.exe (upstream encoding/algorithm/location changed). Split into
# probe + predicate + entry for testability. Never throws -- caller reacts to $false.
# -----------------------------------------------------------------------------

# Pattern matched against `@electron/fuses read` output to detect the disabled state.
$script:AsarFuseDisabledPattern = 'EnableEmbeddedAsarIntegrityValidation[^\r\n]*Disabled'

function Get-FuseProbeOutput {
    param([Parameter(Mandatory)][string]$ExePath)
    $raw = cmd.exe /c "npx --yes $($script:FusesPackage) read --app `"$ExePath`" 2>&1"
    return ($raw | Out-String)
}

function Test-AsarIntegrityFuseDisabled {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$ProbeOutput)
    return [bool]($ProbeOutput -match $script:AsarFuseDisabledPattern)
}

function Set-AsarIntegrityFuseOff {
    param([Parameter(Mandatory)][string]$ExePath)
    $raw = cmd.exe /c "npx --yes $($script:FusesPackage) write --app `"$ExePath`" EnableEmbeddedAsarIntegrityValidation=off 2>&1"
    return [pscustomobject]@{ Output = ($raw | Out-String); ExitCode = $LASTEXITCODE }
}

function Invoke-FuseFlip {
    param([Parameter(Mandatory)][string]$ExePath)

    if (-not (Test-Path -LiteralPath $ExePath)) {
        Write-Warn "Invoke-FuseFlip: target not found at $ExePath"
        return $false
    }
    # The only remaining npx use; the main path needs node.exe alone, so npx is not
    # checked up front. Say so plainly instead of failing with a generic error.
    if (-not (Get-Command npx -ErrorAction SilentlyContinue)) {
        Write-Warn "Fuse fallback needs npx (bundled with the regular Node.js installer from https://nodejs.org), which was not found."
        return $false
    }

    $prevWarn = $env:NODE_NO_WARNINGS
    $env:NODE_NO_WARNINGS = '1'
    try {
        Write-Log "Probing Electron fuse state on $(Split-Path $ExePath -Leaf)..."
        $before = Get-FuseProbeOutput -ExePath $ExePath
        if (Test-AsarIntegrityFuseDisabled -ProbeOutput $before) {
            Write-Success "ASAR integrity fuse already off -- nothing to do."
            return $true
        }

        Write-Log "Disabling ASAR integrity fuse (EnableEmbeddedAsarIntegrityValidation=off)..."
        $write = Set-AsarIntegrityFuseOff -ExePath $ExePath
        if ($write.ExitCode -ne 0) {
            Write-Warn "Fuse write returned non-zero exit ($($write.ExitCode))."
            foreach ($line in $write.Output.Split("`n")) {
                $trimmed = $line.TrimEnd()
                if ($trimmed) { Write-Log "    $trimmed" }
            }
            return $false
        }

        # Re-probe -- some tool builds print "Fuses written" without persisting.
        $after = Get-FuseProbeOutput -ExePath $ExePath
        if (Test-AsarIntegrityFuseDisabled -ProbeOutput $after) {
            Write-Success "Fuse disabled and confirmed via re-probe."
            return $true
        }
        Write-Warn "Fuse write reported success but re-probe still shows Enabled."
        return $false
    }
    catch {
        Write-Warn "Invoke-FuseFlip threw: $($_.Exception.Message)"
        return $false
    }
    finally {
        $env:NODE_NO_WARNINGS = $prevWarn
    }
}

function Create-UpdateShortcut {
    Write-Step "Creating Quick Update Shortcut..."
    Try {
        # Ensure the verified-update helper exists before pointing at it (idempotent).
        Save-UpdateScript

        $WshShell = New-Object -comObject WScript.Shell
        $DesktopPath = [Environment]::GetFolderPath('Desktop')
        # On identity mismatch (#34) this is the ADMIN's desktop, invisible to the user
        # of Claude -- fall back to the Public desktop (visible to all, admin-writable).
        $desktopLabel = "your Desktop"
        if ($env:PUBLIC -and (Get-MismatchedConsoleUser)) {
            $publicDesktop = Join-Path $env:PUBLIC 'Desktop'
            if (Test-Path $publicDesktop) {
                $DesktopPath = $publicDesktop
                $desktopLabel = "the shared Public Desktop (visible to all accounts)"
            }
        }
        $ShortcutPath = Join-Path $DesktopPath "Update Claude RTL.lnk"
        $LocalUpdatePath = Join-Path $global:RtlStateDir 'update.ps1'

        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
        $Shortcut.TargetPath = "powershell.exe"
        # Point at the LOCAL verified-update helper (verifies patch.ps1 via the pinned
        # pubkey), not remote install.ps1 which a hijacked repo could influence.
        $Shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$LocalUpdatePath`""
        $Shortcut.Description = "Verified update of the Claude Desktop RTL patch"

        $ClaudeDir = Find-ClaudeDir
        if ($ClaudeDir -and (Test-Path (Join-Path $ClaudeDir "app\claude.exe"))) {
            $Shortcut.IconLocation = "$(Join-Path $ClaudeDir "app\claude.exe"),0"
        } else {
            $Shortcut.IconLocation = "powershell.exe,0"
        }

        $Shortcut.Save()
        Write-Success "Shortcut created successfully on ${desktopLabel}: $ShortcutPath"
        Write-Success "It launches the local verified-update helper: $LocalUpdatePath"
    } Catch {
        Write-Warn "Failed to create shortcut: $($_.Exception.Message)"
    }
}

# -----------------------------------------------------------------------------
# AUTO-UPDATE WATCHER (Scheduled Task)
# Written to ProgramData\ClaudeRtlPatch\watcher.ps1 and launched via -File (not
# -EncodedCommand -- the encoded form trips Defender's Trojan:Win32/Goptaju
# heuristic once the body downloads patch.ps1). The watcher only MONITORS for new
# claude.exe versions; when it fires it fetches patch.ps1 LIVE and runs THAT.
# -----------------------------------------------------------------------------
function Save-WatcherScript {
    # -OnlyIfChanged: used by auto re-patches to roll a newer watcher body out to
    # existing installs without re-registering the task. A running watcher read its
    # script at start and holds no handle on it; it picks the new body up at its next
    # start (logon). Skips the write when the file already matches.
    param([switch]$OnlyIfChanged)
    try {
        if (-not (Protect-RtlStateDir)) {
            Write-Warn "State dir could not be secured; refusing to write the auto-update watcher."
            return
        }
        $watcherPath = Join-Path $global:RtlStateDir 'watcher.ps1'

        # Single-quoted here-string: $ signs are preserved literally for runtime evaluation inside the watcher.
        $watcherBody = @'
$ErrorActionPreference = "Continue"
# Scheduled Task PowerShell defaults to TLS 1.0; GitHub needs 1.2.
try {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }
$stateDir       = Join-Path $env:ProgramData "ClaudeRtlPatch"
$stateFile      = Join-Path $stateDir "state.json"
$logFile        = Join-Path $stateDir "watcher.log"
$lastActionFile = Join-Path $stateDir "last-action.txt"
$pubkeyPinFile  = Join-Path $stateDir "trusted-pubkey.b64"
# ProgramData files written by the elevated installer aren't writable by a standard
# user, so an unelevated watcher (#34) can't append the log. Probe for append access
# and, only on access-denied, move the writable artifacts (log + throttle) to the
# user's LocalAppData; state.json and the pubkey pin stay in ProgramData (read-only).
try {
    if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }
    $probe = [System.IO.File]::Open($logFile, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write)
    $probe.Close()
} catch [System.UnauthorizedAccessException] {
    try {
        $userStateDir = Join-Path $env:LOCALAPPDATA "ClaudeRtlPatch"
        if (-not (Test-Path $userStateDir)) { New-Item -ItemType Directory -Path $userStateDir -Force | Out-Null }
        $logFile        = Join-Path $userStateDir "watcher.log"
        $lastActionFile = Join-Path $userStateDir "last-action.txt"
    } catch {}
} catch {}
# The watcher fetches patch.ps1 + patch.ps1.sig directly and verifies them with the
# locally-pinned pubkey. The unsigned install.ps1 is never used, so the only trusted
# network artifact is patch.ps1, validated byte-for-byte against the offline key.
$repoBase       = "https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main"
$patchUrl       = "$repoBase/patch.ps1"
$sigUrl         = "$repoBase/patch.ps1.sig"

function Write-WLog($msg) {
    try {
        if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) {
            Move-Item $logFile "$logFile.old" -Force
        }
        "$([DateTime]::Now.ToString('o'))  $msg" | Out-File -Append -FilePath $logFile -Encoding UTF8
    } catch {}
}

function Get-VerFromPath($p) {
    if (-not $p) { return $null }
    $cur = $p
    for ($i = 0; $i -lt 4 -and $cur; $i++) {
        $leaf = Split-Path -Leaf $cur
        if ($leaf -match '^Claude_(\d+(?:\.\d+){1,3})_') {
            try { return [Version]$matches[1] } catch { return $null }
        }
        $cur = Split-Path -Parent $cur
    }
    return $null
}

function Show-Toast($title, $body) {
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType=WindowsRuntime]
        $safeTitle = [System.Security.SecurityElement]::Escape($title)
        $safeBody  = [System.Security.SecurityElement]::Escape($body)
        $xmlStr = "<toast><visual><binding template='ToastGeneric'><text>$safeTitle</text><text>$safeBody</text></binding></visual></toast>"
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml($xmlStr)
        $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("Claude RTL Patch").Show($toast)
    } catch {
        Write-WLog "Toast failed: $($_.Exception.Message)"
    }
}

function Get-PatchedVer {
    if (-not (Test-Path $stateFile)) { return $null }
    try {
        $s = Get-Content $stateFile -Raw | ConvertFrom-Json
        if ($s.patchedVersion) { return [Version]$s.patchedVersion }
    } catch { Write-WLog "State read error: $($_.Exception.Message)" }
    return $null
}

function Get-PinnedRsa {
    # Loads the pinned pubkey and returns an RSA object plus the original base64 blob
    # (so callers can forward it via env var without re-encoding). Used directly to
    # verify patch.ps1.sig; install.ps1 is never consulted.
    try {
        if (-not (Test-Path $pubkeyPinFile)) {
            Write-WLog "No pinned pubkey at $pubkeyPinFile -- refusing to auto-update."
            return $null
        }
        $pubB64 = (Get-Content $pubkeyPinFile -Raw).Trim()
        if (-not $pubB64) {
            Write-WLog "Pinned pubkey file is empty -- refusing to auto-update."
            return $null
        }
        $pubJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($pubB64))
        $pubObj  = $pubJson | ConvertFrom-Json
        $params = New-Object System.Security.Cryptography.RSAParameters
        $params.Modulus  = [Convert]::FromBase64String($pubObj.Modulus)
        $params.Exponent = [Convert]::FromBase64String($pubObj.Exponent)
        $rsa = [System.Security.Cryptography.RSA]::Create()
        $rsa.ImportParameters($params)
        return @{ Rsa = $rsa; PubB64 = $pubB64 }
    } catch {
        Write-WLog "Get-PinnedRsa error: $($_.Exception.Message)"
        return $null
    }
}

function Invoke-AutoPatch($newVer, $exePath) {
    # Throttle: skip if we acted in the last 90s (avoids loops on Electron startup).
    if (Test-Path $lastActionFile) {
        try {
            $last = [DateTime]::Parse((Get-Content $lastActionFile -Raw))
            if (((Get-Date) - $last).TotalSeconds -lt 90) {
                Write-WLog "Throttled (last action $([int]((Get-Date)-$last).TotalSeconds)s ago)"
                return
            }
        } catch {}
    }
    (Get-Date).ToString('o') | Set-Content $lastActionFile -Encoding UTF8

    Write-WLog "Detected Claude v$newVer at $exePath -- verifying signature before patching..."

    $pinned = Get-PinnedRsa
    if (-not $pinned) {
        Show-Toast "Claude RTL: auto-update BLOCKED" "Trusted pubkey pin is missing or unreadable. Re-install the patch manually to restore auto-updates."
        return
    }

    # Fetch as raw bytes and verify those directly. The signature is over the
    # LF-normalized bytes the maintainer signed (raw.githubusercontent.com serves LF
    # via .gitattributes); decoding to string first could alter BOMs.
    try {
        $wc = New-Object System.Net.WebClient
        $patchBytes = $wc.DownloadData($patchUrl)
        $sigB64     = $wc.DownloadString($sigUrl).Trim()
    } catch {
        Write-WLog "Download failed: $($_.Exception.Message)"
        Show-Toast "Claude RTL: auto-update failed" "Network error downloading patch. Will retry next launch."
        return
    }

    try {
        $sigBytes = [Convert]::FromBase64String($sigB64)
    } catch {
        Write-WLog "Signature is not valid base64: $($_.Exception.Message)"
        Show-Toast "Claude RTL: auto-update BLOCKED" "Downloaded signature is malformed. Will not run patch."
        return
    }

    $valid = $pinned.Rsa.VerifyData(
        $patchBytes, $sigBytes,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)

    if (-not $valid) {
        Write-WLog "SIGNATURE MISMATCH on patch.ps1 -- refusing to auto-update."
        Show-Toast "Claude RTL: auto-update BLOCKED" "patch.ps1 does not match the pinned maintainer key. The repo may have been compromised. Re-install manually only after verifying the source out-of-band."
        return
    }

    Write-WLog "Signature verified ($($patchBytes.Length) bytes). Writing temp file and launching patch.ps1..."

    # Write with a UTF-8 BOM (PS 5.1 needs it to parse patch.ps1); strip any incoming
    # BOM first to avoid a double-BOM.
    $tmpFile = Join-Path $env:TEMP 'claude_rtl_patch.ps1'
    $content = [System.Text.Encoding]::UTF8.GetString($patchBytes)
    if ($content.Length -gt 0 -and $content[0] -eq [char]0xFEFF) { $content = $content.Substring(1) }
    [System.IO.File]::WriteAllText($tmpFile, $content, [System.Text.UTF8Encoding]::new($true))

    # An unelevated watcher (#34) must NOT kill Claude before elevation: the re-patch
    # pauses on a UAC prompt, which without approval leaves a kill-relaunch loop.
    # Elevated watchers keep the snappy kill-first behavior.
    $watcherIsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($watcherIsAdmin) {
        Show-Toast "Claude updated to v$newVer" "Auto-patching now. A PowerShell window will open with the patch log."
        # claude.exe is also the Claude Code CLI: end only the desktop app (MSIX folder)
        # and the CLI copies it runs (...\claude-code\...), same filter as
        # Stop-ClaudeServices. A standalone CLI in a terminal is left alone.
        Get-Process -Name claude -ErrorAction SilentlyContinue |
            Where-Object { -not $_.Path -or $_.Path -match '\\WindowsApps\\|\\claude-code\\' } |
            Stop-Process -Force -ErrorAction SilentlyContinue
        Get-Process -Name cowork-svc -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    } else {
        Show-Toast "Claude updated to v$newVer" "The RTL patch needs re-applying. Please approve the admin (UAC) prompt."
    }

    try {
        # Propagate the pinned pubkey to the child so its Save-TrustedPubkey keeps the
        # SAME anchor. The watcher is elevated (RunLevel Highest), so the spawned child
        # inherits the token without a UAC prompt.
        $env:CLAUDE_RTL_TRUSTED_PUBKEY = $pinned.PubB64
        $env:CLAUDE_RTL_AUTO = '1'
        Start-Process -FilePath "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -ArgumentList @(
                '-NoProfile',
                '-ExecutionPolicy', 'Bypass',
                '-File', $tmpFile,
                '-Auto'
            ) | Out-Null
        Write-WLog "Spawned verified patch.ps1 (file=$tmpFile)"
    } catch {
        Write-WLog "Failed to launch patch.ps1: $($_.Exception.Message)"
        Show-Toast "Auto-patch FAILED to start" "Please run patch.ps1 manually as Administrator. See watcher.log."
    } finally {
        Remove-Item Env:CLAUDE_RTL_AUTO -ErrorAction SilentlyContinue
        Remove-Item Env:CLAUDE_RTL_TRUSTED_PUBKEY -ErrorAction SilentlyContinue
    }
}

function Test-AndPatch($exePath) {
    if (-not $exePath) { return }
    $newVer = Get-VerFromPath $exePath
    if (-not $newVer) { return }
    $patchedVer = Get-PatchedVer
    if (-not $patchedVer) { Write-WLog "No state file; ignoring v$newVer"; return }
    if ($newVer -gt $patchedVer) { Invoke-AutoPatch -newVer $newVer -exePath $exePath }
}

Write-WLog "Watcher started (PID $PID, user $env:USERNAME)"
Write-WLog "Currently patched version: $(Get-PatchedVer)"

# Initial sweep -- Claude may already be running a newer version at watcher start.
try {
    # Desktop app only: a Claude Code copy (...\claude-code\...) has no version in its
    # path, so picking one first would skip a pending update.
    $existing = Get-Process -Name claude -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and $_.Path -match '\\WindowsApps\\' } | Select-Object -First 1
    if ($existing) { Test-AndPatch $existing.Path }
} catch {}

$query = "SELECT * FROM __InstanceCreationEvent WITHIN 1 WHERE TargetInstance ISA 'Win32_Process' AND TargetInstance.Name = 'claude.exe'"
Register-CimIndicationEvent -Query $query -SourceIdentifier "ClaudeProcessCreated" | Out-Null
Write-WLog "WMI subscription active. Idling..."

while ($true) {
    $ev = Wait-Event -SourceIdentifier "ClaudeProcessCreated" -Timeout 3600
    if ($null -eq $ev) { continue }
    try {
        $p = $ev.SourceEventArgs.NewEvent.TargetInstance.ExecutablePath
        Test-AndPatch $p
    } catch {
        Write-WLog "Event handler error: $($_.Exception.Message)"
    } finally {
        Remove-Event -EventIdentifier $ev.EventIdentifier
    }
}
'@

        if ($OnlyIfChanged -and (Test-Path -LiteralPath $watcherPath)) {
            $current = $null
            try { $current = [System.IO.File]::ReadAllText($watcherPath, [System.Text.Encoding]::UTF8) } catch { }
            if ($current -ceq $watcherBody) {
                Write-Log "Watcher script is up to date."
                return
            }
        }

        # PS 5.1 needs UTF-8 with BOM to parse Unicode text (Hebrew + toast XML) correctly.
        Remove-PlantedFile $watcherPath
        [System.IO.File]::WriteAllText($watcherPath, $watcherBody, [System.Text.UTF8Encoding]::new($true))
        Write-Log "Watcher script written to $watcherPath"
    } catch {
        Write-Warn "Save-WatcherScript failed: $($_.Exception.Message)"
    }
}

# -----------------------------------------------------------------------------
# Registers the Scheduled Task that launches the watcher at logon via -File.
# -----------------------------------------------------------------------------
function Install-AutoUpdateTask {
    Write-Step "Installing Auto-Update Watcher (Scheduled Task)..."

    if (-not (Test-Path $global:RtlStateFile)) {
        Write-Warn "No patch state found at $global:RtlStateFile."
        Write-Warn "Run option 1 (Install Smart RTL Patch) first so the watcher knows which version is patched."
        return
    }

    # Pin the pubkey BEFORE registering the task (closes the repo-takeover vector).
    Save-TrustedPubkey

    # Write the watcher to disk; the task launches it via -File (not -EncodedCommand).
    Save-WatcherScript
    $watcherPath = Join-Path $global:RtlStateDir 'watcher.ps1'

    # Save-WatcherScript fails closed if the state dir can't be locked. Never register
    # a task that runs a watcher script from an unverified directory.
    if (-not (Test-Path $watcherPath)) {
        Write-Warn "Watcher script was not written (state dir could not be secured); skipping task registration."
        Write-Warn "The RTL patch itself is applied; only the automatic re-patch on updates is disabled."
        return
    }

    Try {
        $userName  = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        # On identity mismatch (#34) GetCurrent() is the admin, who never logs on
        # interactively, so an AtLogOn task registered to it never fires. Register for
        # the console user instead (re-patch goes through the helper's UAC prompt).
        $identityMismatch = $false
        $consoleUser = Get-MismatchedConsoleUser
        if ($consoleUser) {
            $identityMismatch = $true
            $userName = $consoleUser
        }
        $action    = New-ScheduledTaskAction -Execute 'powershell.exe' `
            -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$watcherPath`""
        $trigger   = New-ScheduledTaskTrigger -AtLogOn -User $userName
        $settings  = New-ScheduledTaskSettingsSet `
            -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) `
            -MultipleInstances IgnoreNew -StartWhenAvailable `
            -ExecutionTimeLimit ([TimeSpan]::Zero) `
            -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        $principal = New-ScheduledTaskPrincipal -UserId $userName `
            -RunLevel Highest -LogonType Interactive

        Register-ScheduledTask -TaskName $global:RtlTaskName `
            -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
            -Description "Detects Claude Desktop updates and re-applies the RTL patch automatically." `
            -Force | Out-Null

        Start-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue
        Write-Success "Scheduled Task '$global:RtlTaskName' installed and started."
        Write-Success "Watcher logs: $(Join-Path $global:RtlStateDir 'watcher.log')"
        if ($identityMismatch) {
            Write-Success "Registered for $userName (the account that uses Claude), not the admin account running this patch."
            Write-Warn "When Claude updates, a UAC prompt for admin approval will appear before the patch is re-applied."
            Write-Warn "If ProgramData isn't writable for that account, watcher logs land in its LocalAppData\ClaudeRtlPatch instead."
        } else {
            Write-Success "It will run automatically on every logon (and is now active for this session)."
        }
    } Catch {
        Write-Warn "Failed to install scheduled task: $($_.Exception.Message)"
    }
}

function Uninstall-AutoUpdateTask {
    Write-Step "Removing Auto-Update Watcher..."
    Try {
        $existing = Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue
        if (-not $existing) {
            Write-Warn "Scheduled Task '$global:RtlTaskName' is not installed."
            return
        }
        Stop-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $global:RtlTaskName -Confirm:$false -ErrorAction Stop
        Write-Success "Scheduled Task '$global:RtlTaskName' removed."
        Remove-Item (Join-Path $global:RtlStateDir 'watcher.ps1') -Force -ErrorAction SilentlyContinue
        Write-Log "State file at $global:RtlStateFile was kept. Use option 2 (Restore) to remove all state."
    } Catch {
        Write-Warn "Failed to remove scheduled task: $($_.Exception.Message)"
    }
}

# -----------------------------------------------------------------------------
# CORE PATCHING LOGIC (WITH ATOMIC FALLBACK)
# -----------------------------------------------------------------------------

# Finds a usable node.exe. The admin-owned system install comes first: it runs
# elevated, and per-user installs (Volta, nvm, fnm, scoop) live in folders the
# unelevated user can write -- they can also break under the elevated PATH (#11).
# Returns the first candidate at or above MinNodeVersion as @{ Path; Version };
# otherwise @{ Path = $null; Version = <newest found, or $null> } for an accurate error.
function Resolve-NodeExe {
    $candidates = @(Join-Path $env:ProgramFiles 'nodejs\node.exe')
    $onPath = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { $candidates += $onPath.Source }

    $minVer = [version]$script:MinNodeVersion
    $newest = $null
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
        try {
            # Collect all output: piping into Select-Object -First stops the native
            # process early and leaves $LASTEXITCODE at -1 on PowerShell 5.1.
            $raw = @(& $candidate --version)
            if ($LASTEXITCODE -ne 0 -or "$($raw[0])" -notmatch '^v(\d+)\.(\d+)\.(\d+)') { continue }
            $ver = [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])"
            if ($ver -ge $minVer) { return @{ Path = $candidate; Version = $ver } }
            if (-not $newest -or $ver -gt $newest) { $newest = $ver }
        } catch { }
    }
    return @{ Path = $null; Version = $newest }
}

# Scratch space for the ASAR helper and its inputs. It lives in the ACL-locked
# state dir, never %TEMP%: the unelevated user can write there and could swap
# the script that the elevated node.exe is about to run.
function New-PatchWorkspace {
    if (-not (Protect-RtlStateDir)) { throw "Cannot secure $($global:RtlStateDir) for the ASAR helper." }
    Remove-PatchWorkspaces
    $dir = Join-Path $global:RtlStateDir ('work-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir -ErrorAction Stop | Out-Null
    return $dir
}

# Best-effort and never throws: a leftover temp folder must not fail (or roll
# back) an otherwise good install. Touches only work-<guid> folders, never links.
function Remove-PatchWorkspaces {
    $dirs = Get-ChildItem -LiteralPath $global:RtlStateDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^work-[0-9a-f]{32}$' -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) }
    foreach ($d in @($dirs)) {
        try { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction Stop }
        catch { Write-Warn "Could not remove temporary folder $($d.FullName): $($_.Exception.Message)" }
    }
}

# One install at a time: the watcher, the update shortcut and a manual run can
# overlap, and two transactions on the same asar/exe pair would roll back each
# other's work. An abandoned mutex (crashed run) is simply taken over.
function Install-Patch {
    $mutex = New-Object System.Threading.Mutex($false, 'Global\ClaudeRtlPatchInstall')
    $owned = $false
    try {
        try { $owned = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
        if (-not $owned) { throw "Another Claude RTL patch run is already in progress. Wait for it to finish, then try again." }
        Install-PatchCore
    } finally {
        if ($owned) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Install-PatchCore {
    Write-Host "`n=======================================================" -ForegroundColor Cyan
    Write-Host "     INSTALLING CLAUDE SMART RTL PATCH" -ForegroundColor Cyan
    Write-Host "=======================================================`n" -ForegroundColor Cyan

    $ClaudeDir = Find-ClaudeDir
    if (-not $ClaudeDir) { throw "Claude installation not found on this system." }
    Write-Success "Found Claude at: $ClaudeDir"

    $AppDir = Join-Path $ClaudeDir "app"
    $ResourcesDir = Join-Path $AppDir "resources"
    $AsarPath = Join-Path $ResourcesDir "app.asar"
    $ExePath = Join-Path $AppDir "claude.exe"
    $CoworkSvcPath = Join-Path $ResourcesDir "cowork-svc.exe"

    if (-not (Test-Path $AsarPath)) { throw "app.asar not found!" }

    # Node runs the embedded ASAR helper (no npm or network on this path). Checked
    # before anything is stopped or touched, with an error that says what to do (#11).
    $node = Resolve-NodeExe
    if (-not $node.Path) {
        if ($node.Version) {
            throw ("Node $($node.Version) is too old. This patch requires Node " +
                ">= $($script:MinNodeVersion) (Node $($node.Version) is past end-of-life). " +
                "Please upgrade Node from https://nodejs.org and re-run.")
        }
        throw ("Node.js is required. Please install Node.js " +
            "(>= $($script:MinNodeVersion)) from https://nodejs.org and re-run.")
    }
    $script:NodeExe = $node.Path
    # The fuse fallback still runs npx: make it resolve next to this same node.exe.
    $env:PATH = (Split-Path $node.Path -Parent) + ';' + $env:PATH
    # NODE_OPTIONS (e.g. --require) comes from the unelevated user's environment and
    # would run inside the elevated helper; it has no business in this process.
    if ($env:NODE_OPTIONS) {
        Write-Log "Ignoring NODE_OPTIONS for the elevated patch run."
        Remove-Item Env:NODE_OPTIONS -ErrorAction SilentlyContinue
    }
    Write-Log "Using Node $($node.Version) at $($node.Path)"

    # The helper runs from the state dir, so refuse up front if it can't be locked.
    if (-not (Protect-RtlStateDir)) {
        throw ("Cannot secure $($global:RtlStateDir) (see the warning above). The patch runs its " +
            "helper only from this admin-only folder. Check that antivirus or policy is not blocking " +
            "takeown/icacls on it, then re-run. Nothing was changed.")
    }

    # The options (each persisted, each consuming its HKCU stage), resolved before
    # Claude is stopped so "nothing to apply" closes nothing.
    $RtlState       = Resolve-Rtl
    $FontCfg        = Resolve-CustomFont
    $BrowserFpState = Resolve-BrowserFp
    $EnLocale       = Resolve-ForceEnLocale
    $HebrewUiState  = Resolve-HebrewUi
    $CcHebrewState  = Resolve-ClaudeCodeHebrew
    $DesktopOptions = $RtlState -eq 'on' -or $FontCfg.Name -or $BrowserFpState -eq 'on' -or $EnLocale -ne 'off' -or $HebrewUiState -ne 'off'
    if (-not $DesktopOptions -and $CcHebrewState -ne 'on') {
        throw ("Nothing to apply: every option is off (RTL text, custom font, window layout, browser " +
            "fingerprint, Hebrew interface, Claude Code in Hebrew). To return Claude to its original state, choose 'Remove the patch'. Nothing was changed.")
    }

    # Claude Code in Hebrew lives in the user's profile, not in Claude Desktop:
    # set up (or removed) here, without closing Claude.
    $null = Sync-ClaudeCodeHebrew $CcHebrewState
    if (-not $DesktopOptions) {
        Write-Success 'Every Claude Desktop option is off, so Claude Desktop itself was left unchanged.'
        return
    }

    Stop-ClaudeServices

    # A pending update registers only now that Claude is closed: patch that version.
    $ResolvedDir = Resolve-PendingClaudeUpdate $ClaudeDir
    if ($ResolvedDir -ne $ClaudeDir) {
        $ClaudeDir = $ResolvedDir
        $AppDir = Join-Path $ClaudeDir "app"
        $ResourcesDir = Join-Path $AppDir "resources"
        $AsarPath = Join-Path $ResourcesDir "app.asar"
        $ExePath = Join-Path $AppDir "claude.exe"
        $CoworkSvcPath = Join-Path $ResourcesDir "cowork-svc.exe"
        if (-not (Test-Path $AsarPath)) { throw "app.asar not found in the updated Claude at $ClaudeDir!" }
        # The new package's service may have started on registration.
        Stop-ClaudeServices
    }

    Write-Step "Taking ownership of Claude directories..."
    Take-Ownership $AppDir
    Take-Ownership $ResourcesDir

    # PREFLIGHT: verify every write target is writable before touching content (must run
    # after the ownership grant + service stop above). Aborts cleanly, install untouched.
    Assert-PatchWritable -WriteTargets @($AsarPath, $ExePath, $CoworkSvcPath) `
                         -DirTargets @($ResourcesDir, $AppDir) -TimeoutSeconds 15

    Write-Step "Creating secure backups..."
    # Clean up any orphan .bak.tmp files left by a previously interrupted run.
    foreach ($orphan in @("$AsarPath.bak.tmp", "$ExePath.bak.tmp", "$CoworkSvcPath.bak.tmp")) {
        if (Test-Path -LiteralPath $orphan) { Remove-Item -LiteralPath $orphan -Force -ErrorAction SilentlyContinue }
    }
    # Backup READS these files, so a read-access gate is what matches the operation.
    Wait-FileUnlock -Path $ExePath -TimeoutSeconds 15 -Access Read
    Wait-FileUnlock -Path $CoworkSvcPath -TimeoutSeconds 15 -Access Read
    if (-not (Test-Path "$AsarPath.bak"))      { Copy-FileSafe $AsarPath      "$AsarPath.bak"      'asar'; Write-Success "app.asar.bak created" }
    if (-not (Test-Path "$ExePath.bak") -and (Test-Path $ExePath))             { Copy-FileSafe $ExePath        "$ExePath.bak"        'pe';   Write-Success "claude.exe.bak created" }
    if (-not (Test-Path "$CoworkSvcPath.bak") -and (Test-Path $CoworkSvcPath)) { Copy-FileSafe $CoworkSvcPath  "$CoworkSvcPath.bak"  'pe';   Write-Success "cowork-svc.exe.bak created" }

    # Always restore from backup before patching, so a re-run starts from clean files
    # (first run: .bak equals the live file, so the copy is a no-op). CRITICAL: validate
    # every backup BEFORE overwriting live files -- restoring a corrupt .bak would brick
    # the install, and the rollback path also reads from .bak.
    Write-Step "Ensuring clean state before patching..."
    $RestorePairs = @(
        @{O=$AsarPath;       B="$AsarPath.bak";       T='asar'},
        @{O=$ExePath;        B="$ExePath.bak";        T='pe'},
        @{O=$CoworkSvcPath;  B="$CoworkSvcPath.bak";  T='pe'}
    )
    # Verify ALL existing backups are valid first (all-or-nothing), so a partial restore
    # can't leave claude.exe's embedded asar hash mismatching app.asar.
    foreach ($pair in $RestorePairs) {
        if ((Test-Path $pair.B) -and -not (Test-FileValid -Path $pair.B -Type $pair.T)) {
            $bakName = Split-Path $pair.B -Leaf
            $bakSize = if (Test-Path $pair.B) { (Get-Item -LiteralPath $pair.B).Length } else { 0 }
            throw "Backup '$bakName' appears corrupted ($bakSize bytes, expected valid $($pair.T)).`n    Path: $($pair.B)`n    Delete the corrupted backup file and re-run, or reinstall Claude:`n      Get-AppxPackage *Claude* | Remove-AppxPackage`n    Aborting before touching any live files."
        }
    }
    foreach ($pair in $RestorePairs) {
        if (Test-Path $pair.B) {
            Wait-FileUnlock -Path $pair.O -TimeoutSeconds 15
            Copy-Item $pair.B $pair.O -Force
            Write-Log "Restored $(Split-Path $pair.O -Leaf) from backup"
        }
    }

    # Atomic transaction -- any throw below drops to the Catch and triggers Restore-Patch -IsRollback.
    Try {
        Write-Step "Phase 1: ASAR Injection"
        $OldHash = Compute-AsarHash $AsarPath
        Write-Log "Original Hash: $OldHash"

        # Renderer payload: the RTL text fix and/or the custom font (issue #39). With
        # -Rtl off the payload applies only the font; with neither, renderer files
        # are left untouched. The sanitized font name (or '' when off), its scope
        # and the RTL mode are spliced over the payload's placeholders -- runtime
        # substitution on the in-memory copy; the signed patch.ps1 is untouched.
        if ($RtlState -eq 'on') { Write-Success 'RTL text fix enabled (Hebrew/Arabic text direction in chats)' }
        else { Write-Success 'RTL text fix off (-Rtl off): text direction is left to Claude' }
        if ($FontCfg.Name) {
            Write-Success "Custom font enabled: '$($FontCfg.Name)' for $($script:CustomFontScopeDesc[$FontCfg.Scope]) (must be installed on this machine; disable with -CustomFont none)"
        }
        $RendererInjection = ''
        if ($RtlState -eq 'on' -or $FontCfg.Name) {
            $RendererInjection = $RTL_INJECTION_CODE.Replace('__RTL_CUSTOM_FONT__', $FontCfg.Name).Replace('__RTL_CUSTOM_FONT_SCOPE__', $FontCfg.Scope).Replace("'__RTL_TEXT_MODE__'", "'$RtlState'")
        }

        # Optional Hebrew interface: unlocks Anthropic's own Hebrew UI catalog in the
        # language menu ('menu'), and in 'auto' also switches to it once.
        if ($HebrewUiState -ne 'off') {
            $hebrewDesc = if ($HebrewUiState -eq 'auto') { 'switches the interface to Hebrew' } else { 'Hebrew listed in the language menu' }
            Write-Success "Hebrew interface enabled: $hebrewDesc (disable with -HebrewUi off)"
            $RendererInjection = ($RendererInjection + "`n" + $HEBREW_UI_CODE.Replace("'__HEBREW_UI_MODE__'", "'$HebrewUiState'")).Trim()
        }
        # asar-patch.cjs recognizes an already-patched renderer file by this marker,
        # which only $RTL_INJECTION_CODE carries. The marker text is split here so
        # tools/build-payload.ps1 (which splices between the full markers) skips it.
        if ($RendererInjection -and $RendererInjection -notmatch 'CLAUDE RTL PATCH START') {
            $rtlMark = '// --- CLAUDE RTL ' + 'PATCH'
            $RendererInjection = "$rtlMark START ---`n" + $RendererInjection + "`n$rtlMark END ---"
        }

        # Main-process payload. force-ui-direction=ltr keeps native windows LTR on
        # RTL-language Windows: it belongs with the RTL text fix and with the
        # English-locale layout option, and is left out when neither is on.
        $MainInjection = ''
        if ($RtlState -eq 'on' -or $EnLocale -ne 'off') { $MainInjection = $MAIN_INJECTION_CODE }

        # Optional browser fingerprint fix: append the FP main payload to the main
        # payload, and write its preview-session preload to the admin-only state
        # dir. The preload's hash is spliced into the main payload, which refuses
        # to load a preload that doesn't match. Off: the preload is removed.
        if ($BrowserFpState -eq 'on') {
            Write-Success 'Browser fingerprint fix enabled (preview browser mimics real Chrome; disable with -FixBrowserFingerprint off)'
            $FpMain = $BROWSER_FP_MAIN_CODE
            $PreloadHash = Write-BrowserFpPreload
            if ($PreloadHash) { $FpMain = $FpMain.Replace('__BROWSER_FP_PRELOAD_SHA256__', $PreloadHash) }
            $MainInjection = $MainInjection + "`n" + $FpMain
        } else {
            Remove-BrowserFpPreload
        }

        # Optional English app locale: keeps the window layout LTR on RTL-language
        # Windows (Claude 19+ mirrors its frame by navigator.language).
        if ($EnLocale -ne 'off') {
            Write-Success "English app locale set to $EnLocale (layout stays LTR on RTL-language Windows; disable with -ForceEnglishLocale off)"
            $MainInjection = $MainInjection + "`n" + $FORCE_EN_LOCALE_MAIN_CODE.Replace("'__FORCE_EN_LOCALE__'", "'$EnLocale'")
        }
        # asar-patch.cjs recognizes an already-patched main entry by this marker,
        # which only $MAIN_INJECTION_CODE carries.
        $MainInjection = $MainInjection.Trim()
        if ($MainInjection -and $MainInjection -notmatch 'CLAUDE RTL MAIN PATCH START') {
            $MainInjection = "// --- CLAUDE RTL MAIN PATCH START ---`n" + $MainInjection + "`n// --- CLAUDE RTL MAIN PATCH END ---"
        }

        # Direct edit, no extraction: the helper streams every untouched entry across,
        # injects the renderer payload / main-process switch, keeps unpacked native
        # modules external, and verifies integrity on input and output. It creates
        # $TmpAsarPath exclusively and deletes it on failure, so app.asar is only
        # replaced below, by a verified archive.
        $WorkDir = New-PatchWorkspace
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        $HelperFile   = Join-Path $WorkDir 'asar-patch.cjs'
        $RendererFile = Join-Path $WorkDir 'renderer-payload.js'
        $MainFile     = Join-Path $WorkDir 'main-payload.js'
        [System.IO.File]::WriteAllText($HelperFile, $ASAR_HELPER_CODE, $utf8NoBom)
        [System.IO.File]::WriteAllText($RendererFile, $RendererInjection, $utf8NoBom)
        [System.IO.File]::WriteAllText($MainFile, $MainInjection, $utf8NoBom)

        $TmpAsarPath = "$AsarPath.new"
        if (Test-Path -LiteralPath $TmpAsarPath) { Remove-Item -LiteralPath $TmpAsarPath -Force }
        Write-Log "Patching ASAR archive directly (no extraction)..."
        # stdout is a single JSON line (ASCII); stderr is left to the console.
        $HelperOut = @(& $script:NodeExe $HelperFile $AsarPath $TmpAsarPath $RendererFile $MainFile)
        $HelperExit = $LASTEXITCODE
        $Report = $null
        try { $Report = ($HelperOut | Select-Object -Last 1) | ConvertFrom-Json } catch { }
        if ($HelperExit -ne 0 -or -not $Report -or -not $Report.ok) {
            $why = if ($Report -and $Report.error) { $Report.error } else { "exit code $HelperExit, output: $(($HelperOut | Out-String).Trim())" }
            throw "ASAR patch failed: $why. app.asar was not modified."
        }

        Write-Log "Main-process entry: $($Report.mainEntry)"
        foreach ($f in @($Report.skipped))        { Write-Log "Skipped non-renderer file (no DOM): $f" }
        $RendererWhat = if ($RtlState -eq 'on') { 'RTL JS logic' } else { 'custom font code' }
        foreach ($f in @($Report.injected))       { Write-Log "Injected $RendererWhat into: $f" }
        foreach ($f in @($Report.notUtf8))        { Write-Warn "Left unchanged (not valid UTF-8): $f" }
        foreach ($f in @($Report.unpacked))       { Write-Warn "Left unchanged (stored outside app.asar): $f" }
        if ($Report.main -eq 'injected') {
            Write-Log "Injected main-process code into: $($Report.mainEntry)"
            Write-Success "Injected main-process code into 1 file(s)."
        } elseif ($Report.main -eq 'none') {
            Write-Log "No main-process code needed for the chosen options."
        } else {
            Write-Warn "Main-process entry '$($Report.mainEntry)' not found or already patched."
        }
        $InjectedCount = @($Report.injected).Count
        if (-not $RendererInjection) { Write-Log "No renderer code needed for the chosen options (RTL text off, no custom font)." }
        elseif ($InjectedCount -gt 0) { Write-Success "Injected $RendererWhat into $InjectedCount file(s)." }
        else { Write-Warn "Renderer JS files already patched or not found." }
        # The fingerprint fix relies on how this Claude version builds its built-in
        # browser; it fails safe (does less) when that changes, so say so here.
        if ($BrowserFpState -eq 'on' -and $Report.assumptions) {
            if (-not $Report.assumptions.previewSessions) {
                Write-Warn "Browser fingerprint fix: this Claude version no longer creates its built-in browser the way the fix expects ('launch-preview-' sessions). The fix will likely do nothing until the patcher is updated."
            }
            if ($Report.assumptions.uaReset -eq 'changed') {
                Write-Warn "Browser fingerprint fix: Claude's browser tools now reset the user agent differently. While they are in use the built-in browser may show its own Electron identity."
            }
            if ($Report.assumptions.previewSessions -and $Report.assumptions.uaReset -ne 'changed') {
                Write-Log "Browser fingerprint fix: this Claude version matches what the fix expects."
            }
        }
        Write-Log ("ASAR rewritten and verified in {0:N1}s ({1} entries, {2:N1} MB)." -f $Report.seconds, $Report.files, ($Report.bytes / 1MB))

        if (-not (Test-FileValid -Path $TmpAsarPath -Type 'asar')) {
            if (Test-Path -LiteralPath $TmpAsarPath) { Remove-Item -LiteralPath $TmpAsarPath -Force -ErrorAction SilentlyContinue }
            throw "Patched ASAR archive failed the header check. Refusing to overwrite app.asar."
        }

        $NewHash = Compute-AsarHash $TmpAsarPath
        Write-Log "New Hash: $NewHash"
        # Move-Item -Force doesn't reliably overwrite on Windows PowerShell (#33), so
        # delete the target first. Safe: app.asar.bak was validated and rolls back on throw.
        if (Test-Path -LiteralPath $AsarPath) { Remove-Item -LiteralPath $AsarPath -Force -ErrorAction Stop }
        Move-Item -LiteralPath $TmpAsarPath -Destination $AsarPath -Force

        Write-Step "Phase 2 & 3: Executable Patching & Cert Synchronization"
        if ((Test-Path $ExePath) -and (Test-Path $CoworkSvcPath)) {

            # Read from .bak when present so the patch is idempotent on re-runs.
            $SourceSvc = if (Test-Path "$CoworkSvcPath.bak") { "$CoworkSvcPath.bak" } else { $CoworkSvcPath }
            $SourceExe = if (Test-Path "$ExePath.bak") { "$ExePath.bak" } else { $ExePath }

            $SvcBytes = [System.IO.File]::ReadAllBytes($SourceSvc)
            $AnchorBytes = [System.Text.Encoding]::ASCII.GetBytes("Anthropic, PBC")
            
            $StartPos = -1
            $OldCertSize = 0
            $Offset = 0

            # Search only the image body. The file's own Authenticode signature also
            # holds "Anthropic, PBC" certs; overwriting one of those corrupts the
            # signature and makes the re-sign below fail (#48). Re-signing replaces
            # that blob anyway, so a match there is never a cert worth swapping.
            $SigStart = Get-PeSecurityDirOffset $SvcBytes
            Write-Log "cowork-svc.exe signature starts at $([Convert]::ToString($SigStart, 16)) (file size $([Convert]::ToString($SvcBytes.Length, 16)))."

            while ($true) {
                $AnchorPos = Find-Bytes -Haystack $SvcBytes -Needle $AnchorBytes -StartIndex $Offset
                if ($AnchorPos -eq -1 -or $AnchorPos -ge $SigStart) { break }

                $Limit = [Math]::Max(0, $AnchorPos - 2000)
                for ($i = $AnchorPos; $i -ge $Limit; $i--) {
                    if ($SvcBytes[$i] -eq 0x30 -and $SvcBytes[$i+1] -eq 0x82) {
                        $TotalSize = 4 + (([int]$SvcBytes[$i+2] -shl 8) -bor [int]$SvcBytes[$i+3])
                        if ($TotalSize -gt 500 -and $TotalSize -lt 4000 -and $i -lt $AnchorPos -and ($i + $TotalSize) -gt $AnchorPos -and ($i + $TotalSize) -le $SigStart) {
                            $StartPos = $i
                            $OldCertSize = $TotalSize
                            break
                        }
                    }
                }
                if ($StartPos -ne -1) { break }
                $Offset = $AnchorPos + 1
            }

            if ($StartPos -eq -1) {
                Write-Log "No embedded certificate outside the Authenticode signature in cowork-svc.exe; skipping the byte swap (re-sign only)."
            } else {
                Write-Log "Target cowork-svc hole found at $([Convert]::ToString($StartPos, 16)) (Size: $OldCertSize bytes)."
            }

            # Log the original subject but DON'T clone it: its SERIALNUMBER + jurisdiction
            # OID fields bloat the DER cert (~1136 bytes) past the hole. Pin a compact
            # subject instead (cosmetic -- trust comes from the Root-store entry below).
            # Read the embedded signer cert directly: Get-AuthenticodeSignature also
            # builds the chain and checks revocation online, which costs seconds (far
            # more offline) for a value that is only logged.
            try {
                $OriginalCert = [System.Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($SourceExe)
                Write-Log "Original certificate subject (for reference): $($OriginalCert.Subject)"
            } catch {
                Write-Log "Original certificate subject unavailable: $($_.Exception.Message)"
            }
            $CertSubject = "CN=Anthropic PBC, O=Anthropic PBC, L=San Francisco, S=California, C=US"
            Write-Log "Using compact subject for binary fit: $CertSubject"

            # The replacement cert must fit the fixed hole (size detected per-binary
            # above). Cert size is driven by the key algorithm/length, so walk from
            # smallest key config up and take the first that fits: RSA-1024 (~675 bytes,
            # best Authenticode compatibility), then ECDSA P-256 (~540), then RSA-2048
            # (~936, large holes only). A weak key is fine here -- trust comes from the
            # Root-store entry, not key strength.
            $CertConfigs = @(
                @{ Label = "RSA 1024";    KeyParams = @{ KeyAlgorithm = "RSA"; KeyLength = 1024 } },
                @{ Label = "ECDSA P-256"; KeyParams = @{ KeyAlgorithm = "ECDSA_P256" } },
                @{ Label = "RSA 2048";    KeyParams = @{ KeyAlgorithm = "RSA"; KeyLength = 2048 } }
            )

            $ValidCertFound = $false
            $Store = New-Object System.Security.Cryptography.X509Certificates.X509Store("Root", "LocalMachine")
            $Store.Open("ReadWrite")

            $Cert = $null
            $NewCertBytes = $null

            foreach ($Config in $CertConfigs) {
                Write-Log "Generating self-signed certificate ($($Config.Label))..."
                $KeyParams = $Config.KeyParams
                $Cert = New-SelfSignedCertificate -Subject $CertSubject -Type CodeSigningCert -CertStoreLocation "Cert:\LocalMachine\My" -FriendlyName "Claude_RTL_SelfSigned" @KeyParams

                $NewCertBytes = $Cert.RawData

                if ($StartPos -lt 0 -or $NewCertBytes.Length -le $OldCertSize) {
                    $Store.Add($Cert)
                    $ValidCertFound = $true
                    $HoleNote = if ($StartPos -lt 0) { "no hole to fit" } else { "Hole: $OldCertSize bytes" }
                    Write-Success "Generated certificate fits! ($($Config.Label), Size: $($NewCertBytes.Length) bytes, $HoleNote)"
                    break
                } else {
                    Write-Warn "Certificate too large ($($Config.Label): $($NewCertBytes.Length) bytes > $OldCertSize). Removing and trying a smaller key..."
                    Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.Thumbprint -eq $Cert.Thumbprint } | Remove-Item -ErrorAction SilentlyContinue
                }
            }
            $Store.Close()

            if (-not $ValidCertFound) {
                throw "Failed to generate a certificate small enough to fit the $OldCertSize-byte hole in cowork-svc.exe; even the smallest key config exceeded it."
            }

            # Byte-search hash swap mirrors the original r.js script byte-for-byte.
            Wait-FileUnlock $ExePath
            Write-Log "Reading claude.exe into memory..."
            $ExeBytes = [System.IO.File]::ReadAllBytes($SourceExe)
            $ScanMB = [math]::Round($ExeBytes.Length/1MB,1)
            Write-Log "Scanning $ScanMB MB of claude.exe for ASAR hash matches..."
            $OldHashBytes = [System.Text.Encoding]::ASCII.GetBytes($OldHash)
            $NewHashBytes = [System.Text.Encoding]::ASCII.GetBytes($NewHash)

            # Report live scan progress. Write-Progress draws the bar; the inline print
            # (throttled to 10% steps) keeps a trace in hosts where the bar isn't rendered.
            $global:RtlScanLastPct = -1
            $global:RtlScanMB      = $ScanMB
            $ScanProgress = {
                param($Pct)
                Write-Progress -Activity "Scanning claude.exe for ASAR hash matches" `
                               -Status "$Pct% of $($global:RtlScanMB) MB" -PercentComplete $Pct
                if ($Pct -ge $global:RtlScanLastPct + 10 -or $Pct -eq 100) {
                    Write-Host "  [*] Scanned $Pct%..." -ForegroundColor DarkCyan
                    $global:RtlScanLastPct = $Pct
                }
            }

            $MatchIndices = Find-AllBytesWithProgress -Haystack $ExeBytes -Needle $OldHashBytes -OnProgress $ScanProgress
            Write-Progress -Activity "Scanning claude.exe for ASAR hash matches" -Completed

            $Replacements = 0
            foreach ($Idx in $MatchIndices) {
                [Array]::Copy($NewHashBytes, 0, $ExeBytes, $Idx, $NewHashBytes.Length)
                $Replacements++
            }

            if ($Replacements -gt 0) {
                Write-Log "Writing patched claude.exe to disk..."
                [System.IO.File]::WriteAllBytes($ExePath, $ExeBytes)
                Write-Success "Replaced $Replacements ASAR hash(es) in claude.exe"
            } else {
                # Byte search empty -- the upstream hash format may have shifted. Fall
                # through to the fuse bypass; the re-sign block runs either way.
                Write-Warn "Old hash not found in claude.exe -- falling back to fuse-based bypass."
                if (-not (Invoke-FuseFlip -ExePath $ExePath)) {
                    throw "Both byte-search and fuse-based bypass failed. Aborting before re-sign."
                }
                Write-Success "ASAR integrity bypassed via Electron fuse."
            }

            Write-Log "Re-signing claude.exe with self-signed certificate (this can take several seconds)..."
            $SignResult = Set-AuthenticodeSignature -FilePath $ExePath -Certificate $Cert -HashAlgorithm SHA256
            if ($SignResult.Status -eq 'Valid') { Write-Success "Successfully re-signed claude.exe" }
            else { throw "Re-signing claude.exe failed: $($SignResult.Status)" }

            Wait-FileUnlock $CoworkSvcPath
            if ($StartPos -ge 0) {
                $Diff = $OldCertSize - $NewCertBytes.Length
                Write-Log "Swapping cowork-svc cert and padding with $Diff bytes of 0x00..."

                $PaddedCert = New-Object byte[] $OldCertSize
                [Array]::Copy($NewCertBytes, 0, $PaddedCert, 0, $NewCertBytes.Length)

                [Array]::Copy($PaddedCert, 0, $SvcBytes, $StartPos, $OldCertSize)
            }
            # Written in both cases: the source is the original (.bak), so every run
            # starts from Anthropic's binary and the re-sign below is idempotent.
            [System.IO.File]::WriteAllBytes($CoworkSvcPath, $SvcBytes)
            if ($StartPos -ge 0) { Write-Success "Binary cert replacement completed in cowork-svc.exe" }
            else { Write-Log "cowork-svc.exe restored from the original bytes (no embedded cert to swap)." }

            Write-Log "Re-signing cowork-svc.exe with self-signed certificate (this can take several seconds)..."
            $SignResult2 = Set-AuthenticodeSignature -FilePath $CoworkSvcPath -Certificate $Cert -HashAlgorithm SHA256
            if ($SignResult2.Status -eq 'Valid') { Write-Success "Successfully re-signed cowork-svc.exe" }
            else { throw "Re-signing cowork-svc.exe failed: $($SignResult2.Status)" }

            # WIPE PRIVATE KEY: the public cert stays in Root for verification, but the
            # private key would let an admin attacker sign auto-trusted binaries. Delete
            # the key material via .NET, then remove the cert via X509Store (the Cert:
            # provider's -DeleteKey doesn't bind reliably in PS 5.1).
            $myStore = $null
            $keyDestroyed = $false
            Try {
                $thumb  = $Cert.Thumbprint
                $myStore = New-Object System.Security.Cryptography.X509Certificates.X509Store("My", "LocalMachine")
                $myStore.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
                $found = $myStore.Certificates | Where-Object { $_.Thumbprint -eq $thumb }
                if ($found) {
                    # Destroy the key regardless of algorithm (Remove-CertPrivateKey
                    # handles RSA and ECDSA, and verifies).
                    $keyDestroyed = Remove-CertPrivateKey -Cert $found
                    $myStore.Remove($found)
                    if ($keyDestroyed) {
                        Write-Success "Private signing key wiped and verified gone (Root cert retained)"
                    }
                } else {
                    Write-Warn "Cert with thumbprint $thumb not found in My store; cannot verify key removal."
                }
            } Catch {
                Write-Warn "Could not delete private key: $($_.Exception.Message)"
            } Finally {
                if ($myStore) { $myStore.Close() }
            }

            if (-not $keyDestroyed) {
                # BACKSTOP (rare): the key couldn't be verifiably destroyed, so a usable
                # signing key may persist alongside the trusted Root cert. Surface it loudly
                # (the RTL patch itself still works).
                Write-Warn "Signing private key could NOT be verified as deleted -- see the red banner below."
                Write-Host ""
                Write-Host "================================================================" -ForegroundColor Red
                Write-Host "  [!] SIGNING KEY NOT VERIFIABLY WIPED -- ACTION RECOMMENDED     " -ForegroundColor Red
                Write-Host "================================================================" -ForegroundColor Red
                Write-Host ""
                Write-Host "The self-signed certificate is trusted machine-wide (Root store)," -ForegroundColor Yellow
                Write-Host "and its PRIVATE KEY may still exist on this machine. An attacker" -ForegroundColor Yellow
                Write-Host "with admin rights could reuse it to sign code Windows would trust." -ForegroundColor Yellow
                Write-Host ""
                Write-Host "To neutralize it:" -ForegroundColor Cyan
                Write-Host "  * Reboot and re-run this patch (option 1) -- the wipe usually" -ForegroundColor Cyan
                Write-Host "    succeeds once no process is holding the key store, OR" -ForegroundColor Cyan
                Write-Host "  * Run tools\claude-removal-diag.ps1 to locate and remove the" -ForegroundColor Cyan
                Write-Host "    'Claude_RTL_SelfSigned' certificate and its key container." -ForegroundColor Cyan
                Write-Host ""
            }

            # Both binaries are now signed by $Cert, so every other Claude_RTL_SelfSigned
            # trust anchor is dead weight (#45). Runs only after both re-signs succeeded.
            Remove-StaleRtlCerts -KeepThumbprint $Cert.Thumbprint

        } else {
            Write-Warn "claude.exe or cowork-svc.exe not found. Binary patching skipped."
        }

        Write-Step "Cleanup & Launch"
        Remove-PatchWorkspaces
        Save-PatchState -InstallPath $ClaudeDir

        # Pin on EVERY install (not just with the watcher): the desktop shortcut's
        # update.ps1 reads the same pin and would otherwise fail with "no pinned pubkey".
        Save-TrustedPubkey

        # Always write the local verified-update helper, and refresh any existing
        # shortcut that still points at "irm install.ps1 | iex" to use it instead.
        Save-UpdateScript
        try {
            # Check both spots Create-UpdateShortcut uses: the current desktop and the
            # Public desktop (identity mismatch, #34).
            $shortcutName = "Update Claude RTL.lnk"
            $shortcutSpots = @( (Join-Path ([Environment]::GetFolderPath('Desktop')) $shortcutName) )
            if ($env:PUBLIC) {
                $shortcutSpots += Join-Path (Join-Path $env:PUBLIC 'Desktop') $shortcutName
            }
            if ($shortcutSpots | Where-Object { Test-Path $_ }) {
                Create-UpdateShortcut
            }
        } catch {
            Write-Warn "Update-shortcut refresh failed: $($_.Exception.Message)"
        }

        Start-ClaudeServices

        Write-Host "`n=======================================================" -ForegroundColor Green
        Write-Host " PATCH INSTALLATION COMPLETED SUCCESSFULLY! ENJOY!" -ForegroundColor Green
        Write-Host "=======================================================`n" -ForegroundColor Green

        # Loud warning if the trust anchor didn't land: Save-TrustedPubkey needs the
        # CLAUDE_RTL_TRUSTED_PUBKEY env var to survive UAC, which a hostile EDR could
        # strip. Surface it NOW rather than at the next Claude update.
        $pinPath = Join-Path $global:RtlStateDir 'trusted-pubkey.b64'
        if (-not (Test-Path $pinPath)) {
            Write-Host ""
            Write-Host "================================================================" -ForegroundColor Red
            Write-Host "  [!] TRUST ANCHOR NOT PINNED -- AUTO-UPDATE WILL BE DISABLED   " -ForegroundColor Red
            Write-Host "================================================================" -ForegroundColor Red
            Write-Host ""
            Write-Host "The pinned pubkey file was not written to:" -ForegroundColor Yellow
            Write-Host "  $pinPath" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Most likely cause: this elevated session did not receive the" -ForegroundColor Yellow
            Write-Host "CLAUDE_RTL_TRUSTED_PUBKEY env var from the launching process" -ForegroundColor Yellow
            Write-Host "(usually an AV/EDR that strips the environment on UAC)." -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Effect: auto-update and the 'Update Claude RTL' shortcut will" -ForegroundColor Yellow
            Write-Host "REFUSE to run until this is fixed (safe-by-default)." -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Fix: re-run the installer from a clean PowerShell session:" -ForegroundColor Cyan
            Write-Host "  irm https://raw.githubusercontent.com/shraga100/claude-desktop-rtl-patch/main/install.ps1 | iex" -ForegroundColor Cyan
            Write-Host ""
        }

        if (-not $Auto) {
            $autoPatchPrompt = Read-Host "Do you want to enable Auto Re-Patch after each Claude update? (Y/n)"
            if ($autoPatchPrompt -ne 'n' -and $autoPatchPrompt -ne 'N') {
                try { Install-AutoUpdateTask } catch { Write-Warn "Failed to install auto-patch task: $($_.Exception.Message)" }
            }
        } else {
            # Auto-mode upgrade: re-register the watcher when the installed task predates
            # the on-disk format -- catches legacy -EncodedCommand watchers (Defender's
            # Goptaju flag) and installs missing the pubkey pin.
            try {
                $existingTask = Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue
                $pinPath = Join-Path $global:RtlStateDir 'trusted-pubkey.b64'
                $needsUpgrade = $false
                if ($existingTask) {
                    $argStr = ($existingTask.Actions | ForEach-Object { $_.Arguments }) -join ' '
                    if ($argStr -notmatch 'watcher\.ps1') { $needsUpgrade = $true }
                }
                if (-not (Test-Path $pinPath)) { $needsUpgrade = $true }
                if ($existingTask -and $needsUpgrade) {
                    Write-Log "Detected legacy/encoded watcher -- upgrading to on-disk watcher.ps1 silently."
                    Install-AutoUpdateTask
                } elseif ($existingTask) {
                    # Task is current: refresh only the script body (no re-register, so the
                    # running watcher and the patch it spawned are left untouched).
                    Save-WatcherScript -OnlyIfChanged
                }
            } catch {
                Write-Warn "Watcher upgrade check failed: $($_.Exception.Message)"
            }
        }

    } Catch {
        # Rollback path: surface the failure and restore the live files from .bak.
        $ErrorMessage = $_.Exception.Message
        Write-Host "`n[X] CRITICAL ERROR DETECTED DURING PATCHING!" -ForegroundColor Red
        Write-Host "    Reason: $ErrorMessage" -ForegroundColor Red
        Write-Host "    INITIATING AUTOMATIC ROLLBACK TO PREVENT CORRUPTION..." -ForegroundColor Yellow

        # Temp cleanup is best-effort: a locked leftover must never block the rollback.
        try {
            if ($TmpAsarPath -and (Test-Path -LiteralPath $TmpAsarPath)) { Remove-Item -LiteralPath $TmpAsarPath -Force }
        } catch { Write-Warn "Could not remove $($TmpAsarPath): $($_.Exception.Message)" }
        Remove-PatchWorkspaces

        # Record the failure (auto mode only) BEFORE the rollback relaunches Claude,
        # so the watcher is already paused when that launch fires it again.
        Register-AutoPatchFailure $ErrorMessage

        Restore-Patch -IsRollback

        # Don't claim a successful restore -- Restore-Patch may have aborted and prints
        # its own final status. Just surface the install failure.
        throw "Installation failed. See rollback status above."
    }
}

function Restore-Patch {
    param([switch]$IsRollback)

    if (-not $IsRollback) {
        Write-Host "`n=======================================================" -ForegroundColor Cyan
        Write-Host "     RESTORING CLAUDE TO ORIGINAL STATE" -ForegroundColor Cyan
        Write-Host "=======================================================`n" -ForegroundColor Cyan
    } else {
        Write-Step "Executing Fallback Rollback..."
    }

    $ClaudeDir = Find-ClaudeDir
    if (-not $ClaudeDir) { 
        if ($IsRollback) { Write-Warn "Claude Dir not found during rollback." }
        else { throw "Claude installation not found on this system." }
        return
    }
    
    $AppDir = Join-Path $ClaudeDir "app"
    $ResourcesDir = Join-Path $AppDir "resources"
    
    Stop-ClaudeServices
    Take-Ownership $AppDir
    Take-Ownership $ResourcesDir

    Write-Log "Restoring original files from backup..."
    $Restored = $false
    $Aborted  = $false
    $SnapshotPaths = @()  # tracked so we can clean them up at the end

    $FilesToRestore = @(
        @{"Orig" = Join-Path $ResourcesDir "app.asar";       "Bak" = Join-Path $ResourcesDir "app.asar.bak";       "Type" = 'asar'},
        @{"Orig" = Join-Path $AppDir       "claude.exe";     "Bak" = Join-Path $AppDir       "claude.exe.bak";     "Type" = 'pe'},
        @{"Orig" = Join-Path $ResourcesDir "cowork-svc.exe"; "Bak" = Join-Path $ResourcesDir "cowork-svc.exe.bak"; "Type" = 'pe'}
    )

    # Validate every backup first: a partial restore (one good .bak, one corrupt) would
    # leave claude.exe's embedded asar hash mismatching app.asar -- worse than now.
    $InvalidBaks = @()
    foreach ($Item in $FilesToRestore) {
        if (Test-Path -LiteralPath $Item["Bak"]) {
            if (-not (Test-FileValid -Path $Item["Bak"] -Type $Item["Type"])) {
                $InvalidBaks += (Split-Path $Item["Bak"] -Leaf)
            }
        }
    }

    if ($InvalidBaks.Count -gt 0) {
        Write-Warn "The following backup file(s) appear corrupted and CANNOT be used to restore: $($InvalidBaks -join ', ')"
        Write-Warn "ROLLBACK ABORTED: leaving the system in its current state to avoid making it worse."
        Write-Warn "To recover Claude, reinstall the application:"
        Write-Warn "  Get-AppxPackage *Claude* | Remove-AppxPackage"
        Write-Warn "Then download and install Claude Desktop again."
        $Aborted = $true
    } else {
        # Snapshot current state so a botched restore can be reversed manually.
        # Best-effort only: if a snapshot fails, log and proceed.
        foreach ($Item in $FilesToRestore) {
            if (Test-Path -LiteralPath $Item["Orig"]) {
                $snap = "$($Item['Orig']).pre-rollback"
                Try {
                    Copy-Item -LiteralPath $Item["Orig"] -Destination $snap -Force -ErrorAction Stop
                    $SnapshotPaths += $snap
                } Catch {
                    Write-Warn "Could not snapshot $(Split-Path $Item['Orig'] -Leaf) before rollback: $($_.Exception.Message)"
                }
            }
        }

        foreach ($Item in $FilesToRestore) {
            if (Test-Path -LiteralPath $Item["Bak"]) {
                Try {
                    Wait-FileUnlock -Path $Item["Orig"] -TimeoutSeconds 15
                    Copy-Item -LiteralPath $Item["Bak"] -Destination $Item["Orig"] -Force -ErrorAction Stop
                    Write-Success "Restored $(Split-Path $Item['Orig'] -Leaf)"
                    $Restored = $true
                } Catch {
                    Write-Warn "Failed to copy $(Split-Path $Item['Orig'] -Leaf) back: $($_.Exception.Message)"
                }
            } else {
                Write-Warn "Backup for $(Split-Path $Item['Orig'] -Leaf) not found."
            }
        }

        # Restore worked (past the copies without throwing) -- drop the safety snapshots.
        foreach ($snap in $SnapshotPaths) {
            if (Test-Path -LiteralPath $snap) {
                Remove-Item -LiteralPath $snap -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Write-Log "Cleaning up custom certificates..."
    Try {
        # Delete the private key material FIRST (RSA and ECDSA), THEN the certs --
        # Remove-Item on the Cert: provider drops the cert but NOT the key.
        Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.FriendlyName -eq 'Claude_RTL_SelfSigned' } | ForEach-Object {
            $null = Remove-CertPrivateKey -Cert $_
            Remove-Item $_.PSPath -ErrorAction SilentlyContinue
        }
        Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.FriendlyName -eq 'Claude_RTL_SelfSigned' } | Remove-Item -ErrorAction SilentlyContinue
        Write-Success "Custom certificates removed from system store."
    } Catch {
        Write-Warn "Failed to remove some certificates."
    }

    # A user-initiated restore removes the watcher task so a broken patch can't silently
    # re-install on next logon (#14). Skip on the in-patch rollback path.
    if (-not $IsRollback) {
        Uninstall-AutoUpdateTask
        if (-not $Aborted) { Remove-BrowserFpPreload; $null = Sync-ClaudeCodeHebrew 'off' }
    }

    Start-ClaudeServices

    if ($IsRollback) {
        if ($Aborted) {
            Write-Host "`n[X] ROLLBACK ABORTED: backup integrity check failed. System left in its current state - see messages above." -ForegroundColor Red
        } elseif ($Restored) {
            Write-Host "`n[V] ROLLBACK COMPLETED SUCCESSFULLY." -ForegroundColor Green
        } else {
            Write-Host "`n[!] ROLLBACK FINISHED WITH NO RESTORES (no backups available)." -ForegroundColor Yellow
        }
    } else {
        if ($Aborted)   { Write-Warn "Restore aborted - see messages above." }
        elseif ($Restored) { Write-Success "Restore process completed. Claude is back to original." }
        else            { Write-Warn "Restore process finished, but no backups were found." }
    }
}

# -----------------------------------------------------------------------------
# MAIN MENU LOOP
# -----------------------------------------------------------------------------
# INTERACTIVE MENU
# Letters change a setting (saved at once, used every time the patch is applied,
# auto re-patches included); digits run an action now.
function Get-MenuPatchStatus {
    $dir = $null
    try { $dir = Find-ClaudeDir } catch { }
    if (-not $dir) { return @{ Text = 'Claude Desktop was not found on this computer.'; Color = 'Yellow' } }
    $ver = Get-ClaudeVersionFromPath $dir
    $asar = Join-Path $dir 'app\resources\app.asar'
    $patched = $false
    try {
        # A re-apply always starts from the backup, so a patched app.asar differs from it.
        if ((Test-Path -LiteralPath "$asar.bak") -and (Test-Path -LiteralPath $asar)) {
            $patched = (Get-Item -LiteralPath $asar).Length -ne (Get-Item -LiteralPath "$asar.bak").Length
        }
    } catch { }
    if ($patched) { return @{ Text = "Claude $ver -- the patch is applied."; Color = 'Green' } }
    return @{ Text = "Claude $ver -- not patched."; Color = 'Yellow' }
}

function Get-MenuSettingsKey {
    $f = Get-CustomFontConfig
    return "$(Get-RtlConfig)|$($f.Name)|$($f.Scope)|$(Get-ForceEnLocaleConfig)|$(Get-BrowserFpConfig)|$(Get-HebrewUiConfig)|$(Get-ClaudeCodeHebrewConfig)"
}

function Write-MenuSetting([string]$Key, [string]$Name, [string]$Value, [bool]$On, [string]$Hint) {
    $dots = '.' * [Math]::Max(3, 40 - $Name.Length)
    Write-Host "    $Key  " -NoNewline -ForegroundColor Cyan
    Write-Host "$Name $dots " -NoNewline
    Write-Host $Value -ForegroundColor $(if ($On) { 'Green' } else { 'DarkGray' })
    Write-Host "       $Hint" -ForegroundColor DarkGray
}

function Wait-MenuEnter {
    Write-Host "`nPress Enter to return to the menu..." -ForegroundColor DarkGray
    $null = Read-Host
}

function Show-Menu {
    $baseline = Get-MenuSettingsKey
    while ($true) {
        $status = Get-MenuPatchStatus
        $rtl  = Get-RtlConfig
        $font = Get-CustomFontConfig
        $en   = Get-ForceEnLocaleConfig
        $fp   = Get-BrowserFpConfig
        $heUi = Get-HebrewUiConfig
        $ccHe = Get-ClaudeCodeHebrewConfig
        $auto = [bool](Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue)
        $changed = (Get-MenuSettingsKey) -ne $baseline

        Clear-Host
        # Box-drawing chars are built from code points: patch.ps1 must stay pure ASCII,
        # since PS 5.1 reads a BOM-less script in the system code page.
        $bar = [string][char]0x2550 * 50
        $v   = [string][char]0x2551
        Write-Host "$([char]0x2554)$bar$([char]0x2557)" -ForegroundColor Cyan
        Write-Host "$v   Claude Desktop Patcher: Hebrew/Arabic and more $v" -ForegroundColor Cyan
        Write-Host "$([char]0x255A)$bar$([char]0x255D)" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "  $($status.Text)" -ForegroundColor $status.Color
        Write-Host ""
        Write-Host "  WHAT THE PATCH DOES  (type a letter to switch it; saved for next time)" -ForegroundColor DarkCyan
        Write-MenuSetting 'A' 'Hebrew/Arabic text direction' $rtl.ToUpperInvariant() ($rtl -eq 'on') `
            'Right-aligns Hebrew/Arabic text in chats; code and English stay left-to-right.'
        $fontVal = if ($font.Name) { "$($font.Name), $($script:CustomFontScopeDesc[$font.Scope])" } else { 'OFF' }
        Write-MenuSetting 'B' 'Custom text font' $fontVal ([bool]$font.Name) `
            'Shows text in a font you installed, e.g. Heebo for Hebrew. Works without A.'
        $enVal = if ($en -eq 'off') { 'OFF' } else { "ON ($en)" }
        Write-MenuSetting 'C' 'Window layout left-to-right' $enVal ($en -ne 'off') `
            'On Hebrew/Arabic Windows, Claude 19+ flips its sidebar and title bar. Turn on to stop it.'
        Write-MenuSetting 'D' 'Built-in browser fingerprint fix' $fp.ToUpperInvariant() ($fp -eq 'on') `
            "Helps sites in Claude's built-in browser pass bot checks such as Cloudflare."
        $heVal = switch ($heUi) { 'auto' { 'ON (switch to Hebrew)' } 'menu' { 'ON (in language menu)' } default { 'OFF' } }
        Write-MenuSetting 'E' 'Hebrew interface (official)' $heVal ($heUi -ne 'off') `
            "Unlocks Anthropic's own Hebrew translation of Claude's menus and settings."
        Write-MenuSetting 'F' 'Claude Code answers in Hebrew' $ccHe.ToUpperInvariant() ($ccHe -eq 'on') `
            'Hooks and rules that keep Claude Code (Code tab, terminal) writing to you in Hebrew.'
        Write-Host ""
        Write-Host "  ACTIONS" -ForegroundColor DarkCyan
        Write-Host "    1  Apply the patch with these settings  (closes and reopens Claude)" -ForegroundColor Green
        Write-Host "    2  Remove the patch and restore the original Claude" -ForegroundColor Yellow
        Write-Host "    3  Create a desktop shortcut that re-applies the patch"
        Write-Host "    4  Re-apply automatically after Claude updates ...... " -NoNewline
        Write-Host $(if ($auto) { 'ON' } else { 'OFF' }) -ForegroundColor $(if ($auto) { 'Green' } else { 'DarkGray' })
        Write-Host "    0  Exit" -ForegroundColor DarkGray
        Write-Host ""
        if ($changed) { Write-Host "  Settings changed -- choose 1 to apply them." -ForegroundColor Yellow }
        else          { Write-Host "  Not sure? Keep the settings as they are and choose 1." -ForegroundColor DarkGray }

        $choice = (Read-Host "`n  Your choice").Trim().ToUpperInvariant()
        switch ($choice) {
            'A' { Save-RtlConfig $(if ($rtl -eq 'on') { 'off' } else { 'on' }) }
            'B' { try { Set-CustomFontMenu } catch { Write-Host $_.Exception.Message -ForegroundColor Red; Wait-MenuEnter } }
            'C' { try { Set-ForceEnLocaleMenu } catch { Write-Host $_.Exception.Message -ForegroundColor Red; Wait-MenuEnter } }
            'D' { Save-BrowserFpConfig $(if ($fp -eq 'on') { 'off' } else { 'on' }) }
            'E' { try { Set-HebrewUiMenu } catch { Write-Host $_.Exception.Message -ForegroundColor Red; Wait-MenuEnter } }
            'F' { Save-ClaudeCodeHebrewConfig $(if ($ccHe -eq 'on') { 'off' } else { 'on' }) }
            { $_ -in '1', '2' } {
                Write-Host "`nThis closes Claude Desktop and its background service." -ForegroundColor Yellow
                $confirm = Read-Host "Continue? (Y/n)"
                if ($confirm -eq 'n' -or $confirm -eq 'N') { break }
                try {
                    if ($choice -eq '1') { Install-Patch } else { Restore-Patch }
                } catch {
                    Write-Host "`n[!] Final Script Status:" -ForegroundColor DarkGray
                    Write-Host $_.Exception.Message -ForegroundColor Red
                }
                Write-Host "`nPress Enter to exit..."
                $null = Read-Host
                return
            }
            '3' { Create-UpdateShortcut; Wait-MenuEnter }
            '4' {
                try { if ($auto) { Uninstall-AutoUpdateTask } else { Install-AutoUpdateTask } }
                catch { Write-Host $_.Exception.Message -ForegroundColor Red }
                Wait-MenuEnter
            }
            { $_ -in '0', 'Q', 'X' } { return }
        }
    }
}

# QuickEdit: in the classic console, one click in the window starts a selection
# ("Select" in the title), and while it is active every console write blocks -- the
# whole script freezes on its next Write-Host. An auto re-patch window pops up on its
# own, so a click to focus it could stall the patch with Claude already closed. Auto
# mode turns QuickEdit off while patching and restores the user's mode for the final
# prompt, so the log can still be selected and copied. Returns the previous mode
# (or $null when there's no console to change). Never throws.
function Set-ConsoleQuickEdit([bool]$Enable, $RestoreMode = $null) {
    try {
        if (-not ('RtlConsoleMode' -as [type])) {
            Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RtlConsoleMode {
    [DllImport("kernel32.dll", SetLastError = true)] public static extern IntPtr GetStdHandle(int nStdHandle);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32.dll", SetLastError = true)] public static extern bool SetConsoleMode(IntPtr h, uint mode);
}
'@
        }
        $h = [RtlConsoleMode]::GetStdHandle(-10)   # STD_INPUT_HANDLE
        [uint32]$mode = 0
        if (-not [RtlConsoleMode]::GetConsoleMode($h, [ref]$mode)) { return $null }
        if ($null -ne $RestoreMode) {
            $new = [uint32]$RestoreMode
        } elseif ($Enable) {
            $new = $mode -bor 0x40 -bor 0x80        # ENABLE_QUICK_EDIT_MODE | ENABLE_EXTENDED_FLAGS
        } else {
            $new = ($mode -band (-bnot [uint32]0x40)) -bor 0x80
        }
        $null = [RtlConsoleMode]::SetConsoleMode($h, [uint32]$new)
        return $mode
    } catch {
        return $null
    }
}

if ($Auto) {
    $savedConsoleMode = Set-ConsoleQuickEdit $false
    Write-Host "`n=======================================================" -ForegroundColor Cyan
    Write-Host "  AUTO RE-PATCH MODE (triggered by Claude update)" -ForegroundColor Cyan
    Write-Host "=======================================================`n" -ForegroundColor Cyan
    $exitCode = 0
    try {
        Install-Patch
    } catch {
        Write-Host "`n[!] Auto patch failed: $($_.Exception.Message)" -ForegroundColor Red
        # Failures before the transaction (preflight, backups, ownership) land here;
        # one already recorded inside the transaction is not counted twice.
        Register-AutoPatchFailure $_.Exception.Message
        $exitCode = 1
    }

    if ($null -ne $savedConsoleMode) { $null = Set-ConsoleQuickEdit $true $savedConsoleMode }
    Write-Host "`nPress Enter to close this window..." -ForegroundColor DarkGray
    $null = Read-Host
    Exit $exitCode
} else {
    # Persist toggles passed on the command line (or staged across elevation) now,
    # so the menu labels show them; Install-Patch re-resolves to the same saved value.
    $null = Resolve-Rtl
    $null = Resolve-CustomFont
    $null = Resolve-BrowserFp
    $null = Resolve-ForceEnLocale
    $null = Resolve-HebrewUi
    $null = Resolve-ClaudeCodeHebrew
    Show-Menu
}
