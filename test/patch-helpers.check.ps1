<#
.SYNOPSIS
    Checks for the patch.ps1 helpers behind #48 (signature-aware cowork-svc search),
    #45 (package selection, stale-cert sweep) and the Stop-ClaudeServices CLI filter.
.DESCRIPTION
    Loads the functions straight from patch.ps1's AST (nothing else in patch.ps1 runs)
    and exercises them with synthetic data and mocked cmdlets. Read-only: it never
    touches certificate stores, processes or Claude's files. When an installed Claude
    has a cowork-svc.exe.bak, it is also checked read-only.
    Run:  powershell -NoProfile -ExecutionPolicy Bypass -File test\patch-helpers.check.ps1
#>
$ErrorActionPreference = 'Stop'
$repoRoot  = Split-Path -Parent $PSScriptRoot
$patchPath = Join-Path $repoRoot 'patch.ps1'

$failures = 0
function Assert($cond, [string]$msg) {
    if ($cond) { Write-Host "  [PASS] $msg" -ForegroundColor Green }
    else       { Write-Host "  [FAIL] $msg" -ForegroundColor Red; $script:failures++ }
}

$tokens = $null; $errs = $null
# ParseFile reads the BOM-less file the way `powershell -File patch.ps1` does (system
# ANSI code page), so this also proves a direct run from the repo parses.
$ast = [System.Management.Automation.Language.Parser]::ParseFile($patchPath, [ref]$tokens, [ref]$errs)
Write-Host "patch.ps1 parse"
Assert ($errs.Count -eq 0) "patch.ps1 parses without errors ($($errs.Count))"

