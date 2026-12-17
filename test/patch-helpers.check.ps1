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

foreach ($n in 'Get-PeSecurityDirOffset', 'Find-Bytes', 'Select-ClaudePackage', 'Wait-Until', 'Wait-FileUnlock', 'Test-FileLock', 'Stop-ClaudeServices', 'Remove-StaleRtlCerts',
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

# --- Wait-Until / Wait-FileUnlock ------------------------------------------------
Write-Host "`nWait-Until"
$script:Polls = 0
Assert (Wait-Until -TimeoutSeconds 5 -Condition { $script:Polls++; $script:Polls -ge 3 }) 'returns $true once the condition holds'
Assert ($script:Polls -eq 3) 'stops polling right away'
Assert (-not (Wait-Until -TimeoutSeconds 0.3 -Condition { $false })) 'returns $false on timeout'
$lockFile = [IO.Path]::GetTempFileName()
$hold = [IO.File]::Open($lockFile, 'Open', 'ReadWrite', 'None')
$threw = $false
try { Wait-FileUnlock -Path $lockFile -TimeoutSeconds 1 } catch { $threw = $_.Exception.Message -like '*still locked after 1s*' }
Assert $threw 'Wait-FileUnlock throws while the file stays locked'
$hold.Close()
$threw = $false
try { Wait-FileUnlock -Path $lockFile -TimeoutSeconds 1 } catch { $threw = $true }
Assert (-not $threw) 'Wait-FileUnlock returns once the file is free'
Remove-Item -LiteralPath $lockFile -Force

# --- Stop-ClaudeServices CLI filter ---------------------------------------------
Write-Host "`nStop-ClaudeServices"
$desktop = 'C:\Program Files\WindowsApps\Claude_5.11492.5.0_x64__pzs8sxrjxfjjc\app\claude.exe'
$appCli  = 'C:\Users\u\AppData\Local\Claude-Data\claude_pzs8sxrjxfjjc\claude-code\2.1.325\abc\claude.exe'
$roamCli = 'C:\Users\u\AppData\Roaming\Claude\claude-code\2.1.0\claude.exe'
$local   = 'C:\Users\u\.local\bin\claude.exe'
$script:FakeProcs = @(
    [pscustomobject]@{ Path = $desktop; Id = 11 }, [pscustomobject]@{ Path = $appCli },
    [pscustomobject]@{ Path = $roamCli }, [pscustomobject]@{ Path = $local },
    [pscustomobject]@{ Path = $null })
$script:Stopped = @()
function Get-WmiObject { param($Class) }
$script:Slept = 0
$script:LingerPolls = 3
function Start-Sleep { param($Seconds, $Milliseconds) $script:Slept += 1000 * $Seconds + $Milliseconds }
function Get-Process {
    [CmdletBinding()] param($Name, $Id)
    if ($Id) {
        if ($script:LingerPolls-- -gt 0) { return [pscustomobject]@{ Name = 'claude'; Id = 11 } }
        return @()
    }
    if ($Name -eq 'claude') { return $script:FakeProcs }
    return @()
}
function Stop-Process {
    [CmdletBinding()] param([Parameter(ValueFromPipeline)]$InputObject, [switch]$Force, $Name)
    process { if ($InputObject) { $script:Stopped += , $InputObject.Path } }
}
$script:Logged = @()
Stop-ClaudeServices
Assert ($script:Slept -eq 300) "waits only until the killed processes are gone (slept: $($script:Slept) ms)"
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
    Assert ($pt -match '(?s)\{ \$null = Install-Patch \}\s*\r?\n\s*\} catch \{.*?Register-AutoPatchFailure \$_\.Exception\.Message') 'auto-mode catch records pre-transaction failures'
    Assert ($pt -match '(?s)Patch state recorded at.*?Clear-AutoPatchFailure') 'a recorded patch state clears the failure record'

    # --- the watcher closes Claude only right after it starts ----------------------
    function Test-WatcherFreshStart([string]$watcherText) {
        $wAst = [System.Management.Automation.Language.Parser]::ParseInput($watcherText, [ref]$null, [ref]$null)
        foreach ($name in 'Get-ClaudeUptime', 'Test-AndPatch') {
            $fn = $wAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
            if (-not $fn) { Assert $false "watcher: $name found"; return }
            . ([ScriptBlock]::Create($fn.Extent.Text))
        }
        $limit = [regex]::Match($watcherText, '(?m)^\$freshStartSeconds = (\d+)')
        Assert ($limit.Success -and [int]$limit.Groups[1].Value -eq 60) 'watcher: a Claude open for over 60 s is not closed'
        $freshStartSeconds = 60
        $newExe = 'C:\Program Files\WindowsApps\Claude_2.0.0.0_x64__pzs8sxrjxfjjc\app\claude.exe'
        $oldExe = 'C:\Program Files\WindowsApps\Claude_1.0.0.0_x64__pzs8sxrjxfjjc\app\claude.exe'
        function Get-VerFromPath($p) { if ($p -like '*Claude_2.0*') { [Version]'2.0' } else { [Version]'1.0' } }
        function Get-PatchedVer { [Version]'1.0' }
        function Write-WLog($m) { $script:WLog += $m }
        function Invoke-AutoPatch($newVer, $exePath) { $script:Patched++ }
        function Invoke-UpdateNotice($newVer, $exePath) { $script:Noticed++ }
        function Get-Process { [CmdletBinding()] param($Name) $script:FakeProcs }
        function Proc($path, $ageSeconds) {
            [pscustomobject]@{ Path = $path; StartTime = $(if ($null -ne $ageSeconds) { (Get-Date).AddSeconds(-$ageSeconds) } else { $null }) }
        }
        function Run([object[]]$procs, [string]$exe = $newExe) {
            $script:FakeProcs = $procs; $script:Patched = 0; $script:Noticed = 0; $script:WLog = @(); $deferredVersions = @{}
            Test-AndPatch $exe
            return $script:Patched
        }
        Assert ((Run @((Proc $newExe 10), (Proc $newExe 2))) -eq 1 -and $script:Noticed -eq 0) 'watcher: Claude started 10 s ago -> re-patched, no notice'
        Assert ((Run @((Proc $newExe 600), (Proc $newExe 2))) -eq 0) 'watcher: a helper started now under a Claude open 10 min -> not closed'
        Assert (@($script:WLog | Where-Object { $_ -like '*not closing it*' }).Count -eq 1) 'watcher: ... and says so in the log'
        Assert ($script:Noticed -eq 1) 'watcher: ... and tells the user (window or notification)'
        $script:FakeProcs = @((Proc $newExe 600)); $script:WLog = @(); $script:Noticed = 0; $deferredVersions = @{}
        Test-AndPatch $newExe; Test-AndPatch $newExe; Test-AndPatch $newExe
        Assert (@($script:WLog).Count -eq 1 -and $script:Noticed -eq 1) 'watcher: a deferred version is logged and announced once, not on every helper process'
        Assert ((Run @((Proc $oldExe 600), (Proc $newExe 5))) -eq 1) "watcher: an old version's process does not count toward the new one's age"
        Assert ((Run @((Proc $newExe $null))) -eq 1) 'watcher: no readable start time -> re-patched as before'
        Assert ((Run @((Proc $oldExe 5)) $oldExe) -eq 0) 'watcher: the patched version is left alone'
    }

    # --- the notice for a Claude in use: once per version, no throttle ---------------
    function Test-WatcherNotice([string]$watcherText) {
        $wAst = [System.Management.Automation.Language.Parser]::ParseInput($watcherText, [ref]$null, [ref]$null)
        foreach ($name in 'Invoke-UpdateNotice', 'Invoke-AutoPatch') {
            $fn = $wAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true)
            if (-not $fn) { Assert $false "notice: $name found"; return }
            . ([ScriptBlock]::Create($fn.Extent.Text))
        }
        $lastActionFile = Join-Path $tmpRoot 'notice-last-action.txt'
        $noticeFile = Join-Path $tmpRoot 'update-notice.txt'
        Remove-Item $noticeFile -ErrorAction SilentlyContinue
        $script:Shown = 0
        function Invoke-AutoPatch($newVer, $exePath, [switch]$NoticeOnly) { if ($NoticeOnly) { $script:Shown++ } else { $script:Shown += 100 } }
        function Show-Toast($a, $b) { $script:Shown++ }
        Invoke-UpdateNotice -newVer ([Version]'2.0') -exePath 'C:\x\claude.exe'
        Assert ($script:Shown -eq 1) 'notice: the first time, one window or notification and never a re-patch'
        Invoke-UpdateNotice -newVer ([Version]'2.0') -exePath 'C:\x\claude.exe'
        Assert ($script:Shown -eq 1 -and (Get-Content $noticeFile -Raw).Trim() -eq '2.0') 'notice: not again for the same version (kept on disk, survives a watcher restart)'
        Invoke-UpdateNotice -newVer ([Version]'2.1') -exePath 'C:\x\claude.exe'
        Assert ($script:Shown -eq 2) 'notice: a newer version is announced again'

        # The real Invoke-AutoPatch: a notice must not start the 90 s throttle.
        $fn = $wAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-AutoPatch' }, $true)
        . ([ScriptBlock]::Create($fn.Extent.Text))
        function Write-WLog($m) { }
        function Get-PinnedRsa { $script:PinnedCalled = $true; return $null }
        $old = (Get-Date).AddHours(-2).ToString('o')
        $old | Set-Content $lastActionFile -Encoding UTF8
        $script:PinnedCalled = $false
        Invoke-AutoPatch -newVer '2.0' -exePath 'C:\x\claude.exe' -NoticeOnly
        Assert ($script:PinnedCalled -and (Get-Content $lastActionFile -Raw).Trim() -eq $old) 'notice: verifies the download like a re-patch but leaves last-action.txt alone'
        $body = $fn.Extent.Text
        $noticeBlock = [regex]::Match($body, '(?s)if \(\$NoticeOnly\) \{.*?\breturn\b').Value
        Assert ($noticeBlock -and $noticeBlock -notmatch 'Stop-Process' -and $noticeBlock -match 'CLAUDE_RTL_UPDATE_NOTICE' -and $noticeBlock -notmatch 'CLAUDE_RTL_AUTO') 'notice: closes nothing and opens the window, not an automatic re-apply'
        Assert ($body.IndexOf('if ($NoticeOnly) {') -lt $body.IndexOf('Stop-Process')) 'notice: returns before the code that ends Claude'
    }

    $wm = [regex]::Match([IO.File]::ReadAllText($patchPath), "(?s)\`$watcherBody = @'\r?\n(.*?)\r?\n'@")
    Assert $wm.Success 'watcher body found in patch.ps1'
    if ($wm.Success) { Test-WatcherThrottle $wm.Groups[1].Value 'watcher in patch.ps1'; Test-WatcherFreshStart $wm.Groups[1].Value; Test-WatcherNotice $wm.Groups[1].Value }

    # --- a window the watcher opened never re-registers, stops or removes its task --
    foreach ($n in 'Install-AutoUpdateTask', 'Uninstall-AutoUpdateTask') { Import-PatchFunction $n }
    & {
        # Mocks live in this child scope only.
        $script:UpdateNotice = '2.0'; $script:TaskCalls = @()
        function Save-WatcherScript { param([switch]$OnlyIfChanged) $script:TaskCalls += "save:$OnlyIfChanged" }
        function Save-TrustedPubkey { $script:TaskCalls += 'pin' }
        function Register-ScheduledTask { $script:TaskCalls += 'register' }
        function Start-ScheduledTask { $script:TaskCalls += 'start' }
        function Stop-ScheduledTask { $script:TaskCalls += 'stop' }
        function Unregister-ScheduledTask { $script:TaskCalls += 'unregister' }
        function Get-ScheduledTask { [pscustomobject]@{ TaskName = 'x' } }
        Install-AutoUpdateTask; Uninstall-AutoUpdateTask
        Assert (($script:TaskCalls -join ',') -eq 'save:True') 'notice window: only refreshes watcher.ps1, never registers, stops or removes the task'
        $script:UpdateNotice = $null
    }
    $gui = [IO.File]::ReadAllText($patchPath)
    Assert ($gui -match 'if \(\$sync\.Notice\) \{ \$win\.ShowActivated = \$false \}') 'notice window: opens without taking the focus'
    Assert ($gui -match 'AutoSwitch\.IsEnabled = [^\r\n]*-not \$sync\.Notice' -and $gui -match 'RemoveBtn\.IsEnabled = [^\r\n]*-not \$sync\.Notice') 'notice window: the auto switch and Remove are disabled'
    Assert ([IO.File]::ReadAllText($patchPath) -match '(?s)if \(\$script:UpdateNotice\) \{\s*\$null = Show-PatcherGui\s*\[Environment\]::Exit\(0\)') 'notice window: no window -> exits, never a hidden text menu'

    $taskFn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Install-AutoUpdateTask' }, $true)
    Assert ($taskFn -and $taskFn.Extent.Text -match '\$trigger\.Repetition = \(New-ScheduledTaskTrigger -Once -At \(Get-Date\) `\s*-RepetitionInterval \(New-TimeSpan -Minutes 15\)\)\.Repetition') 'task: the logon trigger repeats every 15 min'
    Assert ($taskFn -and $taskFn.Extent.Text -match '-MultipleInstances IgnoreNew') 'task: a repeat while the watcher runs starts nothing'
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
$autoBlock = [regex]::Match([IO.File]::ReadAllText($patchPath), '(?s)\nif \(\$Auto -and -not \$GuiPreview\) \{(.*?)\n\} elseif \(').Groups[1].Value
$offIdx  = $autoBlock.IndexOf('Set-ConsoleQuickEdit $false')
$hostIdx = $autoBlock.IndexOf('Show-PatcherGui')
$restIdx = $autoBlock.IndexOf('Set-ConsoleQuickEdit $true $savedConsoleMode')
$readIdx = $autoBlock.IndexOf('Read-Host')
Assert ($offIdx -ge 0 -and $offIdx -lt $hostIdx) 'QuickEdit is turned off before anything runs or is printed'
Assert ($restIdx -gt $offIdx -and $restIdx -lt $readIdx) "the user's console mode is restored before the final prompt"
Assert ($autoBlock -match '(?s)Show-PatcherGui -AutoApply.*if \(-not \$script:AutoRepatchRan\) \{ \$null = Invoke-AutoRepatch \}') 'auto mode opens the window, and falls back to one run in the console'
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
    $script:AssistLanguageFile = Join-Path $menuRoot 'assist-language.txt'
    foreach ($n in 'ConvertTo-AssistLanguage', 'Get-AssistLanguageConfig', 'Save-AssistLanguageConfig', 'Get-AssistLanguage', 'Resolve-AssistLanguage',
                   'ConvertTo-OnOff', 'Get-RtlConfig', 'Save-RtlConfig', 'Resolve-Rtl',
                   'ConvertTo-HebrewUiState', 'Get-HebrewUiConfig', 'Get-HebrewUiApplyId', 'Save-HebrewUiConfig', 'Resolve-HebrewUi', 'Set-HebrewUiMenu',
                   'Get-ClaudeCodeHebrewConfig', 'Save-ClaudeCodeHebrewConfig', 'Resolve-ClaudeCodeHebrew',
                   'Get-MenuSettingsKey', 'Write-MenuSetting', 'Wait-MenuEnter', 'Show-Menu') { Import-PatchFunction $n }
    function Write-Log { }
    function Write-Warn { }
    function Write-Success { }

    Assert ((Get-HebrewUiConfig) -eq 'off') 'Hebrew interface is off by default'
    $script:HebrewUi = 'Menu'
    Assert ((Resolve-HebrewUi) -eq 'menu' -and (Get-HebrewUiConfig) -eq 'menu') '-HebrewUi menu is applied and persisted'
    $script:HebrewUi = 'on'
    Assert ((Get-HebrewUiApplyId) -eq '1') 'Hebrew interface: no activation ID until it is switched on'
    Assert ((Resolve-HebrewUi) -eq 'auto') "-HebrewUi on means auto"
    $firstId = Get-HebrewUiApplyId
    Save-HebrewUiConfig 'auto'
    Assert ($firstId -ne '1' -and (Get-HebrewUiApplyId) -eq $firstId) 'Hebrew interface: saving auto again keeps the activation ID'
    Save-HebrewUiConfig 'off'; Start-Sleep -Milliseconds 30; Save-HebrewUiConfig 'auto'
    Assert ((Get-HebrewUiApplyId) -ne $firstId) 'Hebrew interface: off and on again is a new activation'
    $script:HebrewUi = 'maybe'
    Assert ((Resolve-HebrewUi) -eq 'auto') 'an unknown -HebrewUi value keeps the saved choice'
    $script:HebrewUi = $null

    # Language of E and F: auto follows the window (Get-BannerLanguage), or a choice.
    $script:Banner = 'he'
    function Get-BannerLanguage { $script:Banner }
    Assert ((Get-AssistLanguageConfig) -eq 'auto' -and (Get-AssistLanguage) -eq 'he') 'language of E/F: auto, Hebrew by default'
    $script:Banner = 'en'
    Assert ((Get-AssistLanguage) -eq 'he') 'language of E/F: an English window still means Hebrew'
    $script:Banner = 'ar'
    Assert ((Get-AssistLanguage) -eq 'ar') 'language of E/F: an Arabic window means Arabic'
    $idBefore = Get-HebrewUiApplyId
    Start-Sleep -Milliseconds 30
    Assert ((Resolve-AssistLanguage -Apply) -eq 'ar') 'language of E/F: applied as Arabic'
    Assert ((Get-HebrewUiApplyId) -ne $idBefore) 'language of E/F: a new language switches the auto interface once more'
    $idAr = Get-HebrewUiApplyId
    $null = Resolve-AssistLanguage -Apply
    Assert ((Get-HebrewUiApplyId) -eq $idAr) 'language of E/F: the same language again keeps the activation ID'
    $script:AssistLanguage = 'HE'
    Assert ((Resolve-AssistLanguage) -eq 'he' -and (Get-AssistLanguageConfig) -eq 'he') '-AssistLanguage he wins over an Arabic window and is persisted'
    $script:AssistLanguage = 'klingon'
    Assert ((Resolve-AssistLanguage) -eq 'he') 'an unknown -AssistLanguage value keeps the saved choice'
    $script:AssistLanguage = 'auto'
    Assert ((Resolve-AssistLanguage) -eq 'ar') '-AssistLanguage auto follows the window again'
    $script:AssistLanguage = $null
    $script:Banner = 'he'
    Remove-Item function:Get-BannerLanguage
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
    function Get-AssistLanguage { 'he' }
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

