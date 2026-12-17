<#
.SYNOPSIS
    Assembles the renderer RTL payload from src/ and injects it into patch.ps1.
.DESCRIPTION
    The RTL fix is shared with the Chrome extension (extension/): shared/rtl-core.js
    (pure, tested) plus shared/rtl-dom.js (DOM layer) are the single source of truth;
    src/rtl-payload.js is only this product's wrapper (once-per-window guard, custom
    font, the switches patch.ps1 splices in). This script:
      1. Inlines the shared code into src/rtl-payload.js at its /*__RTL_SHARED__*/
         and /*__FONT_SHARED__*/ markers, with tools/shared-inline.cjs (the same
         code the extension's build and the unit tests use). It must be ASCII-only.
      2. (Shared module.exports guards are cut off by shared-inline.cjs.)
      3. Validates the assembled blob with `node --check`.
      4. Replaces the region between the CLAUDE RTL PATCH START/END markers inside
         patch.ps1's $RTL_INJECTION_CODE here-string.
      5. Checks src/asar-patch.cjs (ASCII only, `node --check`, no here-string
         terminator) and splices it between the CLAUDE RTL ASAR HELPER START/END
         markers inside patch.ps1's $ASAR_HELPER_CODE here-string.
      6. Does the same for the browser fingerprint preload/main payloads, for
         src/hebrew-ui.js (between the CLAUDE HEBREW UI START/END markers) and
         for src/claude-code-hebrew.cjs (CLAUDE CODE HEBREW HELPER).
      7. Packs src/claude-code-hebrew/* (hook script, output style, CLAUDE.md
         section) as ASCII-escaped JSON between the CLAUDE CODE HEBREW FILES
         markers.
      8. Packs src/patcher-gui-strings.json (the patcher window's English and
         Hebrew text) and src/patcher-gui-log-he.json (Hebrew for its log) the
         same way, between the PATCHER GUI STRINGS / LOG HE markers.
      9. Writes patch.ps1 back as UTF-8 (no BOM), LF line endings.

    After running this you MUST re-sign:  tools/sign-release.ps1
    then commit patch.ps1 + patch.ps1.sig together.

    NOTE: keep this script ASCII-only. PowerShell 5.1 reads BOM-less .ps1 files
    using the system ANSI code page; non-ASCII bytes (e.g. an em-dash) corrupt and
    break parsing on Hebrew/RTL locales.
.NOTES
    Maintainer-only build tool. Run:  npm run build   (or directly).
#>
$ErrorActionPreference = 'Stop'

$repoRoot       = Split-Path -Parent $PSScriptRoot
$sharedDir      = Join-Path $repoRoot 'shared'
$payPath        = Join-Path $repoRoot 'src\rtl-payload.js'
$helperPath     = Join-Path $repoRoot 'src\asar-patch.cjs'
$fpPreloadPath  = Join-Path $repoRoot 'src\browser-fp-preload.js'
$fpMainPath     = Join-Path $repoRoot 'src\browser-fp-main.js'
$hebrewUiPath   = Join-Path $repoRoot 'src\hebrew-ui.js'
$ccHelperPath   = Join-Path $repoRoot 'src\claude-code-hebrew.cjs'
$ccResDir       = Join-Path $repoRoot 'src\claude-code-hebrew'
$guiStringsPath = Join-Path $repoRoot 'src\patcher-gui-strings.json'
$guiLogHePath   = Join-Path $repoRoot 'src\patcher-gui-log-he.json'
$patchPath      = Join-Path $repoRoot 'patch.ps1'

foreach ($p in @($sharedDir, $payPath, $helperPath, $fpPreloadPath, $fpMainPath, $hebrewUiPath, $ccHelperPath, $ccResDir, $guiStringsPath, $guiLogHePath, $patchPath)) {
    if (-not (Test-Path $p)) { Write-Host "Missing: $p" -ForegroundColor Red; exit 1 }
}

# Read sources, normalize to LF.
function Read-Lf([string]$path) {
    return ([IO.File]::ReadAllText($path)) -replace "`r`n", "`n"
}

$inlinePath = Join-Path $PSScriptRoot 'shared-inline.cjs'

# A source file with the shared code (shared/) inlined at its markers, by the same
# tools/shared-inline.cjs the extension's build and the unit tests use. $null on failure.
# Shared code is embedded in here-strings that PowerShell 5.1 reads in the ANSI code
# page, so the result must be ASCII-only (the extension's copy has no such limit).
function Get-Inlined([string]$path, [string]$label) {
    $out = Join-Path $repoRoot '.inlined.tmp.js'
    & node $inlinePath $path $out
    $ok = $?
    $text = if ($ok -and (Test-Path $out)) { Read-Lf $out } else { $null }
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    if ($null -eq $text) { Write-Host "Inlining shared/ into $label failed - aborting, patch.ps1 untouched." -ForegroundColor Red; exit 1 }
    if ($text -match '[^\x00-\x7F]') {
        Write-Host "$label (with shared/ inlined) contains non-ASCII characters - aborting, patch.ps1 untouched." -ForegroundColor Red; exit 1
    }
    if ($text -match "(?m)^'@") {
        Write-Host "$label (with shared/ inlined) has a line starting with '@ (here-string terminator) - aborting." -ForegroundColor Red; exit 1
    }
    return $text
}

if ((Read-Lf $payPath).IndexOf('/*__RTL_SHARED__*/') -lt 0) {
    Write-Host "Placeholder /*__RTL_SHARED__*/ not found in rtl-payload.js" -ForegroundColor Red; exit 1
}
$payInlined = Get-Inlined $payPath 'src/rtl-payload.js'

