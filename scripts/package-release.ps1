param(
  [Parameter(Mandatory = $true)]
  [string]$Tag,

  [Parameter(Mandatory = $true)]
  [string]$LauncherExe,

  [Parameter(Mandatory = $true)]
  [string]$CoreExe,

  [Parameter(Mandatory = $true)]
  [string]$OutputRoot,

  [string]$UpstreamRepo = 'skuza-oss/vodka'
)

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)

function Get-VodkaBuildId([string]$Path) {
  $bytes = [System.IO.File]::ReadAllBytes($Path)
  $text = [System.Text.Encoding]::Latin1.GetString($bytes)
  $ids = @([regex]::Matches($text, 'VODKA-BUILD-ID:([0-9a-f]{12}-\d{14});') |
      ForEach-Object { $_.Groups[1].Value } |
      Select-Object -Unique)
  if ($ids.Count -ne 1) {
    throw "Expected exactly one valid VODKA build ID in $Path, found $($ids.Count)"
  }
  return $ids[0]
}

if (-not (Test-Path -LiteralPath $LauncherExe -PathType Leaf)) {
  throw "Built launcher does not exist: $LauncherExe"
}
if (-not (Test-Path -LiteralPath $CoreExe -PathType Leaf)) {
  throw "Built localized core does not exist: $CoreExe"
}

$launcherBuildId = Get-VodkaBuildId $LauncherExe
$coreBuildId = Get-VodkaBuildId $CoreExe
if ($launcherBuildId -cne $coreBuildId) {
  throw "Launcher and core build IDs do not match: launcher=$launcherBuildId core=$coreBuildId"
}

$output = [System.IO.Path]::GetFullPath($OutputRoot)
$stage = Join-Path $output 'stage'
$zipPath = Join-Path $output 'vodka-win64.zip'
$sumsPath = Join-Path $output 'SHA256SUMS.txt'

New-Item -ItemType Directory -Force -Path $output | Out-Null
if (Test-Path -LiteralPath $stage) {
  $resolvedStage = [System.IO.Path]::GetFullPath($stage)
  if (-not $resolvedStage.StartsWith($output + [System.IO.Path]::DirectorySeparatorChar)) {
    throw "Refusing to remove staging path outside output root: $resolvedStage"
  }
  Remove-Item -LiteralPath $resolvedStage -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null

$releaseBase = "https://github.com/$UpstreamRepo/releases/download/$Tag"
$officialSums = Join-Path $output 'official-SHA256SUMS.txt'
$officialZip = Join-Path $output 'official-vodka-win64.zip'

Invoke-WebRequest -Uri "$releaseBase/SHA256SUMS.txt" -OutFile $officialSums
Invoke-WebRequest -Uri "$releaseBase/vodka-win64.zip" -OutFile $officialZip

$expected = $null
foreach ($line in Get-Content -LiteralPath $officialSums) {
  $parts = $line.Trim() -split '\s+'
  if ($parts.Count -ge 2 -and $parts[1].TrimStart('*') -eq 'vodka-win64.zip') {
    $expected = $parts[0].ToLowerInvariant()
    break
  }
}
if (-not $expected) {
  throw 'Official SHA256SUMS.txt has no vodka-win64.zip entry'
}

$actual = (Get-FileHash -LiteralPath $officialZip -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -ne $expected) {
  throw "Official archive checksum mismatch: expected $expected, got $actual"
}

Expand-Archive -LiteralPath $officialZip -DestinationPath $stage -Force
$payload = $stage
if (Test-Path -LiteralPath (Join-Path $stage 'vodka-win64\vodka.exe') -PathType Leaf) {
  $payload = Join-Path $stage 'vodka-win64'
}

if (-not (Test-Path -LiteralPath (Join-Path $payload 'vodka.exe') -PathType Leaf)) {
  throw 'Official archive does not contain vodka.exe'
}

Copy-Item -LiteralPath $LauncherExe -Destination (Join-Path $payload 'vodka-launcher.exe') -Force
Copy-Item -LiteralPath $CoreExe -Destination (Join-Path $payload 'vodka.exe') -Force
if (Test-Path -LiteralPath $zipPath) {
  Remove-Item -LiteralPath $zipPath -Force
}
Compress-Archive -Path (Join-Path $payload '*') -DestinationPath $zipPath -CompressionLevel Optimal

$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
[System.IO.File]::WriteAllText($sumsPath, "$hash  vodka-win64.zip`n", $utf8)

Remove-Item -LiteralPath $officialZip -Force
Remove-Item -LiteralPath $officialSums -Force

Write-Host "Created $zipPath"
Write-Host "SHA256 $hash"
