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
    [string]$CustomFontPlacement,
    [Alias('BrowserFP')]
    [string]$FixBrowserFingerprint,
    [Alias('EnglishLocale')]
    [string]$ForceEnglishLocale,
    [Alias('RtlText')]
    [string]$Rtl,
    [Alias('Hebrew')]
    [string]$HebrewUi,
    [Alias('CodeHebrew')]
    [string]$ClaudeCodeHebrew,
    # Language of options E and F: he, ar or auto (the default: Arabic when the
    # patcher window is Arabic, else Hebrew).
    [string]$AssistLanguage,
    # The patcher opens a window by default; -Console keeps the text menu.
    [switch]$Console,
    # Window language: en, ar or he (default: the last choice, else the Windows language).
    [string]$GuiLanguage,
    # Opens the window without admin rights and with every action simulated, to
    # check its layout. Nothing on the computer is changed.
    [switch]$GuiPreview
)

# Env-var fallback for `irm | iex` invocations where param binding is not possible.
if (-not $Auto -and $env:CLAUDE_RTL_AUTO -eq '1') { $Auto = $true }
# Set only by the watcher, for a Claude update found while Claude was already in use:
# the normal window opens without taking the focus and says so; nothing runs until
# the user clicks Apply. Holds the new version.
$script:UpdateNotice = $null
if (-not $Auto -and "$env:CLAUDE_RTL_UPDATE_NOTICE" -match '^\d+(\.\d+){1,3}$') { $script:UpdateNotice = $env:CLAUDE_RTL_UPDATE_NOTICE }
Remove-Item Env:CLAUDE_RTL_UPDATE_NOTICE -ErrorAction SilentlyContinue
if (-not $CustomFont -and $env:CLAUDE_RTL_CUSTOM_FONT) { $CustomFont = $env:CLAUDE_RTL_CUSTOM_FONT }
if (-not $CustomFont -and $env:CLAUDE_RTL_ARABIC_FONT) { $CustomFont = $env:CLAUDE_RTL_ARABIC_FONT }
if (-not $CustomFontScope -and $env:CLAUDE_RTL_CUSTOM_FONT_SCOPE) { $CustomFontScope = $env:CLAUDE_RTL_CUSTOM_FONT_SCOPE }
if (-not $CustomFontPlacement -and $env:CLAUDE_RTL_CUSTOM_FONT_PLACEMENT) { $CustomFontPlacement = $env:CLAUDE_RTL_CUSTOM_FONT_PLACEMENT }
if (-not $FixBrowserFingerprint -and $env:CLAUDE_RTL_BROWSER_FP) { $FixBrowserFingerprint = $env:CLAUDE_RTL_BROWSER_FP }
if (-not $ForceEnglishLocale -and $env:CLAUDE_RTL_FORCE_EN_LOCALE) { $ForceEnglishLocale = $env:CLAUDE_RTL_FORCE_EN_LOCALE }
if (-not $Rtl -and $env:CLAUDE_RTL_TEXT) { $Rtl = $env:CLAUDE_RTL_TEXT }
if (-not $HebrewUi -and $env:CLAUDE_RTL_HEBREW_UI) { $HebrewUi = $env:CLAUDE_RTL_HEBREW_UI }
if (-not $ClaudeCodeHebrew -and $env:CLAUDE_RTL_CLAUDE_CODE_HEBREW) { $ClaudeCodeHebrew = $env:CLAUDE_RTL_CLAUDE_CODE_HEBREW }
if (-not $AssistLanguage -and $env:CLAUDE_RTL_ASSIST_LANGUAGE) { $AssistLanguage = $env:CLAUDE_RTL_ASSIST_LANGUAGE }
if (-not $Console -and $env:CLAUDE_RTL_CONSOLE -eq '1') { $Console = $true }
if (-not $GuiLanguage -and $env:CLAUDE_RTL_GUI_LANGUAGE) { $GuiLanguage = $env:CLAUDE_RTL_GUI_LANGUAGE }

# Passed as a PARAMETER, not an env var: env vars don't survive the UAC elevation
# boundary. Mirror it into the env var the rest of the script reads.
if ($TrustedPubKey) { $env:CLAUDE_RTL_TRUSTED_PUBKEY = $TrustedPubKey }

# -----------------------------------------------------------------------------
# AUTO-ELEVATION: Request Administrator Privileges Automatically
# Supports both file execution and irm|iex piped execution
# -----------------------------------------------------------------------------
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin -and -not $GuiPreview) {
    Write-Host "Requesting Administrator privileges..." -ForegroundColor Yellow
    # -CustomFont/-CustomFontScope would be lost across the update.ps1/install.ps1
    # delegation (parameters aren't forwarded and env vars don't survive the UAC
    # boundary), so stage them in HKCU -- shared with the elevated same-user child,
    # which consumes and deletes them. HKCU is standard-user-writable, so the staged
    # values are treated as UNTRUSTED and sanitized before they touch the payload.
    if ($CustomFont -or $CustomFontScope -or $CustomFontPlacement -or $FixBrowserFingerprint -or $ForceEnglishLocale -or $Rtl -or $HebrewUi -or $ClaudeCodeHebrew -or $AssistLanguage -or $Console -or $GuiLanguage) {
        try {
            New-Item -Path 'HKCU:\Software\ClaudeRtlPatch' -Force | Out-Null
            if ($CustomFont)      { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'CustomFontPending' -Value $CustomFont }
            if ($CustomFontScope) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'CustomFontScopePending' -Value $CustomFontScope }
            if ($CustomFontPlacement) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'CustomFontPlacementPending' -Value $CustomFontPlacement }
            if ($FixBrowserFingerprint) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'BrowserFpPending' -Value $FixBrowserFingerprint }
            if ($ForceEnglishLocale) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'ForceEnLocalePending' -Value $ForceEnglishLocale }
            if ($Rtl) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'RtlPending' -Value $Rtl }
            if ($HebrewUi) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'HebrewUiPending' -Value $HebrewUi }
            if ($ClaudeCodeHebrew) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'ClaudeCodeHebrewPending' -Value $ClaudeCodeHebrew }
            if ($AssistLanguage) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'AssistLanguagePending' -Value $AssistLanguage }
            if ($Console) { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'ConsolePending' -Value '1' }
            # A preference, not a one-shot request: the window reads it on every run.
            if ($GuiLanguage -in 'en', 'ar', 'he') { Set-ItemProperty -Path 'HKCU:\Software\ClaudeRtlPatch' -Name 'GuiLanguage' -Value $GuiLanguage }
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
        // The RTL fix itself (detection core + DOM layer) is shared with the Chrome
        // extension: shared/rtl-core.js and shared/rtl-dom.js, inlined here by
        // tools/build-payload.ps1. This wrapper adds the custom font and the switches
        // patch.ps1 splices in.
        // --- SHARED RTL (inlined from shared/ by build-payload.ps1) ---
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

// rtl-dom.js -- the DOM layer of the RTL fix, shared by the Claude Desktop patch and
// the Chrome extension. Inlined right after shared/rtl-core.js (whose functions it
// uses) by both builds; see the header of rtl-core.js. Defines one name,
// createRtlFixer, so it cannot clash with the wrapper around it.
//
// What Claude does, and what is left for us (measured 2026-12 on the Chat and Code
// tabs, docs/rtl-relevance-report.md): claude.ai directs paragraphs, headings, quotes,
// lists, tables, user messages, the message box (per line) and chat titles, and keeps
// code, math and arithmetic LTR. It decides by the FIRST strong letter, so a Hebrew
// block that opens with a Latin word or a URL, a list whose first item does, and a
// table whose first header does, all come out LTR. This corrects only those blocks.
//
// Rules: a block Claude already made RTL is never touched; only attributes are
// written, never text or nodes (React owns them); live editors, code and math are
// left alone (issue #33).
//
// createRtlFixer(names) -> { start(), stop() }
//   names.managed  attribute marking a dir we set; holds the value it replaced
//   names.inner    a list item or cell that reads against its list / table
//   names.split    a block whose lines each pick their own direction
//   names.styleId  id of the <style> element that gives those attributes effect
// start() adds the style, fixes the page and watches it; stop() undoes all of it.
// Both are idempotent. Keep this file ASCII-only (see rtl-core.js).
function createRtlFixer(names) {
    var MANAGED = names.managed;
    var INNER = names.inner;
    var SPLIT = names.split;

    var BLOCKS = 'p,h1,h2,h3,h4,h5,h6,blockquote,dt,dd,summary,figcaption';
    var LISTS = 'ul,ol';
    var CONTAINERS = BLOCKS + ',' + LISTS + ',table';
    var ALL = CONTAINERS + ',span,div,a,button,label';
    var SKIP = '[contenteditable="true"],[contenteditable=""],[contenteditable="plaintext-only"],' +
        '.ProseMirror,[role="textbox"],pre,code,.katex,svg,script,style';

    var CSS = [
        '[' + MANAGED + '][dir="rtl"]{direction:rtl!important;unicode-bidi:isolate!important}',
        // Lines in both scripts: each line picks its own side.
        '[' + SPLIT + ']{unicode-bidi:plaintext!important;text-align:start!important;padding-inline-end:0!important}',
        // Reading order follows the item, alignment stays with the list / table.
        '[' + INNER + '^="ltr"]{unicode-bidi:plaintext!important}',
        '[' + INNER + '="ltr-start"]{text-align:right!important}',
        '[' + INNER + '^="rtl"]{direction:rtl!important}',
        '[' + INNER + '="rtl-start"]{text-align:left!important}',
        '[' + INNER + ']>ul,[' + INNER + ']>ol{text-align:start!important}',
        // Blocks turned RTL must not pull their code along.
        '[' + MANAGED + '] pre{direction:ltr!important;text-align:left!important}'
    ].join('\n');

    function stamp(el) {
        if (el.getAttribute('dir') === 'rtl') return;
        el.setAttribute(MANAGED, el.getAttribute('dir') || '');
        el.setAttribute('dir', 'rtl');
    }

    function unstamp(el) {
        if (!el.hasAttribute(MANAGED)) return;
        var was = el.getAttribute(MANAGED);
        el.removeAttribute(MANAGED);
        if (was) el.setAttribute('dir', was);
        else el.removeAttribute('dir');
    }

    // Already RTL, and not because of us: Claude got it right.
    function isNativeRtl(el) {
        if (el.hasAttribute(MANAGED)) return false;
        var dir = el.getAttribute('dir');
        if (dir === 'rtl' || dir === 'ltr') return dir === 'rtl';
        return getComputedStyle(el).direction === 'rtl';
    }

    // The nearest dir around an element, ignoring the page-wide one on <html> / <body>.
    function dirHost(el) {
        var host = el.parentElement && el.parentElement.closest('[dir]');
        return host && host !== document.documentElement && host !== document.body ? host : null;
    }

    // Text that counts for direction: no code, math or nested lists, and no inline span
    // with its own dir (the source chips, "github", are <span dir="auto">): the browser
    // isolates those from the block's direction, so they must not vote either.
    function proseText(el) {
        var out = '';
        for (var n = el.firstChild; n; n = n.nextSibling) {
            if (n.nodeType === 3) out += n.nodeValue;
            else if (n.nodeType !== 1) continue;
            else if (n.tagName === 'BR') out += '\n';
            else if (!n.matches('code,pre,ul,ol,.katex,span[dir]')) out += proseText(n);
        }
        return out;
    }

    // The block right before (else after) a list reads RTL: the list belongs to it.
    function besideRtl(el) {
        var near = el.previousElementSibling || el.nextElementSibling;
        return !!near && getComputedStyle(near).direction === 'rtl';
    }

    function fixBlock(el) {
        if (isNativeRtl(el)) return;
        // A quote sides with its first paragraph, as in Claude's own rule.
        var quote = el.tagName === 'BLOCKQUOTE';
        var text = proseText((quote && el.firstElementChild) || el);
        // Lines in both scripts: no single direction is right, so each line picks its own.
        if (!quote && text.indexOf('\n') !== -1 && hasRTL(text) && hasMixedLines(text)) {
            unstamp(el);
            if (!el.hasAttribute(SPLIT)) el.setAttribute(SPLIT, '');
            return;
        }
        el.removeAttribute(SPLIT);
        if (textDir(text, el.hasAttribute(MANAGED)) === 'rtl') stamp(el);
        else unstamp(el);
    }

    // An item or cell keeps its bullet / column side; only the order inside it changes.
    function setInner(el, dir) {
        var now = el.getAttribute(INNER);
        if (now && dir && now.indexOf(dir) === 0) return;
        el.removeAttribute(INNER);
        // "-start": no explicit alignment ("|:-:|"), so hold it to the column's side.
        if (dir) el.setAttribute(INNER, dir + (getComputedStyle(el).textAlign === 'start' ? '-start' : ''));
    }

    function fixList(el) {
        if (isNativeRtl(el)) return;
        var items = Array.prototype.filter.call(el.children, function (c) { return c.tagName === 'LI'; });
        var was = el.hasAttribute(MANAGED);
        var dirs = items.map(function (li) { return textDir(proseText(li), was); });
        var side = majorityDir(dirs);
        // A tie keeps what we had, or follows the RTL list or the RTL heading /
        // paragraph around this one.
        if (!side && (was || el.parentElement.closest('[' + MANAGED + ']') || besideRtl(el))) side = 'rtl';
        var rtl = side === 'rtl' && dirs.indexOf('rtl') !== -1;
        if (rtl) stamp(el);
        else unstamp(el);
        items.forEach(function (li, i) { setInner(li, rtl && dirs[i] === 'ltr' ? 'ltr' : null); });
    }

    function fixTable(table) {
        if (isNativeRtl(table)) return;
        var rows = Array.prototype.slice.call(table.rows);
        if (!rows.length) return;
        function dirOf(cell) { return cell ? cellDir(proseText(cell)) : null; }
        var header = Array.prototype.map.call(rows[0].cells, dirOf);
        var firstCol = rows.slice(1).map(function (r) { return dirOf(r.cells[0]); });
        var side = tableDirFromCells(header, firstCol) || 'ltr';
        if (side === 'rtl') stamp(table);
        else unstamp(table);
        rows.forEach(function (row) {
            Array.prototype.forEach.call(row.cells, function (cell) {
                var d = textDir(proseText(cell));
                setInner(cell, d && d !== side ? d : null);
            });
        });
    }

    // The few labels Claude leaves without any dir. Text-only, so no icon can change sides.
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
    // each table. Without one it is interface (the sidebar is a <ul> too), and flipping
    // that would move icons and menus, so there only plain text is corrected.
    function fixOne(el) {
        if (!el.isConnected || el.closest(SKIP)) return;
        if (el.matches('table')) {
            if (dirHost(el)) fixTable(el);
        } else if (el.hasAttribute('dir') && el.matches(LISTS)) fixList(el);
        else if (el.hasAttribute('dir') && el.matches(BLOCKS)) fixBlock(el);
        else if (!el.matches(LISTS)) fixLeaf(el);
    }

    var observer = null;

    function fixAll(elements) {
        elements.forEach(function (el) {
            try {
                fixOne(el);
            } catch (e) {
                /* never break the page over one element */
            }
        });
        if (observer) observer.takeRecords(); // forget the attributes just written
    }

    // Observer callbacks run before the browser paints, so fixing right here (no timer)
    // means a streamed block is never shown in the wrong direction first.
    function onMutations(records) {
        var todo = new Set();
        function add(el) {
            if (el.matches(ALL)) todo.add(el);
            // The text also decides for every block, list and table around it.
            for (var up = el.closest(CONTAINERS); up; up = up.parentElement && up.parentElement.closest(CONTAINERS)) {
                todo.add(up);
            }
        }
        records.forEach(function (r) {
            var host = r.target.nodeType === 1 ? r.target : r.target.parentElement;
            if (!host || host.closest(SKIP)) return; // typing: drop editor records right away
            // Our own writes never get here (see takeRecords in fixAll), so this is
            // Claude's: if it now says RTL itself, the block is Claude's again.
            if (r.type === 'attributes' && host.getAttribute('dir') === 'rtl') host.removeAttribute(MANAGED);
            add(host);
            r.addedNodes.forEach(function (n) {
                if (n.nodeType !== 1) return;
                add(n);
                n.querySelectorAll(ALL).forEach(function (d) { todo.add(d); });
            });
        });
        fixAll(todo);
    }

    function addStyle() {
        if (document.getElementById(names.styleId)) return;
        var s = document.createElement('style');
        s.id = names.styleId;
        s.textContent = CSS;
        (document.head || document.documentElement).appendChild(s);
    }

    function start() {
        if (observer || !document.body) return;
        addStyle();
        observer = new MutationObserver(onMutations);
        // 'dir' too: React may set its own value again on a block we corrected.
        observer.observe(document.body, {
            childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['dir']
        });
        fixAll(document.querySelectorAll(ALL));
    }

    function stop() {
        if (!observer) return;
        observer.disconnect();
        observer = null;
        document.querySelectorAll('[' + MANAGED + ']').forEach(unstamp);
        [INNER, SPLIT].forEach(function (attr) {
            document.querySelectorAll('[' + attr + ']').forEach(function (el) { el.removeAttribute(attr); });
        });
        var s = document.getElementById(names.styleId);
        if (s) s.remove();
    }

    return { start: start, stop: stop, css: CSS };
}
        // --- END SHARED RTL ---
        // Font helpers shared with the extension (shared/font-core.js): FONT_WEIGHTS,
        // fontLocalSrc, fontMenuLabelCss.
        // font-core.js -- pure helpers for the custom font, shared by the Claude Desktop
// patch (src/rtl-payload.js) and the Chrome extension (extension/src/font.js).
//
// Both build a font family of their own from a font installed on the computer, one
// @font-face per weight, and both name the font next to Claude's "System" entry in its
// font menus. How the family is then put in front of Claude's own fonts differs between
// the two (the Desktop patch also has an "everywhere" mode), so that stays in each
// wrapper.
//
// Each build inlines this file at the __FONT_SHARED__ marker of its wrapper,
// without the module.exports guard at the bottom (tools/shared-inline.cjs).
// Keep it DOM-free and ASCII-only (see shared/rtl-core.js).
'use strict';

// The weights a font may have, as [style name, CSS weight].
var FONT_WEIGHTS = [['Thin', 100], ['ExtraLight', 200], ['Light', 300],
    ['Regular', 400], ['Medium', 500], ['SemiBold', 600], ['Bold', 700],
    ['ExtraBold', 800], ['Black', 900]];

// The CSS src for one weight of an installed font. local() matches a font's full or
// PostScript name, never its family name, and the names vary: "Heebo Bold",
// "Heebo-Bold", or no spaces at all ("Asimon AAA" is installed as AsimonAAA and
// AsimonAAA-Bold). The regular weight may also go by the bare name.
function fontLocalSrc(name, style) {
    var bare = name.replace(/ /g, '');
    var names = [name + ' ' + style, name + '-' + style, bare + '-' + style];
    if (style === 'Regular') names = [name].concat(names, bare);
    return names.filter(function (n, i) { return names.indexOf(n) === i; })
        .map(function (n) { return 'local("' + n + '")'; }).join(',');
}

// The "System" entry of Claude's font menus (the item and the closed button) is
// <span class="block truncate" style="font-family: var(--font-system)">. This adds the
// font's name after it with CSS only, so no text that React owns is touched.
function fontMenuLabelCss(name) {
    return 'span.truncate[style*="var(--font-system)"]::after{content:" \\00b7  ' + name + '"}';
}

        // Optional custom text font (issue #39). patch.ps1 splices a sanitized,
        // locally-installed family name over the placeholder at patch time ('' = off),
        // plus a scope: 'arabic' | 'hebrew' | 'all' (which glyphs the font covers).
        // The guards keep unreplaced placeholders from leaking into live values.
        var CUSTOM_FONT = '__RTL_CUSTOM_FONT__';
        if (CUSTOM_FONT.indexOf('__') === 0) CUSTOM_FONT = '';
        var CUSTOM_FONT_SCOPE = '__RTL_CUSTOM_FONT_SCOPE__';
        if (CUSTOM_FONT_SCOPE.indexOf('__') === 0) CUSTOM_FONT_SCOPE = 'arabic';
        // Where the font is switched on: 'everywhere' (always, over Claude's own font
        // choice) or 'settings' (only when Claude's Settings > Appearance > Interface
        // font is "System"). Anything else, unreplaced included, is 'everywhere'.
        var CUSTOM_FONT_PLACEMENT = '__RTL_CUSTOM_FONT_PLACEMENT__';
        if (CUSTOM_FONT_PLACEMENT !== 'settings') CUSTOM_FONT_PLACEMENT = 'everywhere';
        // 'off' (patch.ps1 -Rtl off): only the custom font is applied, and text
        // direction is left to Claude. Anything else, unreplaced included, is on.
        var RTL_TEXT = '__RTL_TEXT_MODE__' !== 'off';

        // Route glyphs in CUSTOM_FONT_SCOPE to CUSTOM_FONT without touching any other
        // script. Font faces from local() (+ unicode-range for the script-limited scopes)
        // defines a scoped family that silently no-ops when the font isn't installed.
        // To win over claude.ai's own stacks WITHOUT overriding its font variables
        // (fragile; the reason PR #19's approach was rejected), every same-origin
        // font-family declaration is re-declared verbatim in a shadow stylesheet with
        // the scoped family prepended -- appended last so source order settles the
        // tie. Idempotent; re-run as the SPA's split CSS chunks arrive.
        var CUSTOM_FAM = 'claude-rtl-custom';
        var CUSTOM_FONT_STYLE_ID = 'claude-rtl-custom-font';

        // The scoped family: one CUSTOM_FAM face per weight the font really has, from
        // its local() names (fontLocalSrc, shared). Only faces that load are added: a
        // declared weight whose local() fails makes Chromium drop to the next family in
        // the stack, while an absent one uses the closest weight (and a synthetic bold).
        var customFontAdded = false;
        function addCustomFontFaces() {
            if (customFontAdded || typeof FontFace === 'undefined' || !document.fonts) return;
            customFontAdded = true;
            var RANGES = {
                arabic: 'U+0600-06FF,U+0750-077F,U+08A0-08FF,U+FB50-FDFF,U+FE70-FEFF',
                hebrew: 'U+0590-05FF,U+FB1D-FB4F'
            };
            // 'all' (or anything unknown) -> no unicode-range: the face covers every
            // glyph the font supplies; glyphs it lacks fall through to the next family.
            var range = RANGES[CUSTOM_FONT_SCOPE] || '';
            FONT_WEIGHTS.forEach(function(w) {
                var opts = { weight: String(w[1]) };
                if (range) opts.unicodeRange = range;
                try {
                    new FontFace(CUSTOM_FAM, fontLocalSrc(CUSTOM_FONT, w[0]), opts).load().then(
                        function(face) { document.fonts.add(face); }, function() {});
                } catch (e) {}
            });
        }

        // Writes the shadow sheet and keeps it last in the document. It goes after
        // <body>, not into <head>: claude.ai loads its CSS via <link>s inside <body>,
        // which would otherwise follow us in document order and win ties.
        function writeCustomFontSheet(text) {
            var el = document.getElementById(CUSTOM_FONT_STYLE_ID);
            if (!el) {
                el = document.createElement('style');
                el.id = CUSTOM_FONT_STYLE_ID;
            }
            var root = document.documentElement;
            if (el.textContent !== text || el.parentNode !== root || el.nextSibling) {
                el.textContent = text;
                root.appendChild(el);
            }
        }

        // placement 'settings': the font becomes what Claude's own "System" font
        // choice shows (Settings > Appearance > Interface font; Response font follows
        // with "Match interface"). Every font choice other than Anthropic Sans sets
        // <html data-font="system">, whose sans stack is var(--cds-font-system); so
        // only that one variable is redefined, with the scoped family in front of
        // Claude's own system stack. Claude's menus keep working: picking anything
        // else turns the font off. If Claude renames the variable this does nothing.
        // The label of the "System" entry gains the font name via ::after (CSS only,
        // no React-owned text is touched). !important + html:root:root beat
        // html[data-cjk-order], which redefines the variable on <html>.
        function injectCustomFontSlot() {
            if (!CUSTOM_FONT || !document.documentElement) return;
            var root = document.documentElement;
            // Read Claude's own stack with our sheet switched off, or re-runs would
            // read back our override (and miss Claude's CSS arriving late).
            var own = document.getElementById(CUSTOM_FONT_STYLE_ID);
            var sys = '';
            try {
                if (own && own.sheet) own.sheet.disabled = true;
                sys = getComputedStyle(root).getPropertyValue('--cds-font-system') || '';
            } catch (e) {
            } finally {
                try { if (own && own.sheet) own.sheet.disabled = false; } catch (e) {}
            }
            sys = sys.trim();
            if (!sys || sys.indexOf(CUSTOM_FAM) !== -1 || /[{};]/.test(sys)) {
                sys = 'ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif';
            }
            addCustomFontFaces();
            var css = [];
            css.push('html:root:root,html:root:root[data-cjk-order]{--cds-font-system:"' + CUSTOM_FAM + '",' + sys + ' !important}');
            // "System" entry of the font menus (item and closed button): rendered as
            // <span class="block truncate" style="font-family: var(--font-system)">.
            css.push(fontMenuLabelCss(CUSTOM_FONT));
            writeCustomFontSheet(css.join(''));
        }

        function injectCustomFont() {
            if (!CUSTOM_FONT || !document.head || !document.body) return;
            var FAM = CUSTOM_FAM;
            addCustomFontFaces();
            var css = [];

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
                if (sheet.ownerNode && sheet.ownerNode.id === CUSTOM_FONT_STYLE_ID) continue;
                var rules;
                try { rules = sheet.cssRules; } catch (e) { continue; } // cross-origin
                if (rules) scanRules(rules, '', '');
            }

            // (Re-)append so the shadow sheet stays behind late-loaded chunk CSS.
            writeCustomFontSheet(css.join(''));
        }

        function init() {
            if (CUSTOM_FONT) {
                var applyFont = CUSTOM_FONT_PLACEMENT === 'settings' ? injectCustomFontSlot : injectCustomFont;
                applyFont();
                // The SPA's stylesheets stream in after DOMContentLoaded; re-scan on a
                // tapering schedule instead of observing (cheap, self-terminating).
                [1500, 4000, 10000, 25000].forEach(function(d) { setTimeout(applyFont, d); });
                if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
                    document.fonts.ready.then(function() { applyFont(); });
                }
            }
            if (!RTL_TEXT) return;
            createRtlFixer({ managed: 'data-rtl-managed', inner: 'data-rtl-inner',
                             split: 'data-rtl-split', styleId: 'claude-rtl-styles' }).start();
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
        // Top-level page only. Claude runs this preload in every frame
        // (nodeIntegrationInSubFrames), and docs/artifacts load in an iframe at
        // <random uuid>.frame.claudeusercontent.com: a new origin, with empty
        // localStorage, on every load. In there the flag below never sticks and
        // the banner came back on every restart.
        if (window !== window.top) return;
        var FLAG_KEY = 'claude-rtl-patch-welcomed';
        // Tie the banner to the Claude version in the UA, so it shows once per
        // release (the saved flag stops matching) with no manual bump.
        var versionMatch = (navigator.userAgent || '').match(/Claude\/([\d.]+)/);
        var VERSION = versionMatch ? versionMatch[1] : '0';
        if (localStorage.getItem(FLAG_KEY) === VERSION) return;

        function show() {
            if (!document.body || document.getElementById('claude-rtl-welcome-banner')) return;
            var BANNER_LANG = '__BANNER_LANG__';
            var MESSAGES = {
                en: { dir: 'ltr', text: 'Patch applied successfully \u2014 RTL support and window controls fix are active.' },
                ar: { dir: 'rtl', text: '\u062a\u0645 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u0628\u0646\u062c\u0627\u062d \u2014 \u062f\u0639\u0645 RTL \u0648\u0625\u0635\u0644\u0627\u062d \u0623\u0632\u0631\u0627\u0631 \u0627\u0644\u0646\u0627\u0641\u0630\u0629 \u0642\u064a\u062f \u0627\u0644\u062a\u0634\u063a\u064a\u0644.' },
                he: { dir: 'rtl', text: '\u05d4\u05e4\u05d0\u05d8\u05e5\' \u05d4\u05d5\u05d7\u05dc \u05d1\u05d4\u05e6\u05dc\u05d7\u05d4 \u2014 \u05ea\u05de\u05d9\u05db\u05ea RTL \u05d5\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05e4\u05ea\u05d5\u05e8\u05d9 \u05d4\u05d7\u05dc\u05d5\u05df \u05e4\u05e2\u05d9\u05dc\u05d9\u05dd.' }
            };
            var msg = MESSAGES[BANNER_LANG] || MESSAGES.en;
            var bar = document.createElement('div');
            bar.id = 'claude-rtl-welcome-banner';
            bar.dir = msg.dir;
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
                '<span style="flex:1">' + msg.text + '</span>' +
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

# OPTIONAL ENGLISH APP LOCALE
# Claude 19+ mirrors its window frame (title bar, sidebar, header) on Windows when
# navigator.language is an RTL language, even though no RTL UI translation exists
# and the in-app language is English. Pinning the app locale to an English one
# (it drives navigator.language and Accept-Language) keeps the layout LTR. Only
# locales Chromium ships a .pak for take effect, so en-IL maps to en-GB (same
# day/month order and 24h clock). Runs at the top of the main entry
# (index.pre.js), before app ready.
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
// Hebrew (or Arabic) interface (optional, -HebrewUi menu|auto; the language comes
// from -AssistLanguage or the patcher window: cfg.locale 'he' or 'ar').
// claude.ai already ships Anthropic's own Hebrew UI catalog (/i18n/s/he.json) and
// lists "he" as an RTL locale; only the language picker leaves it out. The picker
// offers the base locales plus GrowthBook dynamic config "witty_scone_main"
// ("released"), which arrives in GET /edge-api/bootstrap/<org>/app_start. This
// adds "he" to that list in the page's MAIN world, so Hebrew can be picked, and
// in "auto" mode switches the interface to Hebrew once. No translation is shipped.
//
// The server refuses "he" as the account locale (PUT /api/account_profile -> 400),
// and the picker only switches when that save succeeds. So when that one request (a
// locale-only change to "he") is refused, it is answered in the page: the profile is
// read (GET) and handed back with locale "he". Once the server accepts Hebrew, its
// own answer is used and the choice is saved to the account like any other. Until
// then it lives in claude.ai's localStorage (spa:locale). While it is Hebrew, the account
// locale in the bootstrap is reported as "he" too, or the app would switch back to
// the account's language on load.
//
// The window layout option (keepLtr) works here too, also with the mode 'off': then
// only the layout is kept left-to-right, and no language or request is touched.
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
        // The pure helpers shared with the Chrome extension (shared/hebrew-ui-core.js:
        // parseCatalogLocales, isBootstrapUrl, isReleasedList, addLocaleToFeatures,
        // findFeatures, rewriteBootstrapText, isProfileUrl, isLocaleOnlyUpdate,
        // profileWithLocale), inlined here by tools/build-payload.ps1. Inside this
        // function, because the function is serialized into the page.
        // hebrew-ui-core.js -- pure helpers for unlocking Claude's own Hebrew interface,
// shared by the Claude Desktop patch (src/hebrew-ui.js) and the Chrome extension
// (extension/src/main-world.js).
//
// claude.ai already ships Anthropic's own Hebrew UI catalog (/i18n/s/he.json); only
// the language picker leaves it out. The picker offers the base locales plus the
// GrowthBook "released" list that arrives in GET /edge-api/bootstrap/<org>/app_start.
// These helpers find that list and add "he" to it, and recognise the picker's request
// that saves the choice (PUT /api/account_profile {"locale":"he"}), which the server
// refuses. What each product does with them (modes, localStorage, answering that
// request) stays in its own wrapper: the two behave differently on purpose.
//
// Each build inlines this file at the __HEBREW_UI_SHARED__ marker of its wrapper,
// without the module.exports guard at the bottom (tools/shared-inline.cjs). In the
// Desktop patch the wrapper is a function that is serialized into the page's main
// world, so everything here must stay self-contained: no outside names.
// Keep it DOM-free and ASCII-only (see shared/rtl-core.js).
'use strict';

var HEBREW_LOCALE = 'he';
var BOOTSTRAP_PATH = /^\/edge-api\/bootstrap\/[^\/]+\/app_start$/;
var PROFILE_PATH = '/api/account_profile';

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
    } catch (e) { return false; }
}

// A "released locales" list always carries the base locales.
function isReleasedList(v) {
    if (!Array.isArray(v) || v.indexOf('en-US') < 0 || v.indexOf('de-DE') < 0) return false;
    for (var i = 0; i < v.length; i++) if (typeof v[i] !== 'string') return false;
    return true;
}

// Adds the locale to every "released" list of the GrowthBook features: defaultValue,
// rule force values and rule variations, so a targeting rule cannot hide it again, and
// `value`: since 2026-12 the bootstrap may carry features already evaluated, as
// { value, on, off, source, ruleId }, with no defaultValue or rules at all.
// Returns { found, changed }: how many lists there were, and how many it changed.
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
        visit(f.value);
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

// The GrowthBook features object of the bootstrap payload, or null.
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

// Rewrites the app_start bootstrap JSON text.
//   opts.locale              the locale to unlock (default "he")
//   opts.catalogLocales      locales the page has catalogs for; if given and the
//                            locale is not among them, nothing changes
//   opts.forceAccountLocale  also replace an explicit account locale (top-level
//                            `locale` string), so the browser's Hebrew choice wins
// Returns { text, changed, reason }; text is the original when nothing changed.
function rewriteBootstrapText(text, opts) {
    opts = opts || {};
    var locale = opts.locale || HEBREW_LOCALE;
    function same(reason) { return { text: text, changed: false, reason: reason }; }
    if (typeof text !== 'string' || text.indexOf('"released"') < 0) return same('no-released');
    if (Array.isArray(opts.catalogLocales) && opts.catalogLocales.indexOf(locale) < 0) return same('no-catalog');
    var payload;
    try { payload = JSON.parse(text); } catch (e) { return same('bad-json'); }
    var r = addLocaleToFeatures(findFeatures(payload), locale);
    if (!r.found) return same('no-feature');
    var localeChanged = false;
    if (opts.forceAccountLocale && typeof payload.locale === 'string' && payload.locale !== locale) {
        payload.locale = locale;
        localeChanged = true;
    }
    if (!r.changed && !localeChanged) return same('already');
    return { text: JSON.stringify(payload), changed: true, reason: 'ok' };
}

function isProfileUrl(url, base) {
    try {
        var u = new URL(String(url), base || 'https://claude.ai/');
        return u.hostname === 'claude.ai' && u.pathname === PROFILE_PATH;
    } catch (e) { return false; }
}

// True for a profile update that sets the locale to `locale` (default "he") and
// nothing else: the language picker's save request.
function isLocaleOnlyUpdate(method, bodyText, locale) {
    var m = String(method || '').toUpperCase();
    if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return false;
    var body;
    try { body = JSON.parse(bodyText); } catch (e) { return false; }
    if (!body || typeof body !== 'object' || Array.isArray(body)) return false;
    var keys = Object.keys(body);
    return keys.length === 1 && keys[0] === 'locale' && body.locale === (locale || HEBREW_LOCALE);
}

// The profile JSON with `locale` (default "he"), or null if it is not a JSON object.
function profileWithLocale(text, locale) {
    try {
        var p = JSON.parse(text);
        if (!p || typeof p !== 'object' || Array.isArray(p)) return null;
        p.locale = locale || HEBREW_LOCALE;
        return JSON.stringify(p);
    } catch (e) { return null; }
}

        // The interface language to unlock: 'he' (default) or 'ar'. Arabic has its own
        // full catalog too, is refused by the server the same way, and is RTL as well.
        var LOCALE = cfg && cfg.locale === 'ar' ? 'ar' : HEBREW_LOCALE;
        var LS_APPLIED = 'claude-rtl-patch:hebrew-ui-applied';
        var LS_PREV = 'claude-rtl-patch:hebrew-ui-prev';
        var LS_CHOICE = 'claude-rtl-patch:hebrew-ui-choice';
        var SPA_LOCALE = 'spa:locale';
        var SPA_SOURCE = 'spa:locale-source';

        // ---- pure helpers of this product (unit-tested) ---------------------------
        function normalizeMode(m) { return m === 'auto' || m === 'menu' ? m : 'off'; }

        // The language of a locale-only profile save (the language picker), or null.
        function localeOfUpdate(method, bodyText) {
            var m = String(method || '').toUpperCase();
            if ((m !== 'PUT' && m !== 'PATCH') || typeof bodyText !== 'string') return null;
            var body;
            try { body = JSON.parse(bodyText); } catch (e) { return null; }
            if (!body || typeof body !== 'object' || Array.isArray(body)) return null;
            var keys = Object.keys(body);
            if (keys.length !== 1 || keys[0] !== 'locale' || typeof body.locale !== 'string') return null;
            return /^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,2}$/.test(body.locale) ? body.locale : null;
        }

        // localStorage writes before claude.ai's first-paint script picks a locale.
        // "auto" switches to Hebrew ONCE per activation (applyId; remembering the
        // previous choice); after that the user's own pick in the language menu is
        // respected, until the option is turned off and on again.
        //
        // LS_CHOICE is the last language the user picked while the patch ran (a save
        // from the picker, or that one "auto" switch). A Hebrew choice lives only in
        // spa:locale (the server refuses "he"), and a run without the patch -- the
        // first seconds or minutes after a Claude update, before the watcher patches
        // it again -- puts the account's language back there. So when the last pick
        // was Hebrew and spa:locale is not, Hebrew is put back; a user who picked
        // another language keeps it. Installs from before LS_CHOICE record a current
        // Hebrew choice the first time.
        function planLocaleStorage(mode, ls, applyId) {
            var id = applyId && String(applyId).indexOf('__') !== 0 ? String(applyId) : '1';
            var plan = { set: {}, remove: [] };
            function get(k) { return ls && typeof ls[k] === 'string' ? ls[k] : null; }
            if (mode !== 'auto' && mode !== 'menu') return plan;
            if (mode === 'auto' && get(LS_APPLIED) !== id) {
                plan.set[LS_PREV] = JSON.stringify({ locale: get(SPA_LOCALE), source: get(SPA_SOURCE) });
                plan.set[LS_APPLIED] = id;
                plan.set[LS_CHOICE] = LOCALE;
                plan.set[SPA_LOCALE] = LOCALE;
                plan.set[SPA_SOURCE] = 'user_choice';
                return plan;
            }
            var choice = get(LS_CHOICE);
            if (choice === null && get(SPA_LOCALE) === LOCALE) {
                plan.set[LS_CHOICE] = LOCALE;
            } else if (choice === LOCALE && get(SPA_LOCALE) !== LOCALE) {
                plan.set[SPA_LOCALE] = LOCALE;
                plan.set[SPA_SOURCE] = 'user_choice';
            }
            return plan;
        }

        // keepLtr (window layout option on): CSS for Hebrew text in an LTR page. Each
        // text box orders its words by its own content while staying on the left side;
        // chats, editors and code are left alone. A first, low-priority layer, so
        // Claude's own alignment (centered text, for example) still wins.
        function ltrLayoutCss() {
            var H = ':root:lang(' + LOCALE + ') ';
            var SKIP = ':not([dir],[dir] *,[contenteditable],[contenteditable] *,pre,pre *,code,kbd,kbd *,svg,svg *,.katex,.katex *,.whitespace-pre)';
            return '@layer claude-rtl-ltr-layout{' +
                H + 'body{text-align:left}' +
                H + ':where([dir="rtl"],[contenteditable],textarea){text-align:start}' +
                H + '.text-start:not([dir="rtl"] *,[contenteditable] *){text-align:left!important}' +
                H + 'body :where(div,p,span,label,button,a,h1,h2,h3,h4,h5,h6,li,td,th,legend,summary,output)' + SKIP +
                '{unicode-bidi:plaintext!important}' +
                H + '::placeholder,' + H + '[contenteditable]::before,' + H + '[contenteditable] ::before{unicode-bidi:plaintext!important}' +
                H + 'input::placeholder{text-align:left}}';
        }

        var api = {
            LOCALE: LOCALE, LS_APPLIED: LS_APPLIED, LS_PREV: LS_PREV, LS_CHOICE: LS_CHOICE, SPA_LOCALE: SPA_LOCALE, SPA_SOURCE: SPA_SOURCE,
            normalizeMode: normalizeMode, localeOfUpdate: localeOfUpdate, parseCatalogLocales: parseCatalogLocales, isBootstrapUrl: isBootstrapUrl,
            isReleasedList: isReleasedList, addLocaleToFeatures: addLocaleToFeatures, findFeatures: findFeatures,
            rewriteBootstrapText: rewriteBootstrapText, planLocaleStorage: planLocaleStorage, ltrLayoutCss: ltrLayoutCss,
            isProfileUrl: isProfileUrl, isLocaleOnlyUpdate: isLocaleOnlyUpdate, profileWithLocale: profileWithLocale
        };
        if (cfg && cfg.exportOnly) return api;

        // ---- page wiring (claude.ai MAIN world) -------------------------------------
        try {
            if (typeof window === 'undefined' || window.top !== window) return;
            if (location.hostname !== 'claude.ai') return;
            if (window.__claudeRtlHebrewUi) return;
            Object.defineProperty(window, '__claudeRtlHebrewUi', { value: true });
        } catch (_) { return; }
        var mode = normalizeMode(cfg && cfg.mode);

        // For an RTL interface language claude.ai sets <html dir="rtl">, which moves the
        // sidebar to the right whatever the app locale is. With the window layout option
        // on, that one assignment is ignored; everything that mirrors follows it.
        function keepLayoutLtr() {
            var proto = window.HTMLElement.prototype;
            var dir = Object.getOwnPropertyDescriptor(proto, 'dir');
            if (!dir || !dir.set || !dir.configurable) return;
            Object.defineProperty(proto, 'dir', {
                configurable: true, enumerable: dir.enumerable, get: dir.get,
                set: function (v) {
                    if (v === 'rtl' && this === document.documentElement) return;
                    dir.set.call(this, v);
                }
            });
            function addCss() {
                if (!document.head) return false;
                var s = document.createElement('style');
                s.id = 'claude-rtl-ltr-layout';
                s.textContent = ltrLayoutCss();
                document.head.prepend(s); // first, so its layer is the weakest
                return true;
            }
            if (!addCss()) {
                var mo = new MutationObserver(function () { if (addCss()) mo.disconnect(); });
                mo.observe(document, { childList: true, subtree: true });
            }
        }
        try { if (cfg && cfg.keepLtr) keepLayoutLtr(); } catch (_) {}
        if (mode === 'off' || typeof window.fetch !== 'function') return;

        var store = null;
        try { store = window.localStorage; } catch (_) {}
        function lsGet(k) { try { return store ? store.getItem(k) : null; } catch (_) { return null; } }

        try {
            if (store) {
                var plan = planLocaleStorage(mode, {
                    'claude-rtl-patch:hebrew-ui-applied': lsGet(LS_APPLIED),
                    'claude-rtl-patch:hebrew-ui-choice': lsGet(LS_CHOICE),
                    'spa:locale': lsGet(SPA_LOCALE), 'spa:locale-source': lsGet(SPA_SOURCE)
                }, cfg.applyId);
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
            return rewriteBootstrapText(text, { locale: LOCALE, catalogLocales: catalogs(), forceAccountLocale: lsGet(SPA_LOCALE) === LOCALE });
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

        // Sends the picker's "save Hebrew" request (see isLocaleOnlyUpdate) and, only if
        // the server refuses the value (400/422), answers it in the page instead. Any
        // other result, or trouble reading the profile, reaches the app as it is.
        function answerLocaleUpdate(self, args, url, init) {
            return nativeFetch.apply(self, args).then(function (refused) {
                if (refused.status !== 400 && refused.status !== 422) return refused;
                var keep = function () { return refused; };
                try {
                    var h = new Headers(init.headers || undefined);
                    h.delete('content-type');
                    return nativeFetch.call(self, url, { method: 'GET', headers: h, credentials: init.credentials || 'same-origin' })
                        .then(function (res) { return res.ok ? res.text() : null; })
                        .then(function (text) {
                            var body = text === null ? null : profileWithLocale(text, LOCALE);
                            return body === null ? refused
                                : new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
                        }).catch(keep);
                } catch (_) { return refused; }
            });
        }

        // A language the picker saved successfully becomes the user's last pick.
        function rememberPick(locale) {
            return function (res) {
                try { if (res && res.ok && store) store.setItem(LS_CHOICE, locale); } catch (_) {}
                return res;
            };
        }

        var wrapped = function fetch(input, init) {
            var picked = null;
            try {
                if (init && typeof init.body === 'string' && isProfileUrl(reqUrl(input), location.href)) {
                    picked = localeOfUpdate(reqMethod(input, init), init.body);
                }
                if (picked && isLocaleOnlyUpdate(reqMethod(input, init), init.body, LOCALE) && hebrewAvailable()) {
                    return answerLocaleUpdate(this, arguments, reqUrl(input), init).then(rememberPick(picked));
                }
            } catch (_) {}
            var p = nativeFetch.apply(this, arguments);
            try { if (picked) return p.then(rememberPick(picked)); } catch (_) {}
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
    // the function between the HEBREW-UI markers instead, with shared/ inlined.
    try {
        if (typeof window === 'undefined' || typeof require !== 'function') return;
        if (window.__claudeRtlHebrewUiPreload) return; // once per window, like the RTL payload
        window.__claudeRtlHebrewUiPreload = true;
        if (window.top !== window || location.hostname !== 'claude.ai') return;
        var cfg = { mode: '__HEBREW_UI_MODE__', locale: '__HEBREW_UI_LOCALE__', keepLtr: '__HEBREW_UI_KEEP_LTR__' === 'on', applyId: '__HEBREW_UI_APPLY_ID__' };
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
// Optional "Claude Code in Hebrew" or Arabic (patch.ps1 -ClaudeCodeHebrew, menu option F;
// the language comes from -AssistLanguage / the patcher window, see patch.ps1).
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
// Per language: the output style (file and name), the "language" setting and
// the keys of its texts in files.json. The hook script is the same for both.
const LANGS = {
    he: { styleFile: 'claude-rtl-hebrew.md', styleName: 'hebrew', language: 'hebrew', outputStyle: 'outputStyle', claudeMd: 'claudeMd' },
    ar: { styleFile: 'claude-rtl-arabic.md', styleName: 'arabic', language: 'arabic', outputStyle: 'outputStyleAr', claudeMd: 'claudeMdAr' }
};
const STYLE_FILE = LANGS.he.styleFile;
const STYLE_FILES = Object.keys(LANGS).map(k => LANGS[k].styleFile);
const LANGUAGES = Object.keys(LANGS).map(k => LANGS[k].language);
const STYLE_NAMES = Object.keys(LANGS).map(k => LANGS[k].styleName);
function langOf(code) { return LANGS[code] ? code : 'he'; }
const MD_START = '<!-- claude-rtl-patch:hebrew START. Managed by the Claude RTL patch (option F); changes here are replaced. -->';
const MD_END = '<!-- claude-rtl-patch:hebrew END -->';
// [event, mode argument, matcher]
const EVENTS = [
    ['SessionStart', 'session', 'startup|resume|compact|clear'],
    ['UserPromptSubmit', 'prompt', null],
    ['PostToolUse', 'post', null],
    ['Stop', 'stop', null]
];
// A heading "# <language>" in Hebrew or Arabic: someone already wrote language rules.
const LANGUAGE_HEADING = /^#{1,6}[ \t]*(\u05e9\u05e4\u05d4|\u0627\u0644\u0644\u063a\u0629)[ \t]*$/m;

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
function hookCommand(dir, mode, nodePath, lang) {
    const slash = (s) => s.replace(/\\/g, '/');
    return '"' + slash(nodePath) + '" "' + slash(path.join(dir, 'hooks', HOOK_FILE)) + '" ' + mode + (lang === 'ar' ? ' ar' : '');
}

function isOurs(hook) {
    return !!(hook && typeof hook.command === 'string' && /claude-rtl-hebrew\.(cjs|ps1)\b/.test(hook.command));
}

// Commands of other hooks that look like a Hebrew or Arabic setup of their own.
function foreignHebrewHooks(settings) {
    const found = [];
    const hooks = settings && settings.hooks;
    if (!hooks || typeof hooks !== 'object') return found;
    for (const event of Object.keys(hooks)) {
        for (const group of Array.isArray(hooks[event]) ? hooks[event] : []) {
            for (const h of (group && Array.isArray(group.hooks)) ? group.hooks : []) {
                if (h && typeof h.command === 'string' && /hebrew|arabic/i.test(h.command) && !isOurs(h)) found.push(h.command);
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

function addOurHooks(settings, dir, nodePath, lang) {
    if (!settings.hooks || typeof settings.hooks !== 'object' || Array.isArray(settings.hooks)) settings.hooks = {};
    for (const [event, mode, matcher] of EVENTS) {
        const group = {};
        if (matcher) group.matcher = matcher;
        group.hooks = [{ type: 'command', command: hookCommand(dir, mode, nodePath, lang), timeout: 15 }];
        if (!Array.isArray(settings.hooks[event])) settings.hooks[event] = [];
        settings.hooks[event].push(group);
    }
}

function detectIndent(text) {
    const m = /\n([ \t]+)"/.exec(text || '');
    return m ? m[1] : 2;
}

// Another output style file (not ours) that declares this name ("hebrew", "arabic").
function foreignStyle(stylesDir, name) {
    let names;
    try { names = fs.readdirSync(stylesDir); } catch (_) { return null; }
    for (const n of names) {
        if (STYLE_FILES.indexOf(n) >= 0 || !/\.md$/i.test(n)) continue;
        const text = readText(path.join(stylesDir, n)) || '';
        const fm = /^---\r?\n([\s\S]*?)\r?\n---/.exec(text);
        if (fm && new RegExp('^name:[ \\t]*["\']?' + name + '["\']?[ \\t]*$', 'im').test(fm[1])) return n;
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
        styleFiles: STYLE_FILES.map(f => path.join(dir, 'output-styles', f)),
        settings: path.join(dir, 'settings.json'),
        claudeMd: path.join(dir, 'CLAUDE.md')
    };
}

function install(dir, files, manifestFile, nodePath, langCode) {
    const lang = langOf(langCode);
    const L = LANGS[lang];
    const p = paths(path.resolve(dir));
    const styleFile = path.join(p.stylesDir, L.styleFile);
    if (typeof files[L.outputStyle] !== 'string' || typeof files[L.claudeMd] !== 'string') throw new Error('no ' + lang + ' texts in the files to install');
    const report = { action: 'install', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (typeof nodePath !== 'string' || !path.isAbsolute(nodePath)) throw new Error('the absolute path of node.exe is required');
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir].concat(p.styleFiles, [p.settings, p.claudeMd]));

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
        addOurHooks(settings, p.dir, nodePath, lang);
        report.hooks = 'installed';
    }
    // Values an earlier install of the other language set are ours to switch.
    if (mine.language && settings.language !== L.language && LANGUAGES.indexOf(settings.language) >= 0) delete settings.language;
    if (mine.outputStyle && settings.outputStyle !== L.styleName && STYLE_NAMES.indexOf(settings.outputStyle) >= 0) delete settings.outputStyle;
    if (settings.language === undefined) { settings.language = L.language; mine.language = true; report.language = 'set'; }
    else report.language = settings.language === L.language ? 'already' : 'kept';
    if (settings.outputStyle === undefined) { settings.outputStyle = L.styleName; mine.outputStyle = true; report.outputStyleSetting = 'set'; }
    else report.outputStyleSetting = settings.outputStyle === L.styleName ? 'already' : 'kept';
    if (JSON.stringify(settings) !== original) {
        const backup = p.settings + '.before-claude-rtl';
        if (settingsText !== null && !fs.existsSync(backup)) fs.writeFileSync(backup, settingsText, 'utf8');
        if (settingsText === null) mine.createdSettings = true;
        writeAtomic(p.settings, JSON.stringify(settings, null, detectIndent(settingsText)) + '\n', false);
    }

    // Output style
    for (const f of p.styleFiles) if (f !== styleFile) removeFile(f);   // the other language's
    const otherStyle = foreignStyle(p.stylesDir, L.styleName);
    if (otherStyle) {
        removeFile(styleFile);
        report.outputStyle = 'skipped';
        report.notes.push('An output style named "' + L.styleName + '" already exists (' + otherStyle + '); using it.');
    } else {
        writeAtomic(styleFile, files[L.outputStyle], false);
        report.outputStyle = 'installed';
    }

    // CLAUDE.md
    const crlf = mdText !== null && /\r\n/.test(mdText);
    const block = (MD_START + '\n' + files[L.claudeMd].replace(/\s+$/, '') + '\n' + MD_END + '\n');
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

    mine.lang = lang;
    all[key] = mine;
    saveManifest(manifestFile, all);
    return report;
}

function remove(dir, manifestFile) {
    const p = paths(path.resolve(dir));
    const report = { action: 'remove', dir: p.dir, hooks: '', outputStyle: '', claudeMd: '', language: '', outputStyleSetting: '', notes: [] };
    if (!fs.existsSync(p.dir)) { report.hooks = report.outputStyle = report.claudeMd = 'absent'; return report; }
    assertNoLinks([p.dir, p.hooksDir, p.hookFile, p.oldHookFile, p.stylesDir].concat(p.styleFiles, [p.settings, p.claudeMd]));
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
            if (mine.language && LANGUAGES.indexOf(settings.language) >= 0) { delete settings.language; report.language = 'removed'; }
            if (mine.outputStyle && STYLE_NAMES.indexOf(settings.outputStyle) >= 0) { delete settings.outputStyle; report.outputStyleSetting = 'removed'; }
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
    let styleRemoved = false;
    for (const f of p.styleFiles) if (removeFile(f)) styleRemoved = true;
    report.outputStyle = styleRemoved ? 'removed' : 'absent';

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

module.exports = { install, remove, hookCommand, foreignHebrewHooks, stripOurHooks, stripSection, MD_START, MD_END, HOOK_FILE, STYLE_FILE, LANGS };

if (require.main === module) {
    // Usage: node claude-code-hebrew.cjs install <claudeDir> <files.json> <manifest.json> <node.exe> [he|ar]
    //        node claude-code-hebrew.cjs remove  <claudeDir> <manifest.json>
    const [action, dir, a, b, c, d] = process.argv.slice(2);
    try {
        let report;
        if (action === 'install' && dir && a && b && c) report = install(dir, JSON.parse(fs.readFileSync(a, 'utf8')), b, c, d);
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
 "hook": "'use strict';\n// claude-rtl-hebrew.cjs -- Claude Code hook that keeps the text Claude shows the\n// user in Hebrew or Arabic (installed by the Claude RTL patch, option F / -ClaudeCodeHebrew).\n// Runs on the node.exe the patch itself uses; starts in a few hundredths of a\n// second, so it can run after every tool call.\n//\n// One script for four hook events; the first argument says which, the second\n// the language ('he', the default, or 'ar'):\n//   session  SessionStart      the Hebrew reminder (after a compaction, also a note\n//                              that the summary being English changes nothing)\n//   prompt   UserPromptSubmit  the reminder (plus a note when the message itself is\n//                              mostly English: a pasted text or another session's brief)\n//   post     PostToolUse       a warning quoting the last line Claude wrote if it was\n//                              English, otherwise a short reminder every 4th tool call\n//   stop     Stop              blocks a final answer written mostly in English and\n//                              asks for it again in Hebrew (once per turn, never a loop)\n//\n// Writes ASCII-only JSON, so no console code page can garble the Hebrew. Never\n// fails loudly: any error means no output and exit code 0.\n\nconst fs = require('fs');\nconst os = require('os');\nconst path = require('path');\n\nconst MIN_LATIN = 25;          // fewer Latin letters than this = not worth checking\nconst MAX_LATIN_SHARE = 0.5;   // Latin share of all letters above which the text counts as English\nconst REMIND_EVERY = 4;        // post: the routine reminder goes out on every Nth tool call\nconst TAIL_BYTES = 400000;\n\n// The texts per language; the second argument picks one ('he' when missing).\nconst TEXTS = {\n    he: {\n        reminder: '\u05d7\u05d5\u05d1\u05d4 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05ea \u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4: \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05d1\u05d9\u05df \u05d4\u05db\u05dc\u05d9\u05dd, ' +\n            '\u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05d4\u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05e9\u05de\u05d5\u05ea \u05e9\u05dc\u05d1\u05d9 \u05d4\u05de\u05e9\u05d9\u05de\u05d4, \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05d5\u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u2014 \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4, ' +\n            '\u05d2\u05dd \u05db\u05e9\u05d4\u05e4\u05dc\u05d8 \u05e9\u05dc \u05d4\u05db\u05dc\u05d9\u05dd \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.',\n        // A conversation that opens in English tends to stay English, reminders or not.\n        englishPrompt: '\u05e9\u05d9\u05dd \u05dc\u05d1: \u05d4\u05d4\u05d5\u05d3\u05e2\u05d4 \u05d4\u05d6\u05d5 \u05db\u05ea\u05d5\u05d1\u05d4 \u05d1\u05e8\u05d5\u05d1\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05db\u05e0\u05e8\u05d0\u05d4 \u05d4\u05e0\u05d7\u05d9\u05d4 \u05e9\u05db\u05ea\u05d1 \u05e1\u05e9\u05df \u05d0\u05d7\u05e8 \u05d0\u05d5 \u05d8\u05e7\u05e1\u05d8 \u05de\u05d5\u05d3\u05d1\u05e7. ' +\n            '\u05d6\u05d5 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05e2\u05e0\u05d5\u05ea \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea: \u05db\u05d1\u05e8 \u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05ea\u05db\u05ea\u05d5\u05d1, \u05d5\u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05d0\u05d7\u05e8\u05d9\u05d4, \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.',\n        // The summary a compaction writes is English.\n        compact: '\u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05e9\u05dc \u05d4\u05e9\u05d9\u05d7\u05d4 \u05e2\u05d3 \u05db\u05d4 \u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05db\u05d9 \u05db\u05da \u05e0\u05d5\u05e6\u05e8 \u05d1\u05d3\u05d7\u05d9\u05e1\u05d4. \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05de\u05e9\u05e0\u05d4 \u05d0\u05ea \u05e9\u05e4\u05ea \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea: ' +\n            '\u05d4\u05de\u05e9\u05da \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.',\n        post: '\u05ea\u05d6\u05db\u05d5\u05e8\u05ea: \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 (\u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea, \u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05ea\u05e9\u05d5\u05d1\u05d4 \u05e1\u05d5\u05e4\u05d9\u05ea) \u2014 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.',\n        postWarn: (line) => '\u05d0\u05d6\u05d4\u05e8\u05d4: \u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4 \u05e9\u05db\u05ea\u05d1\u05ea \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d9\u05e6\u05d0\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\"' + line +\n            '\"). \u05de\u05e2\u05db\u05e9\u05d9\u05d5 \u05db\u05ea\u05d5\u05d1 \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3.',\n        stop: (line) => '\u05d1\u05d3\u05d9\u05e7\u05ea \u05e9\u05e4\u05d4 \u05e0\u05db\u05e9\u05dc\u05d4: \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05e9\u05db\u05ea\u05d1\u05ea \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d9\u05e6\u05d0\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\"' + line +\n            '\"). \u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05d3\u05d5\u05e8\u05e9 \u05e9\u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05d2\u05dc\u05d5\u05d9 \u2014 \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d5\u05ea\u05e9\u05d5\u05d1\u05d4 \u05e1\u05d5\u05e4\u05d9\u05ea \u2014 \u05d9\u05d4\u05d9\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. ' +\n            '\u05db\u05ea\u05d5\u05d1 \u05e2\u05db\u05e9\u05d9\u05d5 \u05d0\u05ea \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05de\u05d7\u05d3\u05e9, \u05db\u05d5\u05dc\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea (\u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05db\u05de\u05d5 \u05e9\u05d4\u05dd), ' +\n            '\u05d1\u05dc\u05d9 \u05dc\u05d4\u05e8\u05d9\u05e5 \u05e9\u05d5\u05d1 \u05db\u05dc\u05d9\u05dd.'\n    },\n    ar: {\n        reminder: '\u064a\u062c\u0628 \u0623\u0646 \u062a\u0643\u062a\u0628 \u0628\u0627\u0644\u0644\u063a\u0629 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0643\u0644 \u0646\u0635 \u064a\u0631\u0627\u0647 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645: \u0627\u0644\u0625\u062c\u0627\u0628\u0627\u062a\u060c \u0648\u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645 \u0627\u0644\u0642\u0635\u064a\u0631\u0629 \u0628\u064a\u0646 \u0627\u0644\u0623\u062f\u0648\u0627\u062a\u060c ' +\n            '\u0648\u0623\u0648\u0635\u0627\u0641 \u0627\u0644\u0623\u0648\u0627\u0645\u0631\u060c \u0648\u0623\u0633\u0645\u0627\u0621 \u062e\u0637\u0648\u0627\u062a \u0627\u0644\u0645\u0647\u0645\u0629\u060c \u0648\u0645\u0631\u0628\u0639 \u0627\u0644\u0645\u0644\u062e\u0635\u060c \u0648\u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u2014 \u0645\u0646 \u0627\u0644\u0633\u0637\u0631 \u0627\u0644\u0623\u0648\u0644 \u062d\u062a\u0649 \u0627\u0644\u0623\u062e\u064a\u0631\u060c ' +\n            '\u062d\u062a\u0649 \u0639\u0646\u062f\u0645\u0627 \u062a\u0643\u0648\u0646 \u0645\u062e\u0631\u062c\u0627\u062a \u0627\u0644\u0623\u062f\u0648\u0627\u062a \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u062a\u0628\u0642\u0649 \u0627\u0644\u0634\u064a\u0641\u0631\u0629 \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631 \u0648\u0631\u0633\u0627\u0626\u0644 commit \u0648\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0645\u0644\u0641\u0627\u062a \u0648\u0627\u0644\u0645\u0639\u0631\u0651\u0641\u0627\u062a \u0628\u0644\u063a\u062a\u0647\u0627 \u0627\u0644\u0623\u0635\u0644\u064a\u0629.',\n        englishPrompt: '\u0627\u0646\u062a\u0628\u0647: \u0647\u0630\u0647 \u0627\u0644\u0631\u0633\u0627\u0644\u0629 \u0645\u0643\u062a\u0648\u0628\u0629 \u0641\u064a \u0645\u0639\u0638\u0645\u0647\u0627 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629\u060c \u0648\u063a\u0627\u0644\u0628\u064b\u0627 \u0647\u064a \u062a\u0639\u0644\u064a\u0645\u0627\u062a \u0643\u062a\u0628\u062a\u0647\u0627 \u062c\u0644\u0633\u0629 \u0623\u062e\u0631\u0649 \u0623\u0648 \u0646\u0635 \u0645\u0644\u0635\u0642. ' +\n            '\u0647\u0630\u0627 \u0644\u064a\u0633 \u0633\u0628\u0628\u064b\u0627 \u0644\u0644\u0631\u062f \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629: \u0645\u0646 \u0623\u0648\u0644 \u0633\u0637\u0631 \u062a\u0643\u062a\u0628\u0647 \u0648\u0643\u0644 \u0633\u0637\u0631 \u0628\u0639\u062f\u0647\u060c \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629.',\n        compact: '\u0645\u0644\u062e\u0635 \u0627\u0644\u0645\u062d\u0627\u062f\u062b\u0629 \u062d\u062a\u0649 \u0627\u0644\u0622\u0646 \u0645\u0643\u062a\u0648\u0628 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0644\u0623\u0646\u0647 \u0623\u064f\u0646\u0634\u0626 \u0647\u0643\u0630\u0627 \u0639\u0646\u062f \u0627\u0644\u0636\u063a\u0637. \u0647\u0630\u0627 \u0644\u0627 \u064a\u063a\u064a\u0651\u0631 \u0644\u063a\u0629 \u0627\u0644\u0625\u062c\u0627\u0628\u0627\u062a: ' +\n            '\u062a\u0627\u0628\u0639 \u0627\u0644\u0643\u062a\u0627\u0628\u0629 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629.',\n        post: '\u062a\u0630\u0643\u064a\u0631: \u0643\u0644 \u0646\u0635 \u064a\u0631\u0627\u0647 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645 (\u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645\u060c \u0623\u0648\u0635\u0627\u0641 \u0627\u0644\u0623\u0648\u0627\u0645\u0631\u060c \u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629) \u2014 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629.',\n        postWarn: (line) => '\u062a\u062d\u0630\u064a\u0631: \u0622\u062e\u0631 \u0633\u0637\u0631 \u0643\u062a\u0628\u062a\u0647 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u062e\u0631\u062c \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 (\"' + line +\n            '\"). \u0645\u0646 \u0627\u0644\u0622\u0646 \u0627\u0643\u062a\u0628 \u0643\u0644 \u0646\u0635 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0641\u0642\u0637.',\n        stop: (line) => '\u0641\u0634\u0644 \u0641\u062d\u0635 \u0627\u0644\u0644\u063a\u0629: \u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u0627\u0644\u062a\u064a \u0643\u062a\u0628\u062a\u0647\u0627 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u062e\u0631\u062c\u062a \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 (\"' + line +\n            '\"). \u064a\u0637\u0644\u0628 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0623\u0646 \u064a\u0643\u0648\u0646 \u0643\u0644 \u0646\u0635 \u0638\u0627\u0647\u0631 \u2014 \u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645 \u0648\u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u2014 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629. ' +\n            '\u0623\u0639\u062f \u0643\u062a\u0627\u0628\u0629 \u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u0627\u0644\u0622\u0646 \u0643\u0644\u0647\u0627 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 (\u062a\u0628\u0642\u0649 \u0627\u0644\u0634\u064a\u0641\u0631\u0629 \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631 \u0648\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0645\u0644\u0641\u0627\u062a \u0648\u0627\u0644\u0645\u0639\u0631\u0651\u0641\u0627\u062a \u0643\u0645\u0627 \u0647\u064a)\u060c ' +\n            '\u062f\u0648\u0646 \u062a\u0634\u063a\u064a\u0644 \u0627\u0644\u0623\u062f\u0648\u0627\u062a \u0645\u0631\u0629 \u0623\u062e\u0631\u0649.'\n    }\n};\n\nfunction textsFor(lang) {\n    return Object.prototype.hasOwnProperty.call(TEXTS, lang) ? TEXTS[lang] : TEXTS.he;\n}\n\nfunction clean(text) {\n    return text\n        .replace(/```[\\s\\S]*?```/g, ' ')          // code blocks\n        .replace(/`[^`]*`/g, ' ')                  // inline code\n        .replace(/\\]\\([^)]*\\)/g, ']')              // link targets\n        .replace(/https?:\\/\\/\\S+/g, ' ')           // URLs\n        .replace(/\\S*[\\/\\\\._:=#@$<>{}]\\S*/g, ' ')  // paths, files, identifiers\n        .replace(/\\b[A-Z0-9_]{2,}\\b/g, ' ');       // ALLCAPS / acronyms\n}\n\nfunction isEnglish(text) {\n    if (typeof text !== 'string' || !text) return false;\n    const t = clean(text);\n    // Hebrew and Arabic letters (Arabic, its supplement and presentation forms).\n    const own = (t.match(/[\\u0590-\\u05ff\\u0600-\\u06ff\\u0750-\\u077f\\ufb50-\\ufdff\\ufe70-\\ufeff]/g) || []).length;\n    const lat = (t.match(/[A-Za-z]/g) || []).length;\n    return lat >= MIN_LATIN && lat / Math.max(1, own + lat) > MAX_LATIN_SHARE;\n}\n\nfunction isRealUserMessage(content) {\n    if (typeof content === 'string') return true;\n    return Array.isArray(content) && content.some(b => b && b.type === 'text');\n}\n\n// The last text Claude wrote in the current turn, read from the end of the\n// transcript only (fast on huge transcripts), walking backwards until the\n// user's last real message.\nfunction lastAssistantText(file) {\n    if (typeof file !== 'string' || !file) return null;\n    let fd;\n    try { fd = fs.openSync(file, 'r'); } catch (_) { return null; }\n    let data, cut;\n    try {\n        const size = fs.fstatSync(fd).size;\n        const start = Math.max(0, size - TAIL_BYTES);\n        const buf = Buffer.alloc(size - start);\n        let read = 0;\n        while (read < buf.length) {\n            const n = fs.readSync(fd, buf, read, buf.length - read, start + read);\n            if (n <= 0) break;\n            read += n;\n        }\n        data = buf.subarray(0, read).toString('utf8');\n        cut = start > 0;\n    } finally { fs.closeSync(fd); }\n    const lines = data.split('\\n');\n    const first = cut ? 1 : 0;   // a cut first line is not JSON\n    for (let i = lines.length - 1; i >= first; i--) {\n        const line = lines[i];\n        if (!/\"type\"\\s*:\\s*\"(user|assistant)\"/.test(line)) continue;\n        let row;\n        try { row = JSON.parse(line); } catch (_) { continue; }\n        const content = row && row.message && row.message.content;\n        if (row.type === 'user') {\n            if (isRealUserMessage(content)) return null;\n        } else if (row.type === 'assistant' && Array.isArray(content)) {\n            const texts = content.filter(b => b && b.type === 'text' && typeof b.text === 'string' && b.text.trim());\n            if (texts.length) return texts[texts.length - 1].text;\n        }\n    }\n    return null;\n}\n\n// Tool calls per session, in a small file under %TEMP%. Returns the new count.\nfunction bumpCounter(sessionId) {\n    const sid = String(sessionId || '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 80) || 'default';\n    const dir = path.join(os.tmpdir(), 'claude-rtl-hebrew-hook');\n    const file = path.join(dir, sid + '.count');\n    let n = 0;\n    try { n = parseInt(fs.readFileSync(file, 'ascii').trim(), 10) || 0; } catch (_) { n = 0; }\n    n++;\n    try {\n        fs.mkdirSync(dir, { recursive: true });\n        fs.writeFileSync(file, String(n), 'ascii');\n    } catch (_) { }\n    return n;\n}\n\nfunction firstLine(text, max) {\n    return text.trim().split(/\\r?\\n/)[0].slice(0, max);\n}\n\nfunction asciiJson(value) {\n    return JSON.stringify(value).replace(/[\\u007f-\\uffff]/g, c => '\\\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'));\n}\n\n// Returns the hook's JSON output for this input, or null for none.\nfunction respond(mode, data, lang) {\n    const T = textsFor(lang);\n    if (mode === 'prompt' || mode === 'session') {\n        let msg = T.reminder;\n        if (mode === 'prompt' && isEnglish(data.prompt)) msg += ' ' + T.englishPrompt;\n        else if (mode === 'session' && data.source === 'compact') msg += ' ' + T.compact;\n        const hookEventName = mode === 'prompt' ? 'UserPromptSubmit' : 'SessionStart';\n        return { hookSpecificOutput: { hookEventName, additionalContext: msg } };\n    }\n    if (mode === 'post') {\n        let last = null;\n        try { last = lastAssistantText(data.transcript_path); } catch (_) { last = null; }\n        let msg;\n        if (last && isEnglish(last)) {\n            msg = T.postWarn(firstLine(last, 80));\n        } else if (bumpCounter(data.session_id) % REMIND_EVERY === 0) {\n            msg = T.post;\n        } else {\n            return null;\n        }\n        return { hookSpecificOutput: { hookEventName: 'PostToolUse', additionalContext: msg } };\n    }\n    // Stop: already blocked once in this turn -> let it end.\n    if (data.stop_hook_active) return null;\n    // Only the final answer: lines from mid-turn were already shown and are\n    // handled by the post mode.\n    let final = data.last_assistant_message;\n    if (!(typeof final === 'string' && final.trim())) {\n        try { final = lastAssistantText(data.transcript_path); } catch (_) { final = null; }\n    }\n    if (!final || !isEnglish(final)) return null;\n    return { decision: 'block', reason: T.stop(firstLine(final, 120)) };\n}\n\nmodule.exports = { respond, isEnglish, lastAssistantText };\n\nif (require.main === module) {\n    const mode = process.argv[2] || 'stop';\n    const chunks = [];\n    process.stdin.on('data', c => chunks.push(c));\n    process.stdin.on('error', () => {});\n    process.stdin.on('end', () => {\n        try {\n            const raw = Buffer.concat(chunks).toString('utf8').replace(/^\\ufeff/, '');\n            if (!raw.trim()) return;\n            const out = respond(mode, JSON.parse(raw) || {}, process.argv[3]);\n            if (out) process.stdout.write(asciiJson(out));\n        } catch (_) { }\n    });\n}\n",
 "outputStyle": "---\nname: hebrew\ndescription: \u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05dc\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05db\u05d5\u05dc\u05dc \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d5\u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea\nkeep-coding-instructions: true\n---\n\n# \u05e9\u05e4\u05d4: \u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3\n\n\u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 \u05e0\u05db\u05ea\u05d1 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d5\u05e8 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4:\n- \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea \u05d5\u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05d1\u05e1\u05d5\u05e3 \u05db\u05dc \u05ea\u05d5\u05e8.\n- \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05e9\u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05d1\u05d9\u05df \u05e7\u05e8\u05d9\u05d0\u05d5\u05ea \u05dc\u05db\u05dc\u05d9\u05dd \u2014 \u05d2\u05dd \u05d0\u05d7\u05e8\u05d9 \u05e4\u05dc\u05d8 \u05d0\u05e8\u05d5\u05da \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05de\u05db\u05dc\u05d9, \u05de\u05e7\u05d5\u05d1\u05e5 \u05d0\u05d5 \u05de\u05d3\u05e3 \u05d0\u05d9\u05e0\u05d8\u05e8\u05e0\u05d8.\n- \u05d4\u05ea\u05d9\u05d0\u05d5\u05e8 \u05d4\u05e7\u05e6\u05e8 \u05e9\u05dc \u05db\u05dc \u05e4\u05e7\u05d5\u05d3\u05d4, \u05e9\u05de\u05d5\u05ea \u05e9\u05dc\u05d1\u05d9 \u05d4\u05de\u05e9\u05d9\u05de\u05d4, \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd, \u05d4\u05e9\u05d0\u05dc\u05d5\u05ea \u05d5\u05d4\u05db\u05e4\u05ea\u05d5\u05e8\u05d9\u05dd.\n\n\u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8: \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd, \u05e0\u05ea\u05d9\u05d1\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05d8\u05db\u05e0\u05d9\u05d9\u05dd.\n\n\u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05e9\u05d0\u05ea\u05d4 \u05db\u05d5\u05ea\u05d1 \u05dc\u05de\u05e9\u05ea\u05de\u05e9, \u05d1\u05d3\u05d5\u05e7 \u05e9\u05d4\u05d9\u05d0 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. \u05e4\u05dc\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05de\u05d4\u05db\u05dc\u05d9\u05dd \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05e2\u05d1\u05d5\u05e8 \u05dc\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea.\n",
 "claudeMd": "# \u05e9\u05e4\u05d4\n\n\u05db\u05ea\u05d5\u05d1 \u05ea\u05de\u05d9\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05ea \u05db\u05dc \u05de\u05d4 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4:\n- \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05db\u05d5\u05dc\u05dc \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05d1\u05e1\u05d5\u05e3 \u05db\u05dc \u05ea\u05d5\u05e8.\n- \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea \u05d4\u05e7\u05e6\u05e8\u05d5\u05ea \u05e9\u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05d1\u05d9\u05df \u05e7\u05e8\u05d9\u05d0\u05d5\u05ea \u05dc\u05db\u05dc\u05d9\u05dd, \u05d1\u05d0\u05de\u05e6\u05e2 \u05d4\u05de\u05e9\u05d9\u05de\u05d4. \u05db\u05d0\u05df \u05d4\u05d2\u05dc\u05d9\u05e9\u05d4 \u05dc\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea\n  \u05d4\u05db\u05d9 \u05e0\u05e4\u05d5\u05e6\u05d4: \u05d4\u05df \u05e0\u05db\u05ea\u05d1\u05d5\u05ea \u05de\u05d9\u05d3 \u05d0\u05d7\u05e8\u05d9 \u05e4\u05dc\u05d8 \u05e9\u05dc \u05db\u05dc\u05d9\u05dd, \u05e7\u05d1\u05e6\u05d9\u05dd \u05d0\u05d5 \u05d3\u05e4\u05d9 \u05d0\u05d9\u05e0\u05d8\u05e8\u05e0\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e4\u05dc\u05d8 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea\n  \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e1\u05d9\u05d1\u05d4 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05e9\u05d5\u05e8\u05d4 \u05db\u05d6\u05d5, \u05d5\u05d3\u05d0 \u05e9\u05d4\u05d9\u05d0 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea.\n- \u05e9\u05de\u05d5\u05ea \u05d4\u05e9\u05dc\u05d1\u05d9\u05dd \u05d1\u05e8\u05e9\u05d9\u05de\u05ea \u05d4\u05de\u05e9\u05d9\u05de\u05d5\u05ea.\n- \u05d4\u05ea\u05d9\u05d0\u05d5\u05e8 \u05d4\u05e7\u05e6\u05e8 \u05e9\u05de\u05d5\u05e6\u05d2 \u05dc\u05db\u05dc \u05e4\u05e7\u05d5\u05d3\u05d4 (\u05d4\u05e9\u05d3\u05d4 description).\n- \u05ea\u05d9\u05d1\u05ea \u05d4\u05e1\u05d9\u05db\u05d5\u05dd \u05d1\u05e1\u05d5\u05e3 \u05d4\u05ea\u05d5\u05e8: \u05d4\u05e1\u05d9\u05db\u05d5\u05dd, \u05d4\u05e9\u05d0\u05dc\u05d4 \u05d5\u05ea\u05d5\u05d5\u05d9\u05d5\u05ea \u05d4\u05db\u05e4\u05ea\u05d5\u05e8\u05d9\u05dd.\n- \u05db\u05dc \u05e9\u05d0\u05dc\u05d4 \u05d0\u05d5 \u05d7\u05dc\u05d5\u05df \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e2\u05d5\u05e0\u05d4 \u05e2\u05dc\u05d9\u05d5 \u05d1\u05dc\u05d7\u05d9\u05e6\u05d4 \u05e2\u05dc \u05d0\u05e4\u05e9\u05e8\u05d5\u05ea.\n\n\u05d6\u05d4 \u05ea\u05e7\u05e3 \u05dc\u05db\u05dc \u05d0\u05d5\u05e8\u05da \u05d4\u05e1\u05e9\u05df, \u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05dc \u05db\u05dc \u05ea\u05d5\u05e8 \u05d5\u05e2\u05d3 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4, \u05d2\u05dd \u05d1\u05e1\u05e9\u05e0\u05d9\u05dd \u05d0\u05e8\u05d5\u05db\u05d9\u05dd, \u05d0\u05d7\u05e8\u05d9\n\u05d3\u05d7\u05d9\u05e1\u05ea \u05d4\u05e7\u05e9\u05e8 \u05d5\u05d0\u05d7\u05e8\u05d9 \u05d7\u05d9\u05d3\u05d5\u05e9 \u05e1\u05e9\u05df \u05e9\u05e0\u05e7\u05d8\u05e2. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea, \u05d4\u05d5\u05d3\u05e2\u05d5\u05ea commit, \u05e9\u05de\u05d5\u05ea \u05e7\u05d1\u05e6\u05d9\u05dd \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05d8\u05db\u05e0\u05d9\u05d9\u05dd\n\u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.\n\n## \u05d4\u05e0\u05d7\u05d9\u05d5\u05ea \u05dc\u05e1\u05e9\u05e0\u05d9\u05dd \u05d7\u05d3\u05e9\u05d9\u05dd\n\n\u05db\u05e9\u05d0\u05ea\u05d4 \u05e4\u05d5\u05ea\u05d7 \u05e1\u05e9\u05df \u05d7\u05d3\u05e9 (start_session, hand_off_to_session) \u05d0\u05d5 \u05de\u05e2\u05d1\u05d9\u05e8 \u05de\u05e9\u05d9\u05de\u05d4 \u05dc\u05e1\u05e9\u05df \u05d0\u05d7\u05e8\n(SendMessage), \u05e4\u05ea\u05d7 \u05d0\u05ea \u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05d1\u05e9\u05d5\u05e8\u05d4 \u05d4\u05d6\u05d5, \u05dc\u05e4\u05e0\u05d9 \u05db\u05dc \u05d3\u05d1\u05e8 \u05d0\u05d7\u05e8:\n\n\u05db\u05ea\u05d5\u05d1 \u05db\u05dc \u05d8\u05e7\u05e1\u05d8 \u05e9\u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05e8\u05d5\u05d0\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05e9\u05d5\u05e8\u05d5\u05ea \u05d4\u05ea\u05e7\u05d3\u05de\u05d5\u05ea, \u05ea\u05d9\u05d0\u05d5\u05e8\u05d9 \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05e1\u05d9\u05db\u05d5\u05dd. \u05e7\u05d5\u05d3, \u05e4\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05de\u05d6\u05d4\u05d9\u05dd \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05e9\u05e4\u05ea \u05d4\u05de\u05e7\u05d5\u05e8.\n\n\u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05d4\u05d9\u05d0 \u05d4\u05d4\u05d5\u05d3\u05e2\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4 \u05e9\u05d4\u05e1\u05e9\u05df \u05d4\u05d7\u05d3\u05e9 \u05e8\u05d5\u05d0\u05d4. \u05d0\u05dd \u05d4\u05d9\u05d0 \u05db\u05d5\u05dc\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05d4\u05d5\u05d0 \u05db\u05d5\u05ea\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05db\u05d1\u05e8\n\u05de\u05d4\u05e9\u05d5\u05e8\u05d4 \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4, \u05d5\u05de\u05de\u05e9\u05d9\u05da \u05db\u05da \u05d2\u05dd \u05de\u05d5\u05dc \u05ea\u05d6\u05db\u05d5\u05e8\u05d5\u05ea. \u05d0\u05ea \u05e9\u05d0\u05e8 \u05d4\u05d4\u05e0\u05d7\u05d9\u05d4 \u05de\u05d5\u05ea\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea.\n",
 "outputStyleAr": "---\nname: arabic\ndescription: \u0643\u0644 \u0627\u0644\u0646\u0635 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629\u060c \u0628\u0645\u0627 \u0641\u064a \u0630\u0644\u0643 \u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645 \u0648\u0623\u0648\u0635\u0627\u0641 \u0627\u0644\u0623\u0648\u0627\u0645\u0631\nkeep-coding-instructions: true\n---\n\n# \u0627\u0644\u0644\u063a\u0629: \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0641\u0642\u0637\n\n\u0643\u0644 \u0646\u0635 \u064a\u0631\u0627\u0647 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u064a\u064f\u0643\u062a\u0628 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629\u060c \u0645\u0646 \u0627\u0644\u0633\u0637\u0631 \u0627\u0644\u0623\u0648\u0644 \u0641\u064a \u0627\u0644\u062f\u0648\u0631 \u062d\u062a\u0649 \u0627\u0644\u0623\u062e\u064a\u0631:\n- \u0627\u0644\u0625\u062c\u0627\u0628\u0627\u062a \u0648\u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u0641\u064a \u0646\u0647\u0627\u064a\u0629 \u0643\u0644 \u062f\u0648\u0631.\n- \u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645 \u0627\u0644\u0642\u0635\u064a\u0631\u0629 \u0627\u0644\u062a\u064a \u062a\u064f\u0643\u062a\u0628 \u0628\u064a\u0646 \u0627\u0633\u062a\u062f\u0639\u0627\u0621\u0627\u062a \u0627\u0644\u0623\u062f\u0648\u0627\u062a \u2014 \u062d\u062a\u0649 \u0628\u0639\u062f \u0645\u062e\u0631\u062c\u0627\u062a \u0637\u0648\u064a\u0644\u0629 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0645\u0646 \u0623\u062f\u0627\u0629 \u0623\u0648 \u0645\u0644\u0641 \u0623\u0648 \u0635\u0641\u062d\u0629 \u0648\u064a\u0628.\n- \u0627\u0644\u0648\u0635\u0641 \u0627\u0644\u0642\u0635\u064a\u0631 \u0644\u0643\u0644 \u0623\u0645\u0631\u060c \u0648\u0623\u0633\u0645\u0627\u0621 \u062e\u0637\u0648\u0627\u062a \u0627\u0644\u0645\u0647\u0645\u0629\u060c \u0648\u0645\u0631\u0628\u0639 \u0627\u0644\u0645\u0644\u062e\u0635\u060c \u0648\u0627\u0644\u0623\u0633\u0626\u0644\u0629 \u0648\u0627\u0644\u0623\u0632\u0631\u0627\u0631.\n\n\u062a\u0628\u0642\u0649 \u0628\u0644\u063a\u062a\u0647\u0627 \u0627\u0644\u0623\u0635\u0644\u064a\u0629: \u0627\u0644\u0634\u064a\u0641\u0631\u0629\u060c \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631\u060c \u0648\u0631\u0633\u0627\u0626\u0644 commit\u060c \u0648\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0645\u0644\u0641\u0627\u062a\u060c \u0648\u0627\u0644\u0645\u0633\u0627\u0631\u0627\u062a\u060c \u0648\u0627\u0644\u0645\u0639\u0631\u0651\u0641\u0627\u062a \u0627\u0644\u062a\u0642\u0646\u064a\u0629.\n\n\u0642\u0628\u0644 \u0643\u0644 \u0633\u0637\u0631 \u062a\u0643\u062a\u0628\u0647 \u0644\u0644\u0645\u0633\u062a\u062e\u062f\u0645\u060c \u062a\u062d\u0642\u0642 \u0645\u0646 \u0623\u0646\u0647 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629. \u0627\u0644\u0645\u062e\u0631\u062c\u0627\u062a \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0645\u0646 \u0627\u0644\u0623\u062f\u0648\u0627\u062a \u0644\u064a\u0633\u062a \u0633\u0628\u0628\u064b\u0627 \u0644\u0644\u0627\u0646\u062a\u0642\u0627\u0644 \u0625\u0644\u0649 \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629.\n",
 "claudeMdAr": "# \u0627\u0644\u0644\u063a\u0629\n\n\u0627\u0643\u062a\u0628 \u062f\u0627\u0626\u0645\u064b\u0627 \u0628\u0627\u0644\u0644\u063a\u0629 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0643\u0644 \u0645\u0627 \u064a\u0631\u0627\u0647 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645:\n- \u0627\u0644\u0625\u062c\u0627\u0628\u0627\u062a\u060c \u0628\u0645\u0627 \u0641\u064a\u0647\u0627 \u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u0641\u064a \u0646\u0647\u0627\u064a\u0629 \u0643\u0644 \u062f\u0648\u0631.\n- \u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645 \u0627\u0644\u0642\u0635\u064a\u0631\u0629 \u0627\u0644\u062a\u064a \u062a\u064f\u0643\u062a\u0628 \u0628\u064a\u0646 \u0627\u0633\u062a\u062f\u0639\u0627\u0621\u0627\u062a \u0627\u0644\u0623\u062f\u0648\u0627\u062a \u0641\u064a \u0645\u0646\u062a\u0635\u0641 \u0627\u0644\u0645\u0647\u0645\u0629. \u0647\u0646\u0627 \u064a\u062d\u062f\u062b \u0627\u0644\u0627\u0646\u0632\u0644\u0627\u0642\n  \u0625\u0644\u0649 \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0623\u0643\u062b\u0631 \u0645\u0646 \u0623\u064a \u0645\u0643\u0627\u0646 \u0622\u062e\u0631: \u0641\u0647\u064a \u062a\u064f\u0643\u062a\u0628 \u0645\u0628\u0627\u0634\u0631\u0629 \u0628\u0639\u062f \u0645\u062e\u0631\u062c\u0627\u062a \u0623\u062f\u0648\u0627\u062a \u0623\u0648 \u0645\u0644\u0641\u0627\u062a \u0623\u0648 \u0635\u0641\u062d\u0627\u062a \u0648\u064a\u0628\n  \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u0627\u0644\u0645\u062e\u0631\u062c\u0627\u062a \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0644\u064a\u0633\u062a \u0633\u0628\u0628\u064b\u0627 \u0644\u0644\u0643\u062a\u0627\u0628\u0629 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u0642\u0628\u0644 \u0643\u0644 \u0633\u0637\u0631 \u0643\u0647\u0630\u0627\u060c \u062a\u0623\u0643\u062f \u0623\u0646\u0647 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629.\n- \u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u062e\u0637\u0648\u0627\u062a \u0641\u064a \u0642\u0627\u0626\u0645\u0629 \u0627\u0644\u0645\u0647\u0627\u0645.\n- \u0627\u0644\u0648\u0635\u0641 \u0627\u0644\u0642\u0635\u064a\u0631 \u0627\u0644\u0630\u064a \u064a\u0638\u0647\u0631 \u0644\u0643\u0644 \u0623\u0645\u0631 (\u0627\u0644\u062d\u0642\u0644 description).\n- \u0645\u0631\u0628\u0639 \u0627\u0644\u0645\u0644\u062e\u0635 \u0641\u064a \u0646\u0647\u0627\u064a\u0629 \u0627\u0644\u062f\u0648\u0631: \u0627\u0644\u0645\u0644\u062e\u0635 \u0648\u0627\u0644\u0633\u0624\u0627\u0644 \u0648\u062a\u0633\u0645\u064a\u0627\u062a \u0627\u0644\u0623\u0632\u0631\u0627\u0631.\n- \u0643\u0644 \u0633\u0624\u0627\u0644 \u0623\u0648 \u0646\u0627\u0641\u0630\u0629 \u064a\u062c\u064a\u0628 \u0639\u0646\u0647\u0627 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0628\u0627\u0644\u0646\u0642\u0631 \u0639\u0644\u0649 \u062e\u064a\u0627\u0631.\n\n\u0647\u0630\u0627 \u0633\u0627\u0631\u064a \u0627\u0644\u0645\u0641\u0639\u0648\u0644 \u0637\u0648\u0627\u0644 \u0627\u0644\u062c\u0644\u0633\u0629\u060c \u0645\u0646 \u0627\u0644\u0633\u0637\u0631 \u0627\u0644\u0623\u0648\u0644 \u0641\u064a \u0643\u0644 \u062f\u0648\u0631 \u062d\u062a\u0649 \u0627\u0644\u0623\u062e\u064a\u0631\u060c \u062d\u062a\u0649 \u0641\u064a \u0627\u0644\u062c\u0644\u0633\u0627\u062a \u0627\u0644\u0637\u0648\u064a\u0644\u0629\u060c \u0648\u0628\u0639\u062f\n\u0636\u063a\u0637 \u0627\u0644\u0633\u064a\u0627\u0642\u060c \u0648\u0628\u0639\u062f \u0627\u0633\u062a\u0626\u0646\u0627\u0641 \u062c\u0644\u0633\u0629 \u0627\u0646\u0642\u0637\u0639\u062a. \u062a\u0628\u0642\u0649 \u0627\u0644\u0634\u064a\u0641\u0631\u0629 \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631 \u0648\u0631\u0633\u0627\u0626\u0644 commit \u0648\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0645\u0644\u0641\u0627\u062a \u0648\u0627\u0644\u0645\u0639\u0631\u0651\u0641\u0627\u062a\n\u0627\u0644\u062a\u0642\u0646\u064a\u0629 \u0628\u0644\u063a\u062a\u0647\u0627 \u0627\u0644\u0623\u0635\u0644\u064a\u0629.\n\n## \u062a\u0639\u0644\u064a\u0645\u0627\u062a \u0644\u0644\u062c\u0644\u0633\u0627\u062a \u0627\u0644\u062c\u062f\u064a\u062f\u0629\n\n\u0639\u0646\u062f\u0645\u0627 \u062a\u0641\u062a\u062d \u062c\u0644\u0633\u0629 \u062c\u062f\u064a\u062f\u0629 (start_session\u060c hand_off_to_session) \u0623\u0648 \u062a\u0646\u0642\u0644 \u0645\u0647\u0645\u0629 \u0625\u0644\u0649 \u062c\u0644\u0633\u0629 \u0623\u062e\u0631\u0649\n(SendMessage)\u060c \u0627\u0628\u062f\u0623 \u0627\u0644\u062a\u0639\u0644\u064a\u0645\u0627\u062a \u0628\u0647\u0630\u0627 \u0627\u0644\u0633\u0637\u0631 \u0642\u0628\u0644 \u0623\u064a \u0634\u064a\u0621 \u0622\u062e\u0631:\n\n\u0627\u0643\u062a\u0628 \u0643\u0644 \u0646\u0635 \u064a\u0631\u0627\u0647 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629: \u0627\u0644\u0625\u062c\u0627\u0628\u0627\u062a\u060c \u0648\u0623\u0633\u0637\u0631 \u0627\u0644\u062a\u0642\u062f\u0645\u060c \u0648\u0623\u0648\u0635\u0627\u0641 \u0627\u0644\u0623\u0648\u0627\u0645\u0631\u060c \u0648\u0627\u0644\u0645\u0644\u062e\u0635. \u062a\u0628\u0642\u0649 \u0627\u0644\u0634\u064a\u0641\u0631\u0629 \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631 \u0648\u0627\u0644\u0645\u0639\u0631\u0651\u0641\u0627\u062a \u0628\u0644\u063a\u062a\u0647\u0627 \u0627\u0644\u0623\u0635\u0644\u064a\u0629.\n\n\u0627\u0644\u062a\u0639\u0644\u064a\u0645\u0627\u062a \u0647\u064a \u0623\u0648\u0644 \u0631\u0633\u0627\u0644\u0629 \u062a\u0631\u0627\u0647\u0627 \u0627\u0644\u062c\u0644\u0633\u0629 \u0627\u0644\u062c\u062f\u064a\u062f\u0629. \u0625\u0630\u0627 \u0643\u0627\u0646\u062a \u0643\u0644\u0647\u0627 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629\u060c \u0641\u0633\u062a\u0643\u062a\u0628 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0645\u0646\n\u0627\u0644\u0633\u0637\u0631 \u0627\u0644\u0623\u0648\u0644\u060c \u0648\u062a\u0633\u062a\u0645\u0631 \u0641\u064a \u0630\u0644\u0643 \u062d\u062a\u0649 \u0645\u0639 \u0627\u0644\u062a\u0630\u0643\u064a\u0631\u0627\u062a. \u064a\u0645\u0643\u0646 \u0643\u062a\u0627\u0628\u0629 \u0628\u0642\u064a\u0629 \u0627\u0644\u062a\u0639\u0644\u064a\u0645\u0627\u062a \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629.\n"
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
$script:CustomFontNameRe   = '^[A-Za-z0-9][A-Za-z0-9 ._\-]{0,62}$'
# The scope is spliced into the payload too, so it gets the same whitelisting.
$script:CustomFontScopeRe  = '^(all|arabic|hebrew)$'
$script:CustomFontScopeDesc = @{ all = 'all text'; arabic = 'Arabic/Persian text only'; hebrew = 'Hebrew text only' }
# Where the font is switched on (spliced into the payload, so whitelisted too):
# 'everywhere' = always, over Claude's own font choice; 'settings' = only while
# Claude's Settings > Appearance > Interface font is "System".
$script:CustomFontPlacementRe = '^(everywhere|settings)$'
$script:CustomFontPlacementDesc = @{ everywhere = 'always on'; settings = 'on via Claude Settings > Interface font > System' }

function Get-CustomFontConfig {
    # Persisted config: line 1 = family name, line 2 = scope, line 3 = placement
    # (missing in older files = 'everywhere'). The v1 file (arabic-font.txt, name
    # only, implicit arabic scope) is migrated on read.
    if (-not (Test-Path $script:CustomFontFile) -and (Test-Path $script:CustomFontLegacy)) {
        try {
            $legacy = ([System.IO.File]::ReadAllText($script:CustomFontLegacy)).Trim()
            if ($legacy -match $script:CustomFontNameRe) { Save-CustomFontConfig $legacy 'arabic' }
            Remove-Item -LiteralPath $script:CustomFontLegacy -Force -ErrorAction SilentlyContinue
        } catch { }
    }
    $cfg = @{ Name = ''; Scope = ''; Placement = 'everywhere' }
    if (Test-Path $script:CustomFontFile) {
        try {
            $lines = @([System.IO.File]::ReadAllLines($script:CustomFontFile))
            if ($lines.Count -ge 1 -and $lines[0].Trim() -match $script:CustomFontNameRe)  { $cfg.Name  = $lines[0].Trim() }
            if ($lines.Count -ge 2 -and $lines[1].Trim() -imatch $script:CustomFontScopeRe) { $cfg.Scope = $lines[1].Trim().ToLowerInvariant() }
            if ($lines.Count -ge 3 -and $lines[2].Trim() -imatch $script:CustomFontPlacementRe) { $cfg.Placement = $lines[2].Trim().ToLowerInvariant() }
            if (-not $cfg.Name) { Write-Warn "Persisted custom-font config is invalid; ignoring it." }
        } catch { }
    }
    return $cfg
}

function Save-CustomFontConfig([string]$name, [string]$scope, [string]$placement = 'everywhere') {
    if ($placement -notmatch $script:CustomFontPlacementRe) { $placement = 'everywhere' }
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:CustomFontFile, "$name`n$scope`n$placement", [System.Text.UTF8Encoding]::new($false))
}

# Resolves the custom font for this run: explicit -CustomFont/-CustomFontScope/
# -CustomFontPlacement beat values staged in HKCU by a pre-elevation invocation,
# which beat the per-machine config persisted in the protected state dir (what
# keeps the choice across auto re-patches after Claude updates). 'none' clears the
# persisted config. Returns @{ Name; Scope; Placement } with Name = '' when the
# feature is off. Every source -- including the persisted file -- is validated
# before use.
function Resolve-CustomFont {
    $name  = $script:CustomFont
    $scope = $script:CustomFontScope
    $place = $script:CustomFontPlacement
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
    if (-not $place) {
        try {
            $place = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'CustomFontPlacementPending' -ErrorAction Stop).CustomFontPlacementPending
        } catch { $place = $null }
    }
    # Consume the stage unconditionally so a stale (or hostile) HKCU value can't
    # flip a later auto re-patch run.
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'CustomFontPending', 'CustomFontScopePending', 'CustomFontPlacementPending' -ErrorAction SilentlyContinue

    if ($scope) {
        if ($scope -imatch $script:CustomFontScopeRe) { $scope = $scope.ToLowerInvariant() }
        else {
            Write-Warn "Ignoring font scope '$scope': must be 'all', 'arabic' or 'hebrew'."
            $scope = $null
        }
    }
    if ($place) {
        if ($place -imatch $script:CustomFontPlacementRe) { $place = $place.ToLowerInvariant() }
        else {
            Write-Warn "Ignoring font placement '$place': must be 'everywhere' or 'settings'."
            $place = $null
        }
    }

    $saved = Get-CustomFontConfig

    if ($name) {
        if ($name -ieq 'none') {
            Remove-Item -LiteralPath $script:CustomFontFile -Force -ErrorAction SilentlyContinue
            Write-Log "Custom font disabled ('none'); persisted config cleared."
            return @{ Name = ''; Scope = 'arabic'; Placement = 'everywhere' }
        }
        if ($name -notmatch $script:CustomFontNameRe) {
            Write-Warn "Ignoring custom font '$name' ($src): only letters, digits, spaces, hyphens, dots and underscores are allowed (max 63 chars)."
            $name = $null
        }
    }

    $isNew = [bool]$name -or [bool]$scope -or [bool]$place
    if (-not $name)  { $name  = $saved.Name }
    if (-not $scope) { $scope = if ($saved.Scope) { $saved.Scope } else { 'arabic' } }
    if (-not $place) { $place = $saved.Placement }
    if (-not $name)  { return @{ Name = ''; Scope = $scope; Placement = $place } }

    if ($isNew) {
        try {
            Save-CustomFontConfig $name $scope $place
            Write-Log "Custom font '$name' (scope: $scope, placement: $place, $src) persisted for future re-patches."
        } catch {
            Write-Warn "Could not persist the custom font choice: $($_.Exception.Message)"
        }
    }
    return @{ Name = $name; Scope = $scope; Placement = $place }
}

# Interactive menu flow for the same setting (no flag or env var needed): shows the
# current choice, validates and persists a new one, and offers to re-apply the
# patch immediately (the font only takes effect at injection time).
function Set-CustomFontMenu {
    Write-Host "`n--- Custom Text Font (optional) ---" -ForegroundColor Cyan
    $cfg = Get-CustomFontConfig
    if ($cfg.Name) {
        $curScope = if ($cfg.Scope) { $cfg.Scope } else { 'arabic' }
        Write-Host "Current: $($cfg.Name)  (applies to: $($script:CustomFontScopeDesc[$curScope]); $($script:CustomFontPlacementDesc[$cfg.Placement]))" -ForegroundColor Green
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
            Write-Warn "Invalid name: only letters, digits, spaces, hyphens, dots and underscores are allowed (max 63 chars). Try again."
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

    Write-Host ""
    Write-Host "How is the font switched on?"
    Write-Host "  1. Always on (over Claude's own font setting)"
    Write-Host "  2. From Claude's own Settings: Appearance > Interface font > System"
    Write-Host "     (shown there as 'System $([char]0x00B7) $answer'; pick 'Match interface' under"
    Write-Host "     Response font to use it in replies too; any other choice turns it off)"
    $defPlace = if ($cfg.Placement -eq 'settings') { '2' } else { '1' }
    $place = $null
    while (-not $place) {
        $pick = Read-Host "Placement (1/2) [Enter = $defPlace]"
        if (-not $pick) { $pick = $defPlace }
        $place = switch ($pick.Trim()) {
            '1' { 'everywhere' } '2' { 'settings' }
            default { $null }
        }
        if (-not $place) { Write-Warn "Please answer 1 or 2." }
    }

    try {
        Save-CustomFontConfig $answer $scope $place
        Write-Success "Saved: $answer ($($script:CustomFontScopeDesc[$scope]); $($script:CustomFontPlacementDesc[$place]))"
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

# 'auto' switches the interface once per activation: the page remembers the ID it has
# already served, so turning the option off and on again switches once more, while an
# automatic re-patch (same ID) does not. '1' is what versions without an ID stored.
function Get-HebrewUiApplyId {
    try {
        $id = [System.IO.File]::ReadAllText([System.IO.Path]::ChangeExtension($script:HebrewUiFile, '.id')).Trim()
        if ($id -match '^\d{1,20}$') { return $id }
    } catch { }
    return '1'
}

function Save-HebrewUiConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    if ($state -eq 'auto' -and (Get-HebrewUiConfig) -ne 'auto') {
        [System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($script:HebrewUiFile, '.id'), "$([DateTime]::UtcNow.Ticks)")
    }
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
    if ((Get-AssistLanguage) -eq 'ar') {
        Write-Host "Language: Arabic (follows the patcher window; -AssistLanguage he|ar|auto)" -ForegroundColor Cyan
    }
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
        Write-Warn "Option C (window layout left-to-right) is on: the text will be in Hebrew, but the"
        Write-Warn "sidebar stays on the left. For a fully right-to-left interface, turn C off."
    }
}

# LANGUAGE OF OPTIONS E AND F
# -----------------------------------------------------------------------------
# The interface (E) and Claude Code (F) options unlock Hebrew or Arabic. Claude has
# a full official catalog for both, and its server refuses both as an account
# language, so they work the same way. State: 'auto' (the default), 'he' or 'ar'.
# 'auto' follows the patcher window: Arabic when the window language is Arabic
# (chosen, or Arabic Windows with no choice), else Hebrew, as it always was.
# The effective language of the last patch is kept next to it (.last); a change
# makes the 'auto' interface switch once to the new language.
$script:AssistLanguageFile = Join-Path $global:RtlStateDir 'assist-language.txt'

function ConvertTo-AssistLanguage([string]$val) {
    if (-not $val) { return $null }
    switch ($val.Trim().ToLowerInvariant()) {
        { $_ -in 'he', 'hebrew', 'iw' } { return 'he' }
        { $_ -in 'ar', 'arabic' } { return 'ar' }
        { $_ -in 'auto', 'default' } { return 'auto' }
    }
    return $null
}

function Get-AssistLanguageConfig {
    try {
        $v = ConvertTo-AssistLanguage ([System.IO.File]::ReadAllText($script:AssistLanguageFile))
        if ($v) { return $v }
    } catch { }
    return 'auto'
}

function Save-AssistLanguageConfig([string]$state) {
    if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
    [System.IO.File]::WriteAllText($script:AssistLanguageFile, $state, [System.Text.UTF8Encoding]::new($false))
}

# 'he' or 'ar': the language options E and F use now.
function Get-AssistLanguage {
    $cfg = Get-AssistLanguageConfig
    if ($cfg -ne 'auto') { return $cfg }
    try { if ((Get-BannerLanguage) -eq 'ar') { return 'ar' } } catch { }
    return 'he'
}

# -Apply: for the patch itself, which also notes the language it used (see .last).
function Resolve-AssistLanguage([switch]$Apply) {
    $val = $script:AssistLanguage
    if (-not $val) {
        try {
            $val = (Get-ItemProperty -Path $script:CustomFontStageKey -Name 'AssistLanguagePending' -ErrorAction Stop).AssistLanguagePending
        } catch { $val = $null }
    }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'AssistLanguagePending' -ErrorAction SilentlyContinue
    if ($val) {
        $state = ConvertTo-AssistLanguage $val
        if ($state) {
            Save-AssistLanguageConfig $state
            Write-Log "Language of options E and F set to '$state' and persisted for future re-patches."
        } else {
            Write-Warn "Ignoring -AssistLanguage '$val': must be he, ar or auto."
        }
    }
    $lang = Get-AssistLanguage
    if (-not $Apply) { return $lang }
    # The Hebrew interface in 'auto' switches once per activation (its apply ID);
    # a new language is a new activation, so the interface switches to it once.
    $lastFile = [System.IO.Path]::ChangeExtension($script:AssistLanguageFile, '.last')
    $last = 'he'   # every install before this choice was Hebrew
    try { $last = [System.IO.File]::ReadAllText($lastFile).Trim() } catch { }
    if ($last -ne $lang) {
        if ((Get-HebrewUiConfig) -eq 'auto') {
            [System.IO.File]::WriteAllText([System.IO.Path]::ChangeExtension($script:HebrewUiFile, '.id'), "$([DateTime]::UtcNow.Ticks)")
        }
        try {
            if (-not (Test-Path $global:RtlStateDir)) { New-Item -ItemType Directory -Path $global:RtlStateDir -Force | Out-Null }
            [System.IO.File]::WriteAllText($lastFile, $lang)
        } catch { }
    }
    return $lang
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
function Sync-ClaudeCodeHebrew([string]$State, [string]$Language = 'he') {
    if ($Language -ne 'ar') { $Language = 'he' }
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
            $out = @(& $node $helper install $dir $filesJson $script:ClaudeCodeHebrewManifest $node $Language)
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

# Elevate via UAC. Auto mode opens the patcher window (or pauses at the end in the
# console) so the log is readable.
# -Command rather than -File: the console can then say what it is waiting for before
# PowerShell loads patch.ps1, which is when Windows scans the file (the slow part).
$quotedFile = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($tmpFile)
$launch = "Write-Host ''; Write-Host '  Opening the patcher window, please wait...' -ForegroundColor Cyan; Write-Host '  The first time can take up to half a minute, while Windows checks the file.' -ForegroundColor Gray; & '$quotedFile' -Auto -TrustedPubKey '$pubB64'"
Start-Process -FilePath "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
    -Verb RunAs `
    -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$launch`""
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

function Wait-Until([scriptblock]$Condition, [double]$TimeoutSeconds) {
    <#
    .SYNOPSIS
        Polls $Condition until it is true; returns $false on timeout. Short polls instead
        of fixed sleeps: most waits here are over within a fraction of a second.
    #>
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not (& $Condition)) {
        if ($clock.Elapsed.TotalSeconds -ge $TimeoutSeconds) { return $false }
        Start-Sleep -Milliseconds 100
    }
    return $true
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
        $null = Wait-Until -TimeoutSeconds 10 -Condition {
            $state = (Get-Service -Name $wmiSvc.Name -ErrorAction SilentlyContinue).Status
            $state -eq 'Stopped' -or -not $state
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

    # A killed process keeps its files open until it is really gone. One that outlives
    # this wait is still caught by the file lock checks before anything is written.
    if ($procs) {
        $ids = @($procs | ForEach-Object { $_.Id })
        $null = Wait-Until -TimeoutSeconds 10 -Condition {
            -not (Get-Process -Id $ids -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'claude' })
        }
    }
    $svcGone = { -not (Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue) }
    if (-not (Wait-Until -TimeoutSeconds 2 -Condition $svcGone)) {
        Write-Warn "cowork-svc still running after kill! Waiting 5 more seconds..."
        Stop-Process -Name "cowork-svc" -Force -ErrorAction SilentlyContinue
        $null = Wait-Until -TimeoutSeconds 5 -Condition $svcGone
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
    $unlocked = -not (Test-FileLock $Path $Access)
    if (-not $unlocked) {
        Write-Log "Waiting for file lock release: $(Split-Path $Path -Leaf)..."
        $unlocked = Wait-Until -TimeoutSeconds $TimeoutSeconds -Condition { -not (Test-FileLock $Path $Access) }
    }
    if ($unlocked) {
        Write-Log "File unlocked: $(Split-Path $Path -Leaf)"
        return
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
        $unlocked = -not (Test-FileLock $t 'Write')
        if (-not $unlocked) {
            Write-Log "Preflight waiting on $(Split-Path $t -Leaf)..."
            $unlocked = Wait-Until -TimeoutSeconds $TimeoutSeconds -Condition { -not (Test-FileLock $t 'Write') }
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
            $null = Wait-Until -TimeoutSeconds 10 -Condition {
                (Get-Service -Name $svcName -ErrorAction SilentlyContinue).Status -eq 'Stopped'
            }
        }

        Stop-Process -Name "cowork-svc" -Force -ErrorAction SilentlyContinue
        $null = Wait-Until -TimeoutSeconds 5 -Condition {
            -not (Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue)
        }

        Write-Log "Starting service: $svcName"
        Try {
            Start-Service -Name $svcName -ErrorAction Stop
            
            # Wait up to 15 seconds for Running state
            $timeout = 15
            $Started = Wait-Until -TimeoutSeconds $timeout -Condition { (Get-Service -Name $svcName).Status -eq 'Running' }
            if ($Started) {
                Write-Success "Service '$svcName' is running (fresh binary loaded)."
            } else {
                $status = (Get-Service -Name $svcName).Status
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

# -NoticeOnly: Claude is in use, so nothing is closed. The verified patch.ps1 opens
# the normal window, not focused, saying a new version is waiting; the user applies
# it from there or it is applied at Claude's next start.
function Invoke-AutoPatch($newVer, $exePath, [switch]$NoticeOnly) {
    # Throttle: skip if we acted in the last 90s (avoids loops on Electron startup).
    # Also honors a pause after repeated failures (a future time in the file).
    if (Test-Path $lastActionFile) {
        try {
            $last = [DateTime]::Parse((Get-Content $lastActionFile -Raw))
            if (((Get-Date) - $last).TotalSeconds -lt 90) {
                Write-WLog "Throttled (last action $([int]((Get-Date)-$last).TotalSeconds)s ago)"
                return
            }
        } catch {}
    }
    # A notice is not an action: it must not throttle the re-patch at Claude's next start.
    if (-not $NoticeOnly) { (Get-Date).ToString('o') | Set-Content $lastActionFile -Encoding UTF8 }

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

    if ($NoticeOnly) {
        # Nothing is closed. A hidden console (patch.ps1 exits if its window can't
        # open), the window itself opens without taking the focus.
        try {
            Show-Toast "Claude updated to v$newVer" "The RTL patch isn't applied yet. The patcher window is open: apply it when it suits you, or it is applied the next time Claude starts."
            $env:CLAUDE_RTL_TRUSTED_PUBKEY = $pinned.PubB64
            $env:CLAUDE_RTL_UPDATE_NOTICE = "$newVer"
            $quotedFile = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($tmpFile)
            Start-Process -FilePath "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden `
                -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"& '$quotedFile'`"" | Out-Null
            Write-WLog "Opened the patcher window for v$newVer (file=$tmpFile); Claude left running."
        } catch {
            Write-WLog "Failed to open the patcher window: $($_.Exception.Message)"
        } finally {
            Remove-Item Env:CLAUDE_RTL_UPDATE_NOTICE -ErrorAction SilentlyContinue
            Remove-Item Env:CLAUDE_RTL_TRUSTED_PUBKEY -ErrorAction SilentlyContinue
        }
        return
    }

    # An unelevated watcher (#34) must NOT kill Claude before elevation: the re-patch
    # pauses on a UAC prompt, which without approval leaves a kill-relaunch loop.
    # Elevated watchers keep the snappy kill-first behavior.
    $watcherIsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($watcherIsAdmin) {
        Show-Toast "Claude updated to v$newVer" "Applying the patch again. The patcher window will open and show the progress."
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
        # -Command rather than -File: the console can then say what it is waiting for before
        # PowerShell loads patch.ps1, which is when Windows scans the file (the slow part).
        $quotedFile = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($tmpFile)
        $launch = "Write-Host ''; Write-Host '  Opening the patcher window, please wait...' -ForegroundColor Cyan; Write-Host '  The first time can take up to half a minute, while Windows checks the file.' -ForegroundColor Gray; & '$quotedFile' -Auto"
        Start-Process -FilePath "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$launch`"" | Out-Null
        Write-WLog "Spawned verified patch.ps1 (file=$tmpFile)"
    } catch {
        Write-WLog "Failed to launch patch.ps1: $($_.Exception.Message)"
        Show-Toast "Auto-patch FAILED to start" "Please run patch.ps1 manually as Administrator. See watcher.log."
    } finally {
        Remove-Item Env:CLAUDE_RTL_AUTO -ErrorAction SilentlyContinue
        Remove-Item Env:CLAUDE_RTL_TRUSTED_PUBKEY -ErrorAction SilentlyContinue
    }
}

# Seconds since Claude started: its oldest process from this exe (the main one; the
# rest are its helpers). $null when no start time can be read.
function Get-ClaudeUptime($exePath) {
    try {
        $first = Get-Process -Name claude -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -and $_.Path -ieq $exePath -and $_.StartTime } |
            Sort-Object StartTime | Select-Object -First 1
        if ($first) { return ((Get-Date) - $first.StartTime).TotalSeconds }
    } catch {}
    return $null
}

# Re-patching closes Claude, so it happens only right after Claude starts. A Claude
# that has been open longer is left alone and patched at its next start: a watcher
# that started late (the task restarts a dead one every 15 min) or a helper process
# that starts mid-session must never close Claude under someone working in it.
$freshStartSeconds = 60
$deferredVersions = @{}

# Tells the user about a Claude update that wasn't patched because Claude was in use:
# the patcher window (an elevated watcher), or a notification (an unelevated one,
# where opening the window would raise a UAC prompt nobody asked for). Once per
# version, also across watcher restarts: closing the window means "later".
function Invoke-UpdateNotice($newVer, $exePath) {
    $noticeFile = Join-Path (Split-Path -Parent $lastActionFile) 'update-notice.txt'
    try { if ((Get-Content $noticeFile -Raw -ErrorAction Stop).Trim() -eq "$newVer") { return } } catch {}
    try { "$newVer" | Set-Content $noticeFile -Encoding UTF8 } catch {}
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        Invoke-AutoPatch -newVer $newVer -exePath $exePath -NoticeOnly
    } else {
        Show-Toast "Claude updated to v$newVer" "The RTL patch is re-applied the next time Claude starts."
    }
}

function Test-AndPatch($exePath) {
    if (-not $exePath) { return }
    $newVer = Get-VerFromPath $exePath
    if (-not $newVer) { return }
    $patchedVer = Get-PatchedVer
    if (-not $patchedVer) { Write-WLog "No state file; ignoring v$newVer"; return }
    if ($newVer -le $patchedVer) { return }
    $uptime = Get-ClaudeUptime $exePath
    if ($null -ne $uptime -and $uptime -gt $freshStartSeconds) {
        if (-not $deferredVersions.ContainsKey("$newVer")) {
            $deferredVersions["$newVer"] = $true
            Write-WLog "Claude v$newVer has been open for $([int]$uptime)s; not closing it. The patch is re-applied at its next start."
            Invoke-UpdateNotice -newVer $newVer -exePath $exePath
        }
        return
    }
    Invoke-AutoPatch -newVer $newVer -exePath $exePath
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
    # A window the watcher opened runs inside the task's own instance: re-registering
    # the task from there is unverified (PR #44), so only the script body is refreshed.
    if ($script:UpdateNotice) {
        Write-Log "Opened by the auto-update watcher: refreshing watcher.ps1 only; the task is left as it is."
        Save-WatcherScript -OnlyIfChanged
        return
    }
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
        # Repeats every 15 min for the whole session: with IgnoreNew a repeat is a
        # no-op while the watcher runs, and a watcher that died (#42: killed at logon,
        # nothing restarted it) is back within 15 min instead of at the next logon.
        # -AtLogOn has no -RepetitionInterval; an empty Duration means indefinitely.
        # Only this registration sets it (a manual or window run), never an auto
        # re-patch: re-registering from inside the task's own running instance is
        # unverified (PR #44).
        $trigger.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) `
            -RepetitionInterval (New-TimeSpan -Minutes 15)).Repetition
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
    # Stop-ScheduledTask would end the watcher that opened this window, and with it
    # this run. The window disables the switch and Remove in that case; this is the
    # backstop.
    if ($script:UpdateNotice) {
        Write-Warn "Opened by the auto-update watcher: the watcher can't be removed from here. Open the patcher yourself to turn it off."
        return
    }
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
    $AssistLang     = Resolve-AssistLanguage -Apply
    $DesktopOptions = $RtlState -eq 'on' -or $FontCfg.Name -or $BrowserFpState -eq 'on' -or $EnLocale -ne 'off' -or $HebrewUiState -ne 'off'
    if (-not $DesktopOptions -and $CcHebrewState -ne 'on') {
        throw ("Nothing to apply: every option is off (RTL text, custom font, window layout, browser " +
            "fingerprint, Hebrew interface, Claude Code in Hebrew). To return Claude to its original state, choose 'Remove the patch'. Nothing was changed.")
    }

    # Claude Code in Hebrew lives in the user's profile, not in Claude Desktop:
    # set up (or removed) here, without closing Claude.
    $null = Sync-ClaudeCodeHebrew $CcHebrewState $AssistLang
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
            Write-Success "Custom font enabled: '$($FontCfg.Name)' for $($script:CustomFontScopeDesc[$FontCfg.Scope]), $($script:CustomFontPlacementDesc[$FontCfg.Placement]) (must be installed on this machine; disable with -CustomFont none)"
        }
        $RendererInjection = ''
        if ($RtlState -eq 'on' -or $FontCfg.Name) {
            $bannerLang = Get-BannerLanguage
            $RendererInjection = $RTL_INJECTION_CODE.Replace('__RTL_CUSTOM_FONT__', $FontCfg.Name).Replace('__RTL_CUSTOM_FONT_SCOPE__', $FontCfg.Scope).Replace('__RTL_CUSTOM_FONT_PLACEMENT__', $FontCfg.Placement).Replace("'__RTL_TEXT_MODE__'", "'$RtlState'").Replace("'__BANNER_LANG__'", "'$bannerLang'")
        }

        # Optional Hebrew interface: unlocks Anthropic's own Hebrew UI catalog in the
        # language menu ('menu'), and in 'auto' also switches to it once.
        # The same code keeps the page left-to-right for the window layout option: an
        # interface language written right-to-left mirrors the page by itself, whatever
        # the app locale. So it goes in for that option too, with the Hebrew part off.
        if ($HebrewUiState -ne 'off') {
            $hebrewDesc = if ($HebrewUiState -eq 'auto') { 'switches the interface to Hebrew' } else { 'Hebrew listed in the language menu' }
            Write-Success "Hebrew interface enabled: $hebrewDesc (disable with -HebrewUi off)"
        }
        if ($HebrewUiState -ne 'off' -or $EnLocale -ne 'off') {
            $keepLtr = if ($EnLocale -ne 'off') { 'on' } else { 'off' }
            $RendererInjection = ($RendererInjection + "`n" + $HEBREW_UI_CODE.Replace("'__HEBREW_UI_MODE__'", "'$HebrewUiState'").Replace("'__HEBREW_UI_KEEP_LTR__'", "'$keepLtr'").Replace("'__HEBREW_UI_APPLY_ID__'", "'$(Get-HebrewUiApplyId)'").Replace("'__HEBREW_UI_LOCALE__'", "'$AssistLang'")).Trim()
        }
        # asar-patch.cjs recognizes an already-patched renderer file by this marker,
        # which only $RTL_INJECTION_CODE carries. The marker text is split here so
        # tools/build-payload.ps1 (which splices between the full markers) skips it.
        if ($RendererInjection -and $RendererInjection -notmatch 'CLAUDE RTL PATCH START') {
            $rtlMark = '// --- CLAUDE RTL ' + 'PATCH'
            $RendererInjection = "$rtlMark START ---`n" + $RendererInjection + "`n$rtlMark END ---"
        }

        # Main-process payload: only the options below need one. Without them the
        # main entry is left untouched.
        $MainInjection = ''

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
        # asar-patch.cjs recognizes an already-patched main entry by this marker.
        $MainInjection = $MainInjection.Trim()
        if ($MainInjection) {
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
        $RendererWhat = if ($RtlState -eq 'on') { 'RTL JS logic' } elseif ($FontCfg.Name) { 'custom font code' } else { 'interface code' }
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
            if ($script:GuiSync) {
                # In the patcher window: an installed task is refreshed, as a 'Y' below
                # would; otherwise the window asks the same question.
                $enableAutoPatch = [bool](Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue)
                if (-not $enableAutoPatch) { $enableAutoPatch = Request-GuiConfirm 'AutoRepatch' }
            } else {
                $autoPatchPrompt = Read-Host "Do you want to enable Auto Re-Patch after each Claude update? (Y/n)"
                $enableAutoPatch = $autoPatchPrompt -ne 'n' -and $autoPatchPrompt -ne 'N'
            }
            if ($enableAutoPatch) {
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
# PATCHER WINDOW (GUI)
# -----------------------------------------------------------------------------
# The default for an interactive run: a WPF window that ships inside this script
# (XAML below, no extra file, download or compiled code). -Console keeps the text
# menu, which is also the automatic fallback when WPF can't load (Server Core, no
# desktop session). The window runs on its own STA thread; THIS thread keeps
# running the same functions the text menu calls (Install-Patch, Save-*Config...),
# so both share one code path and one saved configuration. While the window is
# open, a Write-Host/Write-Progress function shadows the cmdlets and mirrors their
# output to the window's log (and still to this console).

# The window's English and Hebrew text. Source of truth: src/patcher-gui-strings.json,
# packed here by tools/build-payload.ps1 with every non-ASCII char escaped (\uXXXX).
$PATCHER_GUI_STRINGS = @'
// --- PATCHER GUI STRINGS START ---
{
 "en": {
  "appTitle": "Claude Desktop Patcher",
  "preview": "Preview: actions are simulated",
  "statusClaude": "Claude {0}",
  "statusNotFound": "Claude Desktop was not found on this computer",
  "statusPatched": "Patch applied",
  "statusNotPatched": "Not patched",
  "statusUnknown": "Checking...",
  "sectionSettings": "Choose what the patch does",
  "settingsHint": "Click a square to turn it on or off, then click \"Apply the patch\".",
  "rtlTitle": "Hebrew and Arabic text direction",
  "rtlDesc": "Claude already right-aligns plain Hebrew and Arabic text by itself. This also right-aligns the cases it still gets wrong, mostly paragraphs, lists and tables that start with an English word. Code and English stay left-to-right.",
  "fontTitle": "Custom text font",
  "fontDesc": "Shows the text in a font installed on this computer, for example Heebo for Hebrew. Works even with the text direction fix off.",
  "fontName": "Font",
  "fontScope": "Use it for",
  "scopeAll": "All text",
  "scopeHebrew": "Hebrew text only",
  "scopeArabic": "Arabic and Persian text only",
  "fontInvalid": "Use only English letters, digits, spaces, hyphens, dots and underscores (up to 63).",
  "fontNotInstalled": "This font is not installed. It will show once you install it.",
  "fontEmpty": "Pick a font from the list or type its name.",
  "localeTitle": "Keep the window layout left-to-right",
  "localeDesc": "When Windows is in Hebrew or Arabic, or Claude's interface is in Hebrew, Claude moves its sidebar and title bar to the right. This keeps them on the left.",
  "localeGb": "English (UK): 11/12/2026, 15:05",
  "localeUs": "English (US): 12/11/26, 3:05 PM",
  "fpTitle": "Prevent blocks in the built-in browser",
  "fpDesc": "Claude opens sites through a built-in browser, and some sites block it because they take it for a bot (for example, sites protected by Cloudflare). This makes it look like regular Chrome, so that such sites open.",
  "heUiTitle": "Hebrew interface (official translation)",
  "heUiDesc": "Anthropic has already translated Claude's menus, settings and buttons into Hebrew, but Hebrew is not in the language list yet. This unlocks it now. Kept on this computer only, and you can go back to English at any time in Claude's language list.",
  "heUiTip": "The Hebrew interface is on, so its text will be in Hebrew while the sidebar stays on the left. For a fully right-to-left interface, turn this off.",
  "ccTitle": "Claude Code answers in Hebrew",
  "ccDesc": "Claude Code often answers in English, even when you write to it in Hebrew. This forces it to answer in Hebrew: it is reminded throughout the session, and a final answer written in English is sent back to be rewritten. Code and commands stay in English. Applies only to the Code tab (and to Claude Code in the terminal).",
  "autoTitle": "Re-apply automatically after Claude updates",
  "autoDesc": "Each Claude update stops the patch from working. This detects the update and applies the patch again.",
  "autoNeedsPatch": "You can turn it on after applying the patch for the first time.",
  "apply": "Apply the patch",
  "applyNote": "Claude closes and opens again",
  "remove": "Remove the patch",
  "shortcut": "Patch shortcut",
  "shortcutNote": "To re-apply manually",
  "shortcutTip": "Creates a desktop shortcut to this patch (not to Claude). After a Claude update, double-click it to apply the patch again. Not needed if automatic re-applying is on.",
  "hintChanged": "Settings changed. Click \"Apply the patch\" to use them.",
  "hintUpdate": "Claude was updated to version {0} while you were using it, so the patch wasn't applied yet. Click \"Apply the patch\" when it suits you (Claude will close and reopen), or close this window: it is applied the next time Claude starts.",
  "hintIdle": "Not sure? Keep the settings as they are and click \"Apply the patch\".",
  "busy": "Working... please keep this window open.",
  "busyAuto": "Applying the patch again automatically. Please keep this window open.",
  "doneApply": "\u2713 Success! The patch was applied, and Claude was reopened.",
  "doneAuto": "\u2713 Success! The patch was applied again, and you can close this window.",
  "doneRemove": "Done. Claude is back to its original files.",
  "doneOther": "Done.",
  "failed": "Something went wrong. The details are in the log.",
  "logTitle": "Log",
  "logEmpty": "What the patcher does will show up here, step by step.",
  "copy": "Copy",
  "copied": "Copied",
  "openLog": "Open log file",
  "confirmTitle": "Claude Desktop Patcher",
  "confirmApply": "This closes Claude Desktop and its background service, applies the patch and opens Claude again.\n\nContinue?",
  "confirmRemove": "This closes Claude Desktop and restores its original files.\n\nContinue?",
  "askAutoRepatch": "Each Claude update stops the patch from working.\n\nDetect updates and apply the patch again automatically? (recommended)",
  "waitBusy": "Please wait until the current action finishes.",
  "langEn": "English",
  "langAr": "\u0627\u0644\u0639\u0631\u0628\u064a\u0629",
  "langHe": "\u05e2\u05d1\u05e8\u05d9\u05ea",
  "fontPlacement": "When to show it",
  "placeEverywhere": "Always",
  "placeSettings": "Only when I turn it on in Claude's settings",
  "placeSettingsTip": "In Claude: Settings > Appearance > Interface font > System (shown there as \"System \u00b7 {0}\"). To use it in replies too, pick \"Match interface\" under Response font. Any other choice there turns it off.",
  "picRtl": "React \u05d4\u05d9\u05d0 \u05e1\u05e4\u05e8\u05d9\u05d9\u05d4 \u05e0\u05e4\u05d5\u05e6\u05d4 \u05dc\u05d1\u05e0\u05d9\u05d9\u05ea \u05de\u05de\u05e9\u05e7\u05d9\u05dd.",
  "picUiA": "\u05e6'\u05d0\u05d8 \u05d7\u05d3\u05e9",
  "picUiB": "\u05e4\u05e8\u05d5\u05d9\u05e7\u05d8\u05d9\u05dd",
  "picUiC": "\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea",
  "picCcAsk": "\u05ea\u05e7\u05df \u05d0\u05ea \u05d4\u05d1\u05d0\u05d2",
  "picCcReply": "\u05d0\u05e0\u05d9 \u05d1\u05d5\u05d3\u05e7 \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5.",
  "rtlShort": "Right-aligns Hebrew even when text, lists or tables start in English, which Claude itself doesn't do yet.",
  "heUiShort": "Anthropic has already translated Claude into Hebrew, but still hides it. This unlocks it for you before everyone else.",
  "ccShort": "Claude Code often answers in English even when you write in Hebrew. This forces Hebrew. Code tab and terminal only.",
  "moreTitle": "More options",
  "moreNone": "Built-in browser, font and window layout. Most people can skip these.",
  "moreOn": "On now: {0}",
  "localeLabel": "English for dates and sites",
  "logShow": "Show the log",
  "logHide": "Back to the settings",
  "layoutNote": "\"Keep the window layout left-to-right\" is on: the interface text will be in Hebrew, but the sidebar stays on the left. For a fully right-to-left interface, turn it off under \"More options\"."
 },
 "he": {
  "appTitle": "\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05d0 \u05e8\u05e9\u05de\u05d9 \u05dc\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4",
  "preview": "\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05d4\u05e4\u05e2\u05d5\u05dc\u05d5\u05ea \u05de\u05d3\u05d5\u05de\u05d5\u05ea",
  "statusClaude": "\u05e7\u05dc\u05d5\u05d3 {0}",
  "statusNotFound": "\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d1\u05de\u05d7\u05e9\u05d1 \u05d4\u05d6\u05d4",
  "statusPatched": "\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d5\u05d7\u05dc",
  "statusNotPatched": "\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05d0 \u05de\u05d5\u05d7\u05dc",
  "statusUnknown": "\u05d1\u05d5\u05d3\u05e7...",
  "sectionSettings": "\u05d1\u05d7\u05e8\u05d5 \u05de\u05d4 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05d5\u05e9\u05d4",
  "settingsHint": "\u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \u05e8\u05d9\u05d1\u05d5\u05e2 \u05db\u05d3\u05d9 \u05dc\u05d4\u05e4\u05e2\u05d9\u05dc \u05d0\u05d5 \u05dc\u05db\u05d1\u05d5\u05ea \u05d0\u05d5\u05ea\u05d5, \u05d5\u05d0\u05d6 \u05e2\u05dc \"\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\".",
  "rtlTitle": "\u05db\u05d9\u05d5\u05d5\u05df \u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d5\u05d1\u05e2\u05e8\u05d1\u05d9\u05ea",
  "rtlDesc": "\u05e7\u05dc\u05d5\u05d3 \u05db\u05d1\u05e8 \u05de\u05d9\u05d9\u05e9\u05e8 \u05dc\u05d9\u05de\u05d9\u05df \u05dc\u05d1\u05d3 \u05d8\u05e7\u05e1\u05d8 \u05e8\u05d2\u05d9\u05dc \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d5\u05d1\u05e2\u05e8\u05d1\u05d9\u05ea. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05de\u05d9\u05d9\u05e9\u05e8\u05ea \u05dc\u05d9\u05de\u05d9\u05df \u05d2\u05dd \u05de\u05e7\u05e8\u05d9\u05dd \u05e9\u05d4\u05d5\u05d0 \u05e2\u05d3\u05d9\u05d9\u05df \u05dc\u05d0 \u05e4\u05d5\u05ea\u05e8, \u05d1\u05e2\u05d9\u05e7\u05e8 \u05e4\u05e1\u05e7\u05d0\u05d5\u05ea, \u05e8\u05e9\u05d9\u05de\u05d5\u05ea \u05d5\u05d8\u05d1\u05dc\u05d0\u05d5\u05ea \u05e9\u05e0\u05e4\u05ea\u05d7\u05d5\u05ea \u05d1\u05de\u05d9\u05dc\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e7\u05d5\u05d3 \u05d5\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df.",
  "fontTitle": "\u05e4\u05d5\u05e0\u05d8 \u05de\u05d5\u05ea\u05d0\u05dd",
  "fontDesc": "\u05de\u05e6\u05d9\u05d2 \u05d8\u05e7\u05e1\u05d8 \u05d1\u05e4\u05d5\u05e0\u05d8 \u05e9\u05d4\u05ea\u05e7\u05e0\u05ea\u05dd \u05d1\u05de\u05d7\u05e9\u05d1, \u05dc\u05de\u05e9\u05dc Heebo \u05dc\u05e2\u05d1\u05e8\u05d9\u05ea. \u05e2\u05d5\u05d1\u05d3 \u05d2\u05dd \u05db\u05e9\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05d9\u05d5\u05d5\u05df \u05d4\u05d8\u05e7\u05e1\u05d8 \u05db\u05d1\u05d5\u05d9.",
  "fontName": "\u05e4\u05d5\u05e0\u05d8",
  "fontScope": "\u05dc\u05d4\u05d7\u05d9\u05dc \u05e2\u05dc",
  "scopeAll": "\u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8",
  "scopeHebrew": "\u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3",
  "scopeArabic": "\u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05e8\u05d1\u05d9\u05ea \u05d5\u05d1\u05e4\u05e8\u05e1\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3",
  "fontInvalid": "\u05d0\u05e4\u05e9\u05e8 \u05dc\u05d4\u05e9\u05ea\u05de\u05e9 \u05e8\u05e7 \u05d1\u05d0\u05d5\u05ea\u05d9\u05d5\u05ea \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05e1\u05e4\u05e8\u05d5\u05ea, \u05e8\u05d5\u05d5\u05d7\u05d9\u05dd, \u05de\u05e7\u05e4\u05d9\u05dd, \u05e0\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05e7\u05d5\u05d5\u05d9\u05dd \u05ea\u05d7\u05ea\u05d5\u05e0\u05d9\u05dd (\u05e2\u05d3 63 \u05ea\u05d5\u05d5\u05d9\u05dd).",
  "fontNotInstalled": "\u05d4\u05e4\u05d5\u05e0\u05d8 \u05d4\u05d6\u05d4 \u05dc\u05d0 \u05de\u05d5\u05ea\u05e7\u05df \u05d1\u05de\u05d7\u05e9\u05d1. \u05d4\u05d5\u05d0 \u05d9\u05d5\u05e6\u05d2 \u05d0\u05d7\u05e8\u05d9 \u05e9\u05ea\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05d5\u05ea\u05d5.",
  "fontEmpty": "\u05d1\u05d7\u05e8\u05d5 \u05e4\u05d5\u05e0\u05d8 \u05de\u05d4\u05e8\u05e9\u05d9\u05de\u05d4 \u05d0\u05d5 \u05d4\u05e7\u05dc\u05d9\u05d3\u05d5 \u05d0\u05ea \u05e9\u05de\u05d5.",
  "localeTitle": "\u05e4\u05e8\u05d9\u05e1\u05ea \u05d7\u05dc\u05d5\u05df \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df",
  "localeDesc": "\u05db\u05e9-Windows \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05d5 \u05d1\u05e2\u05e8\u05d1\u05d9\u05ea, \u05d0\u05d5 \u05db\u05e9\u05d4\u05de\u05de\u05e9\u05e7 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05e7\u05dc\u05d5\u05d3 \u05de\u05e2\u05d1\u05d9\u05e8 \u05d0\u05ea \u05d4\u05e1\u05e8\u05d2\u05dc \u05d4\u05e6\u05d3\u05d3\u05d9 \u05d5\u05d0\u05ea \u05e9\u05d5\u05e8\u05ea \u05d4\u05db\u05d5\u05ea\u05e8\u05ea \u05dc\u05d9\u05de\u05d9\u05df. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05de\u05e9\u05d0\u05d9\u05e8\u05d4 \u05d0\u05d5\u05ea\u05dd \u05d1\u05e6\u05d3 \u05e9\u05de\u05d0\u05dc.",
  "localeGb": "\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\u05d1\u05e8\u05d9\u05d8\u05e0\u05d9\u05d4): 11/12/2026 \u05d1\u05e9\u05e2\u05d4 15:05",
  "localeUs": "\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea (\u05d0\u05e8\u05d4\"\u05d1): 12/11/26 \u05d1\u05e9\u05e2\u05d4 3:05 PM",
  "fpTitle": "\u05de\u05e0\u05d9\u05e2\u05ea \u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05d1\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4",
  "fpDesc": "\u05e7\u05dc\u05d5\u05d3 \u05e0\u05db\u05e0\u05e1 \u05dc\u05d0\u05ea\u05e8\u05d9\u05dd \u05d3\u05e8\u05da \u05d3\u05e4\u05d3\u05e4\u05df \u05de\u05d5\u05d1\u05e0\u05d4, \u05d5\u05d9\u05e9 \u05d0\u05ea\u05e8\u05d9\u05dd \u05e9\u05d7\u05d5\u05e1\u05de\u05d9\u05dd \u05d0\u05d5\u05ea\u05d5 \u05db\u05d9 \u05d4\u05dd \u05d7\u05d5\u05e9\u05d1\u05d9\u05dd \u05e9\u05d4\u05d5\u05d0 \u05d1\u05d5\u05d8 (\u05dc\u05de\u05e9\u05dc \u05d0\u05ea\u05e8\u05d9\u05dd \u05e2\u05dd \u05d4\u05d2\u05e0\u05d4 \u05e9\u05dc Cloudflare). \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05d2\u05d5\u05e8\u05de\u05ea \u05dc\u05d5 \u05dc\u05d4\u05d9\u05e8\u05d0\u05d5\u05ea \u05db\u05de\u05d5 Chrome \u05e8\u05d2\u05d9\u05dc, \u05db\u05d3\u05d9 \u05e9\u05d0\u05ea\u05e8\u05d9\u05dd \u05db\u05d0\u05dc\u05d4 \u05d9\u05d9\u05e4\u05ea\u05d7\u05d5.",
  "heUiTitle": "\u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea (\u05e8\u05e9\u05de\u05d9)",
  "heUiDesc": "Anthropic \u05db\u05d1\u05e8 \u05ea\u05e8\u05d2\u05de\u05d4 \u05dc\u05e2\u05d1\u05e8\u05d9\u05ea \u05d0\u05ea \u05d4\u05ea\u05e4\u05e8\u05d9\u05d8\u05d9\u05dd, \u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05d5\u05d4\u05db\u05e4\u05ea\u05d5\u05e8\u05d9\u05dd \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3, \u05d0\u05d1\u05dc \u05d4\u05e2\u05d1\u05e8\u05d9\u05ea \u05e2\u05d3\u05d9\u05d9\u05df \u05dc\u05d0 \u05de\u05d5\u05e4\u05d9\u05e2\u05d4 \u05d1\u05e8\u05e9\u05d9\u05de\u05ea \u05d4\u05e9\u05e4\u05d5\u05ea. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05e4\u05d5\u05ea\u05d7\u05ea \u05d0\u05d5\u05ea\u05d4 \u05db\u05d1\u05e8 \u05e2\u05db\u05e9\u05d9\u05d5. \u05d4\u05d1\u05d7\u05d9\u05e8\u05d4 \u05e0\u05e9\u05de\u05e8\u05ea \u05d1\u05de\u05d7\u05e9\u05d1 \u05d4\u05d6\u05d4 \u05d1\u05dc\u05d1\u05d3, \u05d5\u05d0\u05e4\u05e9\u05e8 \u05dc\u05d7\u05d6\u05d5\u05e8 \u05dc\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05d1\u05db\u05dc \u05e8\u05d2\u05e2 \u05d1\u05e8\u05e9\u05d9\u05de\u05ea \u05d4\u05e9\u05e4\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3.",
  "heUiTip": "\u05d4\u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05e4\u05d5\u05e2\u05dc, \u05d5\u05dc\u05db\u05df \u05d4\u05d8\u05e7\u05e1\u05d8\u05d9\u05dd \u05d9\u05d4\u05d9\u05d5 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d5\u05d4\u05e1\u05e8\u05d2\u05dc \u05d4\u05e6\u05d3\u05d3\u05d9 \u05d9\u05d9\u05e9\u05d0\u05e8 \u05d1\u05e6\u05d3 \u05e9\u05de\u05d0\u05dc. \u05db\u05d3\u05d9 \u05e9\u05d4\u05db\u05d5\u05dc \u05d9\u05d4\u05d9\u05d4 \u05de\u05d9\u05de\u05d9\u05df \u05dc\u05e9\u05de\u05d0\u05dc, \u05db\u05d1\u05d5 \u05d0\u05ea \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5.",
  "ccTitle": "\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05e2\u05d5\u05e0\u05d4 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea",
  "ccDesc": "\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05e2\u05d5\u05e0\u05d4 \u05d4\u05e8\u05d1\u05d4 \u05e4\u05e2\u05de\u05d9\u05dd \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05d2\u05dd \u05db\u05e9\u05db\u05d5\u05ea\u05d1\u05d9\u05dd \u05dc\u05d5 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05de\u05db\u05e8\u05d9\u05d7\u05d4 \u05d0\u05d5\u05ea\u05d5 \u05dc\u05e2\u05e0\u05d5\u05ea \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05d4\u05d5\u05d0 \u05de\u05e7\u05d1\u05dc \u05ea\u05d6\u05db\u05d5\u05e8\u05d5\u05ea \u05dc\u05d0\u05d5\u05e8\u05da \u05db\u05dc \u05d4\u05e9\u05d9\u05d7\u05d4, \u05d5\u05d0\u05dd \u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05d4\u05e1\u05d5\u05e4\u05d9\u05ea \u05e0\u05db\u05ea\u05d1\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05d4\u05d9\u05d0 \u05d7\u05d5\u05d6\u05e8\u05ea \u05d0\u05dc\u05d9\u05d5 \u05dc\u05db\u05ea\u05d9\u05d1\u05d4 \u05de\u05d7\u05d3\u05e9. \u05e7\u05d5\u05d3 \u05d5\u05e4\u05e7\u05d5\u05d3\u05d5\u05ea \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05d7\u05dc \u05e8\u05e7 \u05e2\u05dc \u05dc\u05e9\u05d5\u05e0\u05d9\u05ea Code (\u05d5\u05e2\u05dc \u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05d8\u05e8\u05de\u05d9\u05e0\u05dc).",
  "autoTitle": "\u05d4\u05d7\u05dc\u05d4 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d0\u05d7\u05e8\u05d9 \u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3",
  "autoDesc": "\u05d0\u05d7\u05e8\u05d9 \u05db\u05dc \u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05e4\u05e1\u05d9\u05e7 \u05dc\u05e4\u05e2\u05d5\u05dc. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05de\u05d6\u05d4\u05d4 \u05d0\u05ea \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d5\u05de\u05d7\u05d9\u05dc\u05d4 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d7\u05d3\u05e9.",
  "autoNeedsPatch": "\u05d0\u05e4\u05e9\u05e8 \u05dc\u05d4\u05e4\u05e2\u05d9\u05dc \u05d0\u05d5\u05ea\u05d4 \u05d0\u05d7\u05e8\u05d9 \u05e9\u05de\u05d7\u05d9\u05dc\u05d9\u05dd \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d1\u05e4\u05e2\u05dd \u05d4\u05e8\u05d0\u05e9\u05d5\u05e0\u05d4.",
  "apply": "\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df",
  "applyNote": "\u05e7\u05dc\u05d5\u05d3 \u05d9\u05d9\u05e1\u05d2\u05e8 \u05d5\u05d9\u05d9\u05e4\u05ea\u05d7 \u05de\u05d7\u05d3\u05e9",
  "remove": "\u05d4\u05e1\u05e8\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df",
  "shortcut": "\u05e7\u05d9\u05e6\u05d5\u05e8 \u05d3\u05e8\u05da \u05dc\u05ea\u05d9\u05e7\u05d5\u05df \u05d1\u05e9\u05d5\u05dc\u05d7\u05df \u05d4\u05e2\u05d1\u05d5\u05d3\u05d4",
  "shortcutNote": "\u05dc\u05de\u05d9 \u05e9\u05dc\u05d0 \u05e8\u05d5\u05e6\u05d4 \u05d4\u05d7\u05dc\u05d4 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea",
  "shortcutTip": "\u05d9\u05d5\u05e6\u05e8 \u05d1\u05e9\u05d5\u05dc\u05d7\u05df \u05d4\u05e2\u05d1\u05d5\u05d3\u05d4 \u05e7\u05d9\u05e6\u05d5\u05e8 \u05d3\u05e8\u05da \u05dc\u05ea\u05d9\u05e7\u05d5\u05df \u05d4\u05d6\u05d4 (\u05dc\u05d0 \u05dc\u05e7\u05dc\u05d5\u05d3). \u05d0\u05d7\u05e8\u05d9 \u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3, \u05dc\u05d7\u05d9\u05e6\u05d4 \u05db\u05e4\u05d5\u05dc\u05d4 \u05e2\u05dc\u05d9\u05d5 \u05de\u05d7\u05d9\u05dc\u05d4 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d7\u05d3\u05e9. \u05d0\u05dd \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e4\u05d5\u05e2\u05dc\u05ea, \u05d0\u05d9\u05df \u05d1\u05d5 \u05e6\u05d5\u05e8\u05da.",
  "hintChanged": "\u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05d4\u05e9\u05ea\u05e0\u05d5. \u05db\u05d3\u05d9 \u05dc\u05d4\u05e4\u05e2\u05d9\u05dc \u05d0\u05d5\u05ea\u05df, \u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \"\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\".",
  "hintUpdate": "\u05e7\u05dc\u05d5\u05d3 \u05e2\u05d5\u05d3\u05db\u05df \u05dc\u05d2\u05e8\u05e1\u05d4 {0} \u05d1\u05d6\u05de\u05df \u05e9\u05e2\u05d1\u05d3\u05ea\u05dd \u05d1\u05d5, \u05d5\u05dc\u05db\u05df \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05d5\u05d3 \u05dc\u05d0 \u05d4\u05d5\u05d7\u05dc. \u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \"\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\" \u05db\u05e9\u05e0\u05d5\u05d7 \u05dc\u05db\u05dd (\u05e7\u05dc\u05d5\u05d3 \u05d9\u05d9\u05e1\u05d2\u05e8 \u05d5\u05d9\u05d9\u05e4\u05ea\u05d7 \u05de\u05d7\u05d3\u05e9), \u05d0\u05d5 \u05e1\u05d2\u05e8\u05d5 \u05d0\u05ea \u05d4\u05d7\u05dc\u05d5\u05df: \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d9\u05d5\u05d7\u05dc \u05d1\u05e4\u05e2\u05dd \u05d4\u05d1\u05d0\u05d4 \u05e9\u05e7\u05dc\u05d5\u05d3 \u05d9\u05d9\u05e4\u05ea\u05d7.",
  "hintIdle": "\u05dc\u05d0 \u05d1\u05d8\u05d5\u05d7\u05d9\u05dd? \u05d4\u05e9\u05d0\u05d9\u05e8\u05d5 \u05d0\u05ea \u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05db\u05de\u05d5 \u05e9\u05d4\u05df \u05d5\u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \"\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\".",
  "busy": "\u05e2\u05d5\u05d1\u05d3... \u05d4\u05e9\u05d0\u05d9\u05e8\u05d5 \u05d0\u05ea \u05d4\u05d7\u05dc\u05d5\u05df \u05e4\u05ea\u05d5\u05d7.",
  "busyAuto": "\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d5\u05d7\u05dc \u05de\u05d7\u05d3\u05e9 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea. \u05d4\u05e9\u05d0\u05d9\u05e8\u05d5 \u05d0\u05ea \u05d4\u05d7\u05dc\u05d5\u05df \u05e4\u05ea\u05d5\u05d7.",
  "doneApply": "\u2713 \u05d4\u05d4\u05e8\u05e6\u05d4 \u05d4\u05e6\u05dc\u05d9\u05d7\u05d4! \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d4\u05d5\u05d7\u05dc, \u05d5\u05e7\u05dc\u05d5\u05d3 \u05e0\u05e4\u05ea\u05d7 \u05de\u05d7\u05d3\u05e9.",
  "doneAuto": "\u2713 \u05d4\u05d4\u05e8\u05e6\u05d4 \u05d4\u05e6\u05dc\u05d9\u05d7\u05d4! \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d4\u05d5\u05d7\u05dc \u05de\u05d7\u05d3\u05e9, \u05d5\u05d0\u05e4\u05e9\u05e8 \u05dc\u05e1\u05d2\u05d5\u05e8 \u05d0\u05ea \u05d4\u05d7\u05dc\u05d5\u05df.",
  "doneRemove": "\u05d4\u05e1\u05ea\u05d9\u05d9\u05dd. \u05e7\u05dc\u05d5\u05d3 \u05d7\u05d6\u05e8 \u05dc\u05e7\u05d1\u05e6\u05d9\u05dd \u05d4\u05de\u05e7\u05d5\u05e8\u05d9\u05d9\u05dd.",
  "doneOther": "\u05d4\u05e1\u05ea\u05d9\u05d9\u05dd.",
  "failed": "\u05de\u05e9\u05d4\u05d5 \u05d4\u05e9\u05ea\u05d1\u05e9. \u05d4\u05e4\u05e8\u05d8\u05d9\u05dd \u05d1\u05d9\u05d5\u05de\u05df.",
  "logTitle": "\u05d9\u05d5\u05de\u05df",
  "logEmpty": "\u05db\u05d0\u05df \u05ea\u05e8\u05d0\u05d5, \u05e9\u05dc\u05d1 \u05d0\u05d7\u05e8 \u05e9\u05dc\u05d1, \u05de\u05d4 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05d5\u05e9\u05d4.",
  "copy": "\u05d4\u05e2\u05ea\u05e7\u05d4",
  "copied": "\u05d4\u05d5\u05e2\u05ea\u05e7",
  "openLog": "\u05e4\u05ea\u05d9\u05d7\u05ea \u05e7\u05d5\u05d1\u05e5 \u05d4\u05d9\u05d5\u05de\u05df",
  "confirmTitle": "\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4",
  "confirmApply": "\u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05ea\u05e1\u05d2\u05d5\u05e8 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05d5\u05d0\u05ea \u05e9\u05d9\u05e8\u05d5\u05ea \u05d4\u05e8\u05e7\u05e2 \u05e9\u05dc\u05d5, \u05ea\u05d7\u05d9\u05dc \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d5\u05ea\u05e4\u05ea\u05d7 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05de\u05d7\u05d3\u05e9.\n\n\u05dc\u05d4\u05de\u05e9\u05d9\u05da?",
  "confirmRemove": "\u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05ea\u05e1\u05d2\u05d5\u05e8 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05d5\u05ea\u05e9\u05d7\u05d6\u05e8 \u05d0\u05ea \u05d4\u05e7\u05d1\u05e6\u05d9\u05dd \u05d4\u05de\u05e7\u05d5\u05e8\u05d9\u05d9\u05dd \u05e9\u05dc\u05d5.\n\n\u05dc\u05d4\u05de\u05e9\u05d9\u05da?",
  "askAutoRepatch": "\u05d0\u05d7\u05e8\u05d9 \u05db\u05dc \u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05e4\u05e1\u05d9\u05e7 \u05dc\u05e4\u05e2\u05d5\u05dc.\n\n\u05dc\u05d6\u05d4\u05d5\u05ea \u05e2\u05d3\u05db\u05d5\u05e0\u05d9\u05dd \u05d5\u05dc\u05d4\u05d7\u05d9\u05dc \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d7\u05d3\u05e9 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea? (\u05de\u05d5\u05de\u05dc\u05e5)",
  "waitBusy": "\u05d7\u05db\u05d5 \u05e9\u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05d4\u05e0\u05d5\u05db\u05d7\u05d9\u05ea \u05ea\u05e1\u05ea\u05d9\u05d9\u05dd.",
  "langEn": "English",
  "langAr": "\u0627\u0644\u0639\u0631\u0628\u064a\u0629",
  "langHe": "\u05e2\u05d1\u05e8\u05d9\u05ea",
  "fontPlacement": "\u05de\u05ea\u05d9 \u05dc\u05d4\u05e6\u05d9\u05d2 \u05d0\u05d5\u05ea\u05d5",
  "placeEverywhere": "\u05ea\u05de\u05d9\u05d3",
  "placeSettings": "\u05e8\u05e7 \u05db\u05e9\u05d0\u05e4\u05e2\u05d9\u05dc \u05d0\u05d5\u05ea\u05d5 \u05d1\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3",
  "placeSettingsTip": "\u05d0\u05d9\u05e4\u05d4 \u05de\u05e4\u05e2\u05d9\u05dc\u05d9\u05dd \u05d1\u05e7\u05dc\u05d5\u05d3:\n\u05db\u05e9\u05d4\u05de\u05de\u05e9\u05e7 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea: Settings > Appearance > Interface font > System \u00b7 {0}\n\u05db\u05e9\u05d4\u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05d4\u05d2\u05d3\u05e8\u05d5\u05ea > \u05de\u05e8\u05d0\u05d4 > \u05d2\u05d5\u05e4\u05df \u05d4\u05de\u05de\u05e9\u05e7 > \u05dc\u05e4\u05d9 \u05d4\u05de\u05e2\u05e8\u05db\u05ea \u00b7 {0}\n\u05db\u05d3\u05d9 \u05e9\u05d4\u05e4\u05d5\u05e0\u05d8 \u05d9\u05d5\u05e4\u05d9\u05e2 \u05d2\u05dd \u05d1\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea, \u05d1\u05d7\u05e8\u05d5 Match interface (\"\u05d4\u05ea\u05d0\u05de\u05d4 \u05dc\u05de\u05de\u05e9\u05e7\") \u05ea\u05d7\u05ea Response font (\"\u05d2\u05d5\u05e4\u05df \u05d4\u05ea\u05e9\u05d5\u05d1\u05d5\u05ea\").\n\u05db\u05dc \u05d1\u05d7\u05d9\u05e8\u05d4 \u05d0\u05d7\u05e8\u05ea \u05d1\u05d2\u05d5\u05e4\u05df \u05d4\u05de\u05de\u05e9\u05e7 \u05de\u05db\u05d1\u05d4 \u05d0\u05ea \u05d4\u05e4\u05d5\u05e0\u05d8.",
  "picRtl": "React \u05d4\u05d9\u05d0 \u05e1\u05e4\u05e8\u05d9\u05d9\u05d4 \u05e0\u05e4\u05d5\u05e6\u05d4 \u05dc\u05d1\u05e0\u05d9\u05d9\u05ea \u05de\u05de\u05e9\u05e7\u05d9\u05dd.",
  "picUiA": "\u05e6'\u05d0\u05d8 \u05d7\u05d3\u05e9",
  "picUiB": "\u05e4\u05e8\u05d5\u05d9\u05e7\u05d8\u05d9\u05dd",
  "picUiC": "\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea",
  "picCcAsk": "\u05ea\u05e7\u05df \u05d0\u05ea \u05d4\u05d1\u05d0\u05d2",
  "picCcReply": "\u05d0\u05e0\u05d9 \u05d1\u05d5\u05d3\u05e7 \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5.",
  "rtlShort": "\u05de\u05d9\u05d9\u05e9\u05e8 \u05dc\u05d9\u05de\u05d9\u05df \u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d2\u05dd \u05db\u05e9\u05e4\u05e1\u05e7\u05d4, \u05e8\u05e9\u05d9\u05de\u05d4 \u05d0\u05d5 \u05d8\u05d1\u05dc\u05d4 \u05e0\u05e4\u05ea\u05d7\u05d5\u05ea \u05d1\u05de\u05d9\u05dc\u05d4 \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea. \u05e7\u05dc\u05d5\u05d3 \u05e2\u05e6\u05de\u05d5 \u05e2\u05d3\u05d9\u05d9\u05df \u05dc\u05d0 \u05e4\u05d5\u05ea\u05e8 \u05d0\u05ea \u05d6\u05d4.",
  "heUiShort": "Anthropic \u05db\u05d1\u05e8 \u05ea\u05e8\u05d2\u05de\u05d4 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05dc\u05e2\u05d1\u05e8\u05d9\u05ea, \u05d0\u05d1\u05dc \u05d4\u05ea\u05e8\u05d2\u05d5\u05dd \u05e2\u05d3\u05d9\u05d9\u05df \u05de\u05d5\u05e1\u05ea\u05e8. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05e4\u05d5\u05ea\u05d7\u05ea \u05d0\u05d5\u05ea\u05d5 \u05dc\u05db\u05dd \u05dc\u05e4\u05e0\u05d9 \u05db\u05d5\u05dc\u05dd.",
  "ccShort": "\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05e2\u05d5\u05e0\u05d4 \u05d4\u05e8\u05d1\u05d4 \u05e4\u05e2\u05de\u05d9\u05dd \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05d2\u05dd \u05db\u05e9\u05db\u05d5\u05ea\u05d1\u05d9\u05dd \u05dc\u05d5 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05de\u05db\u05e8\u05d9\u05d7\u05d4 \u05d0\u05d5\u05ea\u05d5 \u05dc\u05e2\u05e0\u05d5\u05ea \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea. \u05d7\u05dc \u05e8\u05e7 \u05e2\u05dc \u05dc\u05e9\u05d5\u05e0\u05d9\u05ea Code \u05d5\u05d4\u05d8\u05e8\u05de\u05d9\u05e0\u05dc.",
  "moreTitle": "\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05e0\u05d5\u05e1\u05e4\u05d5\u05ea",
  "moreNone": "\u05d4\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4, \u05d4\u05e4\u05d5\u05e0\u05d8 \u05d5\u05e4\u05e8\u05d9\u05e1\u05ea \u05d4\u05d7\u05dc\u05d5\u05df. \u05dc\u05e8\u05d5\u05d1 \u05d0\u05d9\u05df \u05e6\u05d5\u05e8\u05da \u05dc\u05d2\u05e2\u05ea \u05d1\u05d4\u05df.",
  "moreOn": "\u05e4\u05d5\u05e2\u05dc \u05e2\u05db\u05e9\u05d9\u05d5: {0}",
  "localeLabel": "\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea \u05dc\u05ea\u05d0\u05e8\u05d9\u05db\u05d9\u05dd \u05d5\u05dc\u05d0\u05ea\u05e8\u05d9\u05dd",
  "logShow": "\u05d4\u05e6\u05d2\u05ea \u05d4\u05d9\u05d5\u05de\u05df",
  "logHide": "\u05d7\u05d6\u05e8\u05d4 \u05dc\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea",
  "layoutNote": "\"\u05e4\u05e8\u05d9\u05e1\u05ea \u05d7\u05dc\u05d5\u05df \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df\" \u05e4\u05d5\u05e2\u05dc\u05ea: \u05d4\u05d8\u05e7\u05e1\u05d8\u05d9\u05dd \u05d1\u05de\u05de\u05e9\u05e7 \u05d9\u05d4\u05d9\u05d5 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea, \u05d0\u05d1\u05dc \u05d4\u05e1\u05e8\u05d2\u05dc \u05d4\u05e6\u05d3\u05d3\u05d9 \u05d9\u05d9\u05e9\u05d0\u05e8 \u05d1\u05e6\u05d3 \u05e9\u05de\u05d0\u05dc. \u05db\u05d3\u05d9 \u05e9\u05db\u05dc \u05d4\u05de\u05de\u05e9\u05e7 \u05d9\u05d4\u05d9\u05d4 \u05de\u05d9\u05de\u05d9\u05df \u05dc\u05e9\u05de\u05d0\u05dc, \u05db\u05d1\u05d5 \u05d0\u05d5\u05ea\u05d4 \u05ea\u05d7\u05ea \"\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05e0\u05d5\u05e1\u05e4\u05d5\u05ea\"."
 },
 "ar": {
  "appTitle": "\u0623\u062f\u0627\u0629 \u062a\u0639\u062f\u064a\u0644 Claude Desktop",
  "preview": "\u0645\u0639\u0627\u064a\u0646\u0629: \u0627\u0644\u0625\u062c\u0631\u0627\u0621\u0627\u062a \u0645\u062d\u0627\u0643\u0627\u0629 \u0641\u0642\u0637",
  "statusClaude": "Claude {0}",
  "statusNotFound": "\u0644\u0645 \u064a\u062a\u0645 \u0627\u0644\u0639\u062b\u0648\u0631 \u0639\u0644\u0649 Claude Desktop \u0639\u0644\u0649 \u0647\u0630\u0627 \u0627\u0644\u062c\u0647\u0627\u0632",
  "statusPatched": "\u062a\u0645 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634",
  "statusNotPatched": "\u063a\u064a\u0631 \u0645\u0637\u0628\u0651\u0642",
  "statusUnknown": "\u062c\u0627\u0631\u064d \u0627\u0644\u0641\u062d\u0635...",
  "sectionSettings": "\u0627\u062e\u062a\u0631 \u0645\u0627 \u064a\u0641\u0639\u0644\u0647 \u0627\u0644\u0628\u0627\u062a\u0634",
  "settingsHint": "\u0627\u0636\u063a\u0637 \u0639\u0644\u0649 \u0623\u064a \u0645\u0631\u0628\u0639 \u0644\u062a\u0641\u0639\u064a\u0644\u0647 \u0623\u0648 \u0625\u064a\u0642\u0627\u0641\u0647\u060c \u062b\u0645 \u0627\u0636\u063a\u0637 \u0639\u0644\u0649 \"\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634\".",
  "rtlTitle": "\u0627\u062a\u062c\u0627\u0647 \u0627\u0644\u0646\u0635 \u0627\u0644\u0639\u0631\u0628\u064a \u0648\u0627\u0644\u0639\u0628\u0631\u064a",
  "rtlDesc": "\u064a\u0642\u0648\u0645 Claude \u0628\u0627\u0644\u0641\u0639\u0644 \u0628\u0645\u062d\u0627\u0630\u0627\u0629 \u0627\u0644\u0646\u0635 \u0627\u0644\u0639\u0631\u0628\u064a \u0648\u0627\u0644\u0639\u0628\u0631\u064a \u0627\u0644\u0639\u0627\u062f\u064a \u0644\u0644\u064a\u0645\u064a\u0646. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u0635\u062d\u0651\u062d \u0623\u064a\u0636\u064b\u0627 \u0627\u0644\u062d\u0627\u0644\u0627\u062a \u0627\u0644\u062a\u064a \u064a\u062e\u0637\u0626 \u0641\u064a\u0647\u0627\u060c \u0645\u062b\u0644 \u0627\u0644\u0641\u0642\u0631\u0627\u062a \u0648\u0627\u0644\u0642\u0648\u0627\u0626\u0645 \u0648\u0627\u0644\u062c\u062f\u0627\u0648\u0644 \u0627\u0644\u062a\u064a \u062a\u0628\u062f\u0623 \u0628\u0643\u0644\u0645\u0629 \u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u062a\u0628\u0642\u0649 \u0627\u0644\u0623\u0643\u0648\u0627\u062f \u0648\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0645\u0646 \u0627\u0644\u064a\u0633\u0627\u0631 \u0644\u0644\u064a\u0645\u064a\u0646.",
  "fontTitle": "\u062e\u0637 \u0646\u0635 \u0645\u062e\u0635\u0651\u0635",
  "fontDesc": "\u064a\u0639\u0631\u0636 \u0627\u0644\u0646\u0635 \u0628\u062e\u0637 \u0645\u062b\u0628\u0651\u062a \u0639\u0644\u0649 \u062c\u0647\u0627\u0632\u0643\u060c \u0645\u062b\u0644 Cairo \u0644\u0644\u0639\u0631\u0628\u064a\u0629. \u064a\u0639\u0645\u0644 \u062d\u062a\u0649 \u0639\u0646\u062f \u0625\u064a\u0642\u0627\u0641 \u0625\u0635\u0644\u0627\u062d \u0627\u062a\u062c\u0627\u0647 \u0627\u0644\u0646\u0635.",
  "fontName": "\u0627\u0644\u062e\u0637",
  "fontScope": "\u062a\u0637\u0628\u064a\u0642\u0647 \u0639\u0644\u0649",
  "scopeAll": "\u0643\u0644 \u0627\u0644\u0646\u0635\u0648\u0635",
  "scopeHebrew": "\u0627\u0644\u0646\u0635 \u0627\u0644\u0639\u0628\u0631\u064a \u0641\u0642\u0637",
  "scopeArabic": "\u0627\u0644\u0646\u0635 \u0627\u0644\u0639\u0631\u0628\u064a \u0648\u0627\u0644\u0641\u0627\u0631\u0633\u064a \u0641\u0642\u0637",
  "fontInvalid": "\u0627\u0633\u062a\u062e\u062f\u0645 \u062d\u0631\u0648\u0641\u064b\u0627 \u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0648\u0623\u0631\u0642\u0627\u0645\u064b\u0627 \u0648\u0645\u0633\u0627\u0641\u0627\u062a \u0648\u0634\u0631\u0637\u0627\u062a \u0648\u0646\u0642\u0627\u0637\u064b\u0627 \u0648\u0634\u0631\u0637\u0627\u062a \u0633\u0641\u0644\u064a\u0629 \u0641\u0642\u0637 (\u062d\u062a\u0649 63 \u062d\u0631\u0641\u064b\u0627).",
  "fontNotInstalled": "\u0647\u0630\u0627 \u0627\u0644\u062e\u0637 \u063a\u064a\u0631 \u0645\u062b\u0628\u0651\u062a \u0639\u0644\u0649 \u062c\u0647\u0627\u0632\u0643. \u0633\u064a\u0638\u0647\u0631 \u0628\u0645\u062c\u0631\u062f \u062a\u062b\u0628\u064a\u062a\u0647.",
  "fontEmpty": "\u0627\u062e\u062a\u0631 \u062e\u0637\u064b\u0627 \u0645\u0646 \u0627\u0644\u0642\u0627\u0626\u0645\u0629 \u0623\u0648 \u0627\u0643\u062a\u0628 \u0627\u0633\u0645\u0647.",
  "localeTitle": "\u0625\u0628\u0642\u0627\u0621 \u062a\u062e\u0637\u064a\u0637 \u0627\u0644\u0646\u0627\u0641\u0630\u0629 \u0645\u0646 \u0627\u0644\u064a\u0633\u0627\u0631 \u0644\u0644\u064a\u0645\u064a\u0646",
  "localeDesc": "\u0639\u0646\u062f\u0645\u0627 \u064a\u0643\u0648\u0646 Windows \u0628\u0627\u0644\u0644\u063a\u0629 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0623\u0648 \u0627\u0644\u0639\u0628\u0631\u064a\u0629\u060c \u0623\u0648 \u062a\u0643\u0648\u0646 \u0648\u0627\u062c\u0647\u0629 Claude \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0623\u0648 \u0627\u0644\u0639\u0628\u0631\u064a\u0629\u060c \u064a\u0646\u0642\u0644 Claude \u0627\u0644\u0634\u0631\u064a\u0637 \u0627\u0644\u062c\u0627\u0646\u0628\u064a \u0648\u0634\u0631\u064a\u0637 \u0627\u0644\u0639\u0646\u0648\u0627\u0646 \u0625\u0644\u0649 \u0627\u0644\u064a\u0645\u064a\u0646. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u0628\u0642\u064a\u0647\u0645\u0627 \u0639\u0644\u0649 \u0627\u0644\u064a\u0633\u0627\u0631.",
  "localeGb": "\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 (\u0627\u0644\u0645\u0645\u0644\u0643\u0629 \u0627\u0644\u0645\u062a\u062d\u062f\u0629): 11/12/2026\u060c 15:05",
  "localeUs": "\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 (\u0627\u0644\u0648\u0644\u0627\u064a\u0627\u062a \u0627\u0644\u0645\u062a\u062d\u062f\u0629): 12/11/26\u060c 3:05 PM",
  "fpTitle": "\u0645\u0646\u0639 \u0627\u0644\u062d\u0638\u0631 \u0641\u064a \u0627\u0644\u0645\u062a\u0635\u0641\u062d \u0627\u0644\u0645\u062f\u0645\u062c",
  "fpDesc": "\u064a\u0641\u062a\u062d Claude \u0627\u0644\u0645\u0648\u0627\u0642\u0639 \u0639\u0628\u0631 \u0645\u062a\u0635\u0641\u062d \u0645\u062f\u0645\u062c\u060c \u0648\u0628\u0639\u0636 \u0627\u0644\u0645\u0648\u0627\u0642\u0639 \u062a\u062d\u0638\u0631\u0647 \u0644\u0623\u0646\u0647\u0627 \u062a\u0638\u0646\u0647 \u0628\u0648\u062a (\u0645\u062b\u0644 \u0627\u0644\u0645\u0648\u0627\u0642\u0639 \u0627\u0644\u0645\u062d\u0645\u064a\u0629 \u0628\u0640 Cloudflare). \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u062c\u0639\u0644\u0647 \u064a\u0628\u062f\u0648 \u0643\u0645\u062a\u0635\u0641\u062d Chrome \u0639\u0627\u062f\u064a \u062d\u062a\u0649 \u062a\u0641\u062a\u062d \u062a\u0644\u0643 \u0627\u0644\u0645\u0648\u0627\u0642\u0639.",
  "heUiTitle": "\u0648\u0627\u062c\u0647\u0629 \u0639\u0631\u0628\u064a\u0629 (\u062a\u0631\u062c\u0645\u0629 \u0631\u0633\u0645\u064a\u0629)",
  "heUiDesc": "\u0642\u0627\u0645\u062a Anthropic \u0628\u0627\u0644\u0641\u0639\u0644 \u0628\u062a\u0631\u062c\u0645\u0629 \u0642\u0648\u0627\u0626\u0645 \u0648\u0625\u0639\u062f\u0627\u062f\u0627\u062a \u0648\u0623\u0632\u0631\u0627\u0631 Claude \u0625\u0644\u0649 \u0627\u0644\u0639\u0631\u0628\u064a\u0629\u060c \u0644\u0643\u0646 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u063a\u064a\u0631 \u0638\u0627\u0647\u0631\u0629 \u0641\u064a \u0642\u0627\u0626\u0645\u0629 \u0627\u0644\u0644\u063a\u0627\u062a \u0628\u0639\u062f. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u0641\u062a\u062d\u0647\u0627 \u0627\u0644\u0622\u0646. \u064a\u064f\u062d\u0641\u0638 \u0639\u0644\u0649 \u0647\u0630\u0627 \u0627\u0644\u062c\u0647\u0627\u0632 \u0641\u0642\u0637\u060c \u0648\u064a\u0645\u0643\u0646\u0643 \u0627\u0644\u0639\u0648\u062f\u0629 \u0644\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0641\u064a \u0623\u064a \u0648\u0642\u062a \u0645\u0646 \u0642\u0627\u0626\u0645\u0629 \u0627\u0644\u0644\u063a\u0627\u062a \u0641\u064a Claude.",
  "heUiTip": "\u0627\u0644\u0648\u0627\u062c\u0647\u0629 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0645\u0641\u0639\u0651\u0644\u0629\u060c \u0644\u0630\u0627 \u0633\u062a\u0643\u0648\u0646 \u0627\u0644\u0646\u0635\u0648\u0635 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0628\u064a\u0646\u0645\u0627 \u064a\u0628\u0642\u0649 \u0627\u0644\u0634\u0631\u064a\u0637 \u0627\u0644\u062c\u0627\u0646\u0628\u064a \u0639\u0644\u0649 \u0627\u0644\u064a\u0633\u0627\u0631. \u0644\u0648\u0627\u062c\u0647\u0629 \u0643\u0627\u0645\u0644\u0629 \u0645\u0646 \u0627\u0644\u064a\u0645\u064a\u0646 \u0644\u0644\u064a\u0633\u0627\u0631\u060c \u0623\u0648\u0642\u0641 \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631.",
  "ccTitle": "\u0631\u062f\u0648\u062f Claude Code \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629",
  "ccDesc": "\u063a\u0627\u0644\u0628\u064b\u0627 \u0645\u0627 \u064a\u0631\u062f Claude Code \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u062d\u062a\u0649 \u0639\u0646\u062f \u0627\u0644\u0643\u062a\u0627\u0628\u0629 \u0644\u0647 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u062c\u0628\u0631\u0647 \u0639\u0644\u0649 \u0627\u0644\u0631\u062f \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629: \u064a\u062a\u0644\u0642\u0649 \u062a\u0630\u0643\u064a\u0631\u0627\u062a \u0637\u0648\u0627\u0644 \u0627\u0644\u062c\u0644\u0633\u0629\u060c \u0648\u0625\u0630\u0627 \u0643\u064f\u062a\u0628\u062a \u0627\u0644\u0625\u062c\u0627\u0628\u0629 \u0627\u0644\u0646\u0647\u0627\u0626\u064a\u0629 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u062a\u064f\u0639\u0627\u062f \u0625\u0644\u064a\u0647 \u0644\u064a\u0643\u062a\u0628\u0647\u0627 \u0645\u0646 \u062c\u062f\u064a\u062f. \u062a\u0628\u0642\u0649 \u0627\u0644\u0623\u0643\u0648\u0627\u062f \u0648\u0627\u0644\u0623\u0648\u0627\u0645\u0631 \u0628\u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u064a\u0646\u0637\u0628\u0642 \u0641\u0642\u0637 \u0639\u0644\u0649 \u062a\u0628\u0648\u064a\u0628 Code (\u0648\u0639\u0644\u0649 Claude Code \u0641\u064a \u0627\u0644\u0637\u0631\u0641\u064a\u0629).",
  "autoTitle": "\u0625\u0639\u0627\u062f\u0629 \u0627\u0644\u062a\u0637\u0628\u064a\u0642 \u062a\u0644\u0642\u0627\u0626\u064a\u064b\u0627 \u0628\u0639\u062f \u062a\u062d\u062f\u064a\u062b\u0627\u062a Claude",
  "autoDesc": "\u0643\u0644 \u062a\u062d\u062f\u064a\u062b \u0644\u0640 Claude \u064a\u0648\u0642\u0641 \u0639\u0645\u0644 \u0627\u0644\u0628\u0627\u062a\u0634. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u0643\u062a\u0634\u0641 \u0627\u0644\u062a\u062d\u062f\u064a\u062b \u0648\u064a\u0639\u064a\u062f \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u062a\u0644\u0642\u0627\u0626\u064a\u064b\u0627.",
  "autoNeedsPatch": "\u064a\u0645\u0643\u0646\u0643 \u062a\u0641\u0639\u064a\u0644\u0647 \u0628\u0639\u062f \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u0644\u0644\u0645\u0631\u0629 \u0627\u0644\u0623\u0648\u0644\u0649.",
  "apply": "\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634",
  "applyNote": "\u0633\u064a\u062a\u0645 \u0625\u063a\u0644\u0627\u0642 Claude \u0648\u0625\u0639\u0627\u062f\u0629 \u0641\u062a\u062d\u0647",
  "remove": "\u0625\u0632\u0627\u0644\u0629 \u0627\u0644\u0628\u0627\u062a\u0634",
  "shortcut": "\u0627\u062e\u062a\u0635\u0627\u0631 \u0627\u0644\u0628\u0627\u062a\u0634",
  "shortcutNote": "\u0644\u0625\u0639\u0627\u062f\u0629 \u0627\u0644\u062a\u0637\u0628\u064a\u0642 \u064a\u062f\u0648\u064a\u064b\u0627",
  "shortcutTip": "\u064a\u0646\u0634\u0626 \u0627\u062e\u062a\u0635\u0627\u0631\u064b\u0627 \u0639\u0644\u0649 \u0633\u0637\u062d \u0627\u0644\u0645\u0643\u062a\u0628 \u0644\u0647\u0630\u0627 \u0627\u0644\u0628\u0627\u062a\u0634 (\u0648\u0644\u064a\u0633 \u0644\u0640 Claude). \u0628\u0639\u062f \u0623\u064a \u062a\u062d\u062f\u064a\u062b \u0644\u0640 Claude\u060c \u0627\u0636\u063a\u0637 \u0639\u0644\u064a\u0647 \u0645\u0631\u062a\u064a\u0646 \u0644\u0625\u0639\u0627\u062f\u0629 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634. \u0644\u0627 \u062d\u0627\u062c\u0629 \u0644\u0647 \u0625\u0630\u0627 \u0643\u0627\u0646 \u0625\u0639\u0627\u062f\u0629 \u0627\u0644\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u062a\u0644\u0642\u0627\u0626\u064a \u0645\u0641\u0639\u0651\u0644\u064b\u0627.",
  "hintChanged": "\u062a\u063a\u064a\u0651\u0631\u062a \u0627\u0644\u0625\u0639\u062f\u0627\u062f\u0627\u062a. \u0627\u0636\u063a\u0637 \u0639\u0644\u0649 \"\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634\" \u0644\u062a\u0641\u0639\u064a\u0644\u0647\u0627.",
  "hintUpdate": "\u062a\u0645 \u062a\u062d\u062f\u064a\u062b Claude \u0625\u0644\u0649 \u0627\u0644\u0625\u0635\u062f\u0627\u0631 {0} \u0623\u062b\u0646\u0627\u0621 \u0627\u0633\u062a\u062e\u062f\u0627\u0645\u0643 \u0644\u0647\u060c \u0644\u0630\u0644\u0643 \u0644\u0645 \u064a\u064f\u0637\u0628\u064e\u0651\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u0628\u0639\u062f. \u0627\u0636\u063a\u0637 \u0639\u0644\u0649 \"\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634\" \u0639\u0646\u062f\u0645\u0627 \u064a\u0646\u0627\u0633\u0628\u0643 (\u0633\u064a\u062a\u0645 \u0625\u063a\u0644\u0627\u0642 Claude \u0648\u0625\u0639\u0627\u062f\u0629 \u0641\u062a\u062d\u0647)\u060c \u0623\u0648 \u0623\u063a\u0644\u0642 \u0647\u0630\u0647 \u0627\u0644\u0646\u0627\u0641\u0630\u0629: \u0633\u064a\u064f\u0637\u0628\u064e\u0651\u0642 \u0641\u064a \u0627\u0644\u0645\u0631\u0629 \u0627\u0644\u0642\u0627\u062f\u0645\u0629 \u0627\u0644\u062a\u064a \u064a\u064f\u0641\u062a\u062d \u0641\u064a\u0647\u0627 Claude.",
  "hintIdle": "\u063a\u064a\u0631 \u0645\u062a\u0623\u0643\u062f\u061f \u0627\u062a\u0631\u0643 \u0627\u0644\u0625\u0639\u062f\u0627\u062f\u0627\u062a \u0643\u0645\u0627 \u0647\u064a \u0648\u0627\u0636\u063a\u0637 \u0639\u0644\u0649 \"\u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634\".",
  "busy": "\u062c\u0627\u0631\u064d \u0627\u0644\u0639\u0645\u0644... \u064a\u064f\u0631\u062c\u0649 \u0625\u0628\u0642\u0627\u0621 \u0647\u0630\u0647 \u0627\u0644\u0646\u0627\u0641\u0630\u0629 \u0645\u0641\u062a\u0648\u062d\u0629.",
  "busyAuto": "\u062c\u0627\u0631\u064d \u0625\u0639\u0627\u062f\u0629 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u062a\u0644\u0642\u0627\u0626\u064a\u064b\u0627. \u064a\u064f\u0631\u062c\u0649 \u0625\u0628\u0642\u0627\u0621 \u0647\u0630\u0647 \u0627\u0644\u0646\u0627\u0641\u0630\u0629 \u0645\u0641\u062a\u0648\u062d\u0629.",
  "doneApply": "\u2713 \u062a\u0645 \u0628\u0646\u062c\u0627\u062d! \u062a\u0645 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u0648\u0625\u0639\u0627\u062f\u0629 \u0641\u062a\u062d Claude.",
  "doneAuto": "\u2713 \u062a\u0645 \u0628\u0646\u062c\u0627\u062d! \u062a\u0645 \u0625\u0639\u0627\u062f\u0629 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634\u060c \u0648\u064a\u0645\u0643\u0646\u0643 \u0625\u063a\u0644\u0627\u0642 \u0647\u0630\u0647 \u0627\u0644\u0646\u0627\u0641\u0630\u0629.",
  "doneRemove": "\u062a\u0645. \u0639\u0627\u062f Claude \u0625\u0644\u0649 \u0645\u0644\u0641\u0627\u062a\u0647 \u0627\u0644\u0623\u0635\u0644\u064a\u0629.",
  "doneOther": "\u062a\u0645.",
  "failed": "\u062d\u062f\u062b \u062e\u0637\u0623 \u0645\u0627. \u0627\u0644\u062a\u0641\u0627\u0635\u064a\u0644 \u0645\u0648\u062c\u0648\u062f\u0629 \u0641\u064a \u0627\u0644\u0633\u062c\u0644.",
  "logTitle": "\u0627\u0644\u0633\u062c\u0644",
  "logEmpty": "\u0633\u064a\u0638\u0647\u0631 \u0647\u0646\u0627 \u0643\u0644 \u0645\u0627 \u062a\u0642\u0648\u0645 \u0628\u0647 \u0627\u0644\u0623\u062f\u0627\u0629 \u062e\u0637\u0648\u0629 \u0628\u062e\u0637\u0648\u0629.",
  "copy": "\u0646\u0633\u062e",
  "copied": "\u062a\u0645 \u0627\u0644\u0646\u0633\u062e",
  "openLog": "\u0641\u062a\u062d \u0645\u0644\u0641 \u0627\u0644\u0633\u062c\u0644",
  "confirmTitle": "\u0623\u062f\u0627\u0629 \u062a\u0639\u062f\u064a\u0644 Claude Desktop",
  "confirmApply": "\u0633\u064a\u062a\u0645 \u0625\u063a\u0644\u0627\u0642 Claude Desktop \u0648\u062e\u062f\u0645\u0629 \u0627\u0644\u062e\u0644\u0641\u064a\u0629 \u0627\u0644\u062e\u0627\u0635\u0629 \u0628\u0647\u060c \u062b\u0645 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u0648\u0625\u0639\u0627\u062f\u0629 \u0641\u062a\u062d Claude.\n\n\u0647\u0644 \u062a\u0631\u064a\u062f \u0627\u0644\u0645\u062a\u0627\u0628\u0639\u0629\u061f",
  "confirmRemove": "\u0633\u064a\u062a\u0645 \u0625\u063a\u0644\u0627\u0642 Claude Desktop \u0648\u0627\u0633\u062a\u0639\u0627\u062f\u0629 \u0645\u0644\u0641\u0627\u062a\u0647 \u0627\u0644\u0623\u0635\u0644\u064a\u0629.\n\n\u0647\u0644 \u062a\u0631\u064a\u062f \u0627\u0644\u0645\u062a\u0627\u0628\u0639\u0629\u061f",
  "askAutoRepatch": "\u0643\u0644 \u062a\u062d\u062f\u064a\u062b \u0644\u0640 Claude \u064a\u0648\u0642\u0641 \u0639\u0645\u0644 \u0627\u0644\u0628\u0627\u062a\u0634.\n\n\u0647\u0644 \u062a\u0631\u064a\u062f \u0627\u0643\u062a\u0634\u0627\u0641 \u0627\u0644\u062a\u062d\u062f\u064a\u062b\u0627\u062a \u0648\u0625\u0639\u0627\u062f\u0629 \u062a\u0637\u0628\u064a\u0642 \u0627\u0644\u0628\u0627\u062a\u0634 \u062a\u0644\u0642\u0627\u0626\u064a\u064b\u0627\u061f (\u0645\u064f\u0648\u0635\u0649 \u0628\u0647)",
  "waitBusy": "\u064a\u064f\u0631\u062c\u0649 \u0627\u0644\u0627\u0646\u062a\u0638\u0627\u0631 \u062d\u062a\u0649 \u064a\u0646\u062a\u0647\u064a \u0627\u0644\u0625\u062c\u0631\u0627\u0621 \u0627\u0644\u062d\u0627\u0644\u064a.",
  "langEn": "English",
  "langAr": "\u0627\u0644\u0639\u0631\u0628\u064a\u0629",
  "langHe": "\u05e2\u05d1\u05e8\u05d9\u05ea",
  "fontPlacement": "\u0645\u062a\u0649 \u064a\u0638\u0647\u0631 \u0627\u0644\u062e\u0637",
  "placeEverywhere": "\u062f\u0627\u0626\u0645\u064b\u0627",
  "placeSettings": "\u0641\u0642\u0637 \u0639\u0646\u062f \u062a\u0641\u0639\u064a\u0644\u0647 \u0645\u0646 \u0625\u0639\u062f\u0627\u062f\u0627\u062a Claude",
  "placeSettingsTip": "\u062f\u0627\u062e\u0644 Claude: Settings > Appearance > Interface font > System (\u064a\u0638\u0647\u0631 \u0628\u0627\u0633\u0645 \"System \u00b7 {0}\"). \u0644\u0627\u0633\u062a\u062e\u062f\u0627\u0645\u0647 \u0641\u064a \u0627\u0644\u0631\u062f\u0648\u062f \u0623\u064a\u0636\u064b\u0627\u060c \u0627\u062e\u062a\u0631 \"Match interface\" \u062a\u062d\u062a Response font. \u0623\u064a \u062e\u064a\u0627\u0631 \u0622\u062e\u0631 \u0647\u0646\u0627\u0643 \u064a\u0648\u0642\u0641\u0647.",
  "picRtl": "React \u0647\u064a \u0645\u0643\u062a\u0628\u0629 \u0634\u0627\u0626\u0639\u0629 \u0644\u0628\u0646\u0627\u0621 \u0627\u0644\u0648\u0627\u062c\u0647\u0627\u062a.",
  "picUiA": "\u0645\u062d\u0627\u062f\u062b\u0629 \u062c\u062f\u064a\u062f\u0629",
  "picUiB": "\u0627\u0644\u0645\u0634\u0627\u0631\u064a\u0639",
  "picUiC": "\u0627\u0644\u0625\u0639\u062f\u0627\u062f\u0627\u062a",
  "picCcAsk": "\u0623\u0635\u0644\u062d \u0647\u0630\u0627 \u0627\u0644\u062e\u0637\u0623",
  "picCcReply": "\u0633\u0623\u0641\u062d\u0635 \u0627\u0644\u0645\u0644\u0641 \u0627\u0644\u0622\u0646.",
  "rtlShort": "\u064a\u062d\u0627\u0630\u064a \u0627\u0644\u0646\u0635 \u0627\u0644\u0639\u0631\u0628\u064a \u0644\u0644\u064a\u0645\u064a\u0646 \u062d\u062a\u0649 \u0639\u0646\u062f\u0645\u0627 \u062a\u0628\u062f\u0623 \u0627\u0644\u0641\u0642\u0631\u0629 \u0623\u0648 \u0627\u0644\u0642\u0627\u0626\u0645\u0629 \u0623\u0648 \u0627\u0644\u062c\u062f\u0648\u0644 \u0628\u0643\u0644\u0645\u0629 \u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629\u060c \u0648\u0647\u0648 \u0645\u0627 \u0644\u0627 \u064a\u0641\u0639\u0644\u0647 Claude \u0646\u0641\u0633\u0647 \u0628\u0639\u062f.",
  "heUiShort": "\u0642\u0627\u0645\u062a Anthropic \u0628\u062a\u0631\u062c\u0645\u0629 Claude \u0625\u0644\u0649 \u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0644\u0643\u0646\u0647\u0627 \u0644\u0627 \u062a\u0632\u0627\u0644 \u0645\u062e\u0641\u064a\u0629. \u0647\u0630\u0627 \u0627\u0644\u062e\u064a\u0627\u0631 \u064a\u0641\u062a\u062d\u0647\u0627 \u0644\u0643 \u0642\u0628\u0644 \u0627\u0644\u062c\u0645\u064a\u0639.",
  "ccShort": "\u064a\u062c\u0628\u0631 Claude Code \u0639\u0644\u0649 \u0627\u0644\u0631\u062f \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0628\u062f\u0644\u064b\u0627 \u0645\u0646 \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629. \u0644\u062a\u0628\u0648\u064a\u0628 Code \u0648\u0627\u0644\u0637\u0631\u0641\u064a\u0629 \u0641\u0642\u0637.",
  "moreTitle": "\u062e\u064a\u0627\u0631\u0627\u062a \u0625\u0636\u0627\u0641\u064a\u0629",
  "moreNone": "\u0627\u0644\u0645\u062a\u0635\u0641\u062d \u0627\u0644\u0645\u062f\u0645\u062c\u060c \u0627\u0644\u062e\u0637 \u0627\u0644\u0645\u062e\u0635\u0651\u0635\u060c \u0648\u062a\u062e\u0637\u064a\u0637 \u0627\u0644\u0646\u0627\u0641\u0630\u0629. \u064a\u0645\u0643\u0646 \u0644\u0645\u0639\u0638\u0645 \u0627\u0644\u0645\u0633\u062a\u062e\u062f\u0645\u064a\u0646 \u062a\u062e\u0637\u064a\u0647\u0627.",
  "moreOn": "\u0645\u0641\u0639\u0651\u0644 \u0627\u0644\u0622\u0646: {0}",
  "localeLabel": "\u0635\u064a\u063a\u0629 \u0627\u0644\u0625\u0646\u062c\u0644\u064a\u0632\u064a\u0629 \u0644\u0644\u062a\u0648\u0627\u0631\u064a\u062e \u0648\u0627\u0644\u0645\u0648\u0627\u0642\u0639",
  "logShow": "\u0639\u0631\u0636 \u0627\u0644\u0633\u062c\u0644",
  "logHide": "\u0627\u0644\u0639\u0648\u062f\u0629 \u0644\u0644\u0625\u0639\u062f\u0627\u062f\u0627\u062a",
  "layoutNote": "\u062e\u064a\u0627\u0631 \"\u0625\u0628\u0642\u0627\u0621 \u062a\u062e\u0637\u064a\u0637 \u0627\u0644\u0646\u0627\u0641\u0630\u0629 \u0645\u0646 \u0627\u0644\u064a\u0633\u0627\u0631 \u0644\u0644\u064a\u0645\u064a\u0646\" \u0645\u0641\u0639\u0651\u0644: \u0633\u062a\u0643\u0648\u0646 \u0646\u0635\u0648\u0635 \u0627\u0644\u0648\u0627\u062c\u0647\u0629 \u0628\u0627\u0644\u0639\u0631\u0628\u064a\u0629 \u0644\u0643\u0646 \u0627\u0644\u0634\u0631\u064a\u0637 \u0627\u0644\u062c\u0627\u0646\u0628\u064a \u0633\u064a\u0628\u0642\u0649 \u0639\u0644\u0649 \u0627\u0644\u064a\u0633\u0627\u0631. \u0644\u0648\u0627\u062c\u0647\u0629 \u0643\u0627\u0645\u0644\u0629 \u0645\u0646 \u0627\u0644\u064a\u0645\u064a\u0646 \u0644\u0644\u064a\u0633\u0627\u0631\u060c \u0623\u0648\u0642\u0641\u0647 \u0645\u0646 \"\u062e\u064a\u0627\u0631\u0627\u062a \u0625\u0636\u0627\u0641\u064a\u0629\"."
 }
}
// --- PATCHER GUI STRINGS END ---
'@

# Hebrew for the log lines, as [English template, Hebrew] pairs; {0}, {1}... stand
# for the variable parts. Source of truth: src/patcher-gui-log-he.json. Translated
# only on display: patch.log and this console stay in English.
$PATCHER_GUI_LOG_HE = @'
// --- PATCHER GUI LOG HE START ---
[
["all text","\u05db\u05dc \u05d4\u05d8\u05e7\u05e1\u05d8"],
["Arabic/Persian text only","\u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05e8\u05d1\u05d9\u05ea \u05d5\u05d1\u05e4\u05e8\u05e1\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3"],
["Hebrew text only","\u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d1\u05dc\u05d1\u05d3"],
["always on","\u05e4\u05d5\u05e2\u05dc \u05ea\u05de\u05d9\u05d3"],
["on via Claude Settings > Interface font > System","\u05de\u05d5\u05e4\u05e2\u05dc \u05de\u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3"],
["your Desktop","\u05e9\u05d5\u05dc\u05d7\u05df \u05d4\u05e2\u05d1\u05d5\u05d3\u05d4 \u05e9\u05dc\u05db\u05dd"],
["the shared Public Desktop (visible to all accounts)","\u05e9\u05d5\u05dc\u05d7\u05df \u05d4\u05e2\u05d1\u05d5\u05d3\u05d4 \u05d4\u05e6\u05d9\u05d1\u05d5\u05e8\u05d9 (\u05d2\u05dc\u05d5\u05d9 \u05dc\u05db\u05dc \u05d4\u05d7\u05e9\u05d1\u05d5\u05e0\u05d5\u05ea)"],
["Running","\u05e4\u05d5\u05e2\u05dc"],
["Stopped","\u05e0\u05e2\u05e6\u05e8"],
["yes","\u05db\u05df"],
["no","\u05dc\u05d0"],
["Persisted custom-font config is invalid; ignoring it.","\u05d4\u05d2\u05d3\u05e8\u05ea \u05d4\u05e4\u05d5\u05e0\u05d8 \u05d4\u05e9\u05de\u05d5\u05e8\u05d4 \u05dc\u05d0 \u05ea\u05e7\u05d9\u05e0\u05d4, \u05d5\u05dc\u05db\u05df \u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05de\u05e0\u05d4."],
["Ignoring font scope '{0}': must be 'all', 'arabic' or 'hebrew'.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05d9\u05e7\u05e3 \u05d4\u05e4\u05d5\u05e0\u05d8 {0}. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: all, arabic \u05d0\u05d5 hebrew."],
["Ignoring font placement '{0}': must be 'everywhere' or 'settings'.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d0\u05d5\u05e4\u05df \u05d4\u05d4\u05e4\u05e2\u05dc\u05d4 {0}. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: everywhere \u05d0\u05d5 settings."],
["Custom font disabled ('none'); persisted config cleared.","\u05d4\u05e4\u05d5\u05e0\u05d8 \u05d4\u05de\u05d5\u05ea\u05d0\u05dd \u05db\u05d5\u05d1\u05d4, \u05d5\u05d4\u05d4\u05d2\u05d3\u05e8\u05d4 \u05d4\u05e9\u05de\u05d5\u05e8\u05d4 \u05e0\u05de\u05d7\u05e7\u05d4."],
["Ignoring custom font '{0}' ({1}): only letters, digits, spaces, hyphens, dots and underscores are allowed (max 63 chars).","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e4\u05d5\u05e0\u05d8 {0} ({1}). \u05de\u05d5\u05ea\u05e8 \u05dc\u05d4\u05e9\u05ea\u05de\u05e9 \u05e8\u05e7 \u05d1\u05d0\u05d5\u05ea\u05d9\u05d5\u05ea \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05e1\u05e4\u05e8\u05d5\u05ea, \u05e8\u05d5\u05d5\u05d7\u05d9\u05dd, \u05de\u05e7\u05e4\u05d9\u05dd, \u05e0\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05e7\u05d5\u05d5\u05d9\u05dd \u05ea\u05d7\u05ea\u05d5\u05e0\u05d9\u05dd, \u05e2\u05d3 63 \u05ea\u05d5\u05d5\u05d9\u05dd."],
["Ignoring custom font '{0}': only letters, digits, spaces, hyphens, dots and underscores are allowed (max 63 chars).","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e4\u05d5\u05e0\u05d8 {0}. \u05de\u05d5\u05ea\u05e8 \u05dc\u05d4\u05e9\u05ea\u05de\u05e9 \u05e8\u05e7 \u05d1\u05d0\u05d5\u05ea\u05d9\u05d5\u05ea \u05d1\u05d0\u05e0\u05d2\u05dc\u05d9\u05ea, \u05e1\u05e4\u05e8\u05d5\u05ea, \u05e8\u05d5\u05d5\u05d7\u05d9\u05dd, \u05de\u05e7\u05e4\u05d9\u05dd, \u05e0\u05e7\u05d5\u05d3\u05d5\u05ea \u05d5\u05e7\u05d5\u05d5\u05d9\u05dd \u05ea\u05d7\u05ea\u05d5\u05e0\u05d9\u05dd, \u05e2\u05d3 63 \u05ea\u05d5\u05d5\u05d9\u05dd."],
["Custom font '{0}' (scope: {1}, placement: {2}, {3}) persisted for future re-patches.","\u05d4\u05e4\u05d5\u05e0\u05d8 {0} \u05e0\u05e9\u05de\u05e8 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea (\u05d4\u05d9\u05e7\u05e3: {1}, \u05d4\u05e4\u05e2\u05dc\u05d4: {2}, \u05de\u05e7\u05d5\u05e8: {3})."],
["Could not persist the custom font choice: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e9\u05de\u05d5\u05e8 \u05d0\u05ea \u05d1\u05d7\u05d9\u05e8\u05ea \u05d4\u05e4\u05d5\u05e0\u05d8: {0}"],
["Browser fingerprint fix enabled and persisted for future re-patches.","\u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05d1\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4 \u05d4\u05d5\u05e4\u05e2\u05dc\u05d4 \u05d5\u05e0\u05e9\u05de\u05e8\u05d4 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Browser fingerprint fix disabled; persisted config cleared.","\u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05d1\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4 \u05db\u05d5\u05d1\u05ea\u05d4, \u05d5\u05d4\u05d4\u05d2\u05d3\u05e8\u05d4 \u05d4\u05e9\u05de\u05d5\u05e8\u05d4 \u05e0\u05de\u05d7\u05e7\u05d4."],
["Ignoring -FixBrowserFingerprint '{0}': must be 'on' or 'off'.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc FixBrowserFingerprint. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: on \u05d0\u05d5 off."],
["Browser fingerprint preload skipped: state dir not secured.","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e2\u05d6\u05e8 \u05e9\u05dc \u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1: \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 \u05dc\u05d0 \u05de\u05d0\u05d5\u05d1\u05d8\u05d7\u05ea."],
["Browser fingerprint preload skipped: could not replace the existing file.","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e2\u05d6\u05e8 \u05e9\u05dc \u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1: \u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05d7\u05dc\u05d9\u05e3 \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e7\u05d9\u05d9\u05dd."],
["Browser fingerprint preload written to {0}","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e2\u05d6\u05e8 \u05e9\u05dc \u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05e0\u05db\u05ea\u05d1 \u05d0\u05dc {0}"],
["Browser fingerprint preload skipped: {0}","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e2\u05d6\u05e8 \u05e9\u05dc \u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1: {0}"],
["Browser fingerprint preload removed.","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05e2\u05d6\u05e8 \u05e9\u05dc \u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05d4\u05d5\u05e1\u05e8."],
["Could not remove {0}: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05e1\u05d9\u05e8 \u05d0\u05ea {0}: {1}"],
["Language of options E and F set to '{0}' and persisted for future re-patches.","\u05e9\u05e4\u05ea \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea E \u05d5-F \u05d4\u05d5\u05d2\u05d3\u05e8\u05d4 \u05dc-{0} \u05d5\u05e0\u05e9\u05de\u05e8\u05d4 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Ignoring -AssistLanguage '{0}': must be he, ar or auto.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc AssistLanguage. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: he, ar \u05d0\u05d5 auto."],
["RTL text fix set to '{0}' and persisted for future re-patches.","\u05db\u05d9\u05d5\u05d5\u05df \u05d4\u05d8\u05e7\u05e1\u05d8 \u05d4\u05d5\u05d2\u05d3\u05e8 \u05dc-{0} \u05d5\u05e0\u05e9\u05de\u05e8 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Ignoring -Rtl '{0}': must be 'on' or 'off'.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc Rtl. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: on \u05d0\u05d5 off."],
["English app locale disabled; persisted config cleared.","\u05e4\u05e8\u05d9\u05e1\u05ea \u05d4\u05d7\u05dc\u05d5\u05df \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df \u05db\u05d5\u05d1\u05ea\u05d4, \u05d5\u05d4\u05d4\u05d2\u05d3\u05e8\u05d4 \u05d4\u05e9\u05de\u05d5\u05e8\u05d4 \u05e0\u05de\u05d7\u05e7\u05d4."],
["English app locale set to {0} and persisted for future re-patches.","\u05e4\u05e8\u05d9\u05e1\u05ea \u05d4\u05d7\u05dc\u05d5\u05df \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df \u05d4\u05d5\u05d2\u05d3\u05e8\u05d4 \u05dc-{0} \u05d5\u05e0\u05e9\u05de\u05e8\u05d4 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Ignoring -ForceEnglishLocale '{0}': must be on, off, en-GB or en-US.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc ForceEnglishLocale. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: on, off, en-GB \u05d0\u05d5 en-US."],
["Hebrew interface set to '{0}' and persisted for future re-patches.","\u05d4\u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d4\u05d5\u05d2\u05d3\u05e8 \u05dc-{0} \u05d5\u05e0\u05e9\u05de\u05e8 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Ignoring -HebrewUi '{0}': must be auto, menu or off.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc HebrewUi. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: auto, menu \u05d0\u05d5 off."],
["Claude Code in Hebrew set to '{0}' and persisted for future re-patches.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d4\u05d5\u05d2\u05d3\u05e8 \u05dc-{0} \u05d5\u05e0\u05e9\u05de\u05e8 \u05d2\u05dd \u05dc\u05d4\u05d7\u05dc\u05d5\u05ea \u05d4\u05d1\u05d0\u05d5\u05ea."],
["Ignoring -ClaudeCodeHebrew '{0}': must be 'on' or 'off'.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de\u05d4\u05e2\u05e8\u05da {0} \u05e9\u05dc ClaudeCodeHebrew. \u05d4\u05e2\u05e8\u05db\u05d9\u05dd \u05d4\u05d0\u05e4\u05e9\u05e8\u05d9\u05d9\u05dd: on \u05d0\u05d5 off."],
["Claude Code in Hebrew: your user folder was not found; skipped.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0\u05d4, \u05d5\u05dc\u05db\u05df \u05d4\u05e9\u05dc\u05d1 \u05d3\u05d5\u05dc\u05d2."],
["Claude Code in Hebrew: Node.js was not found; skipped.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: Node.js \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0, \u05d5\u05dc\u05db\u05df \u05d4\u05e9\u05dc\u05d1 \u05d3\u05d5\u05dc\u05d2."],
["Claude Code in Hebrew: state dir not secured; skipped.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 \u05dc\u05d0 \u05de\u05d0\u05d5\u05d1\u05d8\u05d7\u05ea, \u05d5\u05dc\u05db\u05df \u05d4\u05e9\u05dc\u05d1 \u05d3\u05d5\u05dc\u05d2."],
["Claude Code in Hebrew: {0}","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: {0}"],
["Claude Code in Hebrew set up in {0} (hooks: {1}, output style: {2}, CLAUDE.md: {3}). New Claude Code sessions pick it up.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d4\u05d5\u05d2\u05d3\u05e8 \u05d1\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0} (hooks: {1}, \u05e1\u05d2\u05e0\u05d5\u05df \u05e4\u05dc\u05d8: {2}, CLAUDE.md: {3}). \u05d6\u05d4 \u05d9\u05d9\u05db\u05e0\u05e1 \u05dc\u05ea\u05d5\u05e7\u05e3 \u05d1\u05e1\u05e9\u05e0\u05d9\u05dd \u05d7\u05d3\u05e9\u05d9\u05dd \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3."],
["Claude Code in Hebrew removed from {0}.","\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d4\u05d5\u05e1\u05e8 \u05de\u05d4\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0}."],
["Hebrew hooks of your own are already set ({0}); not adding a second set.","\u05db\u05d1\u05e8 \u05de\u05d5\u05d2\u05d3\u05e8\u05d9\u05dd \u05d0\u05e6\u05dc\u05db\u05dd hooks \u05dc\u05e2\u05d1\u05e8\u05d9\u05ea ({0}), \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05e0\u05d5\u05e1\u05e4\u05d5 \u05d7\u05d3\u05e9\u05d9\u05dd."],
["An output style named \"hebrew\" already exists ({0}); using it.","\u05db\u05d1\u05e8 \u05e7\u05d9\u05d9\u05dd \u05e1\u05d2\u05e0\u05d5\u05df \u05e4\u05dc\u05d8 \u05d1\u05e9\u05dd hebrew ({0}), \u05d5\u05d4\u05d5\u05d0 \u05d6\u05d4 \u05e9\u05d1\u05e9\u05d9\u05de\u05d5\u05e9."],
["CLAUDE.md already has a language section; left as is.","\u05d1\u05e7\u05d5\u05d1\u05e5 CLAUDE.md \u05db\u05d1\u05e8 \u05d9\u05e9 \u05d7\u05dc\u05e7 \u05e2\u05dc \u05e9\u05e4\u05d4, \u05d5\u05dc\u05db\u05df \u05d4\u05d5\u05d0 \u05e0\u05e9\u05d0\u05e8 \u05db\u05de\u05d5 \u05e9\u05d4\u05d5\u05d0."],
["{0} is not valid JSON; its hook entries were left in place.","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05d0\u05d9\u05e0\u05d5 JSON \u05ea\u05e7\u05d9\u05df, \u05d5\u05dc\u05db\u05df \u05d4-hooks \u05e9\u05d1\u05d5 \u05e0\u05e9\u05d0\u05e8\u05d5 \u05d1\u05de\u05e7\u05d5\u05de\u05dd."],
["State dir '{0}' is a reparse point -- removing planted junction/symlink.","\u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 {0} \u05d4\u05d9\u05d0 \u05e7\u05d9\u05e9\u05d5\u05e8 \u05d5\u05dc\u05d0 \u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 \u05e8\u05d2\u05d9\u05dc\u05d4. \u05d4\u05e7\u05d9\u05e9\u05d5\u05e8 \u05d4\u05d7\u05e9\u05d5\u05d3 \u05de\u05d5\u05e1\u05e8."],
["State dir '{0}' is still a reparse point after cleanup -- refusing to trust it.","\u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 {0} \u05e2\u05d3\u05d9\u05d9\u05df \u05e7\u05d9\u05e9\u05d5\u05e8 \u05d2\u05dd \u05d0\u05d7\u05e8\u05d9 \u05d4\u05e0\u05d9\u05e7\u05d5\u05d9, \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1\u05d4."],
["State dir '{0}' owner is {1} (not Administrators/SYSTEM) -- refusing to trust it.","\u05d4\u05d1\u05e2\u05dc\u05d9\u05dd \u05e9\u05dc \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 {0} \u05d4\u05d5\u05d0 {1} \u05d5\u05dc\u05d0 \u05de\u05e0\u05d4\u05dc \u05d4\u05de\u05e2\u05e8\u05db\u05ea, \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1\u05d4."],
["State dir '{0}' still inherits ACEs (inheritance not disabled) -- refusing to trust it.","\u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 {0} \u05e2\u05d3\u05d9\u05d9\u05df \u05d9\u05d5\u05e8\u05e9\u05ea \u05d4\u05e8\u05e9\u05d0\u05d5\u05ea, \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1\u05d4."],
["State dir '{0}' still grants Users write access -- refusing to trust it.","\u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05e8\u05d2\u05d9\u05dc\u05d9\u05dd \u05e2\u05d3\u05d9\u05d9\u05df \u05d9\u05db\u05d5\u05dc\u05d9\u05dd \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 {0}, \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1\u05d4."],
["Protect-RtlStateDir failed: {0}","\u05d0\u05d1\u05d8\u05d7\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1 \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Could not remove existing '{0}' before rewrite: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05e1\u05d9\u05e8 \u05d0\u05ea {0} \u05dc\u05e4\u05e0\u05d9 \u05db\u05ea\u05d9\u05d1\u05d4 \u05de\u05d7\u05d3\u05e9: {1}"],
["State dir could not be secured; not recording patch state (auto-update will stay disabled).","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05de\u05e6\u05d1 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05d0 \u05e0\u05e8\u05e9\u05dd (\u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05ea\u05d9\u05e9\u05d0\u05e8 \u05db\u05d1\u05d5\u05d9\u05d4)."],
["Patch state recorded at {0} (version: {1})","\u05de\u05e6\u05d1 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e0\u05e8\u05e9\u05dd \u05d1\u05e7\u05d5\u05d1\u05e5 {0} (\u05d2\u05e8\u05e1\u05d4: {1})"],
["Failed to save patch state: {0}","\u05e9\u05de\u05d9\u05e8\u05ea \u05de\u05e6\u05d1 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["State dir could not be secured; auto re-patch failure not recorded.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05db\u05e9\u05dc \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05dc\u05d0 \u05e0\u05e8\u05e9\u05dd."],
["Auto re-patch failed {0} time(s) in a row for Claude v{1}.","\u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e0\u05db\u05e9\u05dc\u05d4 \u05d1\u05e8\u05e6\u05e3 (\u05de\u05e1\u05e4\u05e8 \u05e4\u05e2\u05de\u05d9\u05dd: {0}) \u05e2\u05d1\u05d5\u05e8 \u05e7\u05dc\u05d5\u05d3 \u05d1\u05d2\u05e8\u05e1\u05d4 {1}."],
["Could not write the watcher pause to {0}: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e8\u05e9\u05d5\u05dd \u05d0\u05ea \u05d4\u05e9\u05d4\u05d9\u05d9\u05ea \u05d4\u05de\u05e2\u05e7\u05d1 \u05d1\u05e7\u05d5\u05d1\u05e5 {0}: {1}"],
["Auto re-patch is paused until {0} so Claude isn't closed again and again.","\u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05de\u05d5\u05e9\u05d4\u05d9\u05ea \u05e2\u05d3 {0}, \u05db\u05d3\u05d9 \u05e9\u05e7\u05dc\u05d5\u05d3 \u05dc\u05d0 \u05d9\u05d9\u05e1\u05d2\u05e8 \u05e9\u05d5\u05d1 \u05d5\u05e9\u05d5\u05d1."],
["The watcher will retry once on the next Claude launch; repeated failures pause it (1h, 6h, then 24h).","\u05d9\u05d4\u05d9\u05d4 \u05e0\u05d9\u05e1\u05d9\u05d5\u05df \u05e0\u05d5\u05e1\u05e3 \u05d1\u05e4\u05ea\u05d9\u05d7\u05d4 \u05d4\u05d1\u05d0\u05d4 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3. \u05db\u05e9\u05dc\u05d9\u05dd \u05d7\u05d5\u05d6\u05e8\u05d9\u05dd \u05de\u05e9\u05d4\u05d9\u05dd \u05d0\u05ea \u05d4\u05de\u05e2\u05e7\u05d1 (\u05e9\u05e2\u05d4, 6 \u05e9\u05e2\u05d5\u05ea \u05d5\u05d0\u05d6 24 \u05e9\u05e2\u05d5\u05ea)."],
["To retry now: run patch.ps1 and choose option 1.","\u05db\u05d3\u05d9 \u05dc\u05e0\u05e1\u05d5\u05ea \u05e2\u05db\u05e9\u05d9\u05d5: \u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \"\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\"."],
["Could not record the auto re-patch failure: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e8\u05e9\u05d5\u05dd \u05d0\u05ea \u05db\u05e9\u05dc \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea: {0}"],
["Cleared the auto re-patch failure record.","\u05e8\u05d9\u05e9\u05d5\u05dd \u05d4\u05db\u05e9\u05dc\u05d9\u05dd \u05e9\u05dc \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e0\u05de\u05d7\u05e7."],
["Lifted the auto re-patch pause ({0}).","\u05d4\u05e9\u05d4\u05d9\u05d9\u05ea \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d1\u05d5\u05d8\u05dc\u05d4 ({0})."],
["Could not clear the auto re-patch failure record: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05de\u05d7\u05d5\u05e7 \u05d0\u05ea \u05e8\u05d9\u05e9\u05d5\u05dd \u05d4\u05db\u05e9\u05dc\u05d9\u05dd \u05e9\u05dc \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea: {0}"],
["No CLAUDE_RTL_TRUSTED_PUBKEY env var; trusted-pubkey.b64 will not be written.","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05d4\u05d5\u05e2\u05d1\u05e8 \u05dc\u05d4\u05e8\u05e6\u05d4 \u05d4\u05d6\u05d5, \u05d5\u05dc\u05db\u05df \u05d4\u05e7\u05d5\u05d1\u05e5 trusted-pubkey.b64 \u05dc\u05d0 \u05d9\u05d9\u05db\u05ea\u05d1."],
["(Auto-update watcher will refuse to run without it -- this is the safe default.)","(\u05d1\u05dc\u05d9 \u05d4\u05e7\u05d5\u05d1\u05e5 \u05d4\u05d6\u05d4 \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05dc\u05d0 \u05ea\u05e8\u05d5\u05e5. \u05d6\u05d5 \u05d1\u05e8\u05d9\u05e8\u05ea \u05d4\u05de\u05d7\u05d3\u05dc \u05d4\u05d1\u05d8\u05d5\u05d7\u05d4.)"],
["Trusted pubkey from env var failed to parse ({0}). Refusing to pin.","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05e9\u05d4\u05ea\u05e7\u05d1\u05dc \u05dc\u05d0 \u05ea\u05e7\u05d9\u05df ({0}), \u05d5\u05dc\u05db\u05df \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e0\u05e9\u05de\u05e8."],
["State dir could not be secured; refusing to pin the trusted pubkey.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05e9\u05de\u05e8."],
["Trusted pubkey pinned at {0} (sha256={1})","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05e0\u05e9\u05de\u05e8 \u05d1\u05e7\u05d5\u05d1\u05e5 {0} (sha256: {1})"],
["Removed legacy V1 pin file: trusted-pubkey.fpr","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05de\u05e4\u05ea\u05d7 \u05d4\u05d9\u05e9\u05df trusted-pubkey.fpr \u05d4\u05d5\u05e1\u05e8."],
["Save-TrustedPubkey failed: {0}","\u05e9\u05de\u05d9\u05e8\u05ea \u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["State dir could not be secured; refusing to write the verified-update helper.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05de\u05d0\u05d5\u05de\u05ea \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1."],
["Verified-update helper written to {0}","\u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05de\u05d0\u05d5\u05de\u05ea \u05e0\u05db\u05ea\u05d1 \u05d0\u05dc {0}"],
["Save-UpdateScript failed: {0}","\u05db\u05ea\u05d9\u05d1\u05ea \u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05de\u05d0\u05d5\u05de\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Multiple Claude packages found ({0}); using {1} {2}.","\u05e0\u05de\u05e6\u05d0\u05d5 \u05db\u05de\u05d4 \u05d7\u05d1\u05d9\u05dc\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 ({0}). \u05d1\u05e9\u05d9\u05de\u05d5\u05e9: {1} {2}."],
["Claude package found via -AllUsers fallback (registered to another user account).","\u05e7\u05dc\u05d5\u05d3 \u05e0\u05de\u05e6\u05d0, \u05d5\u05d4\u05d5\u05d0 \u05de\u05d5\u05ea\u05e7\u05df \u05d1\u05d7\u05e9\u05d1\u05d5\u05df \u05de\u05e9\u05ea\u05de\u05e9 \u05d0\u05d7\u05e8."],
["-AllUsers fallback ran but found no Claude package either.","\u05e7\u05dc\u05d5\u05d3 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d2\u05dd \u05d1\u05d7\u05e9\u05d1\u05d5\u05e0\u05d5\u05ea \u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05d4\u05d0\u05d7\u05e8\u05d9\u05dd."],
["Get-AppxPackage -AllUsers fallback failed: {0}","\u05d4\u05d7\u05d9\u05e4\u05d5\u05e9 \u05d0\u05d7\u05e8 \u05e7\u05dc\u05d5\u05d3 \u05d1\u05d7\u05e9\u05d1\u05d5\u05e0\u05d5\u05ea \u05d4\u05de\u05e9\u05ea\u05de\u05e9 \u05d4\u05d0\u05d7\u05e8\u05d9\u05dd \u05e0\u05db\u05e9\u05dc: {0}"],
["A legacy (Squirrel-based) Claude installation was detected at: {0}","\u05e0\u05de\u05e6\u05d0\u05d4 \u05d4\u05ea\u05e7\u05e0\u05d4 \u05d9\u05e9\u05e0\u05d4 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d1\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0}"],
["This version is not supported by the RTL patch.","\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05d0 \u05ea\u05d5\u05de\u05da \u05d1\u05d2\u05e8\u05e1\u05d4 \u05d4\u05d6\u05d5."],
["Please uninstall it and install the latest version from: https://claude.ai/download","\u05d4\u05e1\u05d9\u05e8\u05d5 \u05d0\u05d5\u05ea\u05d4 \u05d5\u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05ea \u05d4\u05d2\u05e8\u05e1\u05d4 \u05d4\u05d0\u05d7\u05e8\u05d5\u05e0\u05d4 \u05de\u05db\u05d0\u05df: https://claude.ai/download"],
["A Claude update ({0}) is downloaded but not installed yet (installed: {1}). Waiting for Windows to finish it...","\u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 ({0}) \u05d9\u05e8\u05d3 \u05d0\u05d1\u05dc \u05e2\u05d5\u05d3 \u05dc\u05d0 \u05d4\u05d5\u05ea\u05e7\u05df (\u05de\u05d5\u05ea\u05e7\u05e0\u05ea: {1}). \u05de\u05de\u05ea\u05d9\u05e0\u05d9\u05dd \u05e9-Windows \u05d9\u05e1\u05d9\u05d9\u05dd \u05dc\u05d4\u05ea\u05e7\u05d9\u05df \u05d0\u05d5\u05ea\u05d5..."],
["Claude updated to {0}; patching that version.","\u05e7\u05dc\u05d5\u05d3 \u05d4\u05ea\u05e2\u05d3\u05db\u05df \u05dc\u05d2\u05e8\u05e1\u05d4 {0}. \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d9\u05d5\u05d7\u05dc \u05e2\u05dc\u05d9\u05d4."],
["Asking Windows to install the downloaded update ({0})...","\u05de\u05d1\u05e7\u05e9\u05d9\u05dd \u05de-Windows \u05dc\u05d4\u05ea\u05e7\u05d9\u05df \u05d0\u05ea \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05d9\u05e8\u05d3 ({0})..."],
["Installing the downloaded update failed: {0}","\u05d4\u05ea\u05e7\u05e0\u05ea \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05d9\u05e8\u05d3 \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["A Claude update ({0}) is downloaded but Windows has not installed it yet, so a patch now would be lost at the next launch. Open Claude Desktop once (it finishes the update), close it, then run the patch again. Nothing was changed.","\u05e2\u05d3\u05db\u05d5\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 ({0}) \u05d9\u05e8\u05d3 \u05d0\u05d1\u05dc Windows \u05e2\u05d5\u05d3 \u05dc\u05d0 \u05d4\u05ea\u05e7\u05d9\u05df \u05d0\u05d5\u05ea\u05d5, \u05d5\u05dc\u05db\u05df \u05ea\u05d9\u05e7\u05d5\u05df \u05e9\u05d9\u05d5\u05d7\u05dc \u05e2\u05db\u05e9\u05d9\u05d5 \u05d9\u05d0\u05d1\u05d3 \u05d1\u05e4\u05ea\u05d9\u05d7\u05d4 \u05d4\u05d1\u05d0\u05d4. \u05e4\u05ea\u05d7\u05d5 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05e4\u05e2\u05dd \u05d0\u05d7\u05ea \u05db\u05d3\u05d9 \u05dc\u05e1\u05d9\u05d9\u05dd \u05d0\u05ea \u05d4\u05e2\u05d3\u05db\u05d5\u05df, \u05e1\u05d2\u05e8\u05d5 \u05d0\u05d5\u05ea\u05d5 \u05d5\u05d4\u05d7\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e9\u05d5\u05d1. \u05e9\u05d5\u05dd \u05d3\u05d1\u05e8 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["Halting Claude processes and services...","\u05e1\u05d5\u05d2\u05e8\u05d9\u05dd \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d5\u05d0\u05ea \u05e9\u05d9\u05e8\u05d5\u05ea\u05d9 \u05d4\u05e8\u05e7\u05e2 \u05e9\u05dc\u05d5..."],
["Leaving {0} standalone Claude Code CLI process(es) running.","\u05ea\u05d4\u05dc\u05d9\u05db\u05d9 \u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05e9\u05e8\u05e6\u05d9\u05dd \u05d1\u05d8\u05e8\u05de\u05d9\u05e0\u05dc \u05e0\u05e9\u05d0\u05e8\u05d9\u05dd \u05e4\u05ea\u05d5\u05d7\u05d9\u05dd ({0})."],
["Killing {0} 'claude' process(es)...","\u05e1\u05d5\u05d2\u05e8\u05d9\u05dd \u05ea\u05d4\u05dc\u05d9\u05db\u05d9\u05dd \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 ({0})..."],
["Stopping service: {0} (State: {1})","\u05e2\u05d5\u05e6\u05e8\u05d9\u05dd \u05d0\u05ea \u05d4\u05e9\u05d9\u05e8\u05d5\u05ea {0} (\u05de\u05e6\u05d1: {1})"],
["Service state after stop: {0}","\u05de\u05e6\u05d1 \u05d4\u05e9\u05d9\u05e8\u05d5\u05ea \u05d0\u05d7\u05e8\u05d9 \u05d4\u05e2\u05e6\u05d9\u05e8\u05d4: {0}"],
["No cowork-svc Windows service found.","\u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05e9\u05d9\u05e8\u05d5\u05ea Windows \u05d1\u05e9\u05dd cowork-svc."],
["Killing {0} 'cowork-svc' process(es)...","\u05e1\u05d5\u05d2\u05e8\u05d9\u05dd \u05ea\u05d4\u05dc\u05d9\u05db\u05d9\u05dd \u05e9\u05dc cowork-svc ({0})..."],
["cowork-svc still running after kill! Waiting 5 more seconds...","\u05d4\u05ea\u05d4\u05dc\u05d9\u05da cowork-svc \u05e2\u05d3\u05d9\u05d9\u05df \u05e8\u05e5. \u05de\u05de\u05ea\u05d9\u05e0\u05d9\u05dd \u05e2\u05d5\u05d3 5 \u05e9\u05e0\u05d9\u05d5\u05ea..."],
["Processes and services halted.","\u05e7\u05dc\u05d5\u05d3 \u05d5\u05e9\u05d9\u05e8\u05d5\u05ea\u05d9 \u05d4\u05e8\u05e7\u05e2 \u05e9\u05dc\u05d5 \u05e0\u05e1\u05d2\u05e8\u05d5."],
["File unlocked: {0}","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05e4\u05e0\u05d5\u05d9"],
["Waiting for file lock release: {0}...","\u05de\u05de\u05ea\u05d9\u05e0\u05d9\u05dd \u05e9\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05d9\u05ea\u05e4\u05e0\u05d4..."],
["File '{0}' is still locked after {1}s. A process may still be using it. Try rebooting and running again.","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05e2\u05d3\u05d9\u05d9\u05df \u05ea\u05e4\u05d5\u05e1 \u05d0\u05d7\u05e8\u05d9 {1} \u05e9\u05e0\u05d9\u05d5\u05ea. \u05d9\u05d9\u05ea\u05db\u05df \u05e9\u05ea\u05d5\u05db\u05e0\u05d4 \u05d0\u05d7\u05e8\u05ea \u05de\u05e9\u05ea\u05de\u05e9\u05ea \u05d1\u05d5. \u05d4\u05e4\u05e2\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05de\u05d7\u05e9\u05d1 \u05de\u05d7\u05d3\u05e9 \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1."],
["Restart Manager unavailable (holder names will be omitted): {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05d6\u05d4\u05d5\u05ea \u05d0\u05d9\u05dc\u05d5 \u05ea\u05d5\u05db\u05e0\u05d5\u05ea \u05ea\u05d5\u05e4\u05e1\u05d5\u05ea \u05d0\u05ea \u05d4\u05e7\u05d1\u05e6\u05d9\u05dd: {0}"],
["Preflight: verifying all patch targets are writable...","\u05d1\u05d3\u05d9\u05e7\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05d4\u05d0\u05dd \u05d0\u05e4\u05e9\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05db\u05dc \u05d4\u05e7\u05d1\u05e6\u05d9\u05dd..."],
["Preflight waiting on {0}...","\u05d4\u05d1\u05d3\u05d9\u05e7\u05d4 \u05d4\u05de\u05e7\u05d3\u05d9\u05de\u05d4 \u05de\u05de\u05ea\u05d9\u05e0\u05d4 \u05dc\u05e7\u05d5\u05d1\u05e5 {0}..."],
["Writable: {0}","\u05d0\u05e4\u05e9\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05e7\u05d5\u05d1\u05e5 {0}"],
["Directory may not be writable (continuing anyway): {0} -- {1}","\u05d9\u05d9\u05ea\u05db\u05df \u05e9\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0} (\u05de\u05de\u05e9\u05d9\u05db\u05d9\u05dd \u05d1\u05db\u05dc \u05d6\u05d0\u05ea): {1}"],
["Preflight failed -- the patch was stopped BEFORE modifying anything (your install is untouched).","\u05d4\u05d1\u05d3\u05d9\u05e7\u05d4 \u05d4\u05de\u05e7\u05d3\u05d9\u05de\u05d4 \u05e0\u05db\u05e9\u05dc\u05d4. \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e0\u05e2\u05e6\u05e8 \u05dc\u05e4\u05e0\u05d9 \u05e9\u05e9\u05d9\u05e0\u05d4 \u05de\u05e9\u05d4\u05d5, \u05d5\u05e7\u05dc\u05d5\u05d3 \u05e0\u05e9\u05d0\u05e8 \u05db\u05de\u05d5 \u05e9\u05d4\u05d9\u05d4."],
["These file(s) are not writable right now:","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05e2\u05db\u05e9\u05d9\u05d5 \u05dc\u05e7\u05d1\u05e6\u05d9\u05dd \u05d4\u05d0\u05dc\u05d4:"],
["How to fix:","\u05de\u05d4 \u05e2\u05d5\u05e9\u05d9\u05dd:"],
["* Reboot and, WITHOUT opening Claude, run the patch again (a scanner/indexer can hold a file right after boot).","* \u05d4\u05e4\u05e2\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05de\u05d7\u05e9\u05d1 \u05de\u05d7\u05d3\u05e9, \u05d5\u05d1\u05dc\u05d9 \u05dc\u05e4\u05ea\u05d5\u05d7 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d4\u05d7\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e9\u05d5\u05d1."],
["* Temporarily disable real-time antivirus, then re-run.","* \u05db\u05d1\u05d5 \u05d6\u05de\u05e0\u05d9\u05ea \u05d0\u05ea \u05d4\u05d4\u05d2\u05e0\u05d4 \u05d1\u05d6\u05de\u05df \u05d0\u05de\u05ea \u05e9\u05dc \u05d4\u05d0\u05e0\u05d8\u05d9-\u05d5\u05d9\u05e8\u05d5\u05e1 \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1."],
["* If it persists, reinstall Claude:  Get-AppxPackage *Claude* | Remove-AppxPackage  then reinstall from https://claude.ai/download","* \u05d0\u05dd \u05d6\u05d4 \u05e0\u05de\u05e9\u05da, \u05d4\u05e1\u05d9\u05e8\u05d5 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e8\u05da \u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05e9\u05dc Windows \u05d5\u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05d5\u05ea\u05d5 \u05de\u05d7\u05d3\u05e9 \u05de\u05db\u05d0\u05df: https://claude.ai/download"],
["Preflight passed -- all patch targets are writable.","\u05d4\u05d1\u05d3\u05d9\u05e7\u05d4 \u05d4\u05de\u05e7\u05d3\u05d9\u05de\u05d4 \u05e2\u05d1\u05e8\u05d4. \u05d0\u05e4\u05e9\u05e8 \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc\u05db\u05dc \u05d4\u05e7\u05d1\u05e6\u05d9\u05dd."],
["Copy-FileSafe: source '{0}' does not exist.","\u05d4\u05e2\u05ea\u05e7\u05d4: \u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05dc\u05d0 \u05e7\u05d9\u05d9\u05dd."],
["Source file '{0}' failed integrity check ({1}). Refusing to create a corrupted backup. Reinstall Claude with: Get-AppxPackage *Claude* | Remove-AppxPackage; then reinstall.","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05dc\u05d0 \u05e2\u05d1\u05e8 \u05d0\u05ea \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea ({1}), \u05d5\u05dc\u05db\u05df \u05dc\u05d0 \u05e0\u05d5\u05e6\u05e8 \u05de\u05de\u05e0\u05d5 \u05d2\u05d9\u05d1\u05d5\u05d9. \u05d4\u05e1\u05d9\u05e8\u05d5 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e8\u05da \u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea \u05e9\u05dc Windows \u05d5\u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05d5\u05ea\u05d5 \u05de\u05d7\u05d3\u05e9."],
["Copy-Item failed for {0}: {1}. Trying byte-level fallback...","\u05d4\u05d4\u05e2\u05ea\u05e7\u05d4 \u05e9\u05dc {0} \u05e0\u05db\u05e9\u05dc\u05d4: {1}. \u05de\u05e0\u05e1\u05d9\u05dd \u05d1\u05d3\u05e8\u05da \u05d0\u05d7\u05e8\u05ea..."],
["Byte-level copy succeeded for {0}","\u05d4\u05d4\u05e2\u05ea\u05e7\u05d4 \u05e9\u05dc {0} \u05d4\u05e6\u05dc\u05d9\u05d7\u05d4 \u05d1\u05d3\u05e8\u05da \u05d4\u05d7\u05dc\u05d5\u05e4\u05d9\u05ea"],
["Processes holding {0}: {1}","\u05ea\u05d5\u05db\u05e0\u05d5\u05ea \u05e9\u05ea\u05d5\u05e4\u05e1\u05d5\u05ea \u05d0\u05ea {0}: {1}"],
["Failed to back up '{0}' to '{1}': {2}","\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 \u05e9\u05dc {0} \u05d0\u05dc {1} \u05e0\u05db\u05e9\u05dc: {2}"],
["Copy-FileSafe: failed to stat copy target: {0}","\u05d4\u05e2\u05ea\u05e7\u05d4: \u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d1\u05d3\u05d5\u05e7 \u05d0\u05ea \u05e7\u05d5\u05d1\u05e5 \u05d4\u05d9\u05e2\u05d3: {0}"],
["Copy-FileSafe: size mismatch for '{0}' (source={1}, copy={2}). Aborting.","\u05d4\u05e2\u05ea\u05e7\u05d4: \u05d4\u05d2\u05d5\u05d3\u05dc \u05e9\u05dc {0} \u05dc\u05d0 \u05ea\u05d5\u05d0\u05dd (\u05de\u05e7\u05d5\u05e8: {1}, \u05e2\u05d5\u05ea\u05e7: {2}). \u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05e0\u05e2\u05e6\u05e8\u05ea."],
["Copy-FileSafe: copy of '{0}' failed integrity check ({1}). Aborting.","\u05d4\u05e2\u05ea\u05e7\u05d4: \u05d4\u05e2\u05d5\u05ea\u05e7 \u05e9\u05dc {0} \u05dc\u05d0 \u05e2\u05d1\u05e8 \u05d0\u05ea \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea ({1}). \u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05e0\u05e2\u05e6\u05e8\u05ea."],
["Restarting Claude background service...","\u05de\u05e4\u05e2\u05d9\u05dc\u05d9\u05dd \u05de\u05d7\u05d3\u05e9 \u05d0\u05ea \u05e9\u05d9\u05e8\u05d5\u05ea \u05d4\u05e8\u05e7\u05e2 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3..."],
["Service is '{0}' - forcing stop before restart...","\u05de\u05e6\u05d1 \u05d4\u05e9\u05d9\u05e8\u05d5\u05ea: {0}. \u05e2\u05d5\u05e6\u05e8\u05d9\u05dd \u05d0\u05d5\u05ea\u05d5 \u05dc\u05e4\u05e0\u05d9 \u05d4\u05d4\u05e4\u05e2\u05dc\u05d4 \u05de\u05d7\u05d3\u05e9..."],
["Starting service: {0}","\u05de\u05e4\u05e2\u05d9\u05dc\u05d9\u05dd \u05d0\u05ea \u05d4\u05e9\u05d9\u05e8\u05d5\u05ea {0}"],
["Service '{0}' is running (fresh binary loaded).","\u05d4\u05e9\u05d9\u05e8\u05d5\u05ea {0} \u05e4\u05d5\u05e2\u05dc."],
["Service '{0}' state: {1} after {2}s.","\u05d4\u05e9\u05d9\u05e8\u05d5\u05ea {0} \u05d1\u05de\u05e6\u05d1 {1} \u05d0\u05d7\u05e8\u05d9 {2} \u05e9\u05e0\u05d9\u05d5\u05ea."],
["Could not start service: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05e4\u05e2\u05d9\u05dc \u05d0\u05ea \u05d4\u05e9\u05d9\u05e8\u05d5\u05ea: {0}"],
["cowork-svc service not found via WMI.","\u05d4\u05e9\u05d9\u05e8\u05d5\u05ea cowork-svc \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0."],
["Launching Claude Desktop...","\u05e4\u05d5\u05ea\u05d7\u05d9\u05dd \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4..."],
["Claude Desktop launched.","\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05e0\u05e4\u05ea\u05d7."],
["Claude isn't registered to this (elevated) account -- or isn't installed.","\u05e7\u05dc\u05d5\u05d3 \u05dc\u05d0 \u05de\u05d5\u05ea\u05e7\u05df \u05d1\u05d7\u05e9\u05d1\u05d5\u05df \u05d4\u05de\u05e0\u05d4\u05dc \u05e9\u05d1\u05d5 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e8\u05e5, \u05d0\u05d5 \u05dc\u05d0 \u05de\u05d5\u05ea\u05e7\u05df \u05d1\u05db\u05dc\u05dc."],
["Please start Claude manually from the Start Menu.","\u05e4\u05ea\u05d7\u05d5 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d1\u05e2\u05e6\u05de\u05db\u05dd \u05de\u05ea\u05e4\u05e8\u05d9\u05d8 \u05d4\u05d4\u05ea\u05d7\u05dc\u05d4."],
["Could not launch Claude Desktop: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e4\u05ea\u05d5\u05d7 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4: {0}"],
["Requesting permissions for: {0}","\u05de\u05e7\u05d1\u05dc\u05d9\u05dd \u05d4\u05e8\u05e9\u05d0\u05d5\u05ea \u05dc\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0}"],
["Could not remove old certificate {0} from {1}: {2}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05e1\u05d9\u05e8 \u05d0\u05ea \u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d4\u05d9\u05e9\u05df {0} \u05de\u05ea\u05d5\u05da {1}: {2}"],
["Removed {0} old Claude_RTL_SelfSigned certificate(s) from LocalMachine\\{1}.","\u05d4\u05d5\u05e1\u05e8\u05d5 \u05d0\u05d9\u05e9\u05d5\u05e8\u05d9\u05dd \u05d9\u05e9\u05e0\u05d9\u05dd \u05e9\u05dc \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d4\u05de\u05d0\u05d2\u05e8 {1} (\u05db\u05de\u05d5\u05ea: {0})."],
["Could not sweep old certificates from LocalMachine\\{0}: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e0\u05e7\u05d5\u05ea \u05d0\u05d9\u05e9\u05d5\u05e8\u05d9\u05dd \u05d9\u05e9\u05e0\u05d9\u05dd \u05de\u05d4\u05de\u05d0\u05d2\u05e8 {0}: {1}"],
["Remove-CertPrivateKey: typed delete threw ({0}); trying CngKey fallback.","\u05de\u05d7\u05d9\u05e7\u05ea \u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e0\u05db\u05e9\u05dc\u05d4 ({0}). \u05de\u05e0\u05e1\u05d9\u05dd \u05d1\u05d3\u05e8\u05da \u05d0\u05d7\u05e8\u05ea."],
["Remove-CertPrivateKey: CngKey fallback threw: {0}","\u05d2\u05dd \u05d4\u05d3\u05e8\u05da \u05d4\u05d7\u05dc\u05d5\u05e4\u05d9\u05ea \u05dc\u05de\u05d7\u05d9\u05e7\u05ea \u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Remove-CertPrivateKey: key container '{0}' still exists after delete attempt.","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 {0} \u05e2\u05d3\u05d9\u05d9\u05df \u05e7\u05d9\u05d9\u05dd \u05d0\u05d7\u05e8\u05d9 \u05e0\u05d9\u05e1\u05d9\u05d5\u05df \u05d4\u05de\u05d7\u05d9\u05e7\u05d4."],
["Abnormal ASAR header size: {0}","\u05d2\u05d5\u05d3\u05dc \u05db\u05d5\u05ea\u05e8\u05ea \u05d4-ASAR \u05d7\u05e8\u05d9\u05d2: {0}"],
["Invoke-FuseFlip: target not found at {0}","\u05db\u05d9\u05d1\u05d5\u05d9 \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea: \u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0"],
["Fuse fallback needs npx (bundled with the regular Node.js installer from https://nodejs.org), which was not found.","\u05d4\u05d3\u05e8\u05da \u05d4\u05d7\u05dc\u05d5\u05e4\u05d9\u05ea \u05d3\u05d5\u05e8\u05e9\u05ea \u05d0\u05ea npx, \u05d5\u05d4\u05d5\u05d0 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0. \u05d4\u05d5\u05d0 \u05de\u05d2\u05d9\u05e2 \u05e2\u05dd \u05d4\u05d4\u05ea\u05e7\u05e0\u05d4 \u05d4\u05e8\u05d2\u05d9\u05dc\u05d4 \u05e9\u05dc Node.js \u05de\u05db\u05d0\u05df: https://nodejs.org"],
["Probing Electron fuse state on {0}...","\u05d1\u05d5\u05d3\u05e7\u05d9\u05dd \u05d0\u05ea \u05de\u05e6\u05d1 \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05d1\u05e7\u05d5\u05d1\u05e5 {0}..."],
["ASAR integrity fuse already off -- nothing to do.","\u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05e9\u05dc ASAR \u05db\u05d1\u05e8 \u05db\u05d1\u05d5\u05d9\u05d4. \u05d0\u05d9\u05df \u05de\u05d4 \u05dc\u05e2\u05e9\u05d5\u05ea."],
["Disabling ASAR integrity fuse (EnableEmbeddedAsarIntegrityValidation=off)...","\u05de\u05db\u05d1\u05d9\u05dd \u05d0\u05ea \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05e9\u05dc ASAR..."],
["Fuse write returned non-zero exit ({0}).","\u05db\u05d9\u05d1\u05d5\u05d9 \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd \u05d1\u05e9\u05d2\u05d9\u05d0\u05d4 ({0})."],
["Fuse disabled and confirmed via re-probe.","\u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05db\u05d5\u05d1\u05ea\u05d4, \u05d5\u05d4\u05db\u05d9\u05d1\u05d5\u05d9 \u05d0\u05d5\u05de\u05ea."],
["Fuse write reported success but re-probe still shows Enabled.","\u05d4\u05db\u05d9\u05d1\u05d5\u05d9 \u05d3\u05d5\u05d5\u05d7 \u05db\u05de\u05d5\u05e6\u05dc\u05d7, \u05d0\u05d1\u05dc \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05e2\u05d3\u05d9\u05d9\u05df \u05e4\u05d5\u05e2\u05dc\u05ea."],
["Invoke-FuseFlip threw: {0}","\u05db\u05d9\u05d1\u05d5\u05d9 \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05e0\u05db\u05e9\u05dc: {0}"],
["Creating Quick Update Shortcut...","\u05d9\u05d5\u05e6\u05e8\u05d9\u05dd \u05e7\u05d9\u05e6\u05d5\u05e8 \u05d3\u05e8\u05da \u05dc\u05e2\u05d3\u05db\u05d5\u05df \u05de\u05d4\u05d9\u05e8..."],
["Shortcut created successfully on {0}: {1}","\u05e7\u05d9\u05e6\u05d5\u05e8 \u05d4\u05d3\u05e8\u05da \u05e0\u05d5\u05e6\u05e8. \u05d4\u05de\u05d9\u05e7\u05d5\u05dd: {0}, {1}"],
["It launches the local verified-update helper: {0}","\u05d4\u05d5\u05d0 \u05de\u05e4\u05e2\u05d9\u05dc \u05d0\u05ea \u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05de\u05d0\u05d5\u05de\u05ea: {0}"],
["Failed to create shortcut: {0}","\u05d9\u05e6\u05d9\u05e8\u05ea \u05e7\u05d9\u05e6\u05d5\u05e8 \u05d4\u05d3\u05e8\u05da \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["State dir could not be secured; refusing to write the auto-update watcher.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05de\u05e2\u05e7\u05d1 \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1."],
["Watcher script is up to date.","\u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05de\u05e2\u05e7\u05d1 \u05de\u05e2\u05d5\u05d3\u05db\u05df."],
["Watcher script written to {0}","\u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05de\u05e2\u05e7\u05d1 \u05e0\u05db\u05ea\u05d1 \u05d0\u05dc {0}"],
["Save-WatcherScript failed: {0}","\u05db\u05ea\u05d9\u05d1\u05ea \u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05de\u05e2\u05e7\u05d1 \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Installing Auto-Update Watcher (Scheduled Task)...","\u05de\u05e4\u05e2\u05d9\u05dc\u05d9\u05dd \u05d0\u05ea \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea (\u05de\u05e9\u05d9\u05de\u05d4 \u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea)..."],
["No patch state found at {0}.","\u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05de\u05e6\u05d1 \u05ea\u05d9\u05e7\u05d5\u05df \u05d1\u05e7\u05d5\u05d1\u05e5 {0}."],
["Run option 1 (Install Smart RTL Patch) first so the watcher knows which version is patched.","\u05d4\u05d7\u05d9\u05dc\u05d5 \u05e7\u05d5\u05d3\u05dd \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df, \u05db\u05d3\u05d9 \u05e9\u05d4\u05de\u05e2\u05e7\u05d1 \u05d9\u05d9\u05d3\u05e2 \u05e2\u05dc \u05d0\u05d9\u05d6\u05d5 \u05d2\u05e8\u05e1\u05d4 \u05d4\u05d5\u05d0 \u05de\u05d5\u05d7\u05dc."],
["Watcher script was not written (state dir could not be secured); skipping task registration.","\u05e1\u05e7\u05e8\u05d9\u05e4\u05d8 \u05d4\u05de\u05e2\u05e7\u05d1 \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1 \u05db\u05d9 \u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea \u05ea\u05d9\u05e7\u05d9\u05d9\u05ea \u05d4\u05de\u05e6\u05d1, \u05d5\u05dc\u05db\u05df \u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05dc\u05d0 \u05e0\u05e8\u05e9\u05de\u05d4."],
["The RTL patch itself is applied; only the automatic re-patch on updates is disabled.","\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05e6\u05de\u05d5 \u05de\u05d5\u05d7\u05dc. \u05e8\u05e7 \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d0\u05d7\u05e8\u05d9 \u05e2\u05d3\u05db\u05d5\u05df \u05db\u05d1\u05d5\u05d9\u05d4."],
["Scheduled Task '{0}' installed and started.","\u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea {0} \u05d4\u05d5\u05ea\u05e7\u05e0\u05d4 \u05d5\u05d4\u05d5\u05e4\u05e2\u05dc\u05d4."],
["Watcher logs: {0}","\u05d9\u05d5\u05de\u05df \u05d4\u05de\u05e2\u05e7\u05d1: {0}"],
["Registered for {0} (the account that uses Claude), not the admin account running this patch.","\u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05e0\u05e8\u05e9\u05de\u05d4 \u05dc\u05d7\u05e9\u05d1\u05d5\u05df {0} \u05e9\u05de\u05e9\u05ea\u05de\u05e9 \u05d1\u05e7\u05dc\u05d5\u05d3, \u05d5\u05dc\u05d0 \u05dc\u05d7\u05e9\u05d1\u05d5\u05df \u05d4\u05de\u05e0\u05d4\u05dc \u05e9\u05de\u05e8\u05d9\u05e5 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df."],
["When Claude updates, a UAC prompt for admin approval will appear before the patch is re-applied.","\u05db\u05e9\u05e7\u05dc\u05d5\u05d3 \u05d9\u05ea\u05e2\u05d3\u05db\u05df, \u05ea\u05d5\u05e4\u05d9\u05e2 \u05d1\u05e7\u05e9\u05ea UAC \u05dc\u05d0\u05d9\u05e9\u05d5\u05e8 \u05de\u05e0\u05d4\u05dc \u05dc\u05e4\u05e0\u05d9 \u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05de\u05d7\u05d3\u05e9."],
["If ProgramData isn't writable for that account, watcher logs land in its LocalAppData\\ClaudeRtlPatch instead.","\u05d0\u05dd \u05d4\u05d7\u05e9\u05d1\u05d5\u05df \u05dc\u05d0 \u05d9\u05db\u05d5\u05dc \u05dc\u05db\u05ea\u05d5\u05d1 \u05dc-ProgramData, \u05d9\u05d5\u05de\u05df \u05d4\u05de\u05e2\u05e7\u05d1 \u05d9\u05d9\u05e9\u05de\u05e8 \u05d1\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 LocalAppData\\ClaudeRtlPatch \u05e9\u05dc\u05d5."],
["It will run automatically on every logon (and is now active for this session).","\u05d4\u05d9\u05d0 \u05ea\u05e8\u05d5\u05e5 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d1\u05db\u05dc \u05db\u05e0\u05d9\u05e1\u05d4 \u05dc-Windows, \u05d5\u05db\u05d1\u05e8 \u05e4\u05d5\u05e2\u05dc\u05ea \u05e2\u05db\u05e9\u05d9\u05d5."],
["Failed to install scheduled task: {0}","\u05d4\u05ea\u05e7\u05e0\u05ea \u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Removing Auto-Update Watcher...","\u05de\u05db\u05d1\u05d9\u05dd \u05d0\u05ea \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea..."],
["Scheduled Task '{0}' is not installed.","\u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea {0} \u05dc\u05d0 \u05de\u05d5\u05ea\u05e7\u05e0\u05ea, \u05d5\u05dc\u05db\u05df \u05d0\u05d9\u05df \u05de\u05d4 \u05dc\u05d4\u05e1\u05d9\u05e8."],
["Scheduled Task '{0}' removed.","\u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea {0} \u05d4\u05d5\u05e1\u05e8\u05d4."],
["State file at {0} was kept. Use option 2 (Restore) to remove all state.","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05de\u05e6\u05d1 {0} \u05e0\u05e9\u05de\u05e8."],
["Failed to remove scheduled task: {0}","\u05d4\u05e1\u05e8\u05ea \u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Cannot secure {0} for the ASAR helper.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea {0} \u05e2\u05d1\u05d5\u05e8 \u05db\u05dc\u05d9 \u05d4\u05e2\u05d6\u05e8."],
["Could not remove temporary folder {0}: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d4\u05e1\u05d9\u05e8 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 \u05d4\u05d6\u05de\u05e0\u05d9\u05ea {0}: {1}"],
["AUTO RE-PATCH MODE (triggered by Claude update)","\u05d4\u05d7\u05dc\u05d4 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e9\u05dc \u05d4\u05ea\u05d9\u05e7\u05d5\u05df"],
["Auto patch failed: {0}","\u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Another Claude RTL patch run is already in progress. Wait for it to finish, then try again.","\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05d1\u05e8 \u05e8\u05e5 \u05d1\u05de\u05e7\u05d5\u05dd \u05d0\u05d7\u05e8. \u05d7\u05db\u05d5 \u05e9\u05d9\u05e1\u05ea\u05d9\u05d9\u05dd \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1."],
["INSTALLING CLAUDE SMART RTL PATCH","\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05dc \u05e7\u05dc\u05d5\u05d3"],
["Claude installation not found on this system.","\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d1\u05de\u05d7\u05e9\u05d1 \u05d4\u05d6\u05d4."],
["Found Claude at: {0}","\u05e7\u05dc\u05d5\u05d3 \u05e0\u05de\u05e6\u05d0 \u05d1\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0}"],
["app.asar not found!","\u05d4\u05e7\u05d5\u05d1\u05e5 app.asar \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0."],
["Node {0} is too old. This patch requires Node >= {1} (Node {2} is past end-of-life). Please upgrade Node from https://nodejs.org and re-run.","\u05d4\u05d2\u05e8\u05e1\u05d4 \u05d4\u05de\u05d5\u05ea\u05e7\u05e0\u05ea \u05e9\u05dc Node.js ({0}) \u05d9\u05e9\u05e0\u05d4 \u05de\u05d3\u05d9. \u05e0\u05d3\u05e8\u05e9\u05ea \u05d2\u05e8\u05e1\u05d4 {1} \u05d5\u05de\u05e2\u05dc\u05d4. \u05e2\u05d3\u05db\u05e0\u05d5 \u05de\u05db\u05d0\u05df \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1: https://nodejs.org"],
["Node.js is required. Please install Node.js (>= {0}) from https://nodejs.org and re-run.","\u05e0\u05d3\u05e8\u05e9 Node.js \u05d1\u05d2\u05e8\u05e1\u05d4 {0} \u05d5\u05de\u05e2\u05dc\u05d4. \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05d5\u05ea\u05d5 \u05de\u05db\u05d0\u05df \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1: https://nodejs.org"],
["Ignoring NODE_OPTIONS for the elevated patch run.","\u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05de\u05ea\u05e2\u05dc\u05de\u05ea \u05de-NODE_OPTIONS \u05d1\u05d4\u05e8\u05e6\u05d4 \u05d4\u05d6\u05d5."],
["Using Node {0} at {1}","\u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1-Node.js \u05d1\u05d2\u05e8\u05e1\u05d4 {0} \u05de\u05ea\u05d5\u05da {1}"],
["Cannot secure {0} (see the warning above). The patch runs its helper only from this admin-only folder. Check that antivirus or policy is not blocking takeown/icacls on it, then re-run. Nothing was changed.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d0\u05d1\u05d8\u05d7 \u05d0\u05ea {0} (\u05e8\u05d0\u05d5 \u05d0\u05ea \u05d4\u05d0\u05d6\u05d4\u05e8\u05d4 \u05dc\u05de\u05e2\u05dc\u05d4). \u05d1\u05d3\u05e7\u05d5 \u05e9\u05d4\u05d0\u05e0\u05d8\u05d9-\u05d5\u05d9\u05e8\u05d5\u05e1 \u05d0\u05d5 \u05de\u05d3\u05d9\u05e0\u05d9\u05d5\u05ea \u05d4\u05d0\u05e8\u05d2\u05d5\u05df \u05dc\u05d0 \u05d7\u05d5\u05e1\u05de\u05d9\u05dd \u05d0\u05ea takeown \u05d0\u05d5 icacls, \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1. \u05e9\u05d5\u05dd \u05d3\u05d1\u05e8 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["Nothing to apply: every option is off (RTL text, custom font, window layout, browser fingerprint, Hebrew interface, Claude Code in Hebrew). To return Claude to its original state, choose 'Remove the patch'. Nothing was changed.","\u05d0\u05d9\u05df \u05de\u05d4 \u05dc\u05d4\u05d7\u05d9\u05dc: \u05db\u05dc \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05db\u05d1\u05d5\u05d9\u05d5\u05ea. \u05db\u05d3\u05d9 \u05dc\u05d4\u05d7\u05d6\u05d9\u05e8 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05dc\u05de\u05e6\u05d1\u05d5 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9, \u05dc\u05d7\u05e6\u05d5 \u05e2\u05dc \"\u05d4\u05e1\u05e8\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df\". \u05e9\u05d5\u05dd \u05d3\u05d1\u05e8 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["Every Claude Desktop option is off, so Claude Desktop itself was left unchanged.","\u05db\u05dc \u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05db\u05d1\u05d5\u05d9\u05d5\u05ea, \u05d5\u05dc\u05db\u05df \u05d4\u05d5\u05d0 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["app.asar not found in the updated Claude at {0}!","\u05d4\u05e7\u05d5\u05d1\u05e5 app.asar \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d1\u05d2\u05e8\u05e1\u05d4 \u05d4\u05de\u05e2\u05d5\u05d3\u05db\u05e0\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3, \u05d1\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 {0}."],
["Taking ownership of Claude directories...","\u05de\u05e7\u05d1\u05dc\u05d9\u05dd \u05d4\u05e8\u05e9\u05d0\u05d5\u05ea \u05dc\u05ea\u05d9\u05e7\u05d9\u05d5\u05ea \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3..."],
["Creating secure backups...","\u05d9\u05d5\u05e6\u05e8\u05d9\u05dd \u05d2\u05d9\u05d1\u05d5\u05d9\u05d9\u05dd..."],
["app.asar.bak created","\u05e0\u05d5\u05e6\u05e8 \u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 app.asar.bak"],
["claude.exe.bak created","\u05e0\u05d5\u05e6\u05e8 \u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 claude.exe.bak"],
["cowork-svc.exe.bak created","\u05e0\u05d5\u05e6\u05e8 \u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 cowork-svc.exe.bak"],
["Ensuring clean state before patching...","\u05de\u05d5\u05d5\u05d3\u05d0\u05d9\u05dd \u05de\u05e6\u05d1 \u05e0\u05e7\u05d9 \u05dc\u05e4\u05e0\u05d9 \u05d4\u05d4\u05d7\u05dc\u05d4..."],
["Backup '{0}' appears corrupted ({1} bytes, expected valid {2}).","\u05e0\u05e8\u05d0\u05d4 \u05e9\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 {0} \u05e4\u05d2\u05d5\u05dd (\u05d2\u05d5\u05d3\u05dc: {1} \u05d1\u05ea\u05d9\u05dd, \u05e1\u05d5\u05d2 \u05e6\u05e4\u05d5\u05d9: {2})."],
["Path: {0}","\u05e0\u05ea\u05d9\u05d1: {0}"],
["Delete the corrupted backup file and re-run, or reinstall Claude:","\u05de\u05d7\u05e7\u05d5 \u05d0\u05ea \u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 \u05d4\u05e4\u05d2\u05d5\u05dd \u05d5\u05e0\u05e1\u05d5 \u05e9\u05d5\u05d1, \u05d0\u05d5 \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05de\u05d7\u05d3\u05e9:"],
["Aborting before touching any live files.","\u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05e0\u05e2\u05e6\u05e8\u05ea \u05dc\u05e4\u05e0\u05d9 \u05e9\u05d9\u05e0\u05d5\u05d9 \u05e9\u05dc \u05e7\u05d5\u05d1\u05e5 \u05db\u05dc\u05e9\u05d4\u05d5."],
["Restored {0} from backup","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05e9\u05d5\u05d7\u05d6\u05e8 \u05de\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9"],
["Phase 1: ASAR Injection","\u05e9\u05dc\u05d1 1: \u05d4\u05d5\u05e1\u05e4\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05d0\u05e4\u05dc\u05d9\u05e7\u05e6\u05d9\u05d4"],
["Original Hash: {0}","\u05d8\u05d1\u05d9\u05e2\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9\u05ea: {0}"],
["RTL text fix enabled (Hebrew/Arabic text direction in chats)","\u05db\u05d9\u05d5\u05d5\u05df \u05d4\u05d8\u05e7\u05e1\u05d8 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05d5\u05d1\u05e2\u05e8\u05d1\u05d9\u05ea: \u05e4\u05d5\u05e2\u05dc"],
["RTL text fix off (-Rtl off): text direction is left to Claude","\u05db\u05d9\u05d5\u05d5\u05df \u05d4\u05d8\u05e7\u05e1\u05d8: \u05db\u05d1\u05d5\u05d9, \u05d5\u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d1\u05e2 \u05d0\u05d5\u05ea\u05d5"],
["Custom font enabled: '{0}' for {1}, {2} (must be installed on this machine; disable with -CustomFont none)","\u05e4\u05d5\u05e0\u05d8 \u05de\u05d5\u05ea\u05d0\u05dd: {0}, \u05e2\u05d1\u05d5\u05e8 {1}, {2} (\u05d4\u05e4\u05d5\u05e0\u05d8 \u05e6\u05e8\u05d9\u05da \u05dc\u05d4\u05d9\u05d5\u05ea \u05de\u05d5\u05ea\u05e7\u05df \u05d1\u05de\u05d7\u05e9\u05d1)"],
["Hebrew interface enabled: {0} (disable with -HebrewUi off)","\u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea \u05e4\u05d5\u05e2\u05dc: {0}"],
["Browser fingerprint fix enabled (preview browser mimics real Chrome; disable with -FixBrowserFingerprint off)","\u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05d1\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4 \u05e4\u05d5\u05e2\u05dc\u05ea"],
["English app locale set to {0} (layout stays LTR on RTL-language Windows; disable with -ForceEnglishLocale off)","\u05e4\u05e8\u05d9\u05e1\u05ea \u05d4\u05d7\u05dc\u05d5\u05df \u05de\u05e9\u05de\u05d0\u05dc \u05dc\u05d9\u05de\u05d9\u05df \u05e4\u05d5\u05e2\u05dc\u05ea ({0})"],
["Patching ASAR archive directly (no extraction)...","\u05de\u05e9\u05e0\u05d9\u05dd \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 app.asar..."],
["ASAR patch failed: {0}. app.asar was not modified.","\u05e9\u05d9\u05e0\u05d5\u05d9 \u05d4\u05e7\u05d5\u05d1\u05e5 app.asar \u05e0\u05db\u05e9\u05dc: {0}. \u05d4\u05e7\u05d5\u05d1\u05e5 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["ASAR rewritten and verified in {0} ({1} entries, {2}).","\u05d4\u05e7\u05d5\u05d1\u05e5 app.asar \u05e0\u05db\u05ea\u05d1 \u05d5\u05e0\u05d1\u05d3\u05e7 (\u05d6\u05de\u05df: {0}, \u05e4\u05e8\u05d9\u05d8\u05d9\u05dd: {1}, \u05d2\u05d5\u05d3\u05dc: {2})."],
["Main-process entry: {0}","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05db\u05e0\u05d9\u05e1\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d4\u05dc\u05d9\u05da \u05d4\u05e8\u05d0\u05e9\u05d9: {0}"],
["Skipped non-renderer file (no DOM): {0}","\u05d3\u05d5\u05dc\u05d2 \u05e7\u05d5\u05d1\u05e5 \u05e9\u05dc\u05d0 \u05e7\u05e9\u05d5\u05e8 \u05dc\u05ea\u05e6\u05d5\u05d2\u05d4: {0}"],
["Injected {0} into: {1}","\u05d4\u05e7\u05d5\u05d3 \u05e9\u05dc {0} \u05e0\u05d5\u05e1\u05e3 \u05dc\u05e7\u05d5\u05d1\u05e5 {1}"],
["Left unchanged (not valid UTF-8): {0}","\u05e0\u05e9\u05d0\u05e8 \u05dc\u05dc\u05d0 \u05e9\u05d9\u05e0\u05d5\u05d9 (\u05dc\u05d0 UTF-8 \u05ea\u05e7\u05d9\u05df): {0}"],
["Left unchanged (stored outside app.asar): {0}","\u05e0\u05e9\u05d0\u05e8 \u05dc\u05dc\u05d0 \u05e9\u05d9\u05e0\u05d5\u05d9 (\u05e0\u05de\u05e6\u05d0 \u05de\u05d7\u05d5\u05e5 \u05dc-app.asar): {0}"],
["Injected main-process code into: {0}","\u05e7\u05d5\u05d3 \u05d4\u05ea\u05d4\u05dc\u05d9\u05da \u05d4\u05e8\u05d0\u05e9\u05d9 \u05e0\u05d5\u05e1\u05e3 \u05dc\u05e7\u05d5\u05d1\u05e5 {0}"],
["Injected main-process code into 1 file(s).","\u05e7\u05d5\u05d3 \u05d4\u05ea\u05d4\u05dc\u05d9\u05da \u05d4\u05e8\u05d0\u05e9\u05d9 \u05e0\u05d5\u05e1\u05e3 \u05dc\u05e7\u05d5\u05d1\u05e5 \u05d0\u05d7\u05d3."],
["No main-process code needed for the chosen options.","\u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05e9\u05e0\u05d1\u05d7\u05e8\u05d5 \u05dc\u05d0 \u05d3\u05d5\u05e8\u05e9\u05d5\u05ea \u05e7\u05d5\u05d3 \u05d1\u05ea\u05d4\u05dc\u05d9\u05da \u05d4\u05e8\u05d0\u05e9\u05d9."],
["Main-process entry '{0}' not found or already patched.","\u05e7\u05d5\u05d1\u05e5 \u05d4\u05db\u05e0\u05d9\u05e1\u05d4 {0} \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0, \u05d0\u05d5 \u05e9\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05d1\u05e8 \u05e0\u05de\u05e6\u05d0 \u05d1\u05d5."],
["No renderer code needed for the chosen options (RTL text off, no custom font).","\u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05d9\u05d5\u05ea \u05e9\u05e0\u05d1\u05d7\u05e8\u05d5 \u05dc\u05d0 \u05d3\u05d5\u05e8\u05e9\u05d5\u05ea \u05e7\u05d5\u05d3 \u05ea\u05e6\u05d5\u05d2\u05d4."],
["Injected {0} into {1} file(s).","\u05d4\u05e7\u05d5\u05d3 \u05e9\u05dc {0} \u05e0\u05d5\u05e1\u05e3 \u05dc\u05e7\u05d1\u05e6\u05d9\u05dd (\u05db\u05de\u05d5\u05ea: {1})."],
["Renderer JS files already patched or not found.","\u05e7\u05d5\u05d1\u05e6\u05d9 \u05d4\u05ea\u05e6\u05d5\u05d2\u05d4 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0\u05d5, \u05d0\u05d5 \u05e9\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05db\u05d1\u05e8 \u05e0\u05de\u05e6\u05d0 \u05d1\u05d4\u05dd."],
["Browser fingerprint fix: this Claude version no longer creates its built-in browser the way the fix expects ('launch-preview-' sessions). The fix will likely do nothing until the patcher is updated.","\u05de\u05e0\u05d9\u05e2\u05ea \u05d7\u05e1\u05d9\u05de\u05d5\u05ea: \u05d1\u05d2\u05e8\u05e1\u05d4 \u05d4\u05d6\u05d5 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05d4\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4 \u05d1\u05e0\u05d5\u05d9 \u05d0\u05d7\u05e8\u05ea. \u05db\u05e0\u05e8\u05d0\u05d4 \u05e9\u05d4\u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d4\u05d6\u05d5 \u05dc\u05d0 \u05ea\u05e9\u05e4\u05d9\u05e2 \u05e2\u05d3 \u05e9\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d9\u05e2\u05d5\u05d3\u05db\u05df."],
["Browser fingerprint fix: Claude's browser tools now reset the user agent differently. While they are in use the built-in browser may show its own Electron identity.","\u05de\u05e0\u05d9\u05e2\u05ea \u05d7\u05e1\u05d9\u05de\u05d5\u05ea: \u05db\u05dc\u05d9 \u05d4\u05d3\u05e4\u05d3\u05e4\u05df \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05de\u05d0\u05e4\u05e1\u05d9\u05dd \u05d0\u05ea \u05d4\u05d6\u05d9\u05d4\u05d5\u05d9 \u05d1\u05d3\u05e8\u05da \u05d0\u05d7\u05e8\u05ea. \u05d1\u05d6\u05de\u05df \u05d4\u05e9\u05d9\u05de\u05d5\u05e9 \u05d1\u05d4\u05dd \u05d4\u05d3\u05e4\u05d3\u05e4\u05df \u05d4\u05de\u05d5\u05d1\u05e0\u05d4 \u05e2\u05dc\u05d5\u05dc \u05dc\u05d4\u05d6\u05d3\u05d4\u05d5\u05ea \u05db-Electron."],
["Browser fingerprint fix: this Claude version matches what the fix expects.","\u05de\u05e0\u05d9\u05e2\u05ea \u05d4\u05d7\u05e1\u05d9\u05de\u05d5\u05ea \u05de\u05ea\u05d0\u05d9\u05de\u05d4 \u05dc\u05d2\u05e8\u05e1\u05d4 \u05d4\u05d6\u05d5 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3."],
["Patched ASAR archive failed the header check. Refusing to overwrite app.asar.","\u05d4\u05e7\u05d5\u05d1\u05e5 \u05d4\u05d7\u05d3\u05e9 \u05dc\u05d0 \u05e2\u05d1\u05e8 \u05d0\u05ea \u05d4\u05d1\u05d3\u05d9\u05e7\u05d4, \u05d5\u05dc\u05db\u05df app.asar \u05dc\u05d0 \u05d4\u05d5\u05d7\u05dc\u05e3."],
["New Hash: {0}","\u05d8\u05d1\u05d9\u05e2\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 \u05d4\u05d7\u05d3\u05e9\u05d4: {0}"],
["Phase 2 & 3: Executable Patching & Cert Synchronization","\u05e9\u05dc\u05d1\u05d9\u05dd 2 \u05d5-3: \u05e2\u05d3\u05db\u05d5\u05df \u05e7\u05d5\u05d1\u05e6\u05d9 \u05d4\u05d4\u05e4\u05e2\u05dc\u05d4 \u05d5\u05d4\u05d7\u05ea\u05d9\u05de\u05d5\u05ea"],
["cowork-svc.exe signature starts at {0} (file size {1}).","\u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e9\u05dc cowork-svc.exe \u05de\u05ea\u05d7\u05d9\u05dc\u05d4 \u05d1\u05de\u05d9\u05e7\u05d5\u05dd {0} (\u05d2\u05d5\u05d3\u05dc \u05d4\u05e7\u05d5\u05d1\u05e5: {1})."],
["No embedded certificate outside the Authenticode signature in cowork-svc.exe; skipping the byte swap (re-sign only).","\u05d0\u05d9\u05df \u05d1-cowork-svc.exe \u05d0\u05d9\u05e9\u05d5\u05e8 \u05de\u05d5\u05d8\u05d1\u05e2 \u05dc\u05d4\u05d7\u05dc\u05e4\u05d4, \u05d5\u05dc\u05db\u05df \u05d4\u05d5\u05d0 \u05e8\u05e7 \u05d9\u05d9\u05d7\u05ea\u05dd \u05de\u05d7\u05d3\u05e9."],
["Target cowork-svc hole found at {0} (Size: {1} bytes).","\u05e0\u05de\u05e6\u05d0 \u05de\u05e7\u05d5\u05dd \u05dc\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d1-cowork-svc.exe, \u05d1\u05de\u05d9\u05e7\u05d5\u05dd {0} (\u05d2\u05d5\u05d3\u05dc: {1} \u05d1\u05ea\u05d9\u05dd)."],
["Original certificate subject (for reference): {0}","\u05e9\u05dd \u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9: {0}"],
["Original certificate subject unavailable: {0}","\u05e9\u05dd \u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9 \u05dc\u05d0 \u05d6\u05de\u05d9\u05df: {0}"],
["Using compact subject for binary fit: {0}","\u05de\u05e9\u05ea\u05de\u05e9\u05d9\u05dd \u05d1\u05e9\u05dd \u05d0\u05d9\u05e9\u05d5\u05e8 \u05e7\u05e6\u05e8: {0}"],
["Generating self-signed certificate ({0})...","\u05d9\u05d5\u05e6\u05e8\u05d9\u05dd \u05d0\u05d9\u05e9\u05d5\u05e8 \u05d7\u05ea\u05d9\u05de\u05d4 \u05de\u05e7\u05d5\u05de\u05d9 ({0})..."],
["Generated certificate fits! ({0}, Size: {1} bytes, {2})","\u05e0\u05d5\u05e6\u05e8 \u05d0\u05d9\u05e9\u05d5\u05e8 \u05d1\u05d2\u05d5\u05d3\u05dc \u05de\u05ea\u05d0\u05d9\u05dd ({0}, \u05d2\u05d5\u05d3\u05dc: {1} \u05d1\u05ea\u05d9\u05dd, {2})"],
["Certificate too large ({0}: {1} bytes > {2}). Removing and trying a smaller key...","\u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d2\u05d3\u05d5\u05dc \u05de\u05d3\u05d9 ({0}: {1} \u05d1\u05ea\u05d9\u05dd, \u05d4\u05de\u05e7\u05e1\u05d9\u05de\u05d5\u05dd {2}). \u05de\u05e0\u05e1\u05d9\u05dd \u05de\u05e4\u05ea\u05d7 \u05e7\u05d8\u05df \u05d9\u05d5\u05ea\u05e8..."],
["Failed to generate a certificate small enough to fit the {0}-byte hole in cowork-svc.exe; even the smallest key config exceeded it.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05d9\u05e6\u05d5\u05e8 \u05d0\u05d9\u05e9\u05d5\u05e8 \u05e7\u05d8\u05df \u05de\u05e1\u05e4\u05d9\u05e7 \u05e2\u05d1\u05d5\u05e8 cowork-svc.exe (\u05d4\u05de\u05e7\u05d5\u05dd \u05d4\u05e4\u05e0\u05d5\u05d9: {0} \u05d1\u05ea\u05d9\u05dd)."],
["Reading claude.exe into memory...","\u05e7\u05d5\u05e8\u05d0\u05d9\u05dd \u05d0\u05ea claude.exe..."],
["Scanning {0} of claude.exe for ASAR hash matches...","\u05e1\u05d5\u05e8\u05e7\u05d9\u05dd \u05d0\u05ea claude.exe (\u05d2\u05d5\u05d3\u05dc: {0})..."],
["Scanned {0}...","\u05e0\u05e1\u05e8\u05e7\u05d5 {0}"],
["Writing patched claude.exe to disk...","\u05e9\u05d5\u05de\u05e8\u05d9\u05dd \u05d0\u05ea claude.exe \u05d4\u05de\u05e2\u05d5\u05d3\u05db\u05df..."],
["Replaced {0} ASAR hash(es) in claude.exe","\u05d8\u05d1\u05d9\u05e2\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 \u05e2\u05d5\u05d3\u05db\u05e0\u05d4 \u05d1-claude.exe (\u05db\u05de\u05d5\u05ea: {0})"],
["Old hash not found in claude.exe -- falling back to fuse-based bypass.","\u05d4\u05d8\u05d1\u05d9\u05e2\u05d4 \u05d4\u05d9\u05e9\u05e0\u05d4 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0\u05d4 \u05d1-claude.exe. \u05e2\u05d5\u05d1\u05e8\u05d9\u05dd \u05dc\u05d3\u05e8\u05da \u05d4\u05d7\u05dc\u05d5\u05e4\u05d9\u05ea."],
["Both byte-search and fuse-based bypass failed. Aborting before re-sign.","\u05e9\u05ea\u05d9 \u05d4\u05d3\u05e8\u05db\u05d9\u05dd \u05dc\u05e2\u05d3\u05db\u05d5\u05df claude.exe \u05e0\u05db\u05e9\u05dc\u05d5. \u05d4\u05e4\u05e2\u05d5\u05dc\u05d4 \u05e0\u05e2\u05e6\u05e8\u05ea \u05dc\u05e4\u05e0\u05d9 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4."],
["ASAR integrity bypassed via Electron fuse.","\u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea \u05e9\u05dc ASAR \u05db\u05d5\u05d1\u05ea\u05d4 \u05d1\u05d3\u05e8\u05da \u05d4\u05d7\u05dc\u05d5\u05e4\u05d9\u05ea."],
["Re-signing claude.exe with self-signed certificate (this can take several seconds)...","\u05d7\u05d5\u05ea\u05de\u05d9\u05dd \u05de\u05d7\u05d3\u05e9 \u05d0\u05ea claude.exe (\u05d9\u05db\u05d5\u05dc \u05dc\u05e7\u05d7\u05ea \u05db\u05de\u05d4 \u05e9\u05e0\u05d9\u05d5\u05ea)..."],
["Successfully re-signed claude.exe","\u05d4\u05e7\u05d5\u05d1\u05e5 claude.exe \u05e0\u05d7\u05ea\u05dd \u05de\u05d7\u05d3\u05e9"],
["Re-signing claude.exe failed: {0}","\u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05de\u05d7\u05d3\u05e9 \u05e9\u05dc claude.exe \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Swapping cowork-svc cert and padding with {0} bytes of 0x00...","\u05de\u05d7\u05dc\u05d9\u05e4\u05d9\u05dd \u05d0\u05ea \u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d1-cowork-svc.exe (\u05e8\u05d9\u05e4\u05d5\u05d3: {0} \u05d1\u05ea\u05d9\u05dd)..."],
["Binary cert replacement completed in cowork-svc.exe","\u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 \u05d1-cowork-svc.exe \u05d4\u05d5\u05d7\u05dc\u05e3"],
["cowork-svc.exe restored from the original bytes (no embedded cert to swap).","\u05d4\u05e7\u05d5\u05d1\u05e5 cowork-svc.exe \u05e0\u05db\u05ea\u05d1 \u05de\u05d4\u05d2\u05e8\u05e1\u05d4 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9\u05ea (\u05d0\u05d9\u05df \u05d0\u05d9\u05e9\u05d5\u05e8 \u05dc\u05d4\u05d7\u05dc\u05e4\u05d4)."],
["Re-signing cowork-svc.exe with self-signed certificate (this can take several seconds)...","\u05d7\u05d5\u05ea\u05de\u05d9\u05dd \u05de\u05d7\u05d3\u05e9 \u05d0\u05ea cowork-svc.exe (\u05d9\u05db\u05d5\u05dc \u05dc\u05e7\u05d7\u05ea \u05db\u05de\u05d4 \u05e9\u05e0\u05d9\u05d5\u05ea)..."],
["Successfully re-signed cowork-svc.exe","\u05d4\u05e7\u05d5\u05d1\u05e5 cowork-svc.exe \u05e0\u05d7\u05ea\u05dd \u05de\u05d7\u05d3\u05e9"],
["Re-signing cowork-svc.exe failed: {0}","\u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05de\u05d7\u05d3\u05e9 \u05e9\u05dc cowork-svc.exe \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Private signing key wiped and verified gone (Root cert retained)","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05d4\u05e4\u05e8\u05d8\u05d9 \u05e0\u05de\u05d7\u05e7, \u05d5\u05d4\u05de\u05d7\u05d9\u05e7\u05d4 \u05d0\u05d5\u05de\u05ea\u05d4"],
["Cert with thumbprint {0} not found in My store; cannot verify key removal.","\u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 {0} \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d1\u05de\u05d0\u05d2\u05e8, \u05d5\u05dc\u05db\u05df \u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05d0\u05de\u05ea \u05e9\u05d4\u05de\u05e4\u05ea\u05d7 \u05e0\u05de\u05d7\u05e7."],
["Could not delete private key: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05de\u05d7\u05d5\u05e7 \u05d0\u05ea \u05d4\u05de\u05e4\u05ea\u05d7 \u05d4\u05e4\u05e8\u05d8\u05d9: {0}"],
["Signing private key could NOT be verified as deleted -- see the red banner below.","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05d0\u05de\u05ea \u05e9\u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e0\u05de\u05d7\u05e7. \u05e8\u05d0\u05d5 \u05d0\u05ea \u05d4\u05d0\u05d6\u05d4\u05e8\u05d4 \u05d4\u05d0\u05d3\u05d5\u05de\u05d4 \u05dc\u05de\u05d8\u05d4."],
["SIGNING KEY NOT VERIFIABLY WIPED -- ACTION RECOMMENDED","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05d0\u05d5\u05dc\u05d9 \u05dc\u05d0 \u05e0\u05de\u05d7\u05e7, \u05d5\u05de\u05d5\u05de\u05dc\u05e5 \u05dc\u05d8\u05e4\u05dc \u05d1\u05d6\u05d4"],
["The self-signed certificate is trusted machine-wide (Root store),","\u05d4\u05de\u05d7\u05e9\u05d1 \u05d4\u05d6\u05d4 \u05e1\u05d5\u05de\u05da \u05e2\u05dc \u05d0\u05d9\u05e9\u05d5\u05e8 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d9\u05e7\u05d5\u05df,"],
["and its PRIVATE KEY may still exist on this machine. An attacker","\u05d5\u05d9\u05d9\u05ea\u05db\u05df \u05e9\u05d4\u05de\u05e4\u05ea\u05d7 \u05d4\u05e4\u05e8\u05d8\u05d9 \u05e9\u05dc\u05d5 \u05e2\u05d3\u05d9\u05d9\u05df \u05e0\u05de\u05e6\u05d0 \u05d1\u05de\u05d7\u05e9\u05d1. \u05ea\u05d5\u05e7\u05e3"],
["with admin rights could reuse it to sign code Windows would trust.","\u05e2\u05dd \u05d4\u05e8\u05e9\u05d0\u05d5\u05ea \u05de\u05e0\u05d4\u05dc \u05d9\u05d5\u05db\u05dc \u05dc\u05d7\u05ea\u05d5\u05dd \u05d1\u05d5 \u05e2\u05dc \u05e7\u05d5\u05d3 \u05e9-Windows \u05d9\u05e1\u05de\u05d5\u05da \u05e2\u05dc\u05d9\u05d5."],
["To neutralize it:","\u05d0\u05d9\u05da \u05de\u05d8\u05e4\u05dc\u05d9\u05dd:"],
["* Reboot and re-run this patch (option 1) -- the wipe usually","* \u05d4\u05e4\u05e2\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05de\u05d7\u05e9\u05d1 \u05de\u05d7\u05d3\u05e9 \u05d5\u05d4\u05d7\u05d9\u05dc\u05d5 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e9\u05d5\u05d1. \u05d4\u05de\u05d7\u05d9\u05e7\u05d4 \u05d1\u05d3\u05e8\u05da \u05db\u05dc\u05dc"],
["succeeds once no process is holding the key store, OR","\u05de\u05e6\u05dc\u05d9\u05d7\u05d4 \u05db\u05e9\u05d0\u05e3 \u05ea\u05d5\u05db\u05e0\u05d4 \u05dc\u05d0 \u05ea\u05d5\u05e4\u05e1\u05ea \u05d0\u05ea \u05d4\u05de\u05e4\u05ea\u05d7. \u05d0\u05e4\u05e9\u05e8\u05d5\u05ea \u05d0\u05d7\u05e8\u05ea:"],
["* Run tools\\claude-removal-diag.ps1 to locate and remove the","* \u05d4\u05e8\u05d9\u05e6\u05d5 \u05d0\u05ea tools\\claude-removal-diag.ps1 \u05db\u05d3\u05d9 \u05dc\u05d0\u05ea\u05e8 \u05d5\u05dc\u05d4\u05e1\u05d9\u05e8"],
["'Claude_RTL_SelfSigned' certificate and its key container.","\u05d0\u05ea \u05d4\u05d0\u05d9\u05e9\u05d5\u05e8 Claude_RTL_SelfSigned \u05d5\u05d0\u05ea \u05d4\u05de\u05e4\u05ea\u05d7 \u05e9\u05dc\u05d5."],
["claude.exe or cowork-svc.exe not found. Binary patching skipped.","\u05d4\u05e7\u05d5\u05d1\u05e5 claude.exe \u05d0\u05d5 cowork-svc.exe \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0, \u05d5\u05dc\u05db\u05df \u05d4\u05e9\u05dc\u05d1 \u05d4\u05d6\u05d4 \u05d3\u05d5\u05dc\u05d2."],
["Cleanup & Launch","\u05e0\u05d9\u05e7\u05d5\u05d9 \u05d5\u05e4\u05ea\u05d9\u05d7\u05ea \u05e7\u05dc\u05d5\u05d3"],
["Update-shortcut refresh failed: {0}","\u05e8\u05e2\u05e0\u05d5\u05df \u05e7\u05d9\u05e6\u05d5\u05e8 \u05d4\u05d3\u05e8\u05da \u05dc\u05e2\u05d3\u05db\u05d5\u05df \u05e0\u05db\u05e9\u05dc: {0}"],
["PATCH INSTALLATION COMPLETED SUCCESSFULLY! ENJOY!","\u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d4\u05d5\u05d7\u05dc \u05d1\u05d4\u05e6\u05dc\u05d7\u05d4!"],
["TRUST ANCHOR NOT PINNED -- AUTO-UPDATE WILL BE DISABLED","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05e9\u05de\u05e8, \u05d5\u05dc\u05db\u05df \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9 \u05db\u05d1\u05d5\u05d9"],
["The pinned pubkey file was not written to:","\u05e7\u05d5\u05d1\u05e5 \u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1 \u05d0\u05dc:"],
["Most likely cause: this elevated session did not receive the","\u05d4\u05e1\u05d9\u05d1\u05d4 \u05d4\u05e1\u05d1\u05d9\u05e8\u05d4: \u05d4\u05d4\u05e8\u05e6\u05d4 \u05d4\u05d6\u05d5 \u05dc\u05d0 \u05e7\u05d9\u05d1\u05dc\u05d4 \u05d0\u05ea"],
["CLAUDE_RTL_TRUSTED_PUBKEY env var from the launching process","\u05de\u05e4\u05ea\u05d7 \u05d4\u05d0\u05d9\u05de\u05d5\u05ea \u05de\u05d4\u05ea\u05d4\u05dc\u05d9\u05da \u05e9\u05d4\u05e4\u05e2\u05d9\u05dc \u05d0\u05d5\u05ea\u05d4"],
["(usually an AV/EDR that strips the environment on UAC).","(\u05d1\u05d3\u05e8\u05da \u05db\u05dc\u05dc \u05d1\u05d2\u05dc\u05dc \u05ea\u05d5\u05db\u05e0\u05ea \u05d0\u05d1\u05d8\u05d7\u05d4)."],
["Effect: auto-update and the 'Update Claude RTL' shortcut will","\u05d4\u05de\u05e9\u05de\u05e2\u05d5\u05ea: \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d5\u05e7\u05d9\u05e6\u05d5\u05e8 \u05d4\u05d3\u05e8\u05da Update Claude RTL"],
["REFUSE to run until this is fixed (safe-by-default).","\u05dc\u05d0 \u05d9\u05e8\u05d5\u05e6\u05d5 \u05e2\u05d3 \u05e9\u05d6\u05d4 \u05d9\u05ea\u05d5\u05e7\u05df."],
["Fix: re-run the installer from a clean PowerShell session:","\u05de\u05d4 \u05e2\u05d5\u05e9\u05d9\u05dd: \u05d4\u05e8\u05d9\u05e6\u05d5 \u05d0\u05ea \u05d4\u05d4\u05ea\u05e7\u05e0\u05d4 \u05de\u05d7\u05dc\u05d5\u05df PowerShell \u05d7\u05d3\u05e9:"],
["Failed to install auto-patch task: {0}","\u05d4\u05e4\u05e2\u05dc\u05ea \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["Detected legacy/encoded watcher -- upgrading to on-disk watcher.ps1 silently.","\u05e0\u05de\u05e6\u05d0\u05d4 \u05d2\u05e8\u05e1\u05d4 \u05d9\u05e9\u05e0\u05d4 \u05e9\u05dc \u05d4\u05de\u05e2\u05e7\u05d1, \u05d5\u05d4\u05d9\u05d0 \u05de\u05e9\u05d5\u05d3\u05e8\u05d2\u05ea."],
["Opened by the auto-update watcher: refreshing watcher.ps1 only; the task is left as it is.","\u05d4\u05d7\u05dc\u05d5\u05df \u05e0\u05e4\u05ea\u05d7 \u05de\u05e8\u05db\u05d9\u05d1 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9: \u05de\u05e8\u05e2\u05e0\u05e0\u05d9\u05dd \u05e8\u05e7 \u05d0\u05ea watcher.ps1, \u05d5\u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea \u05e0\u05e9\u05d0\u05e8\u05ea \u05db\u05de\u05d5 \u05e9\u05d4\u05d9\u05d0."],
["Opened by the auto-update watcher: the watcher can't be removed from here. Open the patcher yourself to turn it off.","\u05d4\u05d7\u05dc\u05d5\u05df \u05e0\u05e4\u05ea\u05d7 \u05de\u05e8\u05db\u05d9\u05d1 \u05d4\u05e2\u05d3\u05db\u05d5\u05df \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9, \u05d5\u05dc\u05db\u05df \u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05d4\u05e1\u05d9\u05e8 \u05de\u05de\u05e0\u05d5 \u05d0\u05ea \u05d4\u05e8\u05db\u05d9\u05d1. \u05db\u05d3\u05d9 \u05dc\u05db\u05d1\u05d5\u05ea \u05d0\u05d5\u05ea\u05d5, \u05e4\u05ea\u05d7\u05d5 \u05d0\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d1\u05e2\u05e6\u05de\u05db\u05dd."],
["Watcher upgrade check failed: {0}","\u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05e9\u05d3\u05e8\u05d5\u05d2 \u05e9\u05dc \u05d4\u05de\u05e2\u05e7\u05d1 \u05e0\u05db\u05e9\u05dc\u05d4: {0}"],
["CRITICAL ERROR DETECTED DURING PATCHING!","\u05d0\u05d9\u05e8\u05e2\u05d4 \u05e9\u05d2\u05d9\u05d0\u05d4 \u05d7\u05de\u05d5\u05e8\u05d4 \u05d1\u05d6\u05de\u05df \u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df"],
["Reason: {0}","\u05d4\u05e1\u05d9\u05d1\u05d4: {0}"],
["INITIATING AUTOMATIC ROLLBACK TO PREVENT CORRUPTION...","\u05de\u05d7\u05d6\u05d9\u05e8\u05d9\u05dd \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea \u05d0\u05ea \u05d4\u05de\u05e6\u05d1 \u05d4\u05e7\u05d5\u05d3\u05dd..."],
["Installation failed. See rollback status above.","\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e0\u05db\u05e9\u05dc\u05d4. \u05ea\u05d5\u05e6\u05d0\u05d5\u05ea \u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05de\u05d5\u05e4\u05d9\u05e2\u05d5\u05ea \u05dc\u05de\u05e2\u05dc\u05d4."],
["RESTORING CLAUDE TO ORIGINAL STATE","\u05d4\u05d7\u05d6\u05e8\u05ea \u05e7\u05dc\u05d5\u05d3 \u05dc\u05de\u05e6\u05d1\u05d5 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9"],
["Executing Fallback Rollback...","\u05de\u05e9\u05d7\u05d6\u05e8\u05d9\u05dd \u05d0\u05ea \u05d4\u05de\u05e6\u05d1 \u05d4\u05e7\u05d5\u05d3\u05dd..."],
["Claude Dir not found during rollback.","\u05d4\u05ea\u05d9\u05e7\u05d9\u05d9\u05d4 \u05e9\u05dc \u05e7\u05dc\u05d5\u05d3 \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0\u05d4 \u05d1\u05d6\u05de\u05df \u05d4\u05e9\u05d7\u05d6\u05d5\u05e8."],
["Restoring original files from backup...","\u05de\u05e9\u05d7\u05d6\u05e8\u05d9\u05dd \u05d0\u05ea \u05d4\u05e7\u05d1\u05e6\u05d9\u05dd \u05d4\u05de\u05e7\u05d5\u05e8\u05d9\u05d9\u05dd \u05de\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9..."],
["The following backup file(s) appear corrupted and CANNOT be used to restore: {0}","\u05e0\u05e8\u05d0\u05d4 \u05e9\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9\u05d9\u05dd \u05d4\u05d0\u05dc\u05d4 \u05e4\u05d2\u05d5\u05de\u05d9\u05dd, \u05d5\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05dc\u05e9\u05d7\u05d6\u05e8 \u05de\u05d4\u05dd: {0}"],
["ROLLBACK ABORTED: leaving the system in its current state to avoid making it worse.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05e0\u05e2\u05e6\u05e8. \u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05e0\u05e9\u05d0\u05e8\u05ea \u05d1\u05de\u05e6\u05d1\u05d4 \u05d4\u05e0\u05d5\u05db\u05d7\u05d9 \u05db\u05d3\u05d9 \u05dc\u05d0 \u05dc\u05d4\u05d7\u05de\u05d9\u05e8 \u05d0\u05d5\u05ea\u05d5."],
["To recover Claude, reinstall the application:","\u05db\u05d3\u05d9 \u05dc\u05ea\u05e7\u05df \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3, \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05d0\u05d5\u05ea\u05d5 \u05de\u05d7\u05d3\u05e9:"],
["Then download and install Claude Desktop again.","\u05d5\u05d0\u05d6 \u05d4\u05d5\u05e8\u05d9\u05d3\u05d5 \u05d5\u05d4\u05ea\u05e7\u05d9\u05e0\u05d5 \u05e9\u05d5\u05d1 \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4."],
["Could not snapshot {0} before rollback: {1}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e9\u05de\u05d5\u05e8 \u05e2\u05d5\u05ea\u05e7 \u05e9\u05dc {0} \u05dc\u05e4\u05e0\u05d9 \u05d4\u05e9\u05d7\u05d6\u05d5\u05e8: {1}"],
["Restored {0}","\u05d4\u05e7\u05d5\u05d1\u05e5 {0} \u05e9\u05d5\u05d7\u05d6\u05e8"],
["Failed to copy {0} back: {1}","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05e9\u05dc {0} \u05e0\u05db\u05e9\u05dc: {1}"],
["Backup for {0} not found.","\u05dc\u05d0 \u05e0\u05de\u05e6\u05d0 \u05d2\u05d9\u05d1\u05d5\u05d9 \u05e9\u05dc {0}."],
["Cleaning up custom certificates...","\u05de\u05e1\u05d9\u05e8\u05d9\u05dd \u05d0\u05ea \u05d0\u05d9\u05e9\u05d5\u05e8\u05d9 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d9\u05e7\u05d5\u05df..."],
["Custom certificates removed from system store.","\u05d0\u05d9\u05e9\u05d5\u05e8\u05d9 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05e9\u05dc \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05d4\u05d5\u05e1\u05e8\u05d5."],
["Failed to remove some certificates.","\u05d7\u05dc\u05e7 \u05de\u05d0\u05d9\u05e9\u05d5\u05e8\u05d9 \u05d4\u05d7\u05ea\u05d9\u05de\u05d4 \u05dc\u05d0 \u05d4\u05d5\u05e1\u05e8\u05d5."],
["ROLLBACK ABORTED: backup integrity check failed. System left in its current state - see messages above.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05e0\u05e2\u05e6\u05e8: \u05d4\u05d2\u05d9\u05d1\u05d5\u05d9 \u05dc\u05d0 \u05e2\u05d1\u05e8 \u05d0\u05ea \u05d1\u05d3\u05d9\u05e7\u05ea \u05d4\u05ea\u05e7\u05d9\u05e0\u05d5\u05ea. \u05d4\u05de\u05e2\u05e8\u05db\u05ea \u05e0\u05e9\u05d0\u05e8\u05d4 \u05d1\u05de\u05e6\u05d1\u05d4 \u05d4\u05e0\u05d5\u05db\u05d7\u05d9, \u05d5\u05d4\u05e4\u05e8\u05d8\u05d9\u05dd \u05dc\u05de\u05e2\u05dc\u05d4."],
["ROLLBACK COMPLETED SUCCESSFULLY.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd \u05d1\u05d4\u05e6\u05dc\u05d7\u05d4."],
["ROLLBACK FINISHED WITH NO RESTORES (no backups available).","\u05dc\u05d0 \u05d4\u05d9\u05d4 \u05de\u05d4 \u05dc\u05e9\u05d7\u05d6\u05e8, \u05db\u05d9 \u05d0\u05d9\u05df \u05d2\u05d9\u05d1\u05d5\u05d9\u05d9\u05dd."],
["Restore aborted - see messages above.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05e0\u05e2\u05e6\u05e8. \u05d4\u05e4\u05e8\u05d8\u05d9\u05dd \u05dc\u05de\u05e2\u05dc\u05d4."],
["Restore process completed. Claude is back to original.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd. \u05e7\u05dc\u05d5\u05d3 \u05d7\u05d6\u05e8 \u05dc\u05de\u05e6\u05d1\u05d5 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9."],
["Restore process finished, but no backups were found.","\u05d4\u05e9\u05d7\u05d6\u05d5\u05e8 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd, \u05d0\u05d1\u05dc \u05dc\u05d0 \u05e0\u05de\u05e6\u05d0\u05d5 \u05d2\u05d9\u05d1\u05d5\u05d9\u05d9\u05dd."],
["Could not save the setting: {0}","\u05d0\u05d9 \u05d0\u05e4\u05e9\u05e8 \u05d4\u05d9\u05d4 \u05dc\u05e9\u05de\u05d5\u05e8 \u05d0\u05ea \u05d4\u05d4\u05d2\u05d3\u05e8\u05d4: {0}"],
["Preview mode: the window works, but every action is simulated.","\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05d4\u05d7\u05dc\u05d5\u05df \u05e2\u05d5\u05d1\u05d3, \u05d0\u05d1\u05dc \u05db\u05dc \u05d4\u05e4\u05e2\u05d5\u05dc\u05d5\u05ea \u05de\u05d3\u05d5\u05de\u05d5\u05ea."],
["INSTALLING CLAUDE SMART RTL PATCH (PREVIEW)","\u05d4\u05d7\u05dc\u05ea \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05e2\u05dc \u05e7\u05dc\u05d5\u05d3 (\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4)"],
["Settings: text direction {0}, font '{1}' ({2}, {3}), layout {4}, fingerprint {5}, Hebrew UI {6}, Claude Code {7}","\u05d4\u05d4\u05d2\u05d3\u05e8\u05d5\u05ea: \u05db\u05d9\u05d5\u05d5\u05df \u05d8\u05e7\u05e1\u05d8: {0}. \u05e4\u05d5\u05e0\u05d8: {1} (\u05d4\u05d9\u05e7\u05e3: {2}, \u05d4\u05e4\u05e2\u05dc\u05d4: {3}). \u05e4\u05e8\u05d9\u05e1\u05d4: {4}. \u05de\u05e0\u05d9\u05e2\u05ea \u05d7\u05e1\u05d9\u05de\u05d5\u05ea: {5}. \u05de\u05de\u05e9\u05e7 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: {6}. \u05e7\u05dc\u05d5\u05d3 \u05e7\u05d5\u05d3 \u05d1\u05e2\u05d1\u05e8\u05d9\u05ea: {7}."],
["Stopping Claude Desktop and its service...","\u05e1\u05d5\u05d2\u05e8\u05d9\u05dd \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05d5\u05d0\u05ea \u05e9\u05d9\u05e8\u05d5\u05ea \u05d4\u05e8\u05e7\u05e2 \u05e9\u05dc\u05d5..."],
["Claude Desktop stopped.","\u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4 \u05e0\u05e1\u05d2\u05e8."],
["Patching app.asar...","\u05de\u05e9\u05e0\u05d9\u05dd \u05d0\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 app.asar..."],
["Injecting the RTL payload into the renderer chunks...","\u05de\u05d5\u05e1\u05d9\u05e4\u05d9\u05dd \u05d0\u05ea \u05e7\u05d5\u05d3 \u05d4\u05ea\u05d9\u05e7\u05d5\u05df \u05dc\u05e7\u05d5\u05d1\u05e6\u05d9 \u05d4\u05ea\u05e6\u05d5\u05d2\u05d4..."],
["app.asar patched (preview: not written).","\u05d4\u05e7\u05d5\u05d1\u05e5 app.asar \u05e2\u05d5\u05d3\u05db\u05df (\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05dc\u05d0 \u05e0\u05db\u05ea\u05d1)."],
["Updating the ASAR hash in claude.exe...","\u05de\u05e2\u05d3\u05db\u05e0\u05d9\u05dd \u05d0\u05ea \u05d8\u05d1\u05d9\u05e2\u05ea \u05d4\u05e7\u05d5\u05d1\u05e5 \u05d1-claude.exe..."],
["Preview mode: nothing on this computer was changed.","\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05e9\u05d5\u05dd \u05d3\u05d1\u05e8 \u05d1\u05de\u05d7\u05e9\u05d1 \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05d4."],
["Starting Claude Desktop...","\u05e4\u05d5\u05ea\u05d7\u05d9\u05dd \u05d0\u05ea \u05e7\u05dc\u05d5\u05d3 \u05d3\u05e1\u05e7\u05d8\u05d5\u05e4..."],
["Auto re-patch answer: {0} (preview: no task installed).","\u05d4\u05ea\u05e9\u05d5\u05d1\u05d4 \u05dc\u05d2\u05d1\u05d9 \u05d4\u05d7\u05dc\u05d4 \u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea: {0} (\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05dc\u05d0 \u05d4\u05d5\u05ea\u05e7\u05e0\u05d4 \u05de\u05e9\u05d9\u05de\u05d4)."],
["RESTORING CLAUDE TO ORIGINAL STATE (PREVIEW)","\u05d4\u05d7\u05d6\u05e8\u05ea \u05e7\u05dc\u05d5\u05d3 \u05dc\u05de\u05e6\u05d1\u05d5 \u05d4\u05de\u05e7\u05d5\u05e8\u05d9 (\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4)"],
["Restoring app.asar and claude.exe from backup...","\u05de\u05e9\u05d7\u05d6\u05e8\u05d9\u05dd \u05d0\u05ea app.asar \u05d5\u05d0\u05ea claude.exe \u05de\u05d4\u05d2\u05d9\u05d1\u05d5\u05d9..."],
["Preview mode: no shortcut was created.","\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05dc\u05d0 \u05e0\u05d5\u05e6\u05e8 \u05e7\u05d9\u05e6\u05d5\u05e8 \u05d3\u05e8\u05da."],
["Removing Auto-Update Watcher (Scheduled Task)...","\u05de\u05db\u05d1\u05d9\u05dd \u05d0\u05ea \u05d4\u05d4\u05d7\u05dc\u05d4 \u05d4\u05d0\u05d5\u05d8\u05d5\u05de\u05d8\u05d9\u05ea (\u05de\u05e9\u05d9\u05de\u05d4 \u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea)..."],
["Preview mode: the scheduled task was not changed.","\u05ea\u05e6\u05d5\u05d2\u05d4 \u05de\u05e7\u05d3\u05d9\u05de\u05d4: \u05d4\u05de\u05e9\u05d9\u05de\u05d4 \u05d4\u05de\u05ea\u05d5\u05d6\u05de\u05e0\u05ea \u05dc\u05d0 \u05d4\u05e9\u05ea\u05e0\u05ea\u05d4."]
]
// --- PATCHER GUI LOG HE END ---
'@

# Heebo (SIL Open Font License 1.1, https://github.com/OdedEzer/heebo), Regular and
# SemiBold with Hebrew and Latin only, for the patcher window. Plain font files in
# base64, spliced in from src/gui-font by tools/build-payload.ps1; nothing runs from it.
$PATCHER_GUI_FONT = @'
// --- PATCHER GUI FONT START ---
# heebo-regular.ttf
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
AVQFxAALAABBIiY1NDYzMhYVFAYBBSItLSIiLS0FMywcICkpIB8pAAABALYFMwFUBcQACwAAQSImNTQ2MzIWFRQGAQUiLS0iIi0tBTMsHCApKSAfKQAAAwII
/VEDn/9WAAsAFwAjAABBIiY1NDYzMhYVFAYTIiY1NDYzMhYVFAYnIiY1NDYzMhYVFAYCViEtLSEiLCzZIS0tISIsLJ8iLS0iIS0t/sQtHCApKSAfKv6NLRwg
KiogHyq6LBwgKisfHykAAQDuAg0BiwKgAAsAAEEiJjU0NjMyFhUUBgE8IS0tISItLQINLR0fKiofHysAAAEA8AVNAtcFuAADAABTNSEV8AHnBU1rawAAAQCg
BTMBPQXEAAsAAFMiJjU0NjMyFhUUBu4hLS0hIi0tBTMsHCApKSAfKQABAZn9ywMS/z0AFgAAQSImNTQ2NzY2NyM1IRUjFhYXFhYVFAYCWCItGAsFBgGfAXmb
AQgECxct/cstHBsuIw44GV5eGTcOJC4bHyoAAQAyBLABDgWCAAsAAFMiJjU0NjMyFhUUBp82Nzc2Njk5BLA9Kyw+PiwrPQABAGQEugIHBd8AAwAAQSMBMwIH
oP794gS6ASX//wBkBLoCBwXfBAYA4AAAAAAAAQAAAOIAYQAGAFcABgABAAAAAAAAAAAAAAAAAAMAAQAAAAAAHABeAJUAwQDjAP4BOwFXAWMBgwGlAbgB3gH0
Ai4CVQKYAskDEwMmA0sDYwOSA7EDyAPlBDAEcQSmBOYFHgVBBZUFvQXaBeYF8QX8BhkGOgZGBooGtAbpBywHbgeTB9kIAAgoCEAIbAiKCLYI0wjfCSYJcAmc
CcYJ7An3CgIKDgouCjkKRApvCnoKjAqXCrwKyArXCuMK7gsCCw4LKQtaC2YLdguCC5MLngu/C8oL1QvuC/kMDQxBDE0MXQx6DIYMzgzaDQoNMw0/DXcNgw2P
DbINzw3bDgMODw4mDjEOZQ5wDnsOig6ZDqUO2A7kDvAO/A8LDzsPYA9zD5sPvw/ZD+0QBBA4EEQQUBBrEKQQtRDjETIRThGHEc4R4hI/EoYShhKGEqoSzhLk
EwoTGBMuE0QTUBNcE2wTihPIE98T9xQaFD4USxRZFGIUaxR5FIcUlRSiFM4U+hUwFWUVeBWKFaAVxhXSFd4V9BYLFhcWIxY7FlUWcBaAFpMXGRd1F9gYCxgY
GG0YrRjhGPYZDhkiGToZUhl+GZYaARoYGj4akxrAGv8bFhs8G3IbfxufG7YbzRwDHBocJxw9HGMceRyHHI8AAAABAAAAAxma+rbloF8PPPUAAwgAAAAAAOFs
ThwAAAAA4YPLtvyU/VEHWQfKAAAABgACAAAAAAAABRQArQU6ABwE/ACpBTUAdwVAAKkEjACpBGwAqQVzAHoFtQCpAi4AtwRqADUFBQCpBE8AqQb9AKkFtQCp
BYIAdgUNAKkFggBtBO0AqQTAAFEExgAyBTAAjAUZAB0HGQA9BQUAOgTOAA8EywBXBFsAbQR+AIwEMQBcBIQAXwQ/AF0CyAA9BH4AYARoAIwCAACSAfwAnAH8
AJAB9/+/Aff/vwQPAI0B8gCcBwMAiwRrAIwEkQBcBH4AjASNAF8CtgCMBCEAXwKeAAkEaQCIA+EAIQYDACsD+AApA8kAFgP4AFkFkQA9BtUAPQbVAD0EjAA9
BG8AHwUiAJgFIgCYBSIAmAUiAJgENwA9BDcAPQQ3AD0DGAAUAxgAFAQrADwEKwA8BLQAlAS0AJQCXABkAlz/+QJcAGQC1ABMAtQATATbALUE7wC1BO8AtQJq
ADcCagAOA/YAQQP2AEEETQBRBE0AUQRNAFEEHABTBBwAUwUVALQFEwCEBRMAhAJNAFYC5gA8AuYAPAUZAGcFGQBnBKEAPQS/AI8EvwCPBQQAjgUEAI4FBACO
BEgAOwRfADsEXwA7BPkAswT5ALMD7QA8A+0APAZaALUGWgC1BloAtQZaALUGWgC1BloAtQT/AAkE/wAJBMYANwJ0ADcE1QA3BMIAPQcUAJgFQwA8Bl8AlAYb
AFEFiQBTBuQAcgWbADwG2wAJBLcAZATVADcEqwBTBH8AcwR/AKsEfwBdBH8AXwR/ADUEfwCaBH8AhQR/AE4EfwBxBH8AZAH8AAAB/AAAAAD80QAA/JQBVwAP
AqAAGwIFADwCHQCQAZMAHAHyAIUBsgApBVsAkwIRAKEDyQBLAhgAkwKzAIsDcgAcBO8AeANOABIDSQApAcMAbgIdAJACNQAlBUAAeAY/AFgDnQAEAr4AhQLK
ACcCtgBAArYAFAIhAJICIQAKAZkAJALFACQC1wBpAt4APAGbAGABmwAwA8EAZAPBAGcCZwBsAmcAWgKSAIgBZgBnBGgAPwcuAGgE+gBlBkkAWweNAFAB9QCw
BH8AbgR/AGAGugCYBEwAMwRMAGQETACFBEwAewRMAI0FFABUBEwAvAXcAGkAAAThAAACBwAAASMAAAEtAAABLAAAAgcAAAGVAAABlQAAAYsAAAGZAAAAtgAA
ALYAAAIIAAAA7gAAAPAAAACgAAABmQAAADIAAABkAmsAZAABAAAIYvyiAAAHovyU+oIHWQABAAAAAAAAAAAAAAAAAAAA4gAEBEEBkAAFAAAFMwTNAAAAmgUz
BM0AAALNAGQCiQAAAAAAAAAAAAAAAIAACANAAAAKAAAAAAAAAABOT05FAMAAIPtPCGL8ogAACGIDXgAAACAAAAAABDoFsAAAACAAAwAAAAIAAAADAAAAFAAD
AAEAAAAUAAQCKAAAAFAAQAAFABAALwA5AEAAWgBgAGkAagB6AH4AoACpAKsAtwC7ANcFvAW/BcIFxwXqBfQgDyAUIBogHiAiICYgOiCqIKwhIvsd+yj7Nvs8
+z77QftE+0///wAAACAAMAA6AEEAWwBhAGoAawB7AKAAqQCrALcAuwDXBbAFvgXBBccF0AXwIA4gEyAYIBwgIiAmIDkgqiCsISL7Hfsf+yn7OPs++0D7Q/tG
//8AAABXAAD/wAAA/7r/vP+9AAD/8gAXAAz/6P/9//D7HwAAAAD7FwAAAADgheCVAAAAAOB+4HbggOAb4BjfnwVcBVsAAAAABR8AAAAAAAAAAQBQAAAAbAAA
AHYAAAAAAAAAegAAAAAAAAAAAAAAAAAAAHIAdAAAAHQAqAAAAAAArACwAAAAAAAAAAAAAAAAAAAAAACkAL4AAADEAMYAyAAAAJEAnQC7AKIAwwDNAL8AvACr
AKwAoQDGAJkApwCYAKMAmgCbAMoAyADJAJ4AvgCvAKQAsADMAKoA4QCtAMIArgDLAJcA3ADOAN0APQBBAEQARgBIAEoATQBPAFAAUgBUAFYAWQBbAFwAXgBf
AGEAYwBkAGYAaQBqAGwAbgBwAHYAhAB4AIUAlQCWALUAtgCxALMAtACyAL0AcQByAHMAdAA+AD8AQABCAEUARwBJAEsATgBRAFMAVQBXAFoAYABiAGUAZwBr
AG0AbwB1AHcATABDAFgAaACGAAAAEADGAAMAAQQJAAAAmAAAAAMAAQQJAAEACgCYAAMAAQQJAAIADgCiAAMAAQQJAAMAMACwAAMAAQQJAAQAGgDgAAMAAQQJ
AAUAGgD6AAMAAQQJAAYAGgEUAAMAAQQJAAgAHgEuAAMAAQQJAAkAEgFMAAMAAQQJAAsAIgFeAAMAAQQJAAwAIgFeAAMAAQQJAA0BIgGAAAMAAQQJAA4ANgKi
AAMAAQQJABkACgCYAAMAAQQJAQIADALYAAMAAQQJAQYADgCiAEMAbwBwAHkAcgBpAGcAaAB0ACAAMgAwADEANAAgAFQAaABlACAASABlAGUAYgBvACAAUABy
AG8AagBlAGMAdAAgAEEAdQB0AGgAbwByAHMAIAAoAGgAdAB0AHAAcwA6AC8ALwBnAGkAdABoAHUAYgAuAGMAbwBtAC8ATwBkAGUAZABFAHoAZQByAC8AaABl
AGUAYgBvACkASABlAGUAYgBvAFIAZQBnAHUAbABhAHIAMwAuADEAMAAwADsATgBPAE4ARQA7AEgAZQBlAGIAbwAtAFIAZQBnAHUAbABhAHIASABlAGUAYgBv
ACAAUgBlAGcAdQBsAGEAcgBWAGUAcgBzAGkAbwBuACAAMwAuADEAMAAwAEgAZQBlAGIAbwAtAFIAZQBnAHUAbABhAHIARQB6AGUAcgAgAFQAeQBwAGUAIABI
AG8AdQBzAGUATwBkAGUAZAAgAEUAegBlAHIAZQB6AGUAcgB0AHkAcABlAGgAbwB1AHMAZQAuAGMAbwBtAFQAaABpAHMAIABGAG8AbgB0ACAAUwBvAGYAdAB3
AGEAcgBlACAAaQBzACAAbABpAGMAZQBuAHMAZQBkACAAdQBuAGQAZQByACAAdABoAGUAIABTAEkATAAgAE8AcABlAG4AIABGAG8AbgB0ACAATABpAGMAZQBu
AHMAZQAsACAAVgBlAHIAcwBpAG8AbgAgADEALgAxAC4AIABUAGgAaQBzACAAbABpAGMAZQBuAHMAZQAgAGkAcwAgAGEAdgBhAGkAbABhAGIAbABlACAAdwBp
AHQAaAAgAGEAIABGAEEAUQAgAGEAdAA6ACAAaAB0AHQAcABzADoALwAvAHMAYwByAGkAcAB0AHMALgBzAGkAbAAuAG8AcgBnAC8ATwBGAEwAaAB0AHQAcABz
ADoALwAvAHMAYwByAGkAcAB0AHMALgBzAGkAbAAuAG8AcgBnAC8ATwBGAEwAVwBlAGkAZwBoAHQAAAADAAAAAAAA/2oAZAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAEAAf//AA8AAQACAA4AAABIAAAAhgACAAkAAQAjAAEAJQAmAAEAKAA3AAEAOAA8AAIAPQB3AAEAeAB4AAIAeQCFAAEAwQDBAAEAzgDeAAMADgAFABgAIAAg
AC4ANgACAAEAOAA8AAAAAQAEAAECyAACAAYACgABAkcAAQSOAAEABAABAkYAAQAEAAECOAABAAIAAAAMAAAAIgACAAMAzwDXAAAA2gDaAAkA3gDeAAoAAQAB
ANwAAAABAAAACgBGAHAAA0RGTFQAFGhlYnIAImxhdG4ALgAEAAAAAP//AAIAAQACAAQAAAAA//8AAQACAAQAAAAA//8AAgAAAAIAA2tlcm4AFGtlcm4AHG1h
cmsAIgAAAAIAAQAAAAAAAQABAAAAAgACAAMABAAKBSYFWhCGAAIACAABAAgAAQBcAAQAAAApALIA8AECARQBNgFkAXYBmAHOAewCFgIoAjoCnAKiAtgDCgMo
A6oDyAPSA+QD6gP4BA4EFAQeBCgEQgRsBHoElASaBKQErgS0BL4EzATWBOAE8gABACkAAQACAAMABQAGAAgACwAMAA8AEAARABIAFAAVABYAFwAYABkAGgAb
ABwAHQAfACAAIgAoACsALAAvADEAMwA0ADUANwCRAKcAqwCtAK8AtgC8AA8AD//sABT/hwAV/+8AFv+yABf/1gAZ/28AK//UACz/9AAx/+8AMv/1ADP/zgA0
/98ANwAMAJ7/sQC8/4gABAABAAAAFP/lABb/6AAZ/8kABAAU/+MArP/mAK7/7wCw//QACAAUABQAFgAAAB3/7QAg/+4ALP/tADL/7wAz/+YANP/qAAsAAf9C
AAr/KwAUABQAFgAAABv/3gAd/+sALP/rAC//5gAy/+oAM//oAJj+8gAEAAEAEgAU/+MAGAARABn/5AAIAA//4QAd/+YAK//+ACz/5QAy/+kAM//YADT/wQCn
/2UADQABABMAD//AABT/LQAV/+UAFv81ABf/ngAZ/u0AMv/vADP/hAA0/8gAkQAAAKb+PgC8/twABwAB/+sAFP+wABb/6gAY/+oAGf/VABr/6QCY/4gACgAB
/1IACv9HABj/zwAa/90AG//1AB3/8wAs//MAMQAOADMADwCY/nMABAAU/94AFv/kABf/7AAZ/90ABAABAAAAFP/LABb/7QAZ/9AAGAAB/4wACv8mAA//5AAT
//AAFAAQABYAEAAXAA8AGQAQABv/XQAd/6YAK/+lACz/OgAv/74AMP+wADL/vAAz/68ANP/QADX/swA3/8QAkf/GAJj/AgCn/vQAt/9cALj/aAABAAH/6gAN
AAH/tQAP//MAG//SAB3/1AAs/9IAL//iADL/5AAz//UAmP8oAKf/bgCsABQArgATALAAEQAMAAH/1QAUAA4AG//fAB3/4QAs/+EAL//rADL/7QCY/3MAp//E
AKwADwCuAA4AsAAMAAcAD//nABYADgAd/+YALP/rADL/6wAz/+EAp/9uACAAAf9vAAr/oAAP/+MAE//wABQAEQAV/6AAFgASABcAEQAYAA0AGQASABv/wAAd
/78AIP/qACv/2AAs/78AL//YADD/xgAx/+oAMv/ZADP/7AA1/+kAN//iAJj/GwCg/9MAof/PAKf/cQCsABQArgATALAAEgC3/64AuP/NAL//4gAHAAEADQAP
/+YAHf/rACz/6wAy/+0AM//lADT/5QACADP/8QC8/+oABAAz//UANf/xADf/8QC8/+MAAQC8//UAAwAz//MAtv+/ALz/8gAFAB3/6ACsABQArgATALAAEgC8
ABAAAQC2/6EAAgAd/+wALAAAAAIAtv+MALz/rgAGADEAAAAz//EANf/rADf/8AC2/5MAvP+kAAoAG//hAB3/7QAgABQALP/dADEAMgAzABIANAARAJj/VwC2
AA8AvAAQAAMALP/jADEAAAC2ABYABgAb//EAHf/zACAADQAs//EAmP9eALwADwABAJj/hAACAB3/7AAs/9oAAgAd//AALP/wAAEAFP/GAAIAFAAAABYAAAAD
ABYAFAAXACQAGQAWAAIACv/sABX/7AACAAr/7gAV/+4ABAAd/6EAKQADACz/cQAw/yMACAAB/4gAG//OAB3/xQAr/+wALP+oADD/pQAxAAAANAALAAIACAAB
AAgAAQAQAAQAAAADABoAIAAmAAEAAwCYAKMAvAABALz+7QABAKP/CgABALz/1QAEAAAAAQAIAAEADAAWAAUAPgCEAAIAAQDOAN4AAAACAAYAAQAjAAAAJQAm
ACMAKAA3ACUAPQB3ADUAeQCFAHAAwQDBAH0AEQAAC2IAAQtoAAELaAABC2gAAQtoAAELaAABC2gAAQtoAAELaAABC2gAAgtQAAILUAABC2gAAwtWAAQLXAAC
C2IAAQtoAH4AAATuAAAAAAT0AAAIEgAABPoFAAAABQYAAAAABQwAAAUSAAAFGAUeAAAHBAYIAAAFJAAABtQAAAAABSoAAAUwAAAAAAU2AAAFeAYIBTwFfgAA
BUIGCAAABUgAAAdGAAAAAAVOAAAF9gAAAAAF/AVUBVoAAAVgBWYAAAVsAAAAAAVyAAAFeAAAAAAFfgWEBZwGCAWKBaIAAAWQAAAAAAWWAAAFnAAAAAAFogAA
BagAAAAABa4AAAW0AAAAAAW6AAAFwAAABcYFzAXSBdgAAAAABd4AAAgeAAAAAAXkAAAF6gAAAAAF8AAABfYAAAAABfwAAAYCBggAAAYOAAAGFAAABhoGIAAA
BiYAAAAABiwAAAb4AAAGMgb+AAAGOAAAAAAGPgZEBkoAAAZQBlYAAAZcAAAAAAZiAAALQgAAAAALSAAABmgAAAAABv4AAAZuAAAGdAZ6AAAGgAAAAAAGhgAA
BowAAAAABpIAAAaYAAAAAAaeAAAGpAAAAAAGqgawBrYAAAa8BsIAAAbIAAAAAAbOAAAG1AAAAAAG2gbgBuYAAAbsBvIAAAb4AAAAAAb+AAAHBAAAAAAHCgAA
BxAAAAAABxYAAAccAAAAAAciBygHLgAABzQHOgdAB0YAAAAAB0wAAAdSAAAAAAdYAAAHXgAAAAAHZAAAB3YAAAAAB4IAAAdqAAAAAAdwAAAHdgAAB3wHggAA
B4gHjgeUCJAAAAeIB44HlAiQAAAHiAeOB5QIkAAAB4gHjgeUCJAAAAeaCeAHoAemAAAHmgngB6AHpgAAB5oJ4AegB6YAAAesCcgHsge4AAAHrAnIB7IHuAAA
B74ITgfEB8oAAAe+CE4HxAfKAAAH0AfWB9wH4gAAB9AH1gfcB+IAAAfoB+4H9Af6AAAH6AfuB/QH+gAAB+gH7gf0B/oAAAgACE4IBggMAAAIAAhOCAYIDAAA
CBII9glWCBgAAAgeCCQIKggwAAAIHggkCCoIMAAAC64LtAu6C8AAAAuuC7QLugvAAAAINghOCDwIQgAACDYITgg8CEIAAAhICE4IVAhaAAAISAhOCFQIWgAA
CEgITghUCFoAAAhgCGYIbAlcAAAIYAhmCGwJXAAACHIIxgh4CH4AAAiECVAIigiQAAAIhAlQCIoIkAAACJYInAiiCKgAAAiuCTgItAi6AAAIrgk4CLQIugAA
CMAIxgjMCNIAAAjACMYIzAjSAAAI2AjeCOQI6gAACPAI9gj8CQIAAAjwCPYI/AkCAAAJCAnICQ4JFAAACQgJyAkOCRQAAAkICcgJDgkUAAAJGgkgCSYJLAAA
CTIJOAk+CUQAAAkyCTgJPglEAAAJSglQCVYJXAAACUoJUAlWCVwAAAliCWgJbgl0AAAJYgloCW4JdAl6CYAJhgmMCZIJegmACYYJjAmSCXoJgAmGCYwJkgl6
CYAJhgmMCZIJegmACYYJjAmSCXoJgAmGCYwJkgAACZgJngmkCaoAAAmYCZ4JpAmqAAALrgu0C7oLwAAACogAAAAAAAAAAAmwCeAJtgm8AAAJwgnICc4J1AAA
CdoJ4AnmCewAAAnyCfgJ/goEAAAKCgoQChYKHAAACiIKKAouCjQAAAo6CkAKRgpMAAAKUgpYCl4KZAAACmoKcAp2CnwAAAqCAAAAAAAAAAAKiAAAAAAAAAAA
Co4AAAqUCpoAAQKdAAAAAQKdBbAAAQJ+AtgAAQJ+BbAAAQKbAAAAAQKbBbAAAQKgAAAAAQKgAtgAAQKgBbAAAQJkBbAAAQI2BbAAAQLZAAAAAQK6BbAAAQLa
AtgAAQEXAAAAAQEXBbAAAQI1BbAAAQNrBbAAAQJ4AAAAAQIoAtgAAQEJBbAAAQN+AAAAAQN+BbAAAQLaAAAAAQLaBbAAAQVuBbAAAQLBAtgAAQKGAAAAAQKG
BbAAAQLBAAAAAQLBBbAAAQJ2AAAAAQJ2BbAAAQJgAAAAAQJgBbAAAQJjAAAAAQJjAtgAAQJjBbAAAQUcBbAAAQKYAAAAAQKYBbAAAQKMBbAAAQOMAAAAAQOW
BbAAAQKCAAAAAQKCBbAAAQJnAAAAAQAUBbAAAQJnBbAAAQJlAAAAAQJlAtgAAQJlBbAAAQItAAAAAQItBDoAAQI/Ah0AAQIYAAAAAQI9BDoAAQS5BgAAAQJC
AAAAAQJCAh0AAQJCBgIAAQIfAAAAAQI3BDoAAQI//dUAAQI0AAAAAQI0BDEAAQI0CGIAAQEAAAAAAQEFBDoAAQD+AAAAAQD+BYIAAQJY/dUAAQDwBYIAAQII
AAAAAQIICGIAAQIfBgAAAQD5AAAAAQD5BDEAAQD5BgAAAQOCAAAAAQOCBDoAAQI2AAAAAQI2BDoAAQR9BDoAAQJIAAAAAQJIAh0AAQJIBDoAAQI/AAAAAQI/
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
# heebo-semibold.ttf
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
FAYnIiY1NDYzMhYVFAYC6yc2NicoNDSoJzU1Jyg0NKgoNTUoJzQ0/rUyIiUvLyUkMNovJCQwMCQkL9oyIiUvLyUkMAAAAQGL/s8DS/9FAAMAAEE1IRUBiwHA
/s92dgABAaH9ygM2/0UAEgAAQSImNTQ2NjcjNSEVIx4CFRQGAmwnNRgbBKYBlaUFGxc0/coyIhskOTl2djk5JBskMAAAAQDBBUABewXnAAsAAEEiJjU0NjMy
FhUUBgEeKDU1KCk0NAVAMSIlLzAkJC8AAAEAwQVAAXsF5wALAABBIiY1NDYzMhYVFAYBHig1NSgpNDQFQDEiJS8wJCQvAAADAg/9CwPV/10ACwAXACMAAEEi
JjU0NjMyFhUUBhMiJjU0NjMyFhUUBiciJjU0NjMyFhUUBgJrJzU1JykzM+UnNTUnKDQ0rig1NSgnNDT+tTIiJS8vJSQw/lYxIiUwMCUjMNYwIiUwMiMjLwAB
AOoCBQGjAq0ACwAAQSImNTQ2MzIWFRQGAUcoNTUoKDQ0AgUxIyQwMCQkMAAAAQDkBVMDBQXdAAMAAFM1IRXkAiEFU4qKAAABALIFQAFrBecACwAAQSImNTQ2
MzIWFRQGAQ8oNTUnKTQ0BUAxIiUvMCQkLwAAAQGh/agDNv9FABYAAEEiJjU0Njc2NjUjNSEVIxQWFxYWFRQGAmwnNR8NBQamAZWlCAQNHjT9qDIiHy4pDjgX
dnYVOQ8pLh8kMAABACIEqQFFBbcACwAAUyImNTQ2MzIWFRQGs0RNTURETk4EqU05O01NOzlNAAEAUASuAjMF3QADAABBIwEhAjPU/vEBIASuAS8A//8AUASu
AjMF3QQGAOAAAAABAAAA4gBhAAYAVwAGAAEAAAAAAAAAAAAAAAAAAwABAAAAAAAfAGIAmQDHAOoBBgFDAWEBbgGPAbMBxwHuAgYCQQJpAqwC3gMpAz0DYgN8
A6wDzQPmBAMETwSQBMUFBgU+BWEFtQXfBf0GCgYVBiAGPQZgBm0GswbeBxQHVgeYB70IAwgqCFMIbAiZCLkI5gkDCQ8JVwmiCc8J+gohCiwKNwpDCmMKbgp5
CqQKsArDCs4K8wr/Cw4LGgslCzgLRAtfC5ALnAusC7gLyQvUC/QL/wwKDCQMLwxDDHkMhQyVDLMMvw0IDRQNRQ1vDXsNtA3ADcwN8A4ODhoOQg5ODmUOcA6l
DrAOuw7KDtkO5Q8ZDyUPMQ89D0wPfQ+jD7YP3hACEB0QMRBIEHwQiBCUELAQ6RD7ESoRehGYEdESGBIsEokS0RLREtES9hMaEzATVhNkE3oTkBOcE6gTuBPX
FBcULhRGFGkUjRSaFKkUshS7FMkU1xTlFPIVHhVKFYAVtRXIFdoV8BYWFiIWLhZEFlsWZxZzFosWpRa/Fs8W4hdnF8QYJxhaGGcYvRj9GTEZRhleGXIZihmi
Gc4Z5hpRGmgajxrkGxEbURtoG44bxBvRG/EcCBwfHFUcbBx5HJActRzLHNoc4gAAAAEAAAADGZq+fN4qXw889QADCAAAAAAA4WxOHAAAAADhg8u2/Eb9Cwdi
B8cAAAAGAAIAAAAAAAAFeQC8BVYADgURAI8FOgBhBTgAjwSEAI8EZgCPBXMAZwWsAI8CSQCgBHQALQUPAI8EUwCPBwEAjwWrAI8FhQBgBSEAjwWFAFwFCwCP
BN0ASQTkACwFPQB8BTEADwcIACwFEQAjBOcABgTVAE4EUABSBIAAeQQvAEsEhABMBE0ATwLXACgEiwBOBHQAdAIXAHoCIACNAiAAfwIo/6sCKP+rBDUAeQIR
AIgG9AB4BHYAdQSKAEsEgAB5BIgATALaAHkEHwBFAq0ACgR1AHMD/gATBewAIQQKABwD8QAKBAoATwWvACgHPAAoBzwAKATKACgEugAYBUgAfgVIAH4FSAB+
BUgAfgRNADgETQA4BE0AOANeAA8DXgAPBGMAPARjADwE4ACQBOAAkAJ9AFYCff/PAn0AVgL/AEcC/wBHBPwAqwULAKsFCwCrAp4ANQKe/+kEFwBEBBcARARf
AEcEXwBHBF8ARwRCAEgEQgBIBTIAqgU5AHQFOQB0AnQATgMVADwDFQA7BSUATQUlAE0E3AA8BOkAiATpAIgFMgCIBTIAiAUyAIgEfgApBJMAKQSTACkFIACq
BSAAqgP1AC0D9QAtBrMAqwazAKsGswCrBrMAqwazAKsGswCrBRkACgUZAAoFGwA1AqQANQU8ADUE/AA8B0AAfgV7ADwGcgCQBhUARwWhAEgHBgCIBX8ALQcB
AAoE+QBWBTwANQTXAEgEjwBmBI8AqQSPAE4EjwBKBI8ANwSPAHoEjwBvBI8AQwSPAGUEjwBbAf4AAAH+AAAAAPylAAD8RgGgABIDPgAmAjEAPAJCAIQB1QAh
AikAfwH4ADQFvACJAiUAiAPsADcCTwCOAtIAiQOSABwE0wBTAxn//QNZAA4B7ABiAkIAhALPAFYFHwCPBicAZwOXAAICygB/AtAAKAKqADYCqgAeAjIAgAIy
AAwB3AA4AxUAOAMeAG4DJQBEAckAZQHDADcD6wBTA+sAWwJ3AGwCagBUApIAWAFUAEwEWgA5ByoAUwUpAFEGRwBYB7EATwICAK4EjwBiBI8AXAc1AI0EdABH
BHQAaAR0AIUEdACJBHQAkwUUAFoEdAC0BeQAYwAABQwAAAIPAAABDQAAARMAAAESAAACDwAAAY4AAAGOAAABiwAAAaEAAADBAAAAwQAAAg8AAADqAAAA5AAA
ALIAAAGhAAAAIgAAAFACgwBQAAEAAAhi/KIAAAe2/Eb6OwdiAAEAAAAAAAAAAAAAAAAAAADiAAQEUwJYAAUAAAUzBM0AAACaBTMEzQAAAs0AZAKJAAAAAAAA
AAAAAAAAgAAIA0AAAAoAAAAAAAAAAE5PTkUAwAAg+08IYvyiAAAIYgNeAAAAIAAAAAAEOgWwAAAAIAADAAAAAgAAAAMAAAAUAAMAAQAAABQABAIoAAAAUABA
AAUAEAAvADkAQABaAGAAaQBqAHoAfgCgAKkAqwC3ALsA1wW8Bb8FwgXHBeoF9CAPIBQgGiAeICIgJiA6IKogrCEi+x37KPs2+zz7PvtB+0T7T///AAAAIAAw
ADoAQQBbAGEAagBrAHsAoACpAKsAtwC7ANcFsAW+BcEFxwXQBfAgDiATIBggHCAiICYgOSCqIKwhIvsd+x/7Kfs4+z77QPtD+0b//wAAAFcAAP/AAAD/uv+8
/70AAP/yABcADP/o//3/8PsfAAAAAPsXAAAAAOCF4JUAAAAA4H7gduCA4BvgGN+fBVwFWwAAAAAFHwAAAAAAAAABAFAAAABsAAAAdgAAAAAAAAB6AAAAAAAA
AAAAAAAAAAAAcgB0AAAAdACoAAAAAACsALAAAAAAAAAAAAAAAAAAAAAAAKQAvgAAAMQAxgDIAAAAkQCdALsAogDDAM0AvwC8AKsArAChAMYAmQCnAJgAowCa
AJsAygDIAMkAngC+AK8ApACwAMwAqgDhAK0AwgCuAMsAlwDcAM4A3QA9AEEARABGAEgASgBNAE8AUABSAFQAVgBZAFsAXABeAF8AYQBjAGQAZgBpAGoAbABu
AHAAdgCEAHgAhQCVAJYAtQC2ALEAswC0ALIAvQBxAHIAcwB0AD4APwBAAEIARQBHAEkASwBOAFEAUwBVAFcAWgBgAGIAZQBnAGsAbQBvAHUAdwBMAEMAWABo
AIYAAAASAN4AAwABBAkAAACYAAAAAwABBAkAAQAcAJgAAwABBAkAAgAOALQAAwABBAkAAwAyAMIAAwABBAkABAAcAJgAAwABBAkABQAaAPQAAwABBAkABgAc
AQ4AAwABBAkACAAeASoAAwABBAkACQASAUgAAwABBAkACwAiAVoAAwABBAkADAAiAVoAAwABBAkADQEiAXwAAwABBAkADgA2Ap4AAwABBAkAEAAKAtQAAwAB
BAkAEQAQAt4AAwABBAkAGQAKAtQAAwABBAkBAgAMAu4AAwABBAkBCAAQAt4AQwBvAHAAeQByAGkAZwBoAHQAIAAyADAAMQA0ACAAVABoAGUAIABIAGUAZQBi
AG8AIABQAHIAbwBqAGUAYwB0ACAAQQB1AHQAaABvAHIAcwAgACgAaAB0AHQAcABzADoALwAvAGcAaQB0AGgAdQBiAC4AYwBvAG0ALwBPAGQAZQBkAEUAegBl
AHIALwBoAGUAZQBiAG8AKQBIAGUAZQBiAG8AIABTAGUAbQBpAEIAbwBsAGQAUgBlAGcAdQBsAGEAcgAzAC4AMQAwADAAOwBOAE8ATgBFADsASABlAGUAYgBv
AC0AUwBlAG0AaQBCAG8AbABkAFYAZQByAHMAaQBvAG4AIAAzAC4AMQAwADAASABlAGUAYgBvAC0AUwBlAG0AaQBCAG8AbABkAEUAegBlAHIAIABUAHkAcABl
ACAASABvAHUAcwBlAE8AZABlAGQAIABFAHoAZQByAGUAegBlAHIAdAB5AHAAZQBoAG8AdQBzAGUALgBjAG8AbQBUAGgAaQBzACAARgBvAG4AdAAgAFMAbwBm
AHQAdwBhAHIAZQAgAGkAcwAgAGwAaQBjAGUAbgBzAGUAZAAgAHUAbgBkAGUAcgAgAHQAaABlACAAUwBJAEwAIABPAHAAZQBuACAARgBvAG4AdAAgAEwAaQBj
AGUAbgBzAGUALAAgAFYAZQByAHMAaQBvAG4AIAAxAC4AMQAuACAAVABoAGkAcwAgAGwAaQBjAGUAbgBzAGUAIABpAHMAIABhAHYAYQBpAGwAYQBiAGwAZQAg
AHcAaQB0AGgAIABhACAARgBBAFEAIABhAHQAOgAgAGgAdAB0AHAAcwA6AC8ALwBzAGMAcgBpAHAAdABzAC4AcwBpAGwALgBvAHIAZwAvAE8ARgBMAGgAdAB0
AHAAcwA6AC8ALwBzAGMAcgBpAHAAdABzAC4AcwBpAGwALgBvAHIAZwAvAE8ARgBMAEgAZQBlAGIAbwBTAGUAbQBpAEIAbwBsAGQAVwBlAGkAZwBoAHQAAwAA
AAAAAP9qAGQAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAH//wAPAAEAAgAOAAAASAAAAIYAAgAJAAEAIwABACUAJgABACgANwABADgAPAACAD0AdwABAHgAeAAC
AHkAhQABAMEAwQABAM4A3gADAA4ABQAYACAAIAAuADYAAgABADgAPAAAAAEABAABAtcAAgAGAAoAAQJpAAEE0wABAAQAAQJlAAEABAABAl0AAQACAAAADAAA
ACIAAgADAM8A1wAAANoA2gAJAN4A3gAKAAEAAQDcAAAAAQAAAAoARgBwAANERkxUABRoZWJyACJsYXRuAC4ABAAAAAD//wACAAEAAgAEAAAAAP//AAEAAgAE
AAAAAP//AAIAAAACAANrZXJuABRrZXJuABxtYXJrACIAAAACAAEAAAAAAAEAAQAAAAIAAgADAAQACgUmBVoQbgACAAgAAQAIAAEAXAAEAAAAKQCyAPABAgEU
ATYBZAF2AZgBzgHsAhYCKAI6ApwCogLYAwoDKAOqA8gD0gPkA+oD+AQOBBQEHgQoBEIEbAR6BJQEmgSkBK4EtAS+BMwE1gTgBPIAAQApAAEAAgADAAUABgAI
AAsADAAPABAAEQASABQAFQAWABcAGAAZABoAGwAcAB0AHwAgACIAKAArACwALwAxADMANAA1ADcAkQCnAKsArQCvALYAvAAPAA//5wAU/4MAFf/tABb/kgAX
/9QAGf9LACv/6AAs//oAMf/tADL/9AAz/8gANP/bADcADgCe/7IAvP9lAAQAAf/tABT/4gAW/+UAGf+XAAQAFP/fAKz/4wCu//cAsP/6AAgAFAAUABYAFAAd
//EAIP/3ACz/6wAy/+0AM//jADT/6AALAAH/PgAK/wsAFAAUABYABQAb/8gAHf/XACz/1QAv/+MAMv/oADP/5QCY/s4ABAABAAkAFP/xABgACQAZ//IACAAP
/88AHf/jACv/8gAs/+IAMv/nADP/0wA0/7oAp/9bAA0AAQAVAA//vAAU/ywAFf/kABb/LQAX/5EAGf7yADL/8AAz/3oANP+oAJH/8QCm/lIAvP7rAAcAAf/n
ABT/vgAW/+YAGP/cABn/1wAa/+cAmP+dAAoAAf9WAAr/JQAY/70AGv/aABv/9AAd//EALP/xADEAEAAzABEAmP58AAQAFP/bABb/4AAX/+oAGf/FAAQAAQAF
ABT/2QAW/+sAGf+8ABgAAf+EAAr/KAAP/9kAE//uABQAEgAWABIAFwARABkAEgAb/3kAHf+cACv/qgAs/2kAL/+3ADD/qgAy/7YAM/+lADT/ywA1/6oAN/+9
AJH/0wCY/vwAp/8gALf/VgC4/1sAAQAB/+gADQAB/5MAD//rABv/zQAd/88ALP/NAC//3gAy/+AAM//0AJj/KACn/4wArAAWAK4AFQCwABMADAAB/8EAFAAQ
ABv/2wAd/90ALP/dAC//6QAy/+sAmP9hAKf/qQCsABEArgAQALAADgAHAA//2wAWABAAHf/jACz/5AAy/+kAM//UAKf/UwAgAAH/ZQAK/3cAD//eABP/7gAU
ABMAFf+2ABYAFAAXABMAGAAHABkAFAAb/6sAHf+VACD/3gAr/8AALP+LAC//yQAw/50AMf/jADL/wQAz/+oANf/iADf/2gCY/w8AoP+rAKH/tQCn/3gArAAW
AK4AFQCwABQAt/+WALj/xwC//9AABwABAA8AD//jAB3/6QAs/+kAMv/rADP/4gA0/+IAAgAz/+8AvP/YAAQAM//0ADX/7wA3/+8AvP/WAAEAvP/hAAMAM//x
ALb/sAC8/+IABQAd//QArAAqAK4AHwCwADEAvAAcAAEAtv/NAAIAHf/qACz/8QACALb/lQC8/7QABgAx//sAM//vADX/5AA3/+4Atv+dALz/pwAKABv/8QAd
//YAIAAYACz/7gAxADIAMwAZADQAGACY/2UAtgAIALwAEgADACz/5wAxABUAtgAfAAYAG//vAB3/8QAgAA8ALP/vAJj/bAC8AAgAAQCY/6YAAgAd/+oALP/a
AAIAHf/uACz/7gABABT/0wACABT/qQAW/9kAAwAWABYAFwAeABkAGAACAAr/6gAV/+oAAgAK/+wAFf/sAAQAHf9vACkAAQAs/2wAMP8vAAgAAf9lABv/ugAd
/68AK//qACz/qAAw/6cAMQAcADQADAACAAgAAQAIAAEAEAAEAAAAAwAaACAAJgABAAMAmACjALwAAQC8/uUAAQCj/xQAAQC8/9UABAAAAAEACAABAAwAFgAF
AD4AhAACAAEAzgDeAAAAAgAGAAEAIwAAACUAJgAjACgANwAlAD0AdwA1AHkAhQBwAMEAwQB9ABEAAAtKAAELUAABC1AAAQtQAAELUAABC1AAAQtQAAELUAAB
C1AAAQtQAAILOAACCzgAAQtQAAMLPgAEC0QAAgtKAAELUAB+AAAE7gAAAAAE9AAABfAAAAT6BfYAAAUAAAAAAAUGAAAFDAAABRIFGAAABkQGAgAABR4AAAUk
AAAAAAUqAAAFMAAAAAAFNgAABXgGAgU8BX4AAAVCBgIAAAVIAAAGbgAAAAAFTgAABfAAAAAABfYFVAVaAAAFYAVmAAAFbAAAAAAFcgAABXgAAAAABX4FhAWW
BgIFigWcAAAKagAAAAAFkAAABZYAAAAABZwAAAWiAAAAAAWoAAAFrgAAAAAFtAAABboAAAXABcYFzAXSAAAAAAXYAAAF3gAAAAAF5AAAClIAAAAABeoAAAXw
AAAAAAX2AAAF/AYCAAAGCAAABg4AAAYUBhoAAAYgAAAAAAYmAAAG5gAABiwG7AAABjIAAAAABjgGPgZEAAAGSgZQAAAGVgAAAAAGXAAACyoAAAAACzAAAAZi
AAAAAAZoAAAGbgAABnQGegAABoAAAAAABoYAAAaMAAAAAAaSAAAGmAAAAAAGngAABqQAAAAABqoGsAa2AAAGvAbCAAAKIgAAAAAGyAAABy4AAAAABzQGzgbU
AAAG2gbgAAAG5gAAAAAG7AAABvIAAAAABvgAAAb+AAAAAAcEAAAHCgAAAAAHEAcWB+IAAAccByIHKAcuAAAAAAc0AAAHOgAAAAAHQAAAB0YAAAAAB0wAAAde
AAAAAAdqAAAHUgAAAAAHWAAAB14AAAdkB2oAAAdwB6AHdgd8AAAHcAegB3YHfAAAB3AHoAd2B3wAAAdwB6AHdgd8AAAHggeIB44HlAAAB4IHiAeOB5QAAAeC
B4gHjgeUAAAHmgegB6YHrAAAB5oHoAemB6wAAApwCCQHsge4AAAKcAgkB7IHuAAAB74JpAfEB8oAAAe+CaQHxAfKAAAH0AfWB9wK8gAAB9AH1gfcCvIAAAfQ
B9YH3AryAAAH4ggkB+gH7gAAB+IIJAfoB+4AAAf0CAwH+ggAAAAIBggMCBIIGAAACAYIDAgSCBgAAAuWC5wLoguoAAALlgucC6ILqAAACB4IJAgqCDAAAAge
CCQIKggwAAAINgg8CEIISAAACDYIPAhCCEgAAAg2CDwIQghIAAAITghUCFoIYAAACE4IVAhaCGAAAAhmCGwIcgmYAAAIeAh+CIQIigAACHgIfgiECIoAAAiQ
CwQIlgicAAAIogioCK4ItAAACKIIqAiuCLQAAAi6CMAIxgjMAAAIugjACMYIzAAACNII2AjeCOQAAAjqCPAI9gj8AAAI6gjwCPYI/AAACYYJAgkICQ4AAAmG
CQIJCAkOAAAJhgkCCQgJDgAACRQJGgkgCSYAAAksClgJMgk4AAAJLApYCTIJOAAACT4JRAlKCVAAAAk+CUQJSglQAAAJVglcCWIJaAAACVYJXAliCWgJdAlu
CXQJegmACXQJbgl0CXoJgAl0CW4JdAl6CYAJdAluCXQJegmACXQJbgl0CXoJgAl0CW4JdAl6CYAAAAmGCYwJkgmYAAAJhgmMCZIJmAAAC5YLnAuiC6gAAApw
AAAAAAAAAAAJngmkCaoJsAAAClIJtgm8C5AAAAnCCcgJzgnUAAAJ2gngCeYJ7AAACfIJ+An+CgQAAAoKChAKFgocAAAKIgooCi4KNAAACjoKQApGCkwAAApS
ClgKXgpkAAAKagAAAAAAAAAACnAAAAAAAAAAAAp2AAAKfAqCAAECqwAAAAECrwWwAAECiALYAAECnQAAAAECnQWwAAECnAAAAAECnALYAAECnAWwAAECZAWw
AAECMwAAAAECMwWwAAEC1wAAAAECugWwAAEC1gLYAAEBJQAAAAEBJQWwAAECOgWwAAEDZAWwAAECZgAAAAECKgLYAAEBEwWwAAEDgAAAAAEDgAWwAAEC1gAA
AAEC1gWwAAEFcQWwAAECwwLYAAECkAWwAAECwwAAAAECwwWwAAEChgAAAAEChgWwAAECbgAAAAECbgWwAAECcgAAAAECcgLYAAECcgWwAAEFKQWwAAECnwAA
AAECnwWwAAECmAAAAAECmAWwAAEDigWwAAECiAAAAAECiAWwAAECcwAAAAEAFAWwAAECcwWwAAECagAAAAECagLYAAECagWwAAECKAAAAAECKAQ6AAECQAId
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
// --- PATCHER GUI FONT END ---
'@

$PATCHER_GUI_XAML = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Claude Desktop Patcher" Width="940" Height="810" MinWidth="760" MinHeight="560"
        WindowStartupLocation="Manual" Background="#F6F5F2"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <SolidColorBrush x:Key="Accent" Color="#B4532F"/>
    <SolidColorBrush x:Key="Ink" Color="#1F1E1C"/>
    <SolidColorBrush x:Key="Muted" Color="#66635D"/>
    <SolidColorBrush x:Key="Line" Color="#E2DED5"/>
    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>
    <BooleanToVisibilityConverter x:Key="B2V"/>

    <!-- Shown for keyboard navigation only -->
    <Style x:Key="FocusRing">
      <Setter Property="Control.Template">
        <Setter.Value>
          <ControlTemplate><Rectangle Margin="-3" RadiusX="11" RadiusY="11" Stroke="#1F1E1C" StrokeThickness="2"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="{StaticResource Line}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
    </Style>
    <Style x:Key="RowTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="RowDesc" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="0,3,0,0"/>
    </Style>
    <Style x:Key="FieldLabel" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
    </Style>
    <Style x:Key="IconText" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Icons}"/>
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="{StaticResource Accent}"/>
      <Setter Property="VerticalAlignment" Value="Top"/>
      <Setter Property="Margin" Value="0,2,16,0"/>
    </Style>

    <!-- The switch: the face is shared by the plain switches and the big tiles. Both
         read IsChecked from the CheckBox around it. -->
    <ControlTemplate x:Key="SwitchFace" TargetType="Control">
      <Border x:Name="Track" Width="44" Height="24" CornerRadius="12" Background="#8F8A80">
        <Ellipse x:Name="Knob" Width="18" Height="18" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0"/>
      </Border>
      <ControlTemplate.Triggers>
        <DataTrigger Binding="{Binding IsChecked, RelativeSource={RelativeSource AncestorType=CheckBox}}" Value="True">
          <Setter TargetName="Track" Property="Background" Value="#B4532F"/>
          <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
          <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
        </DataTrigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="VerticalAlignment" Value="Top"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent"><Control Focusable="False" Template="{StaticResource SwitchFace}"/></Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- A big tile: the whole square is the switch -->
    <Style x:Key="Tile" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="500"/>
      <Setter Property="ToolTipService.ShowDuration" Value="30000"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Bd" Background="White" BorderBrush="#E2DED5" BorderThickness="2" CornerRadius="12" Padding="12,12,12,16">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#B5AFA3"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#B4532F"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#FAF8F4"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.55"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The picture in a tile shows how Claude looks with the option off, or on -->
    <Style x:Key="Pic" TargetType="Border">
      <Setter Property="Height" Value="116"/>
      <Setter Property="CornerRadius" Value="7"/>
      <Setter Property="Padding" Value="12,10"/>
      <Setter Property="Margin" Value="0,0,0,14"/>
      <Setter Property="FlowDirection" Value="LeftToRight"/>
      <Setter Property="Background" Value="#EFECE5"/>
      <Style.Triggers>
        <DataTrigger Binding="{Binding IsChecked, RelativeSource={RelativeSource AncestorType=CheckBox}}" Value="True">
          <Setter Property="Background" Value="#F8E6DC"/>
        </DataTrigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="WhenOff" TargetType="FrameworkElement">
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Style.Triggers>
        <DataTrigger Binding="{Binding IsChecked, RelativeSource={RelativeSource AncestorType=CheckBox}}" Value="True">
          <Setter Property="Visibility" Value="Collapsed"/>
        </DataTrigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="WhenOn" TargetType="FrameworkElement">
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Visibility" Value="Collapsed"/>
      <Style.Triggers>
        <DataTrigger Binding="{Binding IsChecked, RelativeSource={RelativeSource AncestorType=CheckBox}}" Value="True">
          <Setter Property="Visibility" Value="Visible"/>
        </DataTrigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="PicText" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="PicIcon" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="{StaticResource Icons}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Margin" Value="0,0,9,0"/>
    </Style>
    <Style x:Key="PicRow" TargetType="StackPanel">
      <Setter Property="Orientation" Value="Horizontal"/>
      <Setter Property="Margin" Value="0,4,0,4"/>
    </Style>

    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Background" Value="White"/>
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="BorderBrush" Value="#CFCABF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="16,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#F3F1EC"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#E9E6DF"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="QuietBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="Padding" Value="12,8"/>
    </Style>
    <Style x:Key="SmallBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Padding" Value="10,4"/>
      <Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Padding" Value="32,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="#B4532F" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#9C4526"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#83391F"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Bd" CornerRadius="6" Padding="12,4" Background="Transparent" BorderThickness="1" BorderBrush="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#1F1E1C"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="White"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="#DDD8CE"/>
                <Setter Property="Foreground" Value="#1F1E1C"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- The header of "more options": opens and closes the rows under it -->
    <Style x:Key="MoreHeader" TargetType="ToggleButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToggleButton">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="11" Padding="18,13">
              <DockPanel>
                <TextBlock x:Name="Chevron" DockPanel.Dock="Right" Text="&#xE70D;" FontFamily="{StaticResource Icons}" FontSize="14"
                           Foreground="{StaticResource Muted}" VerticalAlignment="Center" Margin="16,0,0,0"/>
                <ContentPresenter/>
              </DockPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#FAF8F4"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="Chevron" Property="Text" Value="&#xE70E;"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="ComboArrow" TargetType="ToggleButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="ClickMode" Value="Press"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToggleButton">
            <Border x:Name="Bd" Background="White" BorderBrush="#CFCABF" BorderThickness="1" CornerRadius="7">
              <TextBlock Text="&#xE70D;" FontFamily="{StaticResource Icons}" FontSize="11" Foreground="{StaticResource Muted}"
                         HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,11,0"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#8F8A80"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#B4532F"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Height" Value="34"/>
      <Setter Property="Foreground" Value="{StaticResource Ink}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Style="{StaticResource ComboArrow}" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
              <ContentPresenter x:Name="Shown" IsHitTestVisible="False" Margin="12,0,32,0" VerticalAlignment="Center"
                                Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <TextBox x:Name="PART_EditableTextBox" Visibility="Collapsed" Margin="10,2,32,2" VerticalContentAlignment="Center"
                       BorderThickness="0" Background="Transparent" Foreground="{TemplateBinding Foreground}" IsReadOnly="{TemplateBinding IsReadOnly}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False"
                     IsOpen="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}}">
                <Border Background="White" BorderBrush="#CFCABF" BorderThickness="1" CornerRadius="7" Padding="4" Margin="0,4,0,0"
                        MinWidth="{TemplateBinding ActualWidth}" MaxHeight="280">
                  <ScrollViewer VerticalScrollBarVisibility="Auto"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/></ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEditable" Value="True">
                <Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/>
                <Setter TargetName="Shown" Property="Visibility" Value="Collapsed"/>
                <Setter Property="IsTabStop" Value="False"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Padding" Value="10,6"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="Bd" CornerRadius="5" Padding="{TemplateBinding Padding}" Background="Transparent"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Bd" Property="Background" Value="#F3EFE7"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ScrollPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/>
          <Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Grid Background="Transparent">
                  <Track x:Name="PART_Track" IsDirectionReversed="True">
                    <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                    <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                    <Track.Thumb>
                      <Thumb>
                        <Thumb.Template>
                          <ControlTemplate TargetType="Thumb">
                            <Grid Background="Transparent"><Border x:Name="Bar" Background="#B5AFA3" CornerRadius="3" Margin="3,2"/></Grid>
                            <ControlTemplate.Triggers>
                              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bar" Property="Background" Value="#8F8A80"/></Trigger>
                            </ControlTemplate.Triggers>
                          </ControlTemplate>
                        </Thumb.Template>
                      </Thumb>
                    </Track.Thumb>
                  </Track>
                </Grid>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Background="#F6F5F2">
    <Grid Margin="24,18,24,20">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Header: what this is, and whether it is on -->
      <Grid Margin="0,0,0,18">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel>
          <TextBlock x:Name="TitleText" FontSize="22" FontWeight="SemiBold" Foreground="{StaticResource Ink}"/>
          <WrapPanel Margin="0,5,0,0">
            <Ellipse x:Name="StatusDot" Width="9" Height="9" Fill="#B5B1A8" VerticalAlignment="Center" Margin="0,1,8,0"/>
            <TextBlock x:Name="StatusBadgeText" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,10,0" Visibility="Collapsed"/>
            <TextBlock x:Name="StatusClaude" Foreground="{StaticResource Muted}" VerticalAlignment="Center"/>
          </WrapPanel>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Top">
          <Border x:Name="PreviewBadge" Visibility="Collapsed" Background="#FFF4DB" CornerRadius="6" Padding="10,4" Margin="0,0,12,0" VerticalAlignment="Center">
            <TextBlock x:Name="PreviewText" Foreground="#8A5A00" FontSize="12"/>
          </Border>
          <Border Background="#E9E5DC" CornerRadius="8" Padding="3">
            <StackPanel Orientation="Horizontal">
              <RadioButton x:Name="LangEn" GroupName="lang" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="LangAr" GroupName="lang" Style="{StaticResource Seg}"/>
              <RadioButton x:Name="LangHe" GroupName="lang" Style="{StaticResource Seg}"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </Grid>

      <!-- Settings (the log takes this place when it is open) -->
      <ScrollViewer x:Name="SettingsView" Grid.Row="1" Margin="-5,0" VerticalScrollBarVisibility="Auto" Focusable="False">
        <StackPanel x:Name="SettingsPanel" IsEnabled="False" Margin="5,0,5,5">
          <TextBlock x:Name="SectionText" FontSize="18" FontWeight="SemiBold" Foreground="{StaticResource Ink}"/>
          <TextBlock x:Name="SettingsHint" Style="{StaticResource RowDesc}" Margin="0,3,0,14"/>

          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- 1: text direction -->
            <CheckBox x:Name="RtlSwitch" Style="{StaticResource Tile}">
              <StackPanel>
                <Border Style="{StaticResource Pic}">
                  <Border Background="White" CornerRadius="6" Padding="11,9" VerticalAlignment="Center">
                    <Grid>
                      <Border Style="{StaticResource WhenOff}">
                        <TextBlock x:Name="PicRtlOff" Style="{StaticResource PicText}" LineHeight="20"/>
                      </Border>
                      <Border Style="{StaticResource WhenOn}">
                        <TextBlock x:Name="PicRtlOn" Style="{StaticResource PicText}" LineHeight="20" FlowDirection="RightToLeft"/>
                      </Border>
                    </Grid>
                  </Border>
                </Border>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock x:Name="RtlTitle" Style="{StaticResource RowTitle}" Margin="0,0,10,0"/>
                  <Control Grid.Column="1" Focusable="False" VerticalAlignment="Top" Template="{StaticResource SwitchFace}"/>
                </Grid>
                <TextBlock x:Name="RtlShort" Style="{StaticResource RowDesc}" Margin="0,6,0,0"/>
              </StackPanel>
            </CheckBox>

            <!-- 2: Hebrew interface -->
            <CheckBox x:Name="HeUiSwitch" Grid.Column="2" Style="{StaticResource Tile}">
              <StackPanel>
                <Border Style="{StaticResource Pic}">
                  <Grid>
                    <StackPanel Style="{StaticResource WhenOff}">
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE710;"/><TextBlock Style="{StaticResource PicText}" Text="New chat"/></StackPanel>
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE8B7;"/><TextBlock Style="{StaticResource PicText}" Text="Projects"/></StackPanel>
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE713;"/><TextBlock Style="{StaticResource PicText}" Text="Settings"/></StackPanel>
                    </StackPanel>
                    <StackPanel Style="{StaticResource WhenOn}" FlowDirection="RightToLeft">
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE710;"/><TextBlock x:Name="PicUi1" Style="{StaticResource PicText}"/></StackPanel>
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE8B7;"/><TextBlock x:Name="PicUi2" Style="{StaticResource PicText}"/></StackPanel>
                      <StackPanel Style="{StaticResource PicRow}"><TextBlock Style="{StaticResource PicIcon}" Text="&#xE713;"/><TextBlock x:Name="PicUi3" Style="{StaticResource PicText}"/></StackPanel>
                    </StackPanel>
                  </Grid>
                </Border>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock x:Name="HeUiTitle" Style="{StaticResource RowTitle}" Margin="0,0,10,0"/>
                  <Control Grid.Column="1" Focusable="False" VerticalAlignment="Top" Template="{StaticResource SwitchFace}"/>
                </Grid>
                <TextBlock x:Name="HeUiShort" Style="{StaticResource RowDesc}" Margin="0,6,0,0"/>
              </StackPanel>
            </CheckBox>

            <!-- 3: Claude Code in Hebrew -->
            <CheckBox x:Name="CcSwitch" Grid.Column="4" Style="{StaticResource Tile}">
              <StackPanel>
                <Border Style="{StaticResource Pic}">
                  <StackPanel VerticalAlignment="Center">
                    <Border Background="White" CornerRadius="6" Padding="10,5" HorizontalAlignment="Right">
                      <TextBlock x:Name="PicCcAsk" Style="{StaticResource PicText}" FlowDirection="RightToLeft"/>
                    </Border>
                    <Grid Margin="0,10,0,0">
                      <StackPanel Orientation="Horizontal" Style="{StaticResource WhenOff}">
                        <TextBlock Style="{StaticResource PicIcon}" Text="&#xE943;"/><TextBlock Style="{StaticResource PicText}" Text="Let me check the file."/>
                      </StackPanel>
                      <StackPanel Orientation="Horizontal" Style="{StaticResource WhenOn}" FlowDirection="RightToLeft">
                        <TextBlock Style="{StaticResource PicIcon}" Text="&#xE943;"/><TextBlock x:Name="PicCcReply" Style="{StaticResource PicText}"/>
                      </StackPanel>
                    </Grid>
                  </StackPanel>
                </Border>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock x:Name="CcTitle" Style="{StaticResource RowTitle}" Margin="0,0,10,0"/>
                  <Control Grid.Column="1" Focusable="False" VerticalAlignment="Top" Template="{StaticResource SwitchFace}"/>
                </Grid>
                <TextBlock x:Name="CcShort" Style="{StaticResource RowDesc}" Margin="0,6,0,0"/>
              </StackPanel>
            </CheckBox>
          </Grid>

          <!-- Hebrew interface + left-to-right layout: says what to expect, next to the tiles -->
          <Border x:Name="LayoutNote" Background="#FFF4DB" CornerRadius="8" Padding="14,10" Margin="0,14,0,0" Visibility="Collapsed">
            <DockPanel>
              <TextBlock Style="{StaticResource PicIcon}" Text="&#xE7BA;" FontSize="16" Foreground="#8A5A00" VerticalAlignment="Top" Margin="0,2,12,0"/>
              <TextBlock x:Name="LayoutNoteText" Foreground="#6E4800" TextWrapping="Wrap"/>
            </DockPanel>
          </Border>

          <!-- 4: everything else, closed until asked for -->
          <Border Style="{StaticResource Card}" Margin="0,14,0,0">
            <StackPanel>
              <ToggleButton x:Name="MoreToggle" Style="{StaticResource MoreHeader}">
                <StackPanel>
                  <TextBlock x:Name="MoreTitle" Style="{StaticResource RowTitle}"/>
                  <TextBlock x:Name="MoreSummary" Style="{StaticResource RowDesc}"/>
                </StackPanel>
              </ToggleButton>
              <StackPanel x:Name="MorePanel" Margin="18,4,18,18" Visibility="{Binding IsChecked, ElementName=MoreToggle, Converter={StaticResource B2V}}">

                <!-- Built-in browser -->
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource IconText}" Text="&#xE774;"/>
                  <StackPanel Grid.Column="1" Margin="0,0,20,0">
                    <TextBlock x:Name="FpTitle" Style="{StaticResource RowTitle}"/>
                    <TextBlock x:Name="FpDesc" Style="{StaticResource RowDesc}"/>
                  </StackPanel>
                  <CheckBox x:Name="FpSwitch" Grid.Column="2" Style="{StaticResource Switch}"/>
                </Grid>

                <!-- Custom font -->
                <Grid x:Name="FontRow" Margin="0,22,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource IconText}" Text="&#xE8D2;"/>
                  <StackPanel Grid.Column="1" Margin="0,0,20,0">
                    <TextBlock x:Name="FontTitle" Style="{StaticResource RowTitle}"/>
                    <TextBlock x:Name="FontDesc" Style="{StaticResource RowDesc}"/>
                    <Grid x:Name="FontPanel" Margin="0,10,0,0" Visibility="Collapsed">
                      <Grid.ColumnDefinitions><ColumnDefinition Width="8*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="9*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="13*"/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                      <TextBlock x:Name="FontNameLabel" Style="{StaticResource FieldLabel}"/>
                      <TextBlock x:Name="FontScopeLabel" Grid.Column="2" Style="{StaticResource FieldLabel}"/>
                      <TextBlock x:Name="FontPlacementLabel" Grid.Column="4" Style="{StaticResource FieldLabel}"/>
                      <ComboBox x:Name="FontCombo" Grid.Row="1" IsEditable="True" IsTextSearchEnabled="True" FlowDirection="LeftToRight">
                        <ComboBox.ItemsPanel><ItemsPanelTemplate><VirtualizingStackPanel/></ItemsPanelTemplate></ComboBox.ItemsPanel>
                      </ComboBox>
                      <ComboBox x:Name="FontScopeCombo" Grid.Row="1" Grid.Column="2"/>
                      <ComboBox x:Name="FontPlacementCombo" Grid.Row="1" Grid.Column="4"/>
                      <TextBlock x:Name="FontMsg" Grid.Row="2" Grid.ColumnSpan="5" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0" Visibility="Collapsed"/>
                      <TextBlock x:Name="FontPlacementTip" Grid.Row="3" Grid.ColumnSpan="5" FontSize="12" Foreground="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,6,0,0" Visibility="Collapsed"/>
                    </Grid>
                  </StackPanel>
                  <CheckBox x:Name="FontSwitch" Grid.Column="2" Style="{StaticResource Switch}"/>
                </Grid>

                <!-- Window layout -->
                <Grid x:Name="LocaleRow" Margin="0,22,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource IconText}" Text="&#xE90C;"/>
                  <StackPanel Grid.Column="1" Margin="0,0,20,0">
                    <TextBlock x:Name="LocaleTitle" Style="{StaticResource RowTitle}"/>
                    <TextBlock x:Name="LocaleDesc" Style="{StaticResource RowDesc}"/>
                    <StackPanel x:Name="LocalePanel" Margin="0,10,0,0" Visibility="Collapsed">
                      <TextBlock x:Name="LocaleLabel" Style="{StaticResource FieldLabel}"/>
                      <ComboBox x:Name="LocaleCombo" Width="320" HorizontalAlignment="Left"/>
                      <TextBlock x:Name="HeUiTip" FontSize="12" Foreground="#8A5A00" TextWrapping="Wrap" Margin="0,8,0,0" Visibility="Collapsed"/>
                    </StackPanel>
                  </StackPanel>
                  <CheckBox x:Name="LocaleSwitch" Grid.Column="2" Style="{StaticResource Switch}"/>
                </Grid>
              </StackPanel>
            </StackPanel>
          </Border>
        </StackPanel>
      </ScrollViewer>

      <!-- Log -->
      <Border x:Name="LogView" Grid.Row="1" Style="{StaticResource Card}" Visibility="Collapsed">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Margin="18,12,12,10">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="LogTitle" Style="{StaticResource RowTitle}" VerticalAlignment="Center"/>
            <Button x:Name="CopyBtn" Grid.Column="1" Style="{StaticResource SmallBtn}"/>
            <Button x:Name="OpenLogBtn" Grid.Column="2" Style="{StaticResource SmallBtn}" Margin="6,0,0,0"/>
          </Grid>
          <Border Grid.Row="1" BorderBrush="{StaticResource Line}" BorderThickness="0,1,0,0">
            <Grid>
              <RichTextBox x:Name="LogBox" FlowDirection="LeftToRight" IsReadOnly="True" IsReadOnlyCaretVisible="False"
                           BorderThickness="0" Background="Transparent" VerticalScrollBarVisibility="Auto"
                           FontFamily="Cascadia Mono, Consolas" FontSize="12" Padding="4,6,4,6"/>
              <TextBlock x:Name="LogEmpty" Margin="20,16,20,16" TextWrapping="Wrap" Foreground="{StaticResource Muted}" IsHitTestVisible="False"/>
            </Grid>
          </Border>
        </Grid>
      </Border>

      <!-- Actions -->
      <Border Grid.Row="2" Style="{StaticResource Card}" Margin="0,14,0,0" Padding="18,16,18,14">
        <StackPanel>
          <DockPanel LastChildFill="False">
            <Button x:Name="ApplyBtn" Style="{StaticResource PrimaryBtn}" IsEnabled="False">
              <StackPanel>
                <TextBlock x:Name="ApplyText" FontSize="15" FontWeight="SemiBold" HorizontalAlignment="Center"/>
                <TextBlock x:Name="ApplyNote" FontSize="12" HorizontalAlignment="Center"/>
              </StackPanel>
            </Button>
            <Button x:Name="LogBtn" DockPanel.Dock="Right" Style="{StaticResource QuietBtn}" VerticalAlignment="Center"/>
            <Button x:Name="RemoveBtn" DockPanel.Dock="Right" Style="{StaticResource QuietBtn}" IsEnabled="False" VerticalAlignment="Center"/>
          </DockPanel>
          <ProgressBar x:Name="Progress" Height="4" Margin="0,12,0,0" Visibility="Collapsed" IsIndeterminate="True"
                       Foreground="#B4532F" Background="#EFEDE8" BorderThickness="0" Minimum="0" Maximum="100"/>
          <Border x:Name="HintBox" Margin="0,10,0,0" CornerRadius="8" Background="Transparent">
            <TextBlock x:Name="HintText" TextWrapping="Wrap" Foreground="{StaticResource Muted}"/>
          </Border>
          <Border Height="1" Background="{StaticResource Line}" Margin="0,14,0,14"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <CheckBox x:Name="AutoSwitch" Style="{StaticResource Switch}" VerticalAlignment="Center" IsEnabled="False"/>
            <StackPanel Grid.Column="1" Margin="14,0,16,0" VerticalAlignment="Center">
              <TextBlock x:Name="AutoTitle" FontWeight="SemiBold" Foreground="{StaticResource Ink}" TextWrapping="Wrap"/>
              <TextBlock x:Name="AutoDesc" FontSize="12" Foreground="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,2,0,0"/>
            </StackPanel>
            <Button x:Name="ShortcutBtn" Grid.Column="2" Style="{StaticResource Btn}" IsEnabled="False" Visibility="Collapsed" VerticalAlignment="Center">
              <StackPanel>
                <TextBlock x:Name="ShortcutText" HorizontalAlignment="Center"/>
                <TextBlock x:Name="ShortcutNote" FontSize="12" Foreground="{StaticResource Muted}" HorizontalAlignment="Center"/>
              </StackPanel>
            </Button>
          </Grid>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# Runs on the window's own STA thread, in its own runspace: it sees only $sync.
# Commands go to this (main) thread through $sync.Cmd; log lines, state snapshots
# and questions come back through $sync.Log, $sync.State and $sync.Question.
$PatcherGuiScript = {
    param($sync)
    $ErrorActionPreference = 'Stop'
    try {
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing, System.Windows.Forms
        $win = [System.Windows.Markup.XamlReader]::Parse($sync.Xaml)
        $ui = @{}
        foreach ($m in [regex]::Matches($sync.Xaml, 'x:Name="([A-Za-z0-9]+)"')) { $ui[$m.Groups[1].Value] = $win.FindName($m.Groups[1].Value) }
        if ($sync.FontDir) {
            try {
                $win.FontFamily = New-Object System.Windows.Media.FontFamily ((New-Object Uri ($sync.FontDir + '\')), './#Heebo, Segoe UI')
            } catch { $sync.GuiErrors.Enqueue("[window] font: $($_.Exception.Message)") }
        }
        $st = @{
            Updating = $false; Version = -1; Lang = $sync.Lang; S = $null; Busy = $false; Result = $null
            Para = $null; Blank = $true; Text = (New-Object System.Text.StringBuilder)
            Raw = (New-Object System.Collections.ArrayList)
            Question = $null; FontWant = $false; Step = ''; Reveal = ''; RevealNext = ''; CopiedAt = [DateTime]::MinValue
            LoadedAt = $null; SnapStage = 0; SnapAt = $null
        }
        $bc = New-Object System.Windows.Media.BrushConverter
        $logColors = @{ info = '#24292F'; head = '#0B4F8A'; ok = '#1A7F37'; warn = '#9A6700'; err = '#CF222E'; step = '#6639BA'; muted = '#6E7781' }
        $texts = @{
            TitleText = 'appTitle'; PreviewText = 'preview'; SectionText = 'sectionSettings'; SettingsHint = 'settingsHint'
            RtlTitle = 'rtlTitle'; RtlShort = 'rtlShort'; FontTitle = 'fontTitle'; FontDesc = 'fontDesc'; MoreTitle = 'moreTitle'
            PicRtlOff = 'picRtl'; PicRtlOn = 'picRtl'; PicUi1 = 'picUiA'; PicUi2 = 'picUiB'; PicUi3 = 'picUiC'; PicCcAsk = 'picCcAsk'; PicCcReply = 'picCcReply'
            FontNameLabel = 'fontName'; FontScopeLabel = 'fontScope'; FontPlacementLabel = 'fontPlacement'; LocaleTitle = 'localeTitle'; LocaleDesc = 'localeDesc'; LocaleLabel = 'localeLabel'
            HeUiTitle = 'heUiTitle'; HeUiShort = 'heUiShort'; HeUiTip = 'heUiTip'; LayoutNoteText = 'layoutNote'; FpTitle = 'fpTitle'; FpDesc = 'fpDesc'
            CcTitle = 'ccTitle'; CcShort = 'ccShort'; AutoTitle = 'autoTitle'; ApplyText = 'apply'; ApplyNote = 'applyNote'
            ShortcutText = 'shortcut'; ShortcutNote = 'shortcutNote'
            LogTitle = 'logTitle'; LogEmpty = 'logEmpty'
        }
        # The tiles show one short line; the full explanation is their tooltip.
        $tips = @{ RtlSwitch = 'rtlDesc'; HeUiSwitch = 'heUiDesc'; CcSwitch = 'ccDesc'; ShortcutBtn = 'shortcutTip' }
        # What a screen reader calls the controls that have no text of their own.
        $names = @{
            RtlSwitch = 'rtlTitle'; HeUiSwitch = 'heUiTitle'; CcSwitch = 'ccTitle'; LocaleSwitch = 'localeTitle'; FpSwitch = 'fpTitle'
            FontSwitch = 'fontTitle'; AutoSwitch = 'autoTitle'; LocaleCombo = 'localeLabel'; FontCombo = 'fontName'
            FontScopeCombo = 'fontScope'; FontPlacementCombo = 'fontPlacement'; ApplyBtn = 'apply'; ShortcutBtn = 'shortcut'; MoreToggle = 'moreTitle'
        }

        function Br([string]$hex) { return $bc.ConvertFromString($hex) }
        function T([string]$key) {
            foreach ($lang in @($st.Lang, 'en')) {
                $p = $sync.Strings.$lang.PSObject.Properties[$key]
                if ($p) { return [string]$p.Value }
            }
            return $key
        }
        function Send-Set($h) { $h.Cmd = 'set'; $st.Result = $null; $sync.Cmd.Enqueue($h) }
        function Select-Tag($combo, $tag) {
            foreach ($it in $combo.Items) { if ("$($it.Tag)" -eq "$tag") { $combo.SelectedItem = $it; return } }
        }
        function Set-ComboItems($combo, $pairs) {
            $old = $st.Updating; $st.Updating = $true
            try {
                $sel = if ($combo.SelectedItem) { $combo.SelectedItem.Tag } else { $null }
                $combo.Items.Clear()
                foreach ($p in $pairs) {
                    $ci = New-Object System.Windows.Controls.ComboBoxItem
                    $ci.Tag = $p[0]; $ci.Content = (T $p[1])
                    [void]$combo.Items.Add($ci)
                }
                if ($null -ne $sel) { Select-Tag $combo $sel }
            } finally { $st.Updating = $old }
        }
        function Ask-YesNo([string]$text, [string]$icon = 'Question') {
            $opt = [System.Windows.MessageBoxOptions]::None
            if ($st.Lang -in 'he', 'ar') { $opt = [System.Windows.MessageBoxOptions]'RtlReading, RightAlign' }
            $r = [System.Windows.MessageBox]::Show($win, $text, (T 'confirmTitle'), [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]$icon, [System.Windows.MessageBoxResult]::Yes, $opt)
            return ($r -eq [System.Windows.MessageBoxResult]::Yes)
        }
        function Show-Info([string]$text) {
            $opt = [System.Windows.MessageBoxOptions]::None
            if ($st.Lang -in 'he', 'ar') { $opt = [System.Windows.MessageBoxOptions]'RtlReading, RightAlign' }
            [void][System.Windows.MessageBox]::Show($win, $text, (T 'confirmTitle'), [System.Windows.MessageBoxButton]::OK,
                [System.Windows.MessageBoxImage]::Information, [System.Windows.MessageBoxResult]::OK, $opt)
        }

        function Test-FontInstalled([string]$name) {
            foreach ($f in $sync.Fonts) { if ($f -ieq $name -or $f -like "$name *") { return $true } }
            return $false
        }
        function Update-FontMsg {
            $name = "$($ui.FontCombo.Text)".Trim()
            $msg = ''; $color = '#6B6963'
            if ($ui.FontSwitch.IsChecked) {
                if (-not $name) { $msg = T 'fontEmpty' }
                elseif ($name -notmatch $sync.FontNameRe) { $msg = T 'fontInvalid'; $color = '#B42318' }
                elseif (-not (Test-FontInstalled $name)) { $msg = T 'fontNotInstalled'; $color = '#8A5A00' }
            }
            $ui.FontMsg.Text = $msg
            $ui.FontMsg.Foreground = Br $color
            $ui.FontMsg.Visibility = if ($msg) { 'Visible' } else { 'Collapsed' }
            # 'settings': say where in Claude to switch it on, with the font's own name.
            $settingsMode = $ui.FontPlacementCombo.SelectedItem -and "$($ui.FontPlacementCombo.SelectedItem.Tag)" -eq 'settings'
            $shown = if ($name) { $name } elseif ($st.Lang -eq 'ar') { 'Cairo' } else { 'Heebo' }
            $ui.FontPlacementTip.Text = (T 'placeSettingsTip') -f $shown
            $ui.FontPlacementTip.Visibility = if ($settingsMode) { 'Visible' } else { 'Collapsed' }
        }
        # Saves the font once the name is valid; the main thread validates it again.
        function Save-FontChoice {
            Update-FontMsg
            if (-not $ui.FontSwitch.IsChecked) { return }
            $name = "$($ui.FontCombo.Text)".Trim()
            if (-not $name -or $name -notmatch $sync.FontNameRe) { return }
            $scope = if ($ui.FontScopeCombo.SelectedItem) { "$($ui.FontScopeCombo.SelectedItem.Tag)" } else { 'arabic' }
            $place = if ($ui.FontPlacementCombo.SelectedItem) { "$($ui.FontPlacementCombo.SelectedItem.Tag)" } else { 'everywhere' }
            if ($st.S -and $st.S.FontName -ceq $name -and $st.S.FontScope -eq $scope -and $st.S.FontPlacement -eq $place) { return }
            Send-Set @{ Key = 'font'; Name = $name; Scope = $scope; Placement = $place }
        }

        function Update-Hint {
            $txt = T 'hintIdle'; $col = '#6B6963'
            if ($st.Busy) {
                $txt = if ($sync.Auto -and -not $st.AutoDone) { T 'busyAuto' } else { T 'busy' }
                if ($st.Step) { $txt = $txt + "`n" + $st.Step }
            }
            elseif ($st.Result) {
                if (-not $st.Result.Ok) { $txt = T 'failed'; $col = '#B42318' }
                else {
                    $col = '#1A7F37'
                    $txt = switch ($st.Result.Cmd) { 'apply' { T 'doneApply' } 'remove' { T 'doneRemove' } 'auto' { T 'doneAuto' } default { T 'doneOther' } }
                }
            }
            elseif ($st.S -and $st.S.Changed) { $txt = T 'hintChanged'; $col = '#8A5A00' }
            elseif ($sync.Notice) { $txt = (T 'hintUpdate') -f $sync.Notice; $col = '#8A5A00' }
            $ui.HintText.Text = $txt
            $ui.HintText.Foreground = Br $col
            # How a run ended stands out right under the buttons: a colored box, larger text.
            $ended = -not $st.Busy -and $st.Result
            $ui.HintBox.Background = if (-not $ended) { [System.Windows.Media.Brushes]::Transparent } elseif ($st.Result.Ok) { Br '#E3F2E8' } else { Br '#FDECEA' }
            $ui.HintBox.Padding = New-Object System.Windows.Thickness $(if ($ended) { 12 } else { 0 })
            $ui.HintText.FontSize = if ($ended) { 15 } else { 13 }
            $ui.HintText.FontWeight = if ($ended) { 'SemiBold' } else { 'Normal' }
        }

        # Scrolls an option into view once its extra fields are laid out: they open under
        # its switch, so on a small window they could stay hidden below the edge.
        function Show-Row([string]$name) {
            $st.Reveal = $name
            [void]$win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{
                if (-not $st.Reveal) { return }
                $ui[$st.Reveal].BringIntoView()
                # Only now: focusing a box that has no place yet scrolls to the top.
                if ($st.Reveal -eq 'FontRow') { [void]$ui.FontCombo.Focus() }
                $st.Reveal = ''
            })
        }

        function Set-State($s) {
            $st.S = $s
            $old = $st.Updating; $st.Updating = $true
            try {
                $idle = -not $st.Busy
                if (-not $s.Found) {
                    $ui.StatusClaude.Text = T 'statusNotFound'
                    $ui.StatusDot.Fill = Br '#B42318'
                    $ui.StatusBadgeText.Visibility = 'Collapsed'
                } else {
                    $ui.StatusClaude.Text = ((T 'statusClaude') -f $s.Version).Trim()
                    $ui.StatusBadgeText.Visibility = 'Visible'
                    if ($s.Patched) {
                        $ui.StatusDot.Fill = Br '#1A7F37'
                        $ui.StatusBadgeText.Foreground = Br '#1A6B3C'; $ui.StatusBadgeText.Text = T 'statusPatched'
                    } else {
                        $ui.StatusDot.Fill = Br '#C98A00'
                        $ui.StatusBadgeText.Foreground = Br '#8A5A00'; $ui.StatusBadgeText.Text = T 'statusNotPatched'
                    }
                }

                $ui.RtlSwitch.IsChecked = ($s.Rtl -eq 'on')
                $fontOn = [bool]$s.FontName -or $st.FontWant
                $ui.FontSwitch.IsChecked = $fontOn
                $ui.FontPanel.Visibility = if ($fontOn) { 'Visible' } else { 'Collapsed' }
                if ($s.FontName -and -not $ui.FontCombo.IsKeyboardFocusWithin) { $ui.FontCombo.Text = $s.FontName }
                if ($s.FontName) { Select-Tag $ui.FontScopeCombo $s.FontScope }
                Select-Tag $ui.FontPlacementCombo $s.FontPlacement
                $localeOn = $s.EnLocale -ne 'off'
                $ui.LocaleSwitch.IsChecked = $localeOn
                $ui.LocalePanel.Visibility = if ($localeOn) { 'Visible' } else { 'Collapsed' }
                if ($localeOn) { Select-Tag $ui.LocaleCombo $s.EnLocale }
                $ui.HeUiSwitch.IsChecked = ($s.HebrewUi -ne 'off')
                $ui.HeUiTip.Visibility = if ($s.HebrewUi -ne 'off' -and $s.EnLocale -ne 'off') { 'Visible' } else { 'Collapsed' }
                $ui.LayoutNote.Visibility = $ui.HeUiTip.Visibility
                if ($st.RevealNext) { Show-Row $st.RevealNext; $st.RevealNext = '' }
                $ui.FpSwitch.IsChecked = ($s.BrowserFp -eq 'on')
                $ui.CcSwitch.IsChecked = ($s.CcHebrew -eq 'on')
                # Closed, "more options" still says what is on inside.
                $on = @()
                if ($s.BrowserFp -eq 'on') { $on += T 'fpTitle' }
                if ($s.FontName) { $on += (T 'fontTitle') + " ($($s.FontName))" }
                if ($localeOn) { $on += T 'localeTitle' }
                $ui.MoreSummary.Text = if ($on.Count) { (T 'moreOn') -f ($on -join ', ') } else { T 'moreNone' }

                $canAuto = $s.HasState -or $s.AutoTask
                $ui.AutoSwitch.IsChecked = [bool]$s.AutoTask
                # Opened by the watcher: this run can't change or remove the watcher's task.
                $ui.AutoSwitch.IsEnabled = $canAuto -and $idle -and -not $sync.Notice
                $ui.AutoDesc.Text = if ($canAuto) { T 'autoDesc' } else { (T 'autoDesc') + ' ' + (T 'autoNeedsPatch') }

                $ui.SettingsPanel.IsEnabled = $idle
                $ui.ApplyBtn.IsEnabled = $s.Found -and $idle
                $ui.RemoveBtn.IsEnabled = $s.Found -and $idle -and -not $sync.Notice
                $ui.ShortcutBtn.IsEnabled = $idle
                # The shortcut is the manual way: not needed while automatic is on.
                $ui.ShortcutBtn.Visibility = if ($s.AutoTask) { 'Collapsed' } else { 'Visible' }
                Update-FontMsg
                Update-Hint
            } finally { $st.Updating = $old }
        }

        # The log takes the place of the settings, so neither has to be squeezed.
        function Show-Log([bool]$on) {
            $ui.LogView.Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
            $ui.SettingsView.Visibility = if ($on) { 'Collapsed' } else { 'Visible' }
            $ui.LogBtn.Content = if ($on) { T 'logHide' } else { T 'logShow' }
            if ($on) { $ui.LogBox.ScrollToEnd() }
        }

        function Set-Lang {
            $rtl = $st.Lang -in 'he', 'ar'
            $win.FlowDirection = if ($rtl) { [System.Windows.FlowDirection]::RightToLeft } else { [System.Windows.FlowDirection]::LeftToRight }
            $win.Title = T 'appTitle'
            foreach ($k in $texts.Keys) { $ui[$k].Text = T $texts[$k] }
            $ui.RemoveBtn.Content = T 'remove'
            foreach ($k in $tips.Keys) {
                $tipText = New-Object System.Windows.Controls.TextBlock
                $tipText.Text = T $tips[$k]; $tipText.TextWrapping = 'Wrap'; $tipText.MaxWidth = 340; $tipText.Margin = 4
                $tipText.FlowDirection = $win.FlowDirection
                $tipText.FontFamily = $win.FontFamily; $tipText.FontSize = 13
                $ui[$k].ToolTip = $tipText
                [System.Windows.Automation.AutomationProperties]::SetHelpText($ui[$k], (T $tips[$k]))
            }
            foreach ($k in $names.Keys) { [System.Windows.Automation.AutomationProperties]::SetName($ui[$k], (T $names[$k])) }
            Show-Log ($ui.LogView.Visibility -eq 'Visible')
            $ui.CopyBtn.Content = T 'copy'
            $ui.OpenLogBtn.Content = T 'openLog'
            $ui.LangEn.Content = T 'langEn'
            $ui.LangAr.Content = T 'langAr'
            $ui.LangHe.Content = T 'langHe'
            $old = $st.Updating; $st.Updating = $true
            $ui.LangEn.IsChecked = ($st.Lang -eq 'en')
            $ui.LangAr.IsChecked = ($st.Lang -eq 'ar')
            $ui.LangHe.IsChecked = ($st.Lang -eq 'he')
            $st.Updating = $old
            Set-ComboItems $ui.FontScopeCombo @(@('all', 'scopeAll'), @('hebrew', 'scopeHebrew'), @('arabic', 'scopeArabic'))
            Set-ComboItems $ui.FontPlacementCombo @(@('everywhere', 'placeEverywhere'), @('settings', 'placeSettings'))
            Set-ComboItems $ui.LocaleCombo @(@('en-GB', 'localeGb'), @('en-US', 'localeUs'))
            Set-LogDirection
            if ($st.S) { Set-State $st.S }
            else {
                $ui.StatusClaude.Text = T 'statusUnknown'
                Update-Hint
            }
        }

        function Set-Busy([bool]$on) {
            $st.Busy = $on
            $ui.Progress.Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
            $ui.Progress.IsIndeterminate = $true
            if ($st.S) { Set-State $st.S }
            Update-Hint
        }
        function Start-Action($cmd) {
            $st.Result = $null
            $st.Step = ''
            Set-Busy $true
            $sync.Cmd.Enqueue($cmd)
        }

        # --- Log pane ------------------------------------------------------------------
        $doc = $ui.LogBox.Document
        $doc.Blocks.Clear()
        $doc.PagePadding = New-Object System.Windows.Thickness 12, 4, 12, 4
        $doc.LineHeight = 18
        function Get-LogKind([string]$color) {
            switch ($color) {
                { $_ -in 'Green', 'DarkGreen' } { return 'ok' }
                { $_ -in 'Yellow', 'DarkYellow' } { return 'warn' }
                { $_ -in 'Red', 'DarkRed' } { return 'err' }
                { $_ -in 'Magenta', 'DarkMagenta' } { return 'step' }
                { $_ -in 'DarkGray', 'Gray', 'DarkCyan' } { return 'muted' }
            }
            return 'info'
        }
        # --- Log translation (display only) ---
        $logExact = New-Object 'System.Collections.Generic.Dictionary[string,string]'
        $logTemplates = @()
        foreach ($pair in $sync.LogHe) {
            $en = [string]$pair[0]; $he = [string]$pair[1]
            if ($en -notmatch '\{\d+\}') { $logExact[$en] = $he; continue }
            $lit = [regex]::Split($en, '\{\d+\}')
            $logTemplates += @{
                Start = $lit[0]; Size = ($lit -join '').Length; He = $he
                Re = '^' + ((($lit | ForEach-Object { [regex]::Escape($_) }) -join '(.+?)')) + '$'
            }
        }
        # The most specific template first ('Claude Code in Hebrew: {0}' is the last resort).
        $logTemplates = @($logTemplates | Sort-Object -Property { -$_.Size })
        # The Hebrew for a log line as pieces (@{ Text; Ltr }), or nothing when there is
        # no translation. Variable parts (paths, versions, Windows' own error text) are
        # kept, left-to-right, unless they have a translation of their own.
        function Get-LogHebrew([string]$text, [int]$depth = 0) {
            $he = $null
            if ($logExact.TryGetValue($text, [ref]$he)) { return @{ Text = $he; Ltr = $false } }
            if ($depth -gt 2) { return }
            foreach ($t in $logTemplates) {
                if (-not $text.StartsWith($t.Start, [StringComparison]::Ordinal)) { continue }
                $m = [regex]::Match($text, $t.Re, [System.Text.RegularExpressions.RegexOptions]::Singleline)
                if (-not $m.Success) { continue }
                foreach ($part in [regex]::Split($t.He, '(\{\d+\})')) {
                    if (-not $part) { continue }
                    if ($part -notmatch '^\{(\d+)\}$') { @{ Text = $part; Ltr = $false }; continue }
                    $value = $m.Groups[[int]$Matches[1] + 1].Value
                    $inner = @(Get-LogHebrew $value ($depth + 1))
                    if ($inner.Count) { $inner } else { @{ Text = $value; Ltr = $true } }
                }
                return
            }
        }
        function Set-LogDirection {
            $rtl = $st.Lang -eq 'he'
            $dir = if ($rtl) { [System.Windows.FlowDirection]::RightToLeft } else { [System.Windows.FlowDirection]::LeftToRight }
            $ui.LogBox.FlowDirection = $dir
            $doc.FlowDirection = $dir
            $ui.LogBox.FontFamily = if ($rtl) { $win.FontFamily } else { New-Object System.Windows.Media.FontFamily 'Cascadia Mono, Consolas' }
            $ui.LogBox.FontSize = if ($rtl) { 13 } else { 12 }
            # Lines already shown are rendered again in the new language.
            $doc.Blocks.Clear()
            [void]$st.Text.Clear()
            $st.Para = $null; $st.Blank = $true
            foreach ($l in $st.Raw.ToArray()) { Add-LogText $l.Text $l.Color $l.NoNewline $false }
            $ui.LogBox.ScrollToEnd()
        }
        function Add-LogBlank {
            if ($st.Blank) { return }
            $p = New-Object System.Windows.Documents.Paragraph
            $p.Margin = New-Object System.Windows.Thickness 0
            $p.FontSize = 6
            $p.LineHeight = 6
            $doc.Blocks.Add($p)
            $st.Blank = $true
        }
        # One console line (or the start of one): the [*] [+] [!] [X] markers become
        # icons with a hanging indent, step lines are bold, ===== rules become space.
        function Add-LogSegment([string]$seg, [string]$color) {
            if ($st.Para) {
                if ($seg) {
                    [void]$st.Text.Append($seg)
                    $r = New-Object System.Windows.Documents.Run $seg
                    if ($color) { $r.Foreground = Br $logColors[(Get-LogKind $color)] }
                    $st.Para.Inlines.Add($r)
                }
                return
            }
            if ($seg -match '^\s*=*\s*$') { Add-LogBlank; [void]$st.Text.Append($seg); return }
            $kind = Get-LogKind $color
            $icon = ''; $body = $seg.Trim(); $bold = $false
            if ($seg -match '^\s*\[\*\]\s*(.*)$') { $icon = [string][char]0x2022; $body = $Matches[1] }
            elseif ($seg -match '^\s*\[[+V]\]\s*(.*)$') { $icon = [string][char]0x2713; $body = $Matches[1]; $kind = 'ok' }
            elseif ($seg -match '^\s*\[!\]\s*(.*)$') { $icon = '!'; $body = $Matches[1]; if ($kind -ne 'err') { $kind = 'warn' } }
            elseif ($seg -match '^\s*\[X\]\s*(.*)$') { $icon = [string][char]0x2717; $body = $Matches[1]; $kind = 'err' }
            elseif ($seg -match ('^\s*' + [char]0x25BA + '\s*(.*)$')) { $icon = [string][char]$(if ($st.Lang -eq 'he') { 0x25C2 } else { 0x25B8 }); $body = $Matches[1]; $kind = 'step'; $bold = $true }
            elseif ($body -cmatch '[A-Z]{3}' -and $body -cnotmatch '[a-z]') { $bold = $true; if ($kind -eq 'info') { $kind = 'head' } }
            $p = New-Object System.Windows.Documents.Paragraph
            $p.Foreground = Br $logColors[$kind]
            if ($icon) {
                $p.Margin = New-Object System.Windows.Thickness 16, 1, 0, 1
                $p.TextIndent = -16
                $ir = New-Object System.Windows.Documents.Run ($icon + ' ')
                $ir.FontWeight = [System.Windows.FontWeights]::Bold
                $p.Inlines.Add($ir)
            } else {
                $p.Margin = New-Object System.Windows.Thickness 0, 1, 0, 1
            }
            if ($kind -eq 'step') { $p.Margin = New-Object System.Windows.Thickness 16, 6, 0, 2 }
            if ($bold) { $p.FontWeight = [System.Windows.FontWeights]::SemiBold }
            $pieces = @()
            if ($st.Lang -eq 'he') { $pieces = @(Get-LogHebrew $body) }
            if ($pieces.Count) {
                foreach ($piece in $pieces) {
                    $r = New-Object System.Windows.Documents.Run $piece.Text
                    if ($piece.Ltr) { $r.FlowDirection = [System.Windows.FlowDirection]::LeftToRight }
                    $p.Inlines.Add($r)
                }
                [void]$st.Text.Append($(if ($icon) { "$icon " }) + (($pieces | ForEach-Object { $_.Text }) -join ''))
            } else {
                $p.FlowDirection = [System.Windows.FlowDirection]::LeftToRight
                $p.Inlines.Add((New-Object System.Windows.Documents.Run $body))
                [void]$st.Text.Append($seg)
            }
            # The step in progress is also shown under the button, for whoever keeps the log closed.
            if ($kind -eq 'step') {
                $st.Step = if ($pieces.Count) { ($pieces | ForEach-Object { $_.Text }) -join '' } else { $body }
                if ($st.Busy) { Update-Hint }
            }
            $doc.Blocks.Add($p)
            $st.Para = $p
            $st.Blank = $false
        }
        function Add-LogText([string]$text, [string]$color, [bool]$noNewline, [bool]$keep = $true) {
            if ($keep) { [void]$st.Raw.Add(@{ Text = $text; Color = $color; NoNewline = $noNewline }) }
            $parts = $text -split "`r?`n"
            for ($i = 0; $i -lt $parts.Count; $i++) {
                if ($i -gt 0) { $st.Para = $null; [void]$st.Text.Append("`r`n") }
                Add-LogSegment $parts[$i] $color
            }
            if (-not $noNewline) { $st.Para = $null; [void]$st.Text.Append("`r`n") }
            $ui.LogEmpty.Visibility = 'Collapsed'
        }

        # --- Screenshots for -GuiPreview (CLAUDE_RTL_GUI_SNAPSHOT=<png path>) -----------
        # Renders the window's content (not the title bar) at the screen's scale. A
        # right-to-left window is mirrored by its HWND, so the render is flipped back.
        function Save-Snapshot([string]$path) {
            $scale = [System.Windows.PresentationSource]::FromVisual($win).CompositionTarget.TransformToDevice.M11
            $el = $win.Content
            $w = $el.ActualWidth; $h = $el.ActualHeight
            $dv = New-Object System.Windows.Media.DrawingVisual
            $ctx = $dv.RenderOpen()
            if ($win.FlowDirection -eq [System.Windows.FlowDirection]::RightToLeft) {
                $ctx.PushTransform((New-Object System.Windows.Media.ScaleTransform -1, 1, ($w / 2), 0))
            }
            $ctx.DrawRectangle((New-Object System.Windows.Media.VisualBrush $el), $null, (New-Object System.Windows.Rect 0, 0, $w, $h))
            $ctx.Close()
            $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]($w * $scale)),
                ([int]($h * $scale)), (96 * $scale), (96 * $scale), ([System.Windows.Media.PixelFormats]::Pbgra32)
            $rtb.Render($dv)
            $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
            $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
            $fs = [System.IO.File]::Create($path)
            try { $enc.Save($fs) } finally { $fs.Dispose() }
        }
        function Step-Snapshot {
            $now = [DateTime]::UtcNow
            switch ($st.SnapStage) {
                0 {
                    if (-not ($st.LoadedAt -and $st.S -and ($now - $st.LoadedAt).TotalMilliseconds -gt 1200)) { return }
                    # CLAUDE_RTL_GUI_SNAPSHOT_VIEW: 'idle' and 'more' run nothing; 'busy' and 'log' run the simulated apply.
                    $view = $sync.SnapshotView
                    if ($view -eq 'more') { $ui.MoreToggle.IsChecked = $true }
                    if ($view -eq 'log') { Show-Log $true }
                    $st.SnapAt = $now
                    $st.SnapStage = if ($view -in 'idle', 'more', 'busy') { 2 } else { 1 }
                    if ($view -notin 'idle', 'more' -and -not $sync.Auto) { Start-Action @{ Cmd = 'apply' } }
                }
                1 { if (-not $st.Busy) { $st.SnapStage = 2; $st.SnapAt = $now } }
                2 { if (($now - $st.SnapAt).TotalMilliseconds -gt 800) { $st.SnapStage = 3; Save-Snapshot $sync.Snapshot; $st.Busy = $false; $win.Close() } }
            }
        }

        # --- Events --------------------------------------------------------------------
        # Switches react to Checked/Unchecked, not Click, so keyboard, screen readers
        # (UI Automation's Toggle) and the mouse all work; Set-State sets them under
        # the Updating guard, which keeps a refresh from echoing back as a change.
        $switchKeys = @{ RtlSwitch = 'rtl'; HeUiSwitch = 'heui'; CcSwitch = 'cc'; FpSwitch = 'fp'; LocaleSwitch = 'locale' }
        $onSwitch = {
            param($s, $e)
            if (-not $st.Updating) { Send-Set @{ Key = $switchKeys[$s.Name]; Value = $(if ($s.IsChecked) { 'on' } else { 'off' }) } }
        }
        foreach ($n in $switchKeys.Keys) { $ui[$n].Add_Checked($onSwitch); $ui[$n].Add_Unchecked($onSwitch) }
        $ui.LocaleSwitch.Add_Checked({ if (-not $st.Updating) { $st.RevealNext = 'LocaleRow' } })
        $onFontSwitch = {
            if ($st.Updating) { return }
            if ($ui.FontSwitch.IsChecked) {
                $st.FontWant = $true
                $ui.FontPanel.Visibility = 'Visible'
                if (-not ($st.S -and $st.S.FontName)) {
                    $old = $st.Updating; $st.Updating = $true
                    Select-Tag $ui.FontScopeCombo $(if ($st.Lang -eq 'he') { 'hebrew' } elseif ($st.Lang -eq 'ar') { 'arabic' } else { 'all' })
                    $st.Updating = $old
                }
                Save-FontChoice
                Show-Row 'FontRow'
            } else {
                $st.FontWant = $false
                $ui.FontPanel.Visibility = 'Collapsed'
                Send-Set @{ Key = 'font'; Name = ''; Scope = '' }
            }
        }
        $ui.FontSwitch.Add_Checked($onFontSwitch)
        $ui.FontSwitch.Add_Unchecked($onFontSwitch)
        # Typing autocompletes from the list, so save on Enter, on leaving the box or
        # when a font is picked from the open list -- not on every keystroke.
        $ui.FontCombo.Add_DropDownClosed({ if (-not $st.Updating) { Save-FontChoice } })
        $ui.FontCombo.Add_LostKeyboardFocus({ if (-not $ui.FontCombo.IsKeyboardFocusWithin) { Save-FontChoice } })
        $ui.FontCombo.Add_KeyUp({
            param($s, $e)
            if ($e.Key -eq [System.Windows.Input.Key]::Return) { Save-FontChoice } else { Update-FontMsg }
        })
        $ui.FontScopeCombo.Add_SelectionChanged({ if (-not $st.Updating) { Save-FontChoice } })
        $ui.FontPlacementCombo.Add_SelectionChanged({ if (-not $st.Updating) { Save-FontChoice } })
        $ui.LocaleCombo.Add_SelectionChanged({
            if (-not $st.Updating -and $ui.LocaleCombo.SelectedItem) { Send-Set @{ Key = 'locale'; Value = "$($ui.LocaleCombo.SelectedItem.Tag)" } }
        })
        $ui.MoreToggle.Add_Checked({
            [void]$win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{
                # Bring the section's own header to the top, with its rows under it.
                $at = $ui.MoreToggle.TranslatePoint((New-Object System.Windows.Point 0, 0), $ui.SettingsPanel)
                $ui.SettingsView.ScrollToVerticalOffset($at.Y - 2)
            })
        })
        $ui.LogBtn.Add_Click({ Show-Log ($ui.LogView.Visibility -ne 'Visible') })
        $onAutoSwitch = {
            if (-not $st.Updating) { Start-Action @{ Cmd = 'autotask'; Value = $(if ($ui.AutoSwitch.IsChecked) { 'on' } else { 'off' }) } }
        }
        $ui.AutoSwitch.Add_Checked($onAutoSwitch)
        $ui.AutoSwitch.Add_Unchecked($onAutoSwitch)
        $ui.ApplyBtn.Add_Click({ if (Ask-YesNo (T 'confirmApply') 'Warning') { Start-Action @{ Cmd = 'apply' } } })
        $ui.RemoveBtn.Add_Click({ if (Ask-YesNo (T 'confirmRemove') 'Warning') { Start-Action @{ Cmd = 'remove' } } })
        $ui.ShortcutBtn.Add_Click({ Start-Action @{ Cmd = 'shortcut' } })
        $ui.CopyBtn.Add_Click({
            try {
                $all = $st.Text.ToString()
                if ($all) { [System.Windows.Clipboard]::SetText($all) }
                $ui.CopyBtn.Content = T 'copied'
                $st.CopiedAt = [DateTime]::UtcNow
            } catch { }
        })
        $ui.OpenLogBtn.Add_Click({
            if ($sync.LogFile -and (Test-Path -LiteralPath $sync.LogFile)) {
                Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $sync.LogFile + '"')
            }
        })
        $ui.LangEn.Add_Checked({ if (-not $st.Updating) { $st.Lang = 'en'; Set-Lang; $sync.Cmd.Enqueue(@{ Cmd = 'lang'; Value = 'en' }) } })
        $ui.LangAr.Add_Checked({ if (-not $st.Updating) { $st.Lang = 'ar'; Set-Lang; $sync.Cmd.Enqueue(@{ Cmd = 'lang'; Value = 'ar' }) } })
        $ui.LangHe.Add_Checked({ if (-not $st.Updating) { $st.Lang = 'he'; Set-Lang; $sync.Cmd.Enqueue(@{ Cmd = 'lang'; Value = 'he' }) } })
        $win.Add_Closing({
            param($s, $e)
            if ($st.Busy) { $e.Cancel = $true; Show-Info (T 'waitBusy') }
        })
        $win.Add_Closed({ $sync.Closed = $true })
        # Opens inside the screen the mouse is on, taskbar excluded. Done once the window
        # has a handle: only then are the process's DPI mode and the sizes final.
        $win.Add_SourceInitialized({
            if ($sync.Snapshot) { return }
            try {
                $scale = [System.Windows.PresentationSource]::FromVisual($win).CompositionTarget.TransformToDevice.M11
                $wa = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
                $availW = $wa.Width / $scale; $availH = $wa.Height / $scale
                $win.MinWidth = [Math]::Min($win.MinWidth, $availW)
                $win.MinHeight = [Math]::Min($win.MinHeight, $availH)
                $win.Width = [Math]::Min(940, $availW - 48)
                $win.Height = [Math]::Min(810, $availH - 48)
                $win.Left = $wa.Left / $scale + ($availW - $win.Width) / 2
                $win.Top = $wa.Top / $scale + ($availH - $win.Height) / 2
            } catch { $sync.GuiErrors.Enqueue("[window] placement: $($_.Exception.Message)") }
        })
        $win.Add_ContentRendered({
            $st.LoadedAt = [DateTime]::UtcNow
            # Windows applies the state a process was started in (minimized, say) to its
            # first window too: undo it, and come up in front once.
            $win.WindowState = [System.Windows.WindowState]::Normal
            $win.Topmost = $true
            [void]$win.Activate()
            $win.Topmost = $false
            $sync.Ready = $true
        })

        $timer = New-Object System.Windows.Threading.DispatcherTimer
        $timer.Interval = [TimeSpan]::FromMilliseconds(80)
        $timer.Add_Tick({
            try {
                $lb = $ui.LogBox
                $atEnd = ($lb.VerticalOffset + $lb.ViewportHeight) -ge ($lb.ExtentHeight - 24)
                $n = 0; $added = $false; $item = $null
                while ($n -lt 300 -and $sync.Log.TryDequeue([ref]$item)) {
                    $n++
                    switch ($item.T) {
                        'line' { Add-LogText $item.Text $item.Color $item.NoNewline; $added = $true }
                        'progress' {
                            if ($item.Done -or $item.Pct -lt 0) { $ui.Progress.IsIndeterminate = $true }
                            else { $ui.Progress.IsIndeterminate = $false; $ui.Progress.Value = $item.Pct }
                        }
                        'done' {
                            if ($item.Cmd -eq 'auto') { $st.AutoDone = $true }
                            if ($item.Cmd -in 'apply', 'remove', 'shortcut', 'auto') { $st.Result = @{ Ok = $item.Ok; Cmd = $item.Cmd } }
                            if ($st.Result -and -not $st.Result.Ok) { Show-Log $true }
                            Set-Busy $false
                        }
                    }
                }
                if ($added -and $atEnd) { $lb.ScrollToEnd() }
                if ($sync.State -and $sync.StateVersion -ne $st.Version) { $st.Version = $sync.StateVersion; Set-State $sync.State }
                $q = $sync.Question
                if ($q -and $q.Id -ne $st.Question) {
                    $st.Question = $q.Id
                    $yes = if ($sync.Snapshot) { $true } else { Ask-YesNo (T ('ask' + $q.Kind)) }
                    $sync.Answer = @{ Id = $q.Id; Yes = $yes }
                }
                if ($st.CopiedAt -ne [DateTime]::MinValue -and ([DateTime]::UtcNow - $st.CopiedAt).TotalSeconds -gt 1.5) {
                    $ui.CopyBtn.Content = T 'copy'
                    $st.CopiedAt = [DateTime]::MinValue
                }
                if ($sync.Snapshot) { Step-Snapshot }
            } catch {
                # Surface it (log pane, and the console via $sync.GuiErrors) rather than
                # failing silently on every tick.
                $msg = "[window] $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
                if ($msg -ne $st.LastError) {
                    $st.LastError = $msg
                    $sync.GuiErrors.Enqueue($msg)
                    try { Add-LogText $msg 'Red' $false } catch { }
                }
            }
        })

        # --- Show ----------------------------------------------------------------------
        if ($sync.Preview) { $ui.PreviewBadge.Visibility = 'Visible' }
        # A screenshot ignores the mouse: a stray wheel turn would scroll the settings.
        if ($sync.Snapshot) { $win.Width = 940; $win.Height = $(if ($sync.SnapshotView -eq 'more') { 1160 } else { 810 }); $win.Content.IsHitTestVisible = $false }
        foreach ($f in $sync.Fonts) { [void]$ui.FontCombo.Items.Add($f) }
        Set-Lang
        # An automatic re-apply starts by itself: nothing to click until it is done.
        if ($sync.Auto) { Set-Busy $true }
        # Opened by the watcher while Claude is in use: never take the keyboard from it.
        if ($sync.Notice) { $win.ShowActivated = $false }
        $timer.Start()
        [void]$win.ShowDialog()
        $timer.Stop()
    } catch {
        $sync.Error = "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
    } finally {
        $sync.Closed = $true
    }
}

$script:GuiSync = $null
$script:GuiPrefKey = 'HKCU:\Software\ClaudeRtlPatch'

function Get-GuiStrings {
    $lines = $PATCHER_GUI_STRINGS -split "`r?`n"
    return (($lines[1..($lines.Count - 2)] -join "`n") | ConvertFrom-Json)
}

function Get-GuiLogHebrew {
    $lines = $PATCHER_GUI_LOG_HE -split "`r?`n"
    return (($lines[1..($lines.Count - 2)] -join "`n") | ConvertFrom-Json)
}

# Hides this process's console while the patcher window shows the same log, and
# brings it back when the text menu is needed. Only a console that exists just for
# this script is touched: this file is named on PowerShell's own command line and
# nothing else is attached to the console -- never a console somebody is typing in. Hidden, not detached:
# node.exe, takeown and icacls keep using it instead of opening windows of their
# own. Returns $true when the console is ours and was changed. Never throws.
function Set-OwnConsoleVisible([bool]$Visible) {
    try {
        $self = if ($PSCommandPath) { Split-Path -Leaf $PSCommandPath } else { '' }
        if (-not $self -or [Environment]::CommandLine.IndexOf($self, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
        if (-not ('RtlConsoleWindow' -as [type])) {
            Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RtlConsoleWindow {
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] ids, uint count);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
}
'@
        }
        $h = [RtlConsoleWindow]::GetConsoleWindow()
        if ($h -eq [IntPtr]::Zero) { return $false }
        if (-not $Visible -and [RtlConsoleWindow]::GetConsoleProcessList((New-Object 'uint32[]' 4), 4) -ne 1) { return $false }
        if ($Visible -and [RtlConsoleWindow]::IsWindowVisible($h) -and -not [RtlConsoleWindow]::IsIconic($h)) { return $false }
        $null = [RtlConsoleWindow]::ShowWindow($h, $(if ($Visible) { 9 } else { 0 }))   # SW_RESTORE / SW_HIDE
        return $true
    } catch { return $false }
}

# Window language: -GuiLanguage, else the last choice (HKCU), else Windows' language.
function Get-GuiLanguage {
    $lang = $script:GuiLanguage
    if (-not $lang) {
        try { $lang = (Get-ItemProperty -Path $script:GuiPrefKey -Name 'GuiLanguage' -ErrorAction Stop).GuiLanguage } catch { }
    }
    if (-not $lang) { $lang = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName }
    $norm = "$lang".Trim().ToLowerInvariant()
    if ($norm -in 'he', 'iw', 'hebrew') { return 'he' }
    if ($norm -in 'ar', 'arabic') { return 'ar' }
    return 'en'
}

# The welcome banner inside Claude: the window language once one was chosen (or
# passed with -GuiLanguage); with no choice it stays Hebrew, as it always was, and
# is Arabic only on Arabic Windows. Many Hebrew users run English Windows.
function Get-BannerLanguage {
    $chosen = $script:GuiLanguage
    if (-not $chosen) {
        try { $chosen = (Get-ItemProperty -Path $script:GuiPrefKey -Name 'GuiLanguage' -ErrorAction Stop).GuiLanguage } catch { }
    }
    if ($chosen) { return Get-GuiLanguage }
    if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'ar') { return 'ar' }
    return 'he'
}

function Save-GuiLanguage([string]$Lang) {
    if ($Lang -notin 'en', 'ar', 'he' -or $script:GuiPreviewMode) { return }
    try {
        if (-not (Test-Path $script:GuiPrefKey)) { New-Item -Path $script:GuiPrefKey | Out-Null }
        Set-ItemProperty -Path $script:GuiPrefKey -Name 'GuiLanguage' -Value $Lang
    } catch { }
}

# WPF reads fonts from files only, so the window's font is written next to the saved
# settings (again whenever its content is not exactly ours). Returns its folder, or
# $null: the window then uses Segoe UI.
function Expand-GuiFont {
    try {
        $dir = Join-Path $global:RtlStateDir 'gui-font'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
        $files = @{}; $name = $null
        foreach ($line in ($PATCHER_GUI_FONT -split "`r?`n")) {
            if ($line -match '^// ---' -or -not $line) { continue }
            if ($line -match '^# ([a-z-]+\.ttf)$') { $name = $Matches[1]; $files[$name] = New-Object System.Text.StringBuilder; continue }
            [void]$files[$name].Append($line)
        }
        if (-not $files.Count) { return $null }
        foreach ($f in $files.Keys) {
            $path = Join-Path $dir $f
            $text = $files[$f].ToString()
            if ((Test-Path -LiteralPath $path) -and [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($path)) -ceq $text) { continue }
            [System.IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($text))
        }
        return $dir
    } catch { return $null }
}

# Installed font families whose names the custom-font option accepts.
function Get-InstalledFontNames {
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $names = (New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }
        return @($names | Where-Object { $_ -match $script:CustomFontNameRe } | Sort-Object -Unique)
    } catch { return @() }
}

# Everything the window shows. Finding Claude is slow, so -WithStatus re-checks it
# (at start and after each action); a settings change reuses the last result.
function Publish-GuiState([switch]$WithStatus) {
    if ($WithStatus -or -not $script:GuiStatus) { $script:GuiStatus = Get-PatchStatusInfo }
    $font = Get-CustomFontConfig
    $state = @{
        Found     = [bool]$script:GuiStatus.Found
        Version   = "$($script:GuiStatus.Version)"
        Patched   = [bool]$script:GuiStatus.Patched
        AutoTask  = [bool](Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue)
        HasState  = [bool](Test-Path -LiteralPath $global:RtlStateFile)
        Rtl       = Get-RtlConfig
        FontName  = $font.Name
        FontScope = $(if ($font.Scope) { $font.Scope } else { 'arabic' })
        FontPlacement = $(if ($font.Placement -eq 'settings') { 'settings' } else { 'everywhere' })
        EnLocale  = Get-ForceEnLocaleConfig
        BrowserFp = Get-BrowserFpConfig
        HebrewUi  = Get-HebrewUiConfig
        CcHebrew  = Get-ClaudeCodeHebrewConfig
        Changed   = (Get-MenuSettingsKey) -ne $script:GuiBaseline
    }
    $script:GuiSync.State = $state
    $script:GuiSync.StateVersion = $script:GuiSync.StateVersion + 1
}

# The window's answer to a yes/no question asked in the middle of an action.
function Request-GuiConfirm([string]$Kind) {
    $sync = $script:GuiSync
    if (-not $sync) { return $false }
    $id = [Guid]::NewGuid().ToString('N')
    $sync.Question = @{ Id = $id; Kind = $Kind }
    try {
        while (-not $sync.Closed) {
            $a = $sync.Answer
            if ($a -and $a.Id -eq $id) { return [bool]$a.Yes }
            Start-Sleep -Milliseconds 100
        }
        return $false
    } finally { $sync.Question = $null }
}

# A settings change from the window, saved with the same functions as the menu.
function Set-GuiSetting($c) {
    switch ($c.Key) {
        'rtl' { $v = ConvertTo-OnOff $c.Value; if ($v) { Save-RtlConfig $v } }
        'fp'  { $v = ConvertTo-OnOff $c.Value; if ($v) { Save-BrowserFpConfig $v } }
        'cc'  { $v = ConvertTo-OnOff $c.Value; if ($v) { Save-ClaudeCodeHebrewConfig $v } }
        'locale' { $v = ConvertTo-ForceEnLocaleState $c.Value; if ($v) { Save-ForceEnLocaleConfig $v } }
        'heui'   { $v = ConvertTo-HebrewUiState $c.Value; if ($v) { Save-HebrewUiConfig $v } }
        'font' {
            $name = "$($c.Name)".Trim()
            $scope = "$($c.Scope)".Trim().ToLowerInvariant()
            if ($scope -notmatch $script:CustomFontScopeRe) { $scope = 'arabic' }
            $place = "$($c.Placement)".Trim().ToLowerInvariant()
            if ($place -notmatch $script:CustomFontPlacementRe) { $place = 'everywhere' }
            if (-not $name) {
                Remove-Item -LiteralPath $script:CustomFontFile -Force -ErrorAction SilentlyContinue
            } elseif ($name -match $script:CustomFontNameRe) {
                Save-CustomFontConfig $name $scope $place
            } else {
                Write-Warn "Ignoring custom font '$name': only letters, digits, spaces, hyphens, dots and underscores are allowed (max 63 chars)."
            }
        }
    }
}

# -GuiPreview: what an action would print, with nothing changed on the computer.
function Invoke-GuiPreviewAction([string]$Name, $Value) {
    switch ($Name) {
        'apply' {
            Write-Host "`n=======================================================" -ForegroundColor Cyan
            Write-Host "     INSTALLING CLAUDE SMART RTL PATCH (PREVIEW)" -ForegroundColor Cyan
            Write-Host "=======================================================`n" -ForegroundColor Cyan
            $dir = $null
            try { $dir = Find-ClaudeDir } catch { }
            if (-not $dir) { $dir = 'C:\Program Files\WindowsApps\Claude_1.0.0.0_x64__example' }
            Write-Success "Found Claude at: $dir"
            $font = Get-CustomFontConfig
            Write-Log ("Settings: text direction $(Get-RtlConfig), font '$($font.Name)' ($($font.Scope), $($font.Placement)), layout " +
                "$(Get-ForceEnLocaleConfig), fingerprint $(Get-BrowserFpConfig), Hebrew UI $(Get-HebrewUiConfig), Claude Code $(Get-ClaudeCodeHebrewConfig)")
            Write-Step "Stopping Claude Desktop and its service..."
            Start-Sleep -Milliseconds 500
            Write-Success "Claude Desktop stopped."
            Write-Step "Patching app.asar..."
            Write-Log "Injecting the RTL payload into the renderer chunks..."
            Start-Sleep -Milliseconds 500
            Write-Success "app.asar patched (preview: not written)."
            Write-Step "Updating the ASAR hash in claude.exe..."
            for ($p = 0; $p -le 100; $p += 10) {
                Write-Progress -Activity 'Scanning claude.exe for ASAR hash matches' -Status "$p%" -PercentComplete $p
                if ($p % 20 -eq 0) { Write-Host "  [*] Scanned $p%..." -ForegroundColor DarkCyan }
                Start-Sleep -Milliseconds 150
            }
            Write-Progress -Activity 'Scanning claude.exe for ASAR hash matches' -Completed
            Write-Warn "Preview mode: nothing on this computer was changed."
            Write-Step "Starting Claude Desktop..."
            Start-Sleep -Milliseconds 300
            Write-Host "`n=======================================================" -ForegroundColor Green
            Write-Host " PATCH INSTALLATION COMPLETED SUCCESSFULLY! ENJOY!" -ForegroundColor Green
            Write-Host "=======================================================`n" -ForegroundColor Green
            if (-not $Auto -and -not (Get-ScheduledTask -TaskName $global:RtlTaskName -ErrorAction SilentlyContinue)) {
                $yes = Request-GuiConfirm 'AutoRepatch'
                Write-Log "Auto re-patch answer: $(if ($yes) { 'yes' } else { 'no' }) (preview: no task installed)."
            }
        }
        'remove' {
            Write-Host "`n=======================================================" -ForegroundColor Cyan
            Write-Host "     RESTORING CLAUDE TO ORIGINAL STATE (PREVIEW)" -ForegroundColor Cyan
            Write-Host "=======================================================`n" -ForegroundColor Cyan
            Write-Step "Restoring app.asar and claude.exe from backup..."
            Start-Sleep -Milliseconds 600
            Write-Warn "Preview mode: nothing on this computer was changed."
        }
        'shortcut' {
            Write-Step "Creating Quick Update Shortcut..."
            Write-Warn "Preview mode: no shortcut was created."
        }
        'autotask' {
            if ($Value -eq 'on') { Write-Step 'Installing Auto-Update Watcher (Scheduled Task)...' } else { Write-Step 'Removing Auto-Update Watcher (Scheduled Task)...' }
            Write-Warn "Preview mode: the scheduled task was not changed."
        }
    }
}

# The -Auto run, in the window or in the console. Returns whether it succeeded.
function Invoke-AutoRepatch {
    $script:AutoRepatchRan = $true
    Write-Host "`n=======================================================" -ForegroundColor Cyan
    Write-Host "  AUTO RE-PATCH MODE (triggered by Claude update)" -ForegroundColor Cyan
    Write-Host "=======================================================`n" -ForegroundColor Cyan
    $script:AutoRepatchOk = $true
    try {
        if ($script:GuiPreviewMode) { $null = Invoke-GuiPreviewAction 'apply' } else { $null = Install-Patch }
    } catch {
        Write-Host "`n[!] Auto patch failed: $($_.Exception.Message)" -ForegroundColor Red
        # Failures before the transaction (preflight, backups, ownership) land here;
        # one already recorded inside the transaction is not counted twice.
        Register-AutoPatchFailure $_.Exception.Message
        $script:AutoRepatchOk = $false
    }
    # Anything clicked in the window from here on is an ordinary action.
    $script:Auto = $false
    return $script:AutoRepatchOk
}

function Invoke-GuiCommand($c) {
    if ($c.Cmd -eq 'lang') { Save-GuiLanguage "$($c.Value)"; return }
    if ($c.Cmd -eq 'set') {
        try { Set-GuiSetting $c } catch { Write-Warn "Could not save the setting: $($_.Exception.Message)" }
        Publish-GuiState
        return
    }
    $ok = $true
    try {
        if ($c.Cmd -eq 'auto') {
            $ok = Invoke-AutoRepatch
        } elseif ($script:GuiPreviewMode) {
            Invoke-GuiPreviewAction $c.Cmd $c.Value
        } else {
            switch ($c.Cmd) {
                'apply'    { Install-Patch }
                'remove'   { Restore-Patch }
                'shortcut' { Create-UpdateShortcut }
                'autotask' { if ($c.Value -eq 'on') { Install-AutoUpdateTask } else { Uninstall-AutoUpdateTask } }
            }
        }
    } catch {
        $ok = $false
        Write-Host "`n[X] $($_.Exception.Message)" -ForegroundColor Red
    }
    if ($c.Cmd -in 'apply', 'auto' -and $ok) { $script:GuiBaseline = Get-MenuSettingsKey }
    Publish-GuiState -WithStatus
    # Restore-Patch reports an abort without throwing: judge it by the result.
    if ($c.Cmd -eq 'remove' -and $ok -and -not $script:GuiPreviewMode) { $ok = -not $script:GuiStatus.Patched }
    $script:GuiSync.Log.Enqueue(@{ T = 'done'; Cmd = $c.Cmd; Ok = $ok })
}

# While the window is open, Write-Host and Write-Progress also feed its log. These
# script-scope functions shadow the cmdlets for every function in this script.
function Enable-GuiOutputMirror {
    Set-Item -Path function:script:Write-Host -Value {
        param(
            [Parameter(Position = 0, ValueFromPipeline = $true)][object]$Object,
            [switch]$NoNewline,
            [object]$Separator = ' ',
            [System.ConsoleColor]$ForegroundColor,
            [System.ConsoleColor]$BackgroundColor
        )
        process {
            Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters
            $text = if ($null -eq $Object) { '' }
                    elseif ($Object -is [System.Collections.IEnumerable] -and $Object -isnot [string]) { (@($Object) | ForEach-Object { "$_" }) -join "$Separator" }
                    else { "$Object" }
            $color = if ($PSBoundParameters.ContainsKey('ForegroundColor')) { "$ForegroundColor" } else { '' }
            if ($script:GuiSync) { $script:GuiSync.Log.Enqueue(@{ T = 'line'; Text = $text; Color = $color; NoNewline = [bool]$NoNewline }) }
        }
    }
    Set-Item -Path function:script:Write-Progress -Value {
        param(
            [Parameter(Position = 0)][string]$Activity,
            [Parameter(Position = 1)][string]$Status,
            [int]$Id,
            [int]$PercentComplete = -1,
            [int]$SecondsRemaining,
            [string]$CurrentOperation,
            [int]$ParentId,
            [switch]$Completed,
            [int]$SourceId
        )
        Microsoft.PowerShell.Utility\Write-Progress @PSBoundParameters
        if ($script:GuiSync) { $script:GuiSync.Log.Enqueue(@{ T = 'progress'; Pct = $PercentComplete; Done = [bool]$Completed }) }
    }
}

function Disable-GuiOutputMirror {
    # No scope prefix here: Remove-Item ignores 'function:script:' and removes nothing.
    foreach ($n in 'Write-Host', 'Write-Progress') {
        if (Test-Path -Path "function:$n") { Remove-Item -Path "function:$n" -ErrorAction SilentlyContinue }
    }
}

# -GuiPreview runs unelevated: settings go to a scratch copy, never ProgramData.
function Initialize-GuiPreview {
    $script:GuiPreviewMode = $true
    $dir = Join-Path ([IO.Path]::GetTempPath()) 'ClaudeRtlPatch-preview'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    foreach ($v in 'CustomFontFile', 'CustomFontLegacy', 'BrowserFpFile', 'RtlFile', 'ForceEnLocaleFile', 'HebrewUiFile',
                   'ClaudeCodeHebrewFile', 'ClaudeCodeHebrewManifest', 'BrowserFpPreloadFile') {
        $real = (Get-Variable -Name $v -Scope Script).Value
        $copy = Join-Path $dir (Split-Path -Leaf $real)
        if (-not (Test-Path -LiteralPath $copy) -and (Test-Path -LiteralPath $real)) {
            try { Copy-Item -LiteralPath $real -Destination $copy } catch { }
        }
        Set-Variable -Name $v -Scope Script -Value $copy
    }
    $global:RtlStateDir = $dir
    $global:PatchLogFile = Join-Path $dir 'patch.log'
}

# Opens the patcher window and serves it until it closes. Returns $false when it
# could not open (the caller falls back to the text menu). With -AutoApply it starts
# applying the patch right away, as after a Claude update.
function Show-PatcherGui([switch]$AutoApply) {
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase -ErrorAction Stop
    } catch {
        Write-Host "The patcher window is not available here; using the console. ($($_.Exception.Message))" -ForegroundColor Yellow
        return $false
    }

    $sync = [hashtable]::Synchronized(@{})
    $sync.Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $sync.Cmd = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $sync.Xaml = $PATCHER_GUI_XAML
    $sync.Lang = Get-GuiLanguage
    $sync.Fonts = Get-InstalledFontNames
    $sync.FontNameRe = $script:CustomFontNameRe
    $sync.LogFile = $global:PatchLogFile
    $sync.Preview = [bool]$script:GuiPreviewMode
    $sync.Snapshot = $(if ($script:GuiPreviewMode -and $env:CLAUDE_RTL_GUI_SNAPSHOT) { $env:CLAUDE_RTL_GUI_SNAPSHOT } else { $null })
    $sync.SnapshotView = "$env:CLAUDE_RTL_GUI_SNAPSHOT_VIEW"
    $sync.FontDir = Expand-GuiFont
    $sync.Auto = [bool]$AutoApply
    $sync.Notice = $(if ($AutoApply) { $null } else { $script:UpdateNotice })
    $sync.StateVersion = 0
    $sync.Ready = $false; $sync.Closed = $false; $sync.Error = $null
    $sync.Question = $null; $sync.Answer = $null
    $sync.GuiErrors = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    try { $sync.LogHe = Get-GuiLogHebrew } catch { $sync.LogHe = @() }
    try { $sync.Strings = Get-GuiStrings } catch {
        Write-Host "The patcher window text could not be read; using the console." -ForegroundColor Yellow
        return $false
    }
    if ($script:GuiLanguage) { Save-GuiLanguage $sync.Lang }

    $rs = [RunspaceFactory]::CreateRunspace()
    $rs.ApartmentState = [System.Threading.ApartmentState]::STA
    $rs.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
    $rs.Open()
    $ps = [PowerShell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($PatcherGuiScript.ToString()).AddArgument($sync)
    $handle = $ps.BeginInvoke()

    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    while (-not $sync.Ready -and -not $sync.Closed -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 50 }
    if (-not $sync.Ready) {
        $why = if ($sync.Error) { $sync.Error } else { 'it did not open in time' }
        Write-Host "The patcher window could not open ($why); using the console." -ForegroundColor Yellow
        try { $ps.Stop() } catch { }
        $ps.Dispose(); $rs.Dispose()
        return $false
    }

    $script:ConsoleHidden = Set-OwnConsoleVisible $false
    Write-Host ""
    Write-Host "  The patcher window is open and shows the same log as this console." -ForegroundColor DarkGray
    $script:GuiSync = $sync
    $script:GuiBaseline = Get-MenuSettingsKey
    Enable-GuiOutputMirror
    try {
        if ($script:GuiPreviewMode) { Write-Warn "Preview mode: the window works, but every action is simulated." }
        Publish-GuiState -WithStatus
        if ($AutoApply) { $sync.Cmd.Enqueue(@{ Cmd = 'auto' }) }
        while (-not $sync.Closed -and -not $handle.IsCompleted) {
            $c = $null
            if ($sync.Cmd.TryDequeue([ref]$c)) {
                try { Invoke-GuiCommand $c }
                catch {
                    Write-Host $_.Exception.Message -ForegroundColor Red
                    $sync.Log.Enqueue(@{ T = 'done'; Cmd = $c.Cmd; Ok = $false })
                }
            } else {
                Start-Sleep -Milliseconds 80
            }
            $ge = $null
            while ($sync.GuiErrors.TryDequeue([ref]$ge)) { Microsoft.PowerShell.Utility\Write-Host $ge -ForegroundColor Red }
        }
    } finally {
        Disable-GuiOutputMirror
        $script:GuiSync = $null
        try { $ps.EndInvoke($handle) } catch { }
        $ps.Dispose(); $rs.Dispose()
    }
    if ($sync.Error) {
        if ($script:ConsoleHidden) { $null = Set-OwnConsoleVisible $true; $script:ConsoleHidden = $false }
        Write-Host "The patcher window closed with an error: $($sync.Error)" -ForegroundColor Red
        return $false
    }
    return $true
}

# -----------------------------------------------------------------------------
# MAIN MENU LOOP
# -----------------------------------------------------------------------------
# INTERACTIVE MENU
# Letters change a setting (saved at once, used every time the patch is applied,
# auto re-patches included); digits run an action now.
# @{ Found; Version; Patched } for the console menu and the patcher window.
function Get-PatchStatusInfo {
    $info = @{ Found = $false; Version = ''; Patched = $false }
    $dir = $null
    try { $dir = Find-ClaudeDir } catch { }
    if (-not $dir) { return $info }
    $info.Found = $true
    $ver = Get-ClaudeVersionFromPath $dir
    if ($ver) { $info.Version = $ver.ToString() }
    $asar = Join-Path $dir 'app\resources\app.asar'
    try {
        # A re-apply always starts from the backup, so a patched app.asar differs from it.
        if ((Test-Path -LiteralPath "$asar.bak") -and (Test-Path -LiteralPath $asar)) {
            $info.Patched = (Get-Item -LiteralPath $asar).Length -ne (Get-Item -LiteralPath "$asar.bak").Length
        }
    } catch { }
    return $info
}

function Get-MenuPatchStatus {
    $info = Get-PatchStatusInfo
    if (-not $info.Found) { return @{ Text = 'Claude Desktop was not found on this computer.'; Color = 'Yellow' } }
    if ($info.Patched) { return @{ Text = "Claude $($info.Version) -- the patch is applied."; Color = 'Green' } }
    return @{ Text = "Claude $($info.Version) -- not patched."; Color = 'Yellow' }
}

function Get-MenuSettingsKey {
    $f = Get-CustomFontConfig
    # The language of E and F counts only while one of them is on (switching the
    # window to Arabic then calls for applying again).
    $lang = if ((Get-HebrewUiConfig) -ne 'off' -or (Get-ClaudeCodeHebrewConfig) -eq 'on') { Get-AssistLanguage } else { '' }
    return "$(Get-RtlConfig)|$($f.Name)|$($f.Scope)|$($f.Placement)|$(Get-ForceEnLocaleConfig)|$(Get-BrowserFpConfig)|$(Get-HebrewUiConfig)|$(Get-ClaudeCodeHebrewConfig)|$lang"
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
        $fontVal = if ($font.Name) {
            $v = "$($font.Name), $($script:CustomFontScopeDesc[$font.Scope])"
            if ($font.Placement -eq 'settings') { "$v, via Claude Settings" } else { $v }
        } else { 'OFF' }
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

$script:AutoRepatchRan = $false
$script:AutoRepatchOk = $false
if ($Auto -and -not $GuiPreview) {
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'ConsolePending' -ErrorAction SilentlyContinue
    $savedConsoleMode = Set-ConsoleQuickEdit $false
    if (-not $Console -and (Show-PatcherGui -AutoApply)) {
        [Environment]::Exit($(if ($script:AutoRepatchOk) { 0 } else { 1 }))
    }
    # No window: the same run in the console. A window that broke after the run
    # started must not start it a second time.
    if (-not $script:AutoRepatchRan) { $null = Invoke-AutoRepatch }
    $exitCode = if ($script:AutoRepatchOk) { 0 } else { 1 }

    if ($null -ne $savedConsoleMode) { $null = Set-ConsoleQuickEdit $true $savedConsoleMode }
    Write-Host "`nPress Enter to close this window..." -ForegroundColor DarkGray
    $null = Read-Host
    Exit $exitCode
} elseif ($GuiPreview) {
    # Layout check only: unelevated, settings in a scratch copy, actions simulated.
    Initialize-GuiPreview
    if (-not (Show-PatcherGui -AutoApply:$Auto)) { Write-Host "The patcher window could not open." -ForegroundColor Red }
    elseif ($script:ConsoleHidden) { [Environment]::Exit(0) }
} else {
    # Persist toggles passed on the command line (or staged across elevation) now,
    # so the menu labels show them; Install-Patch re-resolves to the same saved value.
    $null = Resolve-Rtl
    $null = Resolve-CustomFont
    $null = Resolve-BrowserFp
    $null = Resolve-ForceEnLocale
    $null = Resolve-HebrewUi
    $null = Resolve-ClaudeCodeHebrew
    $null = Resolve-AssistLanguage

    # Opened by the watcher, with a hidden console: the window or nothing, never a
    # text menu nobody can see.
    if ($script:UpdateNotice) {
        $null = Show-PatcherGui
        [Environment]::Exit(0)
    }

    # The window by default; the text menu on -Console (also staged across UAC) or
    # when the window can't open.
    $wantConsole = [bool]$Console
    try {
        if ((Get-ItemProperty -Path $script:CustomFontStageKey -Name 'ConsolePending' -ErrorAction Stop).ConsolePending -eq '1') { $wantConsole = $true }
    } catch { }
    Remove-ItemProperty -Path $script:CustomFontStageKey -Name 'ConsolePending' -ErrorAction SilentlyContinue

    if (-not $wantConsole -and (Show-PatcherGui)) {
        # install.ps1 opens this console with -NoExit just to keep the log readable;
        # the window showed the log, so end the process with it -- a hidden console
        # must never be left behind.
        if ($script:ConsoleHidden -or ($TrustedPubKey -and [Environment]::CommandLine -match '(?i)-NoExit')) { [Environment]::Exit(0) }
    } else {
        # In case this console was started minimized.
        $null = Set-OwnConsoleVisible $true
        Show-Menu
    }
}