# --- Patcher window: text, XAML and the main-thread side (no window is opened) -------
Write-Host "`nPatcher window"
function Import-PatchVariable([string]$name) {
    $a = $ast.Find({ param($n)
        $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq "`$$name" }, $true)
    if (-not $a) { throw "Assignment to `$$name not found in patch.ps1" }
    . ([ScriptBlock]::Create($a.Extent.Text))
    Set-Variable -Name $name -Scope Script -Value (Get-Variable -Name $name).Value
}
foreach ($v in 'PATCHER_GUI_FONT', 'PATCHER_GUI_STRINGS', 'PATCHER_GUI_LOG_HE', 'PATCHER_GUI_XAML', 'PatcherGuiScript') { Import-PatchVariable $v }
foreach ($n in 'Expand-GuiFont', 'Get-GuiStrings', 'Get-GuiLogHebrew', 'Set-GuiSetting', 'Enable-GuiOutputMirror', 'Disable-GuiOutputMirror', 'Request-GuiConfirm',
               'ConvertTo-ForceEnLocaleState', 'Get-ForceEnLocaleConfig', 'Save-ForceEnLocaleConfig',
               'Get-CustomFontConfig', 'Save-CustomFontConfig', 'Get-BrowserFpConfig', 'Save-BrowserFpConfig') { Import-PatchFunction $n }