# Wrap with the section markers expected inside patch.ps1.
$block = "// --- CLAUDE RTL PATCH START ---`n" + $payInlined.TrimEnd("`n") + "`n// --- CLAUDE RTL PATCH END ---"

# Validate syntax before touching patch.ps1. Keep the temp file inside the repo
# (system TEMP can be sandbox-protected against cleanup).
$tmp = Join-Path $repoRoot '.payload-check.tmp.js'
[IO.File]::WriteAllText($tmp, $payInlined, (New-Object System.Text.UTF8Encoding $false))
& node --check $tmp
$ok = $?
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if (-not $ok) { Write-Host "node --check failed - aborting, patch.ps1 untouched." -ForegroundColor Red; exit 1 }

# Splice the block into patch.ps1 between the markers (inclusive).
$patch = Read-Lf $patchPath
$pattern = '(?s)// --- CLAUDE RTL PATCH START ---.*?// --- CLAUDE RTL PATCH END ---'
if (-not [regex]::IsMatch($patch, $pattern)) {
    Write-Host "RTL PATCH markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
# Use a MatchEvaluator so '$' in the JS is not interpreted as a replacement token.
$evaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $block }
$updated = [regex]::Replace($patch, $pattern, $evaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# ASAR helper: embedded verbatim, so it must survive PowerShell 5.1 reading the
# BOM-less patch.ps1 as ANSI (ASCII only) and must not end the here-string early.
$helper = (Read-Lf $helperPath).TrimEnd("`n")
if ($helper -match '[^\x00-\x7F]') {
    Write-Host "src/asar-patch.cjs contains non-ASCII characters - aborting, patch.ps1 untouched." -ForegroundColor Red; exit 1
}
if ($helper -match "(?m)^'@") {
    Write-Host "src/asar-patch.cjs has a line starting with '@ (here-string terminator) - aborting." -ForegroundColor Red; exit 1
}
& node --check $helperPath
if (-not $?) { Write-Host "node --check failed on src/asar-patch.cjs - aborting, patch.ps1 untouched." -ForegroundColor Red; exit 1 }
$helperBlock = "// --- CLAUDE RTL ASAR HELPER START ---`n" + $helper + "`n// --- CLAUDE RTL ASAR HELPER END ---"
$helperPattern = '(?s)// --- CLAUDE RTL ASAR HELPER START ---.*?// --- CLAUDE RTL ASAR HELPER END ---'
if (-not [regex]::IsMatch($updated, $helperPattern)) {
    Write-Host "ASAR HELPER markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$helperEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $helperBlock }
$updated = [regex]::Replace($updated, $helperPattern, $helperEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Browser fingerprint preview preload: same ASCII + here-string checks as the
# ASAR helper, then splice between the CLAUDE BROWSER FP PRELOAD markers.
$fpPreload = (Read-Lf $fpPreloadPath).TrimEnd("`n")
if ($fpPreload -match '[^\x00-\x7F]') {
    Write-Host "src/browser-fp-preload.js contains non-ASCII characters - aborting." -ForegroundColor Red; exit 1
}
if ($fpPreload -match "(?m)^'@") {
    Write-Host "src/browser-fp-preload.js has a line starting with '@ - aborting." -ForegroundColor Red; exit 1
}
& node --check $fpPreloadPath
if (-not $?) { Write-Host "node --check failed on src/browser-fp-preload.js - aborting." -ForegroundColor Red; exit 1 }
$fpPreloadBlock = "// --- CLAUDE BROWSER FP PRELOAD START ---`n" + $fpPreload + "`n// --- CLAUDE BROWSER FP PRELOAD END ---"
$fpPreloadPattern = '(?s)// --- CLAUDE BROWSER FP PRELOAD START ---.*?// --- CLAUDE BROWSER FP PRELOAD END ---'
if (-not [regex]::IsMatch($updated, $fpPreloadPattern)) {
    Write-Host "BROWSER FP PRELOAD markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$fpPreloadEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $fpPreloadBlock }
$updated = [regex]::Replace($updated, $fpPreloadPattern, $fpPreloadEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Browser fingerprint main payload.
$fpMain = (Read-Lf $fpMainPath).TrimEnd("`n")
if ($fpMain -match '[^\x00-\x7F]') {
    Write-Host "src/browser-fp-main.js contains non-ASCII characters - aborting." -ForegroundColor Red; exit 1
}
if ($fpMain -match "(?m)^'@") {
    Write-Host "src/browser-fp-main.js has a line starting with '@ - aborting." -ForegroundColor Red; exit 1
}
& node --check $fpMainPath
if (-not $?) { Write-Host "node --check failed on src/browser-fp-main.js - aborting." -ForegroundColor Red; exit 1 }
$fpMainBlock = "// --- CLAUDE BROWSER FP MAIN START ---`n" + $fpMain + "`n// --- CLAUDE BROWSER FP MAIN END ---"
$fpMainPattern = '(?s)// --- CLAUDE BROWSER FP MAIN START ---.*?// --- CLAUDE BROWSER FP MAIN END ---'
if (-not [regex]::IsMatch($updated, $fpMainPattern)) {
    Write-Host "BROWSER FP MAIN markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$fpMainEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $fpMainBlock }
$updated = [regex]::Replace($updated, $fpMainPattern, $fpMainEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Hebrew interface renderer snippet (appended to the renderer payload at patch time).
# Its pure helpers come from shared/hebrew-ui-core.js (/*__HEBREW_UI_SHARED__*/).
$hebrewUi = (Get-Inlined $hebrewUiPath 'src/hebrew-ui.js').TrimEnd("`n")
$tmp = Join-Path $repoRoot '.hebrew-ui-check.tmp.js'
[IO.File]::WriteAllText($tmp, $hebrewUi, (New-Object System.Text.UTF8Encoding $false))
& node --check $tmp
$ok = $?
Remove-Item $tmp -Force -ErrorAction SilentlyContinue
if (-not $ok) { Write-Host "node --check failed on src/hebrew-ui.js (with shared/ inlined) - aborting." -ForegroundColor Red; exit 1 }
$hebrewUiBlock = "// --- CLAUDE HEBREW UI START ---`n" + $hebrewUi + "`n// --- CLAUDE HEBREW UI END ---"
$hebrewUiPattern = '(?s)// --- CLAUDE HEBREW UI START ---.*?// --- CLAUDE HEBREW UI END ---'
if (-not [regex]::IsMatch($updated, $hebrewUiPattern)) {
    Write-Host "HEBREW UI markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$hebrewUiEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $hebrewUiBlock }
$updated = [regex]::Replace($updated, $hebrewUiPattern, $hebrewUiEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Claude Code in Hebrew: the install/remove helper (same checks as the ASAR helper)...
$ccHelper = (Read-Lf $ccHelperPath).TrimEnd("`n")
if ($ccHelper -match '[^\x00-\x7F]') {
    Write-Host "src/claude-code-hebrew.cjs contains non-ASCII characters - aborting." -ForegroundColor Red; exit 1
}
if ($ccHelper -match "(?m)^'@") {
    Write-Host "src/claude-code-hebrew.cjs has a line starting with '@ - aborting." -ForegroundColor Red; exit 1
}
& node --check $ccHelperPath
if (-not $?) { Write-Host "node --check failed on src/claude-code-hebrew.cjs - aborting." -ForegroundColor Red; exit 1 }
$ccHelperBlock = "// --- CLAUDE CODE HEBREW HELPER START ---`n" + $ccHelper + "`n// --- CLAUDE CODE HEBREW HELPER END ---"
$ccHelperPattern = '(?s)// --- CLAUDE CODE HEBREW HELPER START ---.*?// --- CLAUDE CODE HEBREW HELPER END ---'
if (-not [regex]::IsMatch($updated, $ccHelperPattern)) {
    Write-Host "CLAUDE CODE HEBREW HELPER markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$ccHelperEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $ccHelperBlock }
$updated = [regex]::Replace($updated, $ccHelperPattern, $ccHelperEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# ...and the files it installs, as JSON with every non-ASCII char escaped (\uXXXX).
$ccFilesJs = "const fs=require('fs'),p=require('path');const d=process.argv[1];" +
    "const r=f=>fs.readFileSync(p.join(d,f),'utf8').replace(/^\uFEFF/,'').replace(/\r\n/g,'\n');" +
    "const o={hook:r('hook.cjs'),outputStyle:r('output-style.md'),claudeMd:r('claude-md.md'),outputStyleAr:r('output-style-ar.md'),claudeMdAr:r('claude-md-ar.md')};" +
    "process.stdout.write(JSON.stringify(o,null,1).replace(/[\u007f-\uffff]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')))"
$ccFiles = (@(& node -e $ccFilesJs $ccResDir) -join "`n").TrimEnd("`n")
if (-not $? -or -not $ccFiles.StartsWith('{')) { Write-Host "Packing src/claude-code-hebrew failed - aborting." -ForegroundColor Red; exit 1 }
if ($ccFiles -match '[^\x00-\x7F]' -or $ccFiles -match "(?m)^'@") {
    Write-Host "Packed src/claude-code-hebrew is not here-string safe - aborting." -ForegroundColor Red; exit 1
}
$ccFilesBlock = "// --- CLAUDE CODE HEBREW FILES START ---`n" + $ccFiles + "`n// --- CLAUDE CODE HEBREW FILES END ---"
$ccFilesPattern = '(?s)// --- CLAUDE CODE HEBREW FILES START ---.*?// --- CLAUDE CODE HEBREW FILES END ---'
if (-not [regex]::IsMatch($updated, $ccFilesPattern)) {
    Write-Host "CLAUDE CODE HEBREW FILES markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$ccFilesEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $ccFilesBlock }
$updated = [regex]::Replace($updated, $ccFilesPattern, $ccFilesEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# The patcher window's English/Arabic/Hebrew strings: the readable UTF-8 source is
# src/patcher-gui-strings.json; patch.ps1 gets it as JSON with every non-ASCII
# char escaped (\uXXXX). All languages must have the same keys.
$guiStringsJs = "const fs=require('fs');const o=JSON.parse(fs.readFileSync(process.argv[1],'utf8').replace(/^\uFEFF/,''));" +
    "const k=l=>Object.keys(o[l]||{}).sort().join(',');" +
    "if(!o.en||!o.he||!o.ar||k('en')!==k('he')||k('en')!==k('ar')){process.stderr.write('en/he/ar keys differ\n');process.exit(1)}" +
    "process.stdout.write(JSON.stringify(o,null,1).replace(/[\u007f-\uffff]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')))"
$guiStrings = (@(& node -e $guiStringsJs $guiStringsPath) -join "`n").TrimEnd("`n")
if (-not $? -or -not $guiStrings.StartsWith('{')) { Write-Host "Packing src/patcher-gui-strings.json failed - aborting." -ForegroundColor Red; exit 1 }
if ($guiStrings -match '[^\x00-\x7F]' -or $guiStrings -match "(?m)^'@") {
    Write-Host "Packed src/patcher-gui-strings.json is not here-string safe - aborting." -ForegroundColor Red; exit 1
}
$guiStringsBlock = "// --- PATCHER GUI STRINGS START ---`n" + $guiStrings + "`n// --- PATCHER GUI STRINGS END ---"
$guiStringsPattern = '(?s)// --- PATCHER GUI STRINGS START ---.*?// --- PATCHER GUI STRINGS END ---'
if (-not [regex]::IsMatch($updated, $guiStringsPattern)) {
    Write-Host "PATCHER GUI STRINGS markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$guiStringsEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $guiStringsBlock }
$updated = [regex]::Replace($updated, $guiStringsPattern, $guiStringsEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# The window's Hebrew log lines, packed the same way as [English, Hebrew] pairs.
# {n} placeholders must be numbered in order in the English, and exist there when
# the Hebrew uses them.
# The patcher window's font (src/gui-font, see its OFL.txt): base64, 120 characters a line.
$guiFontBlock = "// --- PATCHER GUI FONT START ---`n"
foreach ($f in 'heebo-regular.ttf', 'heebo-semibold.ttf') {
    $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes((Join-Path $repoRoot "src\gui-font\$f")))
    $guiFontBlock += "# $f`n" + (([regex]::Matches($b64, '.{1,120}') | ForEach-Object { $_.Value }) -join "`n") + "`n"
}
$guiFontBlock += "// --- PATCHER GUI FONT END ---"
$guiFontPattern = '(?s)// --- PATCHER GUI FONT START ---.*?// --- PATCHER GUI FONT END ---'
if (-not [regex]::IsMatch($updated, $guiFontPattern)) {
    Write-Host "PATCHER GUI FONT markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$guiFontEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $guiFontBlock }
$updated = [regex]::Replace($updated, $guiFontPattern, $guiFontEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

$guiLogHeJs = "const fs=require('fs');const o=JSON.parse(fs.readFileSync(process.argv[1],'utf8').replace(/^\uFEFF/,''));" +
    "const n=s=>(s.match(/\{\d+\}/g)||[]);const bad=Object.entries(o).filter(([e,h])=>n(e).some((x,i)=>x!=='{'+i+'}')||n(h).some(x=>!n(e).includes(x)));" +
    "if(bad.length){process.stderr.write('bad placeholders: '+bad.map(b=>b[0]).join(' | ')+'\n');process.exit(1)}" +
    "process.stdout.write('[\n'+Object.entries(o).map(p=>JSON.stringify(p).replace(/[\u007f-\uffff]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0'))).join(',\n')+'\n]')"
$guiLogHe = (@(& node -e $guiLogHeJs $guiLogHePath) -join "`n").TrimEnd("`n")
if (-not $? -or -not $guiLogHe.StartsWith('[')) { Write-Host "Packing src/patcher-gui-log-he.json failed - aborting." -ForegroundColor Red; exit 1 }
if ($guiLogHe -match '[^\x00-\x7F]' -or $guiLogHe -match "(?m)^'@") {
    Write-Host "Packed src/patcher-gui-log-he.json is not here-string safe - aborting." -ForegroundColor Red; exit 1
}
$guiLogHeBlock = "// --- PATCHER GUI LOG HE START ---`n" + $guiLogHe + "`n// --- PATCHER GUI LOG HE END ---"
$guiLogHePattern = '(?s)// --- PATCHER GUI LOG HE START ---.*?// --- PATCHER GUI LOG HE END ---'
if (-not [regex]::IsMatch($updated, $guiLogHePattern)) {
    Write-Host "PATCHER GUI LOG HE markers not found in patch.ps1" -ForegroundColor Red; exit 1
}
$guiLogHeEvaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $guiLogHeBlock }
$updated = [regex]::Replace($updated, $guiLogHePattern, $guiLogHeEvaluator, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Sanity guard: never write a suspiciously small file (protects against any
# upstream failure that could otherwise truncate patch.ps1).
if ($updated.Length -lt ($patch.Length / 2)) {
    Write-Host "SANITY FAIL: assembled file too short ($($updated.Length) chars) - aborting, file untouched." -ForegroundColor Red
    exit 1
}

if ($updated -eq $patch) {
    Write-Host "Payload unchanged - patch.ps1 already up to date." -ForegroundColor Yellow
} else {
    [IO.File]::WriteAllText($patchPath, $updated, (New-Object System.Text.UTF8Encoding $false))
    $written = [IO.File]::ReadAllBytes($patchPath).Length
    Write-Host "Injected payload into patch.ps1 (block $($block.Length) chars; file now $written bytes)." -ForegroundColor Green
}

Write-Host ""
Write-Host "NEXT: re-sign and commit:" -ForegroundColor Yellow
Write-Host "  tools/sign-release.ps1"
Write-Host "  git add patch.ps1 patch.ps1.sig"
