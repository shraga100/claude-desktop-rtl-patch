# claude-rtl-hebrew.ps1 -- Claude Code hook that keeps the text Claude shows the
# user in Hebrew (installed by the Claude RTL patch, option F / -ClaudeCodeHebrew).
#
# One script for four hook events; the first argument says which:
#   session  SessionStart      the Hebrew reminder (after a compaction, also a note
#                              that the summary being English changes nothing)
#   prompt   UserPromptSubmit  the reminder (plus a note when the message itself is
#                              mostly English: a pasted text or another session's brief)
#   post     PostToolUse       a warning quoting the last line Claude wrote if it was
#                              English, otherwise a short reminder every 4th tool call
#   stop     Stop              blocks a final answer written mostly in English and
#                              asks for it again in Hebrew (once per turn, never a loop)
#
# Reads the hook input (JSON) from stdin as UTF-8 and writes ASCII-only JSON, so the
# console code page never matters. Never fails loudly: any error means no output.
param([string]$Mode = 'stop')

$ErrorActionPreference = 'Stop'

$MinLatin      = 25    # fewer Latin letters than this = not worth checking
$MaxLatinShare = 0.5   # Latin share of all letters above which the text counts as English
$RemindEvery   = 4     # post: the routine reminder goes out on every Nth tool call
$TailBytes     = 400000

$Reminder = 'חובה לכתוב בעברית את כל הטקסט שהמשתמש רואה: התשובות, שורות ההתקדמות הקצרות בין הכלים, ' +
    'תיאורי הפקודות, שמות שלבי המשימה, תיבת הסיכום והתשובה הסופית — מהשורה הראשונה ועד האחרונה, ' +
    'גם כשהפלט של הכלים באנגלית. קוד, פקודות, הודעות commit, שמות קבצים ומזהים נשארים בשפת המקור.'
# A conversation that opens in English tends to stay English, reminders or not.
$EnglishPromptNote = 'שים לב: ההודעה הזו כתובה ברובה באנגלית, כנראה הנחיה שכתב סשן אחר או טקסט מודבק. ' +
    'זו לא סיבה לענות באנגלית: כבר השורה הראשונה שתכתוב, וכל שורה אחריה, בעברית.'
# The summary a compaction writes is English.
$CompactNote = 'הסיכום של השיחה עד כה כתוב באנגלית, כי כך נוצר בדחיסה. הוא לא משנה את שפת התשובות: ' +
    'המשך לכתוב למשתמש בעברית.'
$PostReminder = 'תזכורת: כל טקסט שהמשתמש רואה (שורות התקדמות, תיאורי פקודות, תשובה סופית) — בעברית.'

function Get-CleanText([string]$Text) {
    $t = [regex]::Replace($Text, '(?s)```.*?```', ' ')          # code blocks
    $t = [regex]::Replace($t, '`[^`]*`', ' ')                    # inline code
    $t = [regex]::Replace($t, '\]\([^)]*\)', ']')                # link targets
    $t = [regex]::Replace($t, 'https?://\S+', ' ')               # URLs
    $t = [regex]::Replace($t, '\S*[/\\._:=#@$<>{}]\S*', ' ')     # paths, files, identifiers
    $t = [regex]::Replace($t, '\b[A-Z0-9_]{2,}\b', ' ')          # ALLCAPS / acronyms
    return $t
}

function Test-English([string]$Text) {
    if (-not $Text) { return $false }
    $t = Get-CleanText $Text
    $heb = [regex]::Matches($t, '[֐-׿]').Count
    $lat = [regex]::Matches($t, '[A-Za-z]').Count
    return ($lat -ge $MinLatin -and ($lat / [Math]::Max(1, $heb + $lat)) -gt $MaxLatinShare)
}

function Test-RealUserMessage($Content) {
    if ($Content -is [string]) { return $true }
    foreach ($b in @($Content)) { if ($b -and $b.type -eq 'text') { return $true } }
    return $false
}