$strings = Get-GuiStrings
$enKeys = @($strings.en.PSObject.Properties.Name | Sort-Object)
$heKeys = @($strings.he.PSObject.Properties.Name | Sort-Object)
$arKeys = @($strings.ar.PSObject.Properties.Name | Sort-Object)
Assert ($enKeys.Count -gt 40 -and (($enKeys -join ',') -eq ($heKeys -join ',')) -and (($enKeys -join ',') -eq ($arKeys -join ','))) "strings: English, Hebrew and Arabic have the same $($enKeys.Count) keys"
Assert ($strings.he.apply -match '[\u0590-\u05FF]') 'strings: the Hebrew text is decoded from its \u escapes'
Assert ($strings.ar.apply -match '[\u0600-\u06FF]') 'strings: the Arabic text is decoded from its \u escapes'

# Welcome banner language: the chosen window language, else Hebrew (Arabic only on Arabic Windows).
foreach ($n in 'Get-GuiLanguage', 'Get-BannerLanguage') { Import-PatchFunction $n }
$savedPrefKey = $script:GuiPrefKey; $savedGuiLang = $script:GuiLanguage
$script:GuiPrefKey = 'HKCU:\Software\ClaudeRtlPatchCheck-' + [guid]::NewGuid().ToString('N')
$script:GuiLanguage = $null
$noChoice = if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'ar') { 'ar' } else { 'he' }
Assert ((Get-BannerLanguage) -eq $noChoice) "banner: with no window language chosen it is '$noChoice'"
$script:GuiLanguage = 'en'; Assert ((Get-BannerLanguage) -eq 'en') 'banner: follows a chosen English window'
$script:GuiLanguage = 'ar'; Assert ((Get-BannerLanguage) -eq 'ar') 'banner: follows a chosen Arabic window'
$script:GuiLanguage = 'he'; Assert ((Get-BannerLanguage) -eq 'he') 'banner: follows a chosen Hebrew window'
$script:GuiPrefKey = $savedPrefKey; $script:GuiLanguage = $savedGuiLang
$guiCode = $PatcherGuiScript.ToString()
$used = @([regex]::Matches($guiCode, "\bT '([A-Za-z]+)'") | ForEach-Object { $_.Groups[1].Value }) +
        @([regex]::Matches($guiCode, "= '([a-z][A-Za-z]+)'") | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -cmatch '[A-Z]' }) +
        @([regex]::Matches($guiCode, "@\('[^']*', '([A-Za-z]+)'\)") | ForEach-Object { $_.Groups[1].Value }) +
        @([regex]::Matches((Get-Content -Raw $patchPath), "Request-GuiConfirm '([A-Za-z]+)'") | ForEach-Object { 'ask' + $_.Groups[1].Value })
