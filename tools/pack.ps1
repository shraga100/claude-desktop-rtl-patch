# Builds the Chrome Web Store ZIP: only the files the extension needs at runtime.
# Usage (from anywhere):  powershell -File tools/pack.ps1
# Entries are written with forward slashes; Compress-Archive in Windows PowerShell 5.1
# writes backslashes, which the Chrome Web Store can reject.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = Split-Path -Parent $PSScriptRoot
$manifest = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'manifest.json') | ConvertFrom-Json
$out = Join-Path $root "dist/claude-hebrew-unlock-$($manifest.version).zip"
New-Item -ItemType Directory -Force -Path (Split-Path $out) | Out-Null
if (Test-Path $out) { Remove-Item $out }

$files = @(Get-Item (Join-Path $root 'manifest.json'))
foreach ($dir in 'src', 'popup', 'icons') {
  $files += Get-ChildItem -Recurse -File (Join-Path $root $dir)
}

$zip = [IO.Compression.ZipFile]::Open($out, [IO.Compression.ZipArchiveMode]::Create)
try {
  foreach ($f in $files) {
    $name = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $name, [IO.Compression.CompressionLevel]::Optimal)
  }
} finally {
  $zip.Dispose()
}
Write-Host "Built $out ($($files.Count) files)"