# The last text Claude wrote in the current turn, read from the end of the
# transcript only (fast on huge transcripts), walking backwards until the user's
# last real message.
function Get-LastAssistantText([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        $start = [Math]::Max([long]0, $fs.Length - $TailBytes)
        $null = $fs.Seek($start, 'Begin')
        $buf = New-Object byte[] ($fs.Length - $start)
        $read = 0
        while ($read -lt $buf.Length) {
            $n = $fs.Read($buf, $read, $buf.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
    } finally { $fs.Dispose() }
    $lines = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read) -split "`n"
    $first = if ($start -gt 0) { 1 } else { 0 }   # a cut first line is not JSON
    for ($i = $lines.Count - 1; $i -ge $first; $i--) {
        $line = $lines[$i]
        if ($line -notmatch '"type"\s*:\s*"(user|assistant)"') { continue }
        try { $row = $line | ConvertFrom-Json } catch { continue }
        if (-not $row -or -not $row.message) { continue }
        $content = $row.message.content
        if ($row.type -eq 'user') {
            if (Test-RealUserMessage $content) { return $null }
        } elseif ($row.type -eq 'assistant' -and $content -isnot [string]) {
            $texts = @($content | Where-Object { $_ -and $_.type -eq 'text' -and $_.text -and $_.text.Trim() })
            if ($texts.Count -gt 0) { return $texts[-1].text }
        }
    }
    return $null
}

# Tool calls per session, in a small file under %TEMP%. Returns the new count.
function Step-Counter([string]$SessionId) {
    $sid = [regex]::Replace("$SessionId", '[^A-Za-z0-9_-]', '')
    if ($sid.Length -gt 80) { $sid = $sid.Substring(0, 80) }
    if (-not $sid) { $sid = 'default' }
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) 'claude-rtl-hebrew-hook'
    $file = Join-Path $dir "$sid.count"
    $n = 0
    try { $n = [int]([System.IO.File]::ReadAllText($file).Trim()) } catch { $n = 0 }
    $n++
    try {
        if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
        [System.IO.File]::WriteAllText($file, "$n")
    } catch { }
    return $n
}

function Get-FirstLine([string]$Text, [int]$Max) {
    $line = ($Text.Trim() -split "`r?`n")[0]
    if ($line.Length -gt $Max) { $line = $line.Substring(0, $Max) }
    return $line
}

# ASCII-only JSON: every non-ASCII char as \uXXXX, so the console code page
# cannot garble the Hebrew on its way to Claude Code.
function Write-AsciiJson($Object) {
    $json = ConvertTo-Json -InputObject $Object -Depth 5 -Compress
    $json = [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    [Console]::Out.Write($json)
}

function Invoke-Hook {
    $stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding $false))
    $raw = $stdin.ReadToEnd()
    if (-not $raw.Trim()) { return }
    $data = $raw | ConvertFrom-Json

    switch ($Mode) {
        { $_ -in 'prompt', 'session' } {
            $msg = $Reminder
            if ($Mode -eq 'prompt' -and $data.prompt -is [string] -and (Test-English $data.prompt)) {
                $msg += ' ' + $EnglishPromptNote
            } elseif ($Mode -eq 'session' -and $data.source -eq 'compact') {
                $msg += ' ' + $CompactNote
            }
            $hookEvent = if ($Mode -eq 'prompt') { 'UserPromptSubmit' } else { 'SessionStart' }
            Write-AsciiJson @{ hookSpecificOutput = @{ hookEventName = $hookEvent; additionalContext = $msg } }
            return
        }
        'post' {
            $last = $null
            try { $last = Get-LastAssistantText $data.transcript_path } catch { $last = $null }
            if ($last -and (Test-English $last)) {
                $msg = 'אזהרה: השורה האחרונה שכתבת למשתמש יצאה באנגלית ("' + (Get-FirstLine $last 80) +
                    '"). מעכשיו כתוב כל טקסט למשתמש בעברית בלבד.'
            } elseif ((Step-Counter $data.session_id) % $RemindEvery -eq 0) {
                $msg = $PostReminder
            } else {
                return
            }
            Write-AsciiJson @{ hookSpecificOutput = @{ hookEventName = 'PostToolUse'; additionalContext = $msg } }
            return
        }
        default {
            # Stop: already blocked once in this turn -> let it end.
            if ($data.stop_hook_active) { return }
            # Only the final answer: lines from mid-turn were already shown and are
            # handled by the post mode.
            $final = $data.last_assistant_message
            if (-not ($final -is [string] -and $final.Trim())) {
                $final = $null
                try { $final = Get-LastAssistantText $data.transcript_path } catch { $final = $null }
            }
            if (-not $final -or -not (Test-English $final)) { return }
            $reason = 'בדיקת שפה נכשלה: התשובה הסופית שכתבת למשתמש יצאה באנגלית ("' + (Get-FirstLine $final 120) +
                '"). המשתמש דורש שכל טקסט גלוי — שורות התקדמות ותשובה סופית — יהיה בעברית. ' +
                'כתוב עכשיו את התשובה הסופית מחדש, כולה בעברית (קוד, פקודות, שמות קבצים ומזהים נשארים כמו שהם), ' +
                'בלי להריץ שוב כלים.'
            Write-AsciiJson ([ordered]@{ decision = 'block'; reason = $reason })
        }
    }
}

try { Invoke-Hook } catch { }
exit 0