$missing = @($used | Sort-Object -Unique | Where-Object { $_ -notin $enKeys })
Assert ($missing.Count -eq 0) "strings: every key the window uses exists ($($missing -join ', '))"

# The Hebrew log: every message the functions behind the window print or throw must
# have a translation. Each is rebuilt from the source with {0}, {1}... for its variable
# parts and pushed through the window's own translator.
$sync = @{ LogHe = Get-GuiLogHebrew }
$from = $guiCode.IndexOf('# --- Log translation (display only) ---')
$to = $guiCode.IndexOf('function Set-LogDirection')
. ([ScriptBlock]::Create($guiCode.Substring($from, $to - $from)))
function Get-HebrewLine([string]$s) { return (@(Get-LogHebrew $s) | ForEach-Object { $_.Text }) -join '' }
function Get-MessageTemplate($x) {
    switch ($x.GetType().Name) {
        'StringConstantExpressionAst' { return $x.Value }
        'ExpandableStringExpressionAst' {
            $src = $x.Extent.Text; $base = $x.Extent.StartOffset; $out = ''; $pos = 1
            foreach ($v in ($x.NestedExpressions | Sort-Object { $_.Extent.StartOffset })) {
                $at = $v.Extent.StartOffset - $base
                if ($at -lt $pos) { continue }
                $out += $src.Substring($pos, $at - $pos) + "{$($script:slot)}"; $script:slot++
                $pos = $v.Extent.EndOffset - $base
            }
            $out += $src.Substring($pos, $src.Length - 1 - $pos)
            return $out.Replace('`n', "`n").Replace('`"', '"').Replace('`$', '$').Replace('""', '"')
        }
        'ParenExpressionAst' { return (Get-MessageTemplate $x.Pipeline) }
        'CommandExpressionAst' { return (Get-MessageTemplate $x.Expression) }
        'PipelineAst' { if ($x.PipelineElements.Count -eq 1) { return (Get-MessageTemplate $x.PipelineElements[0]) } }
        'BinaryExpressionAst' { if ("$($x.Operator)" -eq 'Plus') { return (Get-MessageTemplate $x.Left) + (Get-MessageTemplate $x.Right) }
                                if ("$($x.Operator)" -eq 'Format') { return ((Get-MessageTemplate $x.Left) -replace '\{(\d+):[^}]*\}', '{$1}') } }
    }
    $script:slot++
    return "{$($script:slot - 1)}"
}
# Text-menu screens and the window's own plumbing never reach the log pane.
$notLogged = 'Show-Menu', 'Write-MenuSetting', 'Wait-MenuEnter', 'Set-CustomFontMenu', 'Set-ForceEnLocaleMenu', 'Set-HebrewUiMenu',
             'Get-MenuPatchStatus', 'Write-Log', 'Write-Step', 'Write-Success', 'Write-Warn', 'Write-LogToFile', 'Show-PatcherGui', 'Enable-GuiOutputMirror'