function Import-PatchFunction([string]$name) {
    $fn = $ast.Find({ param($n)
        $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
    if (-not $fn) { throw "Function $name not found in patch.ps1" }
    . ([ScriptBlock]::Create($fn.Extent.Text))
    Set-Item -Path "function:script:$name" -Value (Get-Item "function:$name").ScriptBlock
}

foreach ($n in 'Get-PeSecurityDirOffset', 'Find-Bytes', 'Select-ClaudePackage', 'Stop-ClaudeServices', 'Remove-StaleRtlCerts',
               'Get-ClaudeVersionFromPath', 'Find-StagedClaudeUpdate', 'Resolve-PendingClaudeUpdate') {
    Import-PatchFunction $n
}

$script:Logged = @()
function Write-Log($m)     { $script:Logged += $m }
function Write-Step($m)    { }
function Write-Success($m) { }
function Write-Warn($m)    { }

# --- Get-PeSecurityDirOffset ------------------------------------------------------
Write-Host "`nGet-PeSecurityDirOffset"
function New-FakePe([int]$magic, [uint32]$secOff, [uint32]$secSize, [int]$len) {
    $b = New-Object byte[] $len
    $b[0] = 0x4D; $b[1] = 0x5A
    $pe = 0x80
    [BitConverter]::GetBytes([int]$pe).CopyTo($b, 0x3C)
    $b[$pe] = 0x50; $b[$pe+1] = 0x45
    [BitConverter]::GetBytes([uint16]$magic).CopyTo($b, $pe + 24)
    $dd = if ($magic -eq 0x20b) { $pe + 24 + 112 } else { $pe + 24 + 96 }
    [BitConverter]::GetBytes($secOff).CopyTo($b, $dd + 32)
    [BitConverter]::GetBytes($secSize).CopyTo($b, $dd + 36)
    return ,$b
}
Assert ((Get-PeSecurityDirOffset (New-FakePe 0x20b 0x300 0x100 0x400)) -eq 0x300) 'PE32+: returns the security directory offset'
Assert ((Get-PeSecurityDirOffset (New-FakePe 0x10b 0x300 0x100 0x400)) -eq 0x300) 'PE32: returns the security directory offset'
Assert ((Get-PeSecurityDirOffset (New-FakePe 0x20b 0 0 0x400)) -eq 0x400) 'unsigned PE: returns the file length'
Assert ((Get-PeSecurityDirOffset (New-FakePe 0x20b 0x300 0x200 0x400)) -eq 0x400) 'directory past EOF: returns the file length'
Assert ((Get-PeSecurityDirOffset (New-FakePe 0x999 0x300 0x100 0x400)) -eq 0x400) 'unknown optional-header magic: returns the file length'
$notPe = New-Object byte[] 0x200
Assert ((Get-PeSecurityDirOffset $notPe) -eq 0x200) 'non-PE bytes: returns the file length'
Assert ((Get-PeSecurityDirOffset ([byte[]](1, 2, 3))) -eq 3) 'tiny input: returns the file length'

# Anchor inside the signature must be ignored; one before it must still be found.
$fake = New-FakePe 0x20b 0x300 0x100 0x400
$anchor = [Text.Encoding]::ASCII.GetBytes('Anthropic, PBC')
$anchor.CopyTo($fake, 0x350)
$sig = Get-PeSecurityDirOffset $fake
$pos = Find-Bytes -Haystack $fake -Needle $anchor
Assert ($pos -ge $sig) 'anchor only inside the signature is at/after the signature start (search stops)'
$anchor.CopyTo($fake, 0x200)
$pos = Find-Bytes -Haystack $fake -Needle $anchor
Assert ($pos -eq 0x200 -and $pos -lt $sig) 'anchor in the image body is still found before the signature'

# Installed Claude, read-only (skipped when absent).
# WindowsApps can't be listed without admin, so resolve the folder via Appx.
$bak = $null
$pkgDir = (Get-AppxPackage -Name Claude -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation
if ($pkgDir) {
    $p = Join-Path $pkgDir 'app\resources\cowork-svc.exe.bak'
    if (Test-Path -LiteralPath $p) { $bak = Get-Item -LiteralPath $p }
}
if ($bak) {
    $bytes = [IO.File]::ReadAllBytes($bak.FullName)
    $sig = Get-PeSecurityDirOffset $bytes
    $first = Find-Bytes -Haystack $bytes -Needle $anchor
    Write-Host "  [INFO] $($bak.FullName): signature at $([Convert]::ToString($sig,16)), first anchor at $([Convert]::ToString($first,16))"
    Assert ($sig -lt $bytes.Length) 'installed cowork-svc.exe.bak: signature directory detected'
    $where = if ($first -lt 0 -or $first -ge $sig) { 'only inside the signature -> patch will re-sign without a byte swap' } else { 'in the image body -> patch will swap the embedded cert' }
    Write-Host "  [INFO] 'Anthropic, PBC' found $where"
} else {
    Write-Host "  [SKIP] no installed cowork-svc.exe.bak to check"
}

# --- Select-ClaudePackage --------------------------------------------------------
Write-Host "`nSelect-ClaudePackage"
$store  = [pscustomobject]@{ Name = 'AnthropicPBC.Claude'; Version = '2.26454.2.0' }
$direct = [pscustomobject]@{ Name = 'Claude'; Version = '2.31226.0.0' }
$other  = [pscustomobject]@{ Name = 'SomethingClaude'; Version = '1.0.0.0' }
$script:Logged = @()
Assert ((Select-ClaudePackage @($store, $direct)).Name -eq 'Claude') 'prefers the package named exactly Claude'
Assert (@($script:Logged | Where-Object { $_ -like 'Multiple Claude packages found*' }).Count -eq 1) 'logs when several packages match'
$script:Logged = @()
Assert ((Select-ClaudePackage @($direct)).Name -eq 'Claude') 'single package returned as-is'
Assert ($script:Logged.Count -eq 0) 'no log line for a single package'
Assert ((Select-ClaudePackage @($store)).Name -eq 'AnthropicPBC.Claude') 'only another match: still returned (unchanged behaviour)'
Assert ((Select-ClaudePackage @($other, $store)).Name -eq 'SomethingClaude') 'no exact Claude: first candidate (unchanged behaviour)'
Assert ($null -eq (Select-ClaudePackage @())) 'empty input: $null'
Assert ($null -eq (Select-ClaudePackage $null)) '$null input: $null'

# --- Stop-ClaudeServices CLI filter ---------------------------------------------
Write-Host "`nStop-ClaudeServices"
$desktop = 'C:\Program Files\WindowsApps\Claude_5.11492.5.0_x64__pzs8sxrjxfjjc\app\claude.exe'
$appCli  = 'C:\Users\u\AppData\Local\Claude-Data\claude_pzs8sxrjxfjjc\claude-code\2.1.325\abc\claude.exe'
$roamCli = 'C:\Users\u\AppData\Roaming\Claude\claude-code\2.1.0\claude.exe'
$local   = 'C:\Users\u\.local\bin\claude.exe'
$script:FakeProcs = @(
    [pscustomobject]@{ Path = $desktop }, [pscustomobject]@{ Path = $appCli },
    [pscustomobject]@{ Path = $roamCli }, [pscustomobject]@{ Path = $local },
    [pscustomobject]@{ Path = $null })
$script:Stopped = @()
function Get-WmiObject { param($Class) }
function Start-Sleep { param($Seconds) }
function Get-Process {
    [CmdletBinding()] param($Name)
    if ($Name -eq 'claude') { return $script:FakeProcs }
    return @()
}
function Stop-Process {
    [CmdletBinding()] param([Parameter(ValueFromPipeline)]$InputObject, [switch]$Force, $Name)
    process { if ($InputObject) { $script:Stopped += , $InputObject.Path } }
}
$script:Logged = @()
Stop-ClaudeServices
Assert ($script:Stopped -contains $desktop) 'stops the desktop app'
Assert ($script:Stopped -contains $appCli)  'stops the CLI copies the desktop app runs (Claude-Data\...\claude-code)'
Assert ($script:Stopped -contains $roamCli) 'stops CLI copies under Roaming\Claude\claude-code'
Assert ($script:Stopped -notcontains $local) 'leaves a standalone ~\.local\bin CLI running'
Assert (@($script:Stopped | Where-Object { -not $_ }).Count -eq 1) 'stops a claude.exe whose path is unreadable'
Assert (@($script:Logged | Where-Object { $_ -like 'Leaving 1 standalone*' }).Count -eq 1) 'logs the standalone CLI left running'

# Order: the app's processes go down before its background service.
$script:Order = @()
$script:FakeProcs = @([pscustomobject]@{ Path = $desktop })
function Get-WmiObject { param($Class) [pscustomobject]@{ PathName = 'C:\x\cowork-svc.exe'; Name = 'CoworkVMService'; State = 'Running' } }
function Stop-Service { param($Name, [switch]$Force) $script:Order += 'service' }
function Get-Service { param($Name) [pscustomobject]@{ Status = 'Stopped' } }
function Stop-Process {
    [CmdletBinding()] param([Parameter(ValueFromPipeline)]$InputObject, [switch]$Force, $Name)
    process { if ($InputObject) { $script:Order += 'claude' } }
}
Stop-ClaudeServices
Assert (($script:Order -join ',') -eq 'claude,service') "stops Claude processes before the service (got: $($script:Order -join ','))"

# --- Pending (staged) Claude update ------------------------------------------------
Write-Host "`nResolve-PendingClaudeUpdate"
$wa = Join-Path ([IO.Path]::GetTempPath()) ("rtl-wa-" + [guid]::NewGuid().ToString('N'))
function New-FakeClaude([string]$ver) {
    $d = Join-Path $wa "Claude_${ver}_x64__pzs8sxrjxfjjc"
    $null = New-Item -ItemType Directory -Path (Join-Path $d 'app\resources') -Force
    [IO.File]::WriteAllText((Join-Path $d 'app\resources\app.asar'), 'x')
    return $d
}
try {
    $oldDir = New-FakeClaude '19.9903.0.0'
    $null = New-FakeClaude '18.57950.2.0'
    function Get-AppxPackage { [CmdletBinding()] param([switch]$AllUsers, $Name) }
    function Get-MismatchedConsoleUser { $script:Mismatch }
    function Add-AppxPackage {
        [CmdletBinding()] param([switch]$RegisterByFamilyName, $MainPackage)
        $script:Registered += , $MainPackage
        if ($script:RegisterWorks) { $script:Current = $script:NewDir }
    }
    function Find-ClaudeDir { $script:Calls++; if ($script:Calls -ge $script:SwitchAt) { $script:Current = $script:NewDir }; $script:Current }
    function Reset-Fake { $script:Current = $oldDir; $script:Calls = 0; $script:SwitchAt = 999; $script:Registered = @(); $script:RegisterWorks = $false; $script:Mismatch = $null }

    Reset-Fake; $script:NewDir = $null
    Assert ((Resolve-PendingClaudeUpdate $oldDir) -eq $oldDir) 'no newer folder: keeps the current one (an older folder is ignored)'

    $script:NewDir = New-FakeClaude '19.9903.1.0'
    $staged = Find-StagedClaudeUpdate $oldDir
    Assert ($staged -and $staged.Version -eq [version]'19.9903.1.0' -and $staged.FullName -eq 'Claude_19.9903.1.0_x64__pzs8sxrjxfjjc') 'finds the staged folder and its package full name'

    Reset-Fake; $script:SwitchAt = 3
    Assert ((Resolve-PendingClaudeUpdate $oldDir) -eq $script:NewDir) 'Windows registers it after the stop: patches the new folder'
    Assert ($script:Registered.Count -eq 0) '... without registering it itself'

    Reset-Fake; $script:RegisterWorks = $true
    Assert ((Resolve-PendingClaudeUpdate $oldDir) -eq $script:NewDir) 'not registered by Windows: registers it and patches the new folder'
    Assert (($script:Registered -join ',') -eq 'Claude_19.9903.1.0_x64__pzs8sxrjxfjjc') '... registering the staged package once'

    Reset-Fake
    $threw = $null; try { $null = Resolve-PendingClaudeUpdate $oldDir -TimeoutSeconds 8 } catch { $threw = $_.Exception.Message }
    Assert ($threw -like '*Nothing was changed*') 'never registered: stops before patching the old folder'

    Reset-Fake; $script:Mismatch = 'OTHER\user'; $script:RegisterWorks = $true
    $threw = $null; try { $null = Resolve-PendingClaudeUpdate $oldDir -TimeoutSeconds 8 } catch { $threw = $_.Exception.Message }
    Assert ($script:Registered.Count -eq 0 -and $threw) 'separate admin account (#34): never registers the update to it'
} finally {
    Remove-Item -LiteralPath $wa -Recurse -Force -ErrorAction SilentlyContinue
}

# --- Remove-StaleRtlCerts (shape only; never run against real stores here) -------
Write-Host "`nRemove-StaleRtlCerts"
$fnText = ($ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Remove-StaleRtlCerts' }, $true)).Extent.Text
Assert ($fnText -match "Thumbprint -ne \`$KeepThumbprint") 'keeps the current thumbprint'
Assert ($fnText -match "FriendlyName -eq 'Claude_RTL_SelfSigned'") 'only touches Claude_RTL_SelfSigned certificates'
$patchText = [IO.File]::ReadAllText($patchPath)
$callIdx = $patchText.IndexOf('Remove-StaleRtlCerts -KeepThumbprint $Cert.Thumbprint')
$signIdx = $patchText.IndexOf('Successfully re-signed cowork-svc.exe')
Assert ($callIdx -gt $signIdx -and $signIdx -gt 0) 'the sweep is called only after cowork-svc.exe is re-signed'

# --- Auto re-patch backoff (#48) -------------------------------------------------
Write-Host "`nAuto re-patch backoff"
foreach ($n in 'Get-AutoPatchPause', 'Get-AutoPatchFailureFile', 'Get-WatcherThrottleFiles',
               'Register-AutoPatchFailure', 'Clear-AutoPatchFailure', 'Remove-PlantedFile', 'Get-ClaudeVersionFromPath') {
    Import-PatchFunction $n
}
$pauses = @(1, 2, 3, 4, 9) | ForEach-Object { (Get-AutoPatchPause $_).TotalHours }
Assert (($pauses -join ',') -eq '0,1,6,24,24') "pause table is 0/1h/6h/24h/24h (got $($pauses -join ','))"

$tmpRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl-backoff-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $tmpRoot
$savedStateDir = $global:RtlStateDir; $savedLocal = $env:LOCALAPPDATA
try {
    $global:RtlStateDir = Join-Path $tmpRoot 'ProgramData'
    $null = New-Item -ItemType Directory -Path $global:RtlStateDir
    $env:LOCALAPPDATA = Join-Path $tmpRoot 'LocalAppData'
    $userDir = Join-Path $env:LOCALAPPDATA 'ClaudeRtlPatch'
    $null = New-Item -ItemType Directory -Path $userDir -Force
    $userThrottle = Join-Path $userDir 'last-action.txt'
    (Get-Date).AddMinutes(-5).ToString('o') | Set-Content $userThrottle -Encoding UTF8
    $pdThrottle = Join-Path $global:RtlStateDir 'last-action.txt'
    $failFile = Join-Path $global:RtlStateDir 'auto-failures.json'

    function Protect-RtlStateDir { $true }
    $script:FakeClaudeDir = 'C:\Program Files\WindowsApps\Claude_5.11492.5.0_x64__pzs8sxrjxfjjc'
    function Find-ClaudeDir { $script:FakeClaudeDir }
    function Read-Fail { Get-Content -LiteralPath $failFile -Raw | ConvertFrom-Json }
    function Read-Time($f) { [DateTime]::Parse((Get-Content -LiteralPath $f -Raw).Trim()) }
    function Invoke-Failure($reason) { $script:AutoFailureRecorded = $false; Register-AutoPatchFailure $reason }

    $Auto = $false
    Invoke-Failure 'boom'
    Assert (-not (Test-Path $failFile)) 'manual (non-auto) runs record nothing'

    $Auto = $true
    Invoke-Failure 'Another Claude RTL patch run is already in progress. Wait for it to finish, then try again.'
    Assert (-not (Test-Path $failFile)) 'a busy install mutex is not counted as a failure'

    Invoke-Failure 'Re-signing cowork-svc.exe failed: UnknownError'
    $r = Read-Fail
    Assert ($r.count -eq 1 -and $r.version -eq '5.11492.5.0') 'first failure: count 1 for the installed version'
    Assert ($null -eq $r.pausedUntil -and -not (Test-Path $pdThrottle)) 'first failure: no pause written (normal 90 s throttle)'

    Register-AutoPatchFailure 'second call in the same run'
    Assert ((Read-Fail).count -eq 1) 'a second call in the same run is not counted again'

    Invoke-Failure 'again'
    $r = Read-Fail
    $pd = Read-Time $pdThrottle
    Assert ($r.count -eq 2) 'second failure: count 2'
    Assert ($pd -gt (Get-Date).AddMinutes(55) -and $pd -lt (Get-Date).AddMinutes(65)) 'second failure: ProgramData last-action.txt set ~1h ahead'
    Assert ((Read-Time $userThrottle) -gt (Get-Date).AddMinutes(55)) 'second failure: per-user last-action.txt (unelevated watcher) paused too'

    Invoke-Failure 'again'; Invoke-Failure 'again'
    $r = Read-Fail
    Assert ($r.count -eq 4 -and (Read-Time $pdThrottle) -gt (Get-Date).AddHours(23)) 'fourth failure: count 4, paused ~24h'

    $script:FakeClaudeDir = 'C:\Program Files\WindowsApps\Claude_5.12000.0.0_x64__pzs8sxrjxfjjc'
    Invoke-Failure 'new version'
    Assert ((Read-Fail).count -eq 1 -and (Read-Fail).version -eq '5.12000.0.0') 'a different Claude version restarts the count'

    Invoke-Failure ('x' * 1000)
    Assert ((Read-Fail).lastError.Length -eq 300) 'lastError is capped at 300 chars'

    (Get-Date).AddHours(10).ToString('o') | Set-Content $pdThrottle -Encoding UTF8
    (Get-Date).AddHours(10).ToString('o') | Set-Content $userThrottle -Encoding UTF8
    Clear-AutoPatchFailure
    Assert (-not (Test-Path $failFile)) 'success clears the failure record'
    Assert ((Read-Time $pdThrottle) -le (Get-Date) -and (Read-Time $userThrottle) -le (Get-Date)) 'success lifts a future pause in both throttle files'

    # --- the watcher's own Invoke-AutoPatch honours a future last-action.txt --------
    Write-Host "`nWatcher compatibility"
    function Test-WatcherThrottle([string]$watcherText, [string]$label) {
        $wAst = [System.Management.Automation.Language.Parser]::ParseInput($watcherText, [ref]$null, [ref]$null)
        $fn = $wAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-AutoPatch' }, $true)
        if (-not $fn) { Assert $false "${label}: Invoke-AutoPatch found"; return }
        . ([ScriptBlock]::Create($fn.Extent.Text))
        $script:WLog = @(); $script:PinnedCalled = $false
        function Write-WLog($m) { $script:WLog += $m }
        function Show-Toast($a, $b) { }
        function Get-PinnedRsa { $script:PinnedCalled = $true; return $null }
        $lastActionFile = Join-Path $tmpRoot 'watcher-last-action.txt'

        $future = (Get-Date).AddHours(6).ToString('o')
        $future | Set-Content $lastActionFile -Encoding UTF8
        Invoke-AutoPatch -newVer '9.9.9.9' -exePath 'C:\x\claude.exe'
        Assert (-not $script:PinnedCalled -and @($script:WLog | Where-Object { $_ -like 'Throttled*' }).Count -eq 1) "${label}: future last-action.txt -> throttled, nothing downloaded or killed"
        Assert ((Get-Content $lastActionFile -Raw).Trim() -eq $future) "${label}: the pause is not overwritten by a throttled run"

        $script:WLog = @(); $script:PinnedCalled = $false
        (Get-Date).AddHours(-2).ToString('o') | Set-Content $lastActionFile -Encoding UTF8
        Invoke-AutoPatch -newVer '9.9.9.9' -exePath 'C:\x\claude.exe'
        Assert ($script:PinnedCalled) "${label}: control -- an old last-action.txt does proceed"
    }
    $pt = [IO.File]::ReadAllText($patchPath)
    $regIdx = $pt.IndexOf('Register-AutoPatchFailure $ErrorMessage')
    $rbIdx  = $pt.IndexOf('Restore-Patch -IsRollback', [Math]::Max(0, $regIdx))
    Assert ($regIdx -gt 0 -and $rbIdx -gt $regIdx -and ($rbIdx - $regIdx) -lt 400) 'failure is recorded right before the rollback relaunches Claude'
    Assert ($pt -match '(?s)Install-Patch\s*\r?\n\s*\} catch \{.*?Register-AutoPatchFailure') 'auto-mode catch records pre-transaction failures'
    Assert ($pt -match '(?s)Patch state recorded at.*?Clear-AutoPatchFailure') 'a recorded patch state clears the failure record'

    $wm = [regex]::Match([IO.File]::ReadAllText($patchPath), "(?s)\`$watcherBody = @'\r?\n(.*?)\r?\n'@")
    Assert $wm.Success 'watcher body found in patch.ps1'
    if ($wm.Success) { Test-WatcherThrottle $wm.Groups[1].Value 'watcher in patch.ps1' }
    $installed = Join-Path $env:ProgramData 'ClaudeRtlPatch\watcher.ps1'
    if ($savedLocal -and (Test-Path -LiteralPath $installed)) {
        Test-WatcherThrottle ([IO.File]::ReadAllText($installed)) 'installed watcher.ps1'
    } else {
        Write-Host "  [SKIP] no installed watcher.ps1"
    }
} finally {
    $global:RtlStateDir = $savedStateDir; $env:LOCALAPPDATA = $savedLocal
    Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# --- QuickEdit off in auto mode ----------------------------------------------------
Write-Host "`nAuto-mode console"
$autoBlock = [regex]::Match([IO.File]::ReadAllText($patchPath), '(?s)\nif \(\$Auto\) \{(.*?)\n\} else \{').Groups[1].Value
$offIdx  = $autoBlock.IndexOf('Set-ConsoleQuickEdit $false')
$hostIdx = $autoBlock.IndexOf('Write-Host')
$restIdx = $autoBlock.IndexOf('Set-ConsoleQuickEdit $true $savedConsoleMode')
$readIdx = $autoBlock.IndexOf('Read-Host')
Assert ($offIdx -ge 0 -and $offIdx -lt $hostIdx) 'QuickEdit is turned off before the first console write'
Assert ($restIdx -gt $offIdx -and $restIdx -lt $readIdx) "the user's console mode is restored before the final prompt"
Import-PatchFunction 'Set-ConsoleQuickEdit'
$qe = $null; $threw = $false
try { $qe = Set-ConsoleQuickEdit $false } catch { $threw = $true }
Assert (-not $threw) 'Set-ConsoleQuickEdit never throws (here: no interactive console)'
if ($null -ne $qe) { $null = Set-ConsoleQuickEdit $true $qe }

# --- -Rtl option and the interactive menu --------------------------------------------
Write-Host "`n-Rtl option and menu"
$menuRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl-menu-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $menuRoot
$savedStateDir = $global:RtlStateDir
try {
    $global:RtlStateDir = $menuRoot
    $script:RtlFile = Join-Path $menuRoot 'rtl.txt'
    $script:CustomFontStageKey = 'HKCU:\Software\ClaudeRtlPatch-test-does-not-exist'
    $script:HebrewUiFile = Join-Path $menuRoot 'hebrew-ui.txt'
    $script:ClaudeCodeHebrewFile = Join-Path $menuRoot 'claude-code-hebrew.txt'
    foreach ($n in 'ConvertTo-OnOff', 'Get-RtlConfig', 'Save-RtlConfig', 'Resolve-Rtl',
                   'ConvertTo-HebrewUiState', 'Get-HebrewUiConfig', 'Save-HebrewUiConfig', 'Resolve-HebrewUi', 'Set-HebrewUiMenu',
                   'Get-ClaudeCodeHebrewConfig', 'Save-ClaudeCodeHebrewConfig', 'Resolve-ClaudeCodeHebrew',
                   'Get-MenuSettingsKey', 'Write-MenuSetting', 'Wait-MenuEnter', 'Show-Menu') { Import-PatchFunction $n }
    function Write-Log { }
    function Write-Warn { }
    function Write-Success { }

    Assert ((Get-HebrewUiConfig) -eq 'off') 'Hebrew interface is off by default'
    $script:HebrewUi = 'Menu'
    Assert ((Resolve-HebrewUi) -eq 'menu' -and (Get-HebrewUiConfig) -eq 'menu') '-HebrewUi menu is applied and persisted'
    $script:HebrewUi = 'on'
    Assert ((Resolve-HebrewUi) -eq 'auto') "-HebrewUi on means auto"
    $script:HebrewUi = 'maybe'
    Assert ((Resolve-HebrewUi) -eq 'auto') 'an unknown -HebrewUi value keeps the saved choice'
    $script:HebrewUi = $null
    Save-HebrewUiConfig 'off'

    Assert ((Get-RtlConfig) -eq 'on') 'RTL text fix is on by default'
    $script:Rtl = 'OFF'
    Assert ((Resolve-Rtl) -eq 'off' -and (Get-RtlConfig) -eq 'off') '-Rtl off is applied and persisted'
    $script:Rtl = 'maybe'
    Assert ((Resolve-Rtl) -eq 'off') 'an unknown -Rtl value keeps the saved choice'
    $script:Rtl = $null
    Assert ((Resolve-Rtl) -eq 'off') 'no -Rtl: the saved choice is used'
    Save-RtlConfig 'on'

    Assert ((Get-ClaudeCodeHebrewConfig) -eq 'off') 'Claude Code in Hebrew is off by default'
    $script:ClaudeCodeHebrew = 'yes'
    Assert ((Resolve-ClaudeCodeHebrew) -eq 'on' -and (Get-ClaudeCodeHebrewConfig) -eq 'on') '-ClaudeCodeHebrew yes is applied and persisted'
    $script:ClaudeCodeHebrew = $null
    Save-ClaudeCodeHebrewConfig 'off'

    # Menu: render, switch A and D, then exit. Every external effect is mocked.
    $script:Fp = 'off'
    function Get-MenuPatchStatus { @{ Text = 'Claude 1.0 -- not patched.'; Color = 'Yellow' } }
    function Get-CustomFontConfig { @{ Name = ''; Scope = '' } }
    function Get-ForceEnLocaleConfig { 'off' }
    function Get-BrowserFpConfig { $script:Fp }
    function Save-BrowserFpConfig($s) { $script:Fp = $s }
    function Get-ScheduledTask { [CmdletBinding()] param($TaskName) }
    function Clear-Host { }
    function Write-Host { $script:MenuOut += , ($args -join ' ') }
    function Install-Patch { $script:Installed = $true }
    $script:Answers = [System.Collections.Queue]::new(@('a', 'D', 'e', '1', '', 'f', 'zz', '0'))
    function Read-Host { $script:Answers.Dequeue() }
    $script:MenuOut = @(); $script:Installed = $false
    Show-Menu
    Remove-Item function:Write-Host
    Assert ((Get-RtlConfig) -eq 'off') "menu: 'a' switches the RTL text fix off"
    Assert ($script:Fp -eq 'on') "menu: 'D' switches the fingerprint fix on"
    Assert ((Get-HebrewUiConfig) -eq 'auto') "menu: 'E' then 1 switches the Hebrew interface to auto"
    Assert (@($script:MenuOut | Where-Object { $_ -like '*Hebrew interface (official)*' }).Count -ge 1) 'menu: lists the Hebrew interface option'
    Assert ((Get-ClaudeCodeHebrewConfig) -eq 'on') "menu: 'F' switches Claude Code in Hebrew on"
    Assert (@($script:MenuOut | Where-Object { $_ -like '*Claude Code answers in Hebrew*' }).Count -ge 1) 'menu: lists the Claude Code option'
    Assert (-not $script:Installed) 'menu: exits on 0 without applying anything'
    Assert (@($script:MenuOut | Where-Object { $_ -like '*Settings changed*' }).Count -ge 1) 'menu: says when settings changed'
    Assert ($script:Answers.Count -eq 0) 'menu: unknown input just redraws'
} finally {
    $global:RtlStateDir = $savedStateDir
    Remove-Item -LiteralPath $menuRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# --- Claude Code in Hebrew: install, run the installed hook, remove -------------------
Write-Host "`nClaude Code in Hebrew (end to end)"
$ccRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl-cc-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path (Join-Path $ccRoot 'state') -Force
$savedStateDir = $global:RtlStateDir
try {
    foreach ($v in 'CLAUDE_CODE_HEBREW_HELPER', 'CLAUDE_CODE_HEBREW_FILES') {
        $asg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $n.Left.Extent.Text -eq "`$$v" }, $true)
        . ([ScriptBlock]::Create($asg.Extent.Text))
    }
    foreach ($n in 'Sync-ClaudeCodeHebrew', 'Get-ClaudeCodeConfigDir') { Import-PatchFunction $n }
    $global:RtlStateDir = Join-Path $ccRoot 'state'
    $script:ClaudeCodeHebrewManifest = Join-Path $global:RtlStateDir 'claude-code-hebrew.json'
    $ccDir = Join-Path $ccRoot '.claude'
    function Get-ClaudeCodeConfigDir { $ccDir }
    function Protect-RtlStateDir { $true }
    $script:NodeExe = (Get-Command node.exe -ErrorAction Stop).Source
    $script:CcOut = @()
    function Write-Success($m) { $script:CcOut += $m }
    function Write-Warn($m)    { $script:CcOut += "WARN $m" }

    Assert (-not (Sync-ClaudeCodeHebrew 'off')) 'off with nothing installed: does nothing'
    Assert (Sync-ClaudeCodeHebrew 'on') "installs ($($script:CcOut -join ' | '))"
    $settings = [IO.File]::ReadAllText((Join-Path $ccDir 'settings.json')) | ConvertFrom-Json
    $stopCmd = $settings.hooks.Stop[0].hooks[0].command
    Assert ($stopCmd -eq ('"' + $script:NodeExe.Replace('\', '/') + '" "' + (Join-Path $ccDir 'hooks\claude-rtl-hebrew.cjs').Replace('\', '/') + '" stop')) "registers the Stop hook ($stopCmd)"
    Assert ((Get-ChildItem -LiteralPath $global:RtlStateDir -Directory -Filter 'work-*').Count -eq 0) 'leaves no work folder behind'

    # Run each installed command line exactly as settings.json has it, through
    # cmd.exe the way Node runs a shell command (cmd /d /s /c "..."). Read from
    # the file, since PowerShell 5.1 mangles quotes passed to a native program.
    $hookFile = Join-Path $ccDir 'hooks\claude-rtl-hebrew.cjs'
    $runner = Join-Path $ccRoot 'run-hook.cjs'
    [IO.File]::WriteAllText($runner, @'
const fs = require('fs'), { execSync } = require('child_process');
const [settingsFile, event, inputFile] = process.argv.slice(2);
const cmd = JSON.parse(fs.readFileSync(settingsFile, 'utf8')).hooks[event][0].hooks[0].command;
process.stdout.write(execSync(cmd, { input: fs.readFileSync(inputFile), shell: 'cmd.exe' }));
'@)
    function Invoke-InstalledHook([string]$HookEvent, [string]$Json) {
        $inFile = Join-Path $ccRoot 'in.json'
        [IO.File]::WriteAllText($inFile, $Json)
        return ((& $script:NodeExe $runner (Join-Path $ccDir 'settings.json') $HookEvent $inFile) -join '')
    }
    $english = '{"last_assistant_message":"Now I am checking the configuration file and the hooks to see what is going on."}'
    $out = Invoke-InstalledHook 'Stop' $english
    Assert ($out -like '{"decision":"block"*' -and $out -notmatch '[^\x00-\x7F]') 'installed hook blocks an English final answer (ASCII JSON)'
    $hebrew = '{"last_assistant_message":"\u05e1\u05d9\u05d9\u05de\u05ea\u05d9 \u05dc\u05d1\u05d3\u05d5\u05e7."}'
    $out = Invoke-InstalledHook 'Stop' $hebrew
    Assert (-not $out) 'installed hook lets a Hebrew final answer through'
    $out = Invoke-InstalledHook 'SessionStart' '{"source":"compact"}'
    Assert ($out -like '*"hookEventName":"SessionStart"*') 'installed hook adds the reminder at session start'

    Assert (Sync-ClaudeCodeHebrew 'off') 'removes'
    Assert (-not (Test-Path -LiteralPath $hookFile) -and -not (Test-Path -LiteralPath (Join-Path $ccDir 'settings.json'))) 'nothing of it is left'
} finally {
    $global:RtlStateDir = $savedStateDir
    Remove-Item -LiteralPath $ccRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "`n$failures check(s) failed." -ForegroundColor Red; exit 1 }
Write-Host "`nAll patch helper checks passed." -ForegroundColor Green