$seen = @{}; $untranslated = @()
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    if ($fn.Name -in $notLogged) { continue }
    foreach ($n in $fn.FindAll({ param($n) $n -is [System.Management.Automation.Language.ThrowStatementAst] -or
            ($n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -in 'Write-Log', 'Write-Step', 'Write-Success', 'Write-Warn', 'Write-Host') }, $true)) {
        $arg = $null
        if ($n -is [System.Management.Automation.Language.ThrowStatementAst]) { $arg = $n.Pipeline }
        else {
            for ($i = 1; $i -lt $n.CommandElements.Count; $i++) {
                $c = $n.CommandElements[$i]
                if ($c -isnot [System.Management.Automation.Language.CommandParameterAst]) { $arg = $c; break }
                if ($c.ParameterName -ne 'NoNewline') { $i++ }
            }
        }
        if (-not $arg) { continue }
        $script:slot = 0
        foreach ($line in ((Get-MessageTemplate $arg) -split "`n")) {
            $line = ($line -replace '^\s*\[[*+!XV]\]\s*', '').Trim()
            # Nothing to translate: separators, bare values, commands to copy.
            if ($seen[$line] -or $line -notmatch '[A-Za-z]{2}' -or $line -match '^(irm |Get-AppxPackage )') { continue }
            $seen[$line] = $true
            if ((Get-HebrewLine $line) -notmatch '[\u0590-\u05FF]') { $untranslated += "$($fn.Name): $line" }
        }
    }
}
$untranslated | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
Assert ($seen.Count -gt 250 -and $untranslated.Count -eq 0) "log: all $($seen.Count) messages have Hebrew in src/patcher-gui-log-he.json"
$p = @(Get-LogHebrew 'Restored app.asar')
Assert ($p.Count -gt 1 -and @($p | Where-Object { $_.Ltr -and $_.Text -eq 'app.asar' }).Count -eq 1) 'log: a file name is kept, left-to-right'
Assert ((Get-HebrewLine 'Restored app.asar from backup') -ne (Get-HebrewLine 'Restored app.asar')) 'log: the most specific template wins'
Assert (@(Get-LogHebrew 'Some text nobody translated').Count -eq 0) 'log: an unknown line stays as it is'

$names = @([regex]::Matches($PATCHER_GUI_XAML, 'x:Name="([A-Za-z0-9]+)"') | ForEach-Object { $_.Groups[1].Value })
$refs = @([regex]::Matches($guiCode, '\$ui\.([A-Za-z0-9]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$unknown = @($refs | Where-Object { $_ -notin $names })
Assert ($unknown.Count -eq 0) "XAML: every control the window script uses is named in it ($($unknown -join ', '))"
$xamlOk = $false
try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $w = [System.Windows.Markup.XamlReader]::Parse($PATCHER_GUI_XAML)
    $xamlOk = $w -is [System.Windows.Window] -and $null -ne $w.FindName('LogBox')
} catch { Write-Host "    $($_.Exception.Message)" -ForegroundColor DarkGray }
Assert $xamlOk 'XAML: loads into a WPF window'

$guiRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl-gui-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $guiRoot
$savedStateDir = $global:RtlStateDir
try {
    $global:RtlStateDir = $guiRoot
    foreach ($v in 'RtlFile', 'HebrewUiFile', 'ClaudeCodeHebrewFile', 'ForceEnLocaleFile', 'BrowserFpFile', 'CustomFontFile', 'CustomFontLegacy') {
        Set-Variable -Name $v -Scope Script -Value (Join-Path $guiRoot "$v.txt")
    }
    $script:CustomFontNameRe  = '^[A-Za-z0-9][A-Za-z0-9 ._\-]{0,62}$'
    $script:CustomFontScopeRe = '^(all|arabic|hebrew)$'
    $script:CustomFontPlacementRe = '^(everywhere|settings)$'
    $script:Warned = @()
    function Write-Warn($m) { $script:Warned += $m }

    $fontDir = Expand-GuiFont
    $same = $true
    foreach ($f in 'heebo-regular.ttf', 'heebo-semibold.ttf') {
        $src = [System.IO.File]::ReadAllBytes((Join-Path (Split-Path -Parent $patchPath) "src\gui-font\$f"))
        if (-not $fontDir -or [Convert]::ToBase64String([System.IO.File]::ReadAllBytes((Join-Path $fontDir $f))) -cne [Convert]::ToBase64String($src)) { $same = $false }
    }
    Assert $same 'window font: unpacked byte for byte from patch.ps1'
    $faces = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri ($fontDir + '\'))))
    Assert ($faces.Count -eq 1 -and $faces[0].Source -match '#Heebo$') 'window font: WPF finds the Heebo family in it'
    Assert ((Get-ForceEnLocaleConfig) -eq 'off') 'window layout left-to-right is off by default'
    Set-GuiSetting @{ Key = 'rtl'; Value = 'off' }
    Set-GuiSetting @{ Key = 'fp'; Value = 'on' }
    Set-GuiSetting @{ Key = 'cc'; Value = 'on' }
    Set-GuiSetting @{ Key = 'locale'; Value = 'en-US' }
    Set-GuiSetting @{ Key = 'heui'; Value = 'menu' }
    Assert ((Get-RtlConfig) -eq 'off' -and (Get-BrowserFpConfig) -eq 'on' -and (Get-ClaudeCodeHebrewConfig) -eq 'on' -and
            (Get-ForceEnLocaleConfig) -eq 'en-US' -and (Get-HebrewUiConfig) -eq 'menu') 'settings: saved through the same Save-*Config functions'
    Set-GuiSetting @{ Key = 'heui'; Value = 'bogus' }
    Assert ((Get-HebrewUiConfig) -eq 'menu') 'settings: an unknown value is ignored'
    Set-GuiSetting @{ Key = 'font'; Name = 'Heebo'; Scope = 'HEBREW' }
    $f = Get-CustomFontConfig
    Assert ($f.Name -eq 'Heebo' -and $f.Scope -eq 'hebrew' -and $f.Placement -eq 'everywhere') 'font: name and scope saved (placement defaults to everywhere)'
    Set-GuiSetting @{ Key = 'font'; Name = 'Heebo'; Scope = 'hebrew'; Placement = 'Settings' }
    Assert ((Get-CustomFontConfig).Placement -eq 'settings') "font: placement 'settings' saved"
    Set-GuiSetting @{ Key = 'font'; Name = 'Heebo'; Scope = 'hebrew'; Placement = 'bogus' }
    Assert ((Get-CustomFontConfig).Placement -eq 'everywhere') 'font: an unknown placement falls back to everywhere'
    Set-GuiSetting @{ Key = 'font'; Name = "x'; alert(1)//"; Scope = 'all' }
    Assert ((Get-CustomFontConfig).Name -eq 'Heebo' -and $script:Warned.Count -eq 1) 'font: an unsafe name is refused'
    Set-GuiSetting @{ Key = 'font'; Name = ''; Scope = '' }
    Assert (-not (Get-CustomFontConfig).Name) 'font: an empty name turns it off'

    $script:GuiSync = [hashtable]::Synchronized(@{ Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'; Closed = $true })
    Enable-GuiOutputMirror
    $null = & { Write-Host 'mirrored' -ForegroundColor Green -NoNewline } 6>&1
    Disable-GuiOutputMirror
    $item = $null
    Assert ($script:GuiSync.Log.TryDequeue([ref]$item) -and $item.Text -eq 'mirrored' -and $item.Color -eq 'Green' -and $item.NoNewline) 'Write-Host is mirrored to the window log with its color'
    Assert ((Get-Command Write-Host).CommandType -eq 'Cmdlet' -and (Get-Command Write-Progress).CommandType -eq 'Cmdlet') 'the mirror is removed when the window closes'
    Assert ((Request-GuiConfirm 'AutoRepatch') -eq $false) 'a question asked after the window closed answers no'
    $script:GuiSync = $null
} finally {
    $global:RtlStateDir = $savedStateDir
    Remove-Item -LiteralPath $guiRoot -Recurse -Force -ErrorAction SilentlyContinue
}

# --- Launch lines: the elevated console says it is opening before patch.ps1 loads -----
Write-Host "`nLaunch lines"
$patchText = [IO.File]::ReadAllText($patchPath)
$embedded = @{}
foreach ($v in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
        $n.StringConstantType -eq 'SingleQuotedHereString' -and $n.Value -match '\$launch = ' }, $true)) {
    $embedded[$(if ($v.Value -match 'function Invoke-AutoPatch') { 'watcher.ps1' } else { 'update.ps1' })] = $v.Value
}
$embedded['install.ps1'] = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $patchPath) 'install.ps1'))
Assert ($embedded.Count -eq 3) 'launch: found in install.ps1, update.ps1 and watcher.ps1'
$launchRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl launch o'test " + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $launchRoot
try {
    $stub = Join-Path $launchRoot 'claude_rtl_patch.ps1'
    Set-Content -LiteralPath $stub -Encoding UTF8 -Value 'param([switch]$Auto, [string]$TrustedPubKey) "STUB auto=$Auto key=$TrustedPubKey"; exit'
    foreach ($name in 'install.ps1', 'update.ps1', 'watcher.ps1') {
        $tokens = $null; $errs = $null
        $tree = [System.Management.Automation.Language.Parser]::ParseInput($embedded[$name], [ref]$tokens, [ref]$errs)
        Assert ($errs.Count -eq 0) "launch: $name parses"
        $tmpFile = $stub; $pubB64 = 'abc+/='; $ExpectedPubKey = $pubB64
        foreach ($asg in $tree.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -in '$quotedFile', '$launch' }, $true)) {
            . ([ScriptBlock]::Create($asg.Extent.Text))
        }
        $start = $tree.Find({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Start-Process' -and $n.Extent.Text -match 'launch' }, $true)
        $lineArgs = & ([ScriptBlock]::Create($start.CommandElements[-1].Extent.Text))
        $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe', ($lineArgs -replace '-NoExit ', '')
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $out = $proc.StandardOutput.ReadToEnd(); $proc.WaitForExit()
        $want = if ($name -eq 'install.ps1') { 'STUB auto=False key=abc+/=' } elseif ($name -eq 'update.ps1') { 'STUB auto=True key=abc+/=' } else { 'STUB auto=True key=' }
        Assert ($out.IndexOf('Opening the patcher window') -ge 0 -and $out.IndexOf($want) -gt $out.IndexOf('Opening the patcher window')) "launch: $name prints the message, then runs patch.ps1 with its arguments"
    }
} finally { Remove-Item -LiteralPath $launchRoot -Recurse -Force -ErrorAction SilentlyContinue }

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

# --- Custom font placement (everywhere | settings) ------------------------------------
Write-Host "`nCustom font placement"
$cfRoot = Join-Path ([IO.Path]::GetTempPath()) ("rtl-font-" + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $cfRoot
$savedStateDir = $global:RtlStateDir
try {
    $global:RtlStateDir = $cfRoot
    foreach ($v in 'CustomFontNameRe', 'CustomFontScopeRe', 'CustomFontPlacementRe') {
        $asg = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $n.Left.Extent.Text -eq "`$script:$v" }, $true)
        . ([ScriptBlock]::Create($asg.Extent.Text))
    }
    $script:CustomFontFile = Join-Path $cfRoot 'custom-font.txt'
    $script:CustomFontLegacy = Join-Path $cfRoot 'arabic-font.txt'
    $script:CustomFontStageKey = 'HKCU:\Software\ClaudeRtlPatch-test-does-not-exist'
    foreach ($n in 'Get-CustomFontConfig', 'Save-CustomFontConfig', 'Resolve-CustomFont') { Import-PatchFunction $n }
    function Write-Log { }
    function Write-Warn { }
    $script:CustomFont = $null; $script:CustomFontScope = $null; $script:CustomFontPlacement = $null

    [IO.File]::WriteAllText($script:CustomFontFile, "Heebo`nhebrew")
    $c = Get-CustomFontConfig
    Assert ($c.Name -eq 'Heebo' -and $c.Scope -eq 'hebrew' -and $c.Placement -eq 'everywhere') 'a two-line config (older patcher) reads as placement everywhere'
    $script:CustomFontPlacement = 'Settings'
    $r = Resolve-CustomFont
    Assert ($r.Name -eq 'Heebo' -and $r.Placement -eq 'settings') '-CustomFontPlacement settings alone keeps the saved font'
    Assert ((Get-CustomFontConfig).Placement -eq 'settings') '... and is persisted'
    $script:CustomFontPlacement = 'sometimes'
    Assert ((Resolve-CustomFont).Placement -eq 'settings') 'an unknown placement keeps the saved one'
    $script:CustomFontPlacement = $null
    $script:CustomFont = 'Rubik'
    $r = Resolve-CustomFont
    Assert ($r.Name -eq 'Rubik' -and $r.Scope -eq 'hebrew' -and $r.Placement -eq 'settings') 'a new font keeps the saved scope and placement'
    Save-CustomFontConfig 'Rubik' 'all' 'x"); }'
    Assert ((Get-CustomFontConfig).Placement -eq 'everywhere') 'Save-CustomFontConfig never writes an unknown placement'
    $script:CustomFont = 'none'
    $r = Resolve-CustomFont
    Assert (-not $r.Name -and $r.Placement -eq 'everywhere' -and -not (Test-Path $script:CustomFontFile)) "'none' clears the font and its placement"
} finally {
    $script:CustomFont = $null; $script:CustomFontScope = $null; $script:CustomFontPlacement = $null
    $global:RtlStateDir = $savedStateDir
    Remove-Item -LiteralPath $cfRoot -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "`n$failures check(s) failed." -ForegroundColor Red; exit 1 }
Write-Host "`nAll patch helper checks passed." -ForegroundColor Green
