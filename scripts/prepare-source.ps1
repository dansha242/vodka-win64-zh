param(
  [Parameter(Mandatory = $true)]
  [string]$SourceRoot,

  [string]$OverlayRoot = (Join-Path $PSScriptRoot '..\overlay'),

  [string]$ReleaseRepo = 'dansha242/vodka-win64-zh'
)

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)

function Read-Text([string]$Path) {
  return [System.IO.File]::ReadAllText($Path, $utf8).Replace("`r`n", "`n")
}

function Write-Text([string]$Path, [string]$Text) {
  [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

function Replace-Required(
  [string]$Path,
  [string]$Old,
  [string]$New,
  [string]$Description
) {
  $text = Read-Text $Path
  if (-not $text.Contains($Old)) {
    throw "Could not apply overlay: $Description"
  }
  Write-Text $Path $text.Replace($Old, $New, [System.StringComparison]::Ordinal)
}

$mainPath = Join-Path $SourceRoot 'launcher\src\main.ts'
$updaterPath = Join-Path $SourceRoot 'launcher\src-tauri\src\updater.rs'
$workspacePath = Join-Path $SourceRoot 'launcher\pnpm-workspace.yaml'
$overlayPath = Join-Path $OverlayRoot 'launcher\src\zh-overlay.ts'
$overlayDest = Join-Path $SourceRoot 'launcher\src\zh-overlay.ts'

foreach ($required in @($mainPath, $updaterPath, $workspacePath, $overlayPath)) {
  if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
    throw "Required file is missing: $required"
  }
}

Copy-Item -LiteralPath $overlayPath -Destination $overlayDest -Force

$registryPatch = Join-Path $PSScriptRoot '..\patches\fix-registry-unicode.patch'
& git -C $SourceRoot apply --recount --whitespace=nowarn $registryPatch
if ($LASTEXITCODE -ne 0) {
  throw 'Could not apply the Unicode registry-reader patch'
}

$menuPatch = Join-Path $PSScriptRoot '..\patches\localize-ingame-menu.patch'
& git -C $SourceRoot apply --recount --whitespace=nowarn $menuPatch
if ($LASTEXITCODE -ne 0) {
  throw 'Could not apply the localized in-game menu patch'
}

$updaterPatch = Join-Path $PSScriptRoot '..\patches\dual-channel-updater.patch'
& git -C $SourceRoot apply --recount --whitespace=nowarn $updaterPatch
if ($LASTEXITCODE -ne 0) {
  throw 'Could not apply the dual-channel updater patch'
}

$typesPath = Join-Path $SourceRoot 'launcher\src\types.ts'
$sourceType = "  checksumsUrl: string | null`n  source?: string`n}"
$officialType = "  checksumsUrl: string | null`n  source?: string`n  official: boolean`n}"
Replace-Required $typesPath $sourceType $officialType 'types.ts official update flag'

$oldOfficialRail = (@'
    } else if (updateInfo?.updateAvailable) {
      railBtn.innerHTML = `<span class="dot live"></span><span class="rail-update-label">${tx('Update v{0}', updateInfo.latestVersion)}</span>`
      railBtn.title = t('VODKA v{0} is available — click to install', updateInfo.latestVersion)
    } else {
'@).Replace("`r`n", "`n")
$newOfficialRail = (@'
    } else if (updateInfo?.official) {
      railBtn.innerHTML = `<span class="dot live"></span><span class="rail-update-label">${tx('Chinese build pending')}</span>`
      railBtn.title = t('Official VODKA v{0} is available. The Chinese build is being prepared.', updateInfo.latestVersion)
    } else if (updateInfo?.updateAvailable) {
      railBtn.innerHTML = `<span class="dot live"></span><span class="rail-update-label">${tx('Update v{0}', updateInfo.latestVersion)}</span>`
      railBtn.title = t('VODKA v{0} is available — click to install', updateInfo.latestVersion)
    } else {
'@).Replace("`r`n", "`n")
Replace-Required $mainPath $oldOfficialRail $newOfficialRail 'main.ts official build rail state'

$oldOfficialBanner = (@'
  if (updateInfo?.updateAvailable) {
    const sizeText = updateInfo.assetSize ? ` · ${formatBytes(updateInfo.assetSize)}` : ''
'@).Replace("`r`n", "`n")
$newOfficialBanner = (@'
  if (updateInfo?.official) {
    banner.innerHTML = `
      <div class="update-banner-head">
        <div class="update-banner-copy">
          <strong>${tx('Official VODKA v{0} is available. The Chinese build is being prepared.', updateInfo.latestVersion)}</strong>
          <small>${tx('Official English updates are not installed by this launcher. Please check again shortly.')}</small>
        </div>
        <div class="update-banner-actions">
          <button type="button" class="btn sm ghost" data-action="dismiss-update">${tx('Later')}</button>
          <button type="button" class="btn sm primary" data-action="check-update">${tx('Recheck')}</button>
        </div>
      </div>`
    return
  }

  if (updateInfo?.updateAvailable) {
    const sizeText = updateInfo.assetSize ? ` · ${formatBytes(updateInfo.assetSize)}` : ''
'@).Replace("`r`n", "`n")
Replace-Required $mainPath $oldOfficialBanner $newOfficialBanner 'main.ts official build pending banner'

$manualReopen = '  if (manual && updateInfo?.updateAvailable && updateDismissed) {'
$manualReopenLocalized = '  if (manual && updateInfo?.updateAvailable && updateDismissed && !updateInfo.official) {'
Replace-Required $mainPath $manualReopen $manualReopenLocalized 'main.ts pending update recheck'

$main = Read-Text $mainPath
if (-not $main.Contains("from './zh-overlay'")) {
  Replace-Required $mainPath `
    "import { open } from '@tauri-apps/plugin-dialog'`n" `
    "import { open } from '@tauri-apps/plugin-dialog'`nimport { installChineseOverlay, translateText } from './zh-overlay'`n" `
    'main.ts Chinese overlay import'
}

$main = Read-Text $mainPath
if (-not $main.Contains('installChineseOverlay()')) {
  $newInit = "  await setLanguage(config.language, boot.systemLanguage).catch(() => setLanguage('en', null))`n"
  $oldInit = "  setLanguage(config.language)`n  syncShellTranslations()`n"
  if ($main.Contains($newInit)) {
    Replace-Required $mainPath $newInit ($newInit + "  installChineseOverlay()`n") 'main.ts overlay initialization'
  } elseif ($main.Contains($oldInit)) {
    Replace-Required $mainPath $oldInit ($oldInit + "  installChineseOverlay()`n") 'main.ts overlay initialization'
  } else {
    throw 'Could not apply overlay: main.ts overlay initialization'
  }
}

$main = Read-Text $mainPath
$main = $main.Replace(
  "title: 'Select ' + (field?.label ?? 'MFG-Unlocker DLL'),",
  "title: translateText('Select ' + (field?.label ?? 'MFG-Unlocker DLL')),",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  "filters: ext ? [{ name: ext.toUpperCase() + ' files', extensions: [ext] }] : undefined,",
  "filters: ext ? [{ name: ext.toUpperCase() + ' 文件', extensions: [ext] }] : undefined,",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  "title: 'Import runtime files',",
  "title: translateText('Import runtime files'),",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  "filters: [{ name: 'Runtime files', extensions: ['dll', 'zip', 'nupkg', 'txt'] }],",
  "filters: [{ name: translateText('Runtime files'), extensions: ['dll', 'zip', 'nupkg', 'txt'] }],",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  'title: pkg ? `${pkg.title} — ${targetDir}` : `Runtime Directory — ${root}`,',
  'title: pkg ? `${translateText(pkg.title)} — ${targetDir}` : `运行库目录 — ${root}`,',
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  'title: `Runtime Directory — ${root}`,',
  'title: `运行库目录 — ${root}`,',
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  "const chosen = await open({ title: 'Select your LarpCity folder', directory: true, multiple: false })",
  "const chosen = await open({ title: translateText('Select your LarpCity folder'), directory: true, multiple: false })",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  "          const when = src.newest ? new Date(src.newest * 1000).toLocaleString() : 'unknown date'",
  "          const when = src.newest`n            ? new Date(src.newest * 1000).toLocaleString(config.language === 'zh-CN' ? 'zh-CN' : undefined)`n            : 'unknown date'",
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  ' * Auto-Updater (GitHub Releases, git.gtahub.st mirror)',
  ' * Auto-Updater (Chinese GitHub Releases channel)',
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  '`VODKA v${version} — check for updates (GitHub, mirror git.gtahub.st)`',
  '`VODKA v${version} — check for updates (Chinese release channel)`',
  [System.StringComparison]::Ordinal
)
$main = $main.Replace(
  'title="Check for updates (GitHub, mirror git.gtahub.st)"',
  'title="Check for updates (Chinese release channel)"',
  [System.StringComparison]::Ordinal
)
Write-Text $mainPath $main

$localePath = Join-Path $SourceRoot 'launcher\src\locales\zh-CN.ts'
if (Test-Path -LiteralPath $localePath -PathType Leaf) {
  $locale = Read-Text $localePath
  foreach ($pair in @(
    @('"Game Default (TAAU)": "游戏默认 (TAAU)"', '"Game Default (TAAU)": "游戏默认（TAAU）"'),
    @(
      '"Native PC Actions": "原生 PC 操作",',
      ('"Native PC Actions": "原生 PC 操作",' + "`n" + '  "Native action": "原生操作",')
    ),
    @('"Texture distance, HD models": "纹理显示距离（HD 模型）"', '"Texture distance, HD models": "纹理显示距离（高清模型）"'),
    @('"Texture distance, lone HD": "纹理显示距离（独立 HD）"', '"Texture distance, lone HD": "纹理显示距离（独立高清）"'),
    @(
      '"VODKA v{0} is available": "VODKA v{0} 已发布",',
      ('"VODKA v{0} is available": "VODKA v{0} 已发布",' + "`n" +
        '  "Chinese build pending": "中文版准备中",' + "`n" +
        '  "Official VODKA v{0} is available. The Chinese build is being prepared.": "官方 VODKA v{0} 已发布，中文增强版正在自动构建。",' + "`n" +
        '  "Official English updates are not installed by this launcher. Please check again shortly.": "本启动器不会安装英文官方更新，请稍后重新检查。",')
    ),
    @('"VODKA v{0} — check for updates (GitHub, mirror git.gtahub.st)": "VODKA v{0} · 检查更新（GitHub 或 git.gtahub.st 镜像）"', '"VODKA v{0} — check for updates (GitHub, mirror git.gtahub.st)": "VODKA v{0} · 检查更新（中文更新通道）"')
  )) {
    $locale = $locale.Replace($pair[0], $pair[1], [System.StringComparison]::Ordinal)
  }
  Write-Text $localePath $locale
}

$updater = Read-Text $updaterPath
$updater = $updater.Replace(
  'pub const REPO: &str = "skuza-oss/vodka";',
  "pub const REPO: &str = `"$ReleaseRepo`";",
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'Source::Mirror => "https://git.gtahub.st/api/v1/repos/skuza/vodka/releases/latest".to_owned(),',
  'Source::Mirror => format!("https://api.github.com/repos/{REPO}/releases/latest"),',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'Source::Mirror => "https://git.gtahub.st/skuza/vodka/releases/latest".to_owned(),',
  'Source::Mirror => format!("https://github.com/{REPO}/releases/latest"),',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'Source::GitHub => "GitHub",',
  'Source::GitHub => "GitHub",',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'Source::Mirror => "git.gtahub.st",',
  'Source::Mirror => "GitHub fallback",',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  "            | `"uploads.github.com`"`n            | `"git.gtahub.st`"",
  "            | `"uploads.github.com`"",
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'anyhow!("Could not check for updates. GitHub: {github:#}. git.gtahub.st: {mirror:#}")',
  'anyhow!("Could not check for updates. Primary route: {github:#}. Fallback route: {mirror:#}")',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'anyhow!("Download from GitHub failed ({github:#}); the mirror could not be reached either ({e:#})")',
  'anyhow!("Download from the primary route failed ({github:#}); the fallback route could not be reached either ({e:#})")',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  '"Download from GitHub failed ({github:#}); the mirror does not have v{} yet",',
  '"Download from the primary route failed ({github:#}); the fallback route does not have v{} yet",',
  [System.StringComparison]::Ordinal
)
$updater = $updater.Replace(
  'assert_eq!(info.source, "git.gtahub.st");',
  'assert_eq!(info.source, "GitHub fallback");',
  [System.StringComparison]::Ordinal
)
Write-Text $updaterPath $updater

$preferredRelease = (@'
fn preferred_release(localized: UpdateInfo, official: UpdateInfo) -> UpdateInfo {
    if official.update_available
        && is_newer(&localized.latest_version, &official.latest_version)
    {
        official
    } else {
        localized
    }
}
'@).Replace("`r`n", "`n")
$localizedOnlyRelease = $preferredRelease + (@'

fn ensure_localized_release(info: &UpdateInfo) -> Result<()> {
    ensure!(
        !info.official,
        "Official VODKA v{} is available, but the Chinese build is still being prepared. Check again shortly; the official English package will not be installed.",
        info.latest_version
    );
    Ok(())
}
'@).Replace("`r`n", "`n")
Replace-Required $updaterPath $preferredRelease $localizedOnlyRelease 'updater localized-only guard'

$updateReady = (@'
    let info = check()?;
    if !info.update_available {
        bail!("VODKA v{} is already up to date", info.current_version);
    }

    let current_exe = std::env::current_exe().context("Locating current launcher executable")?;
'@).Replace("`r`n", "`n")
$updateReadyLocalizedOnly = (@'
    let info = check()?;
    if !info.update_available {
        bail!("VODKA v{} is already up to date", info.current_version);
    }

    ensure_localized_release(&info)?;

    let current_exe = std::env::current_exe().context("Locating current launcher executable")?;
'@).Replace("`r`n", "`n")
Replace-Required $updaterPath $updateReady $updateReadyLocalizedOnly 'updater official install rejection'

$shaTest = (@'
    #[test]
    fn parses_sha256sums_lines() {
'@).Replace("`r`n", "`n")
$shaTestWithGuard = (@'
    #[test]
    fn official_release_is_reported_but_not_installable() {
        assert!(ensure_localized_release(&update_info("99.6.4", true)).is_err());
        assert!(ensure_localized_release(&update_info("99.6.4", false)).is_ok());
    }

    #[test]
    fn parses_sha256sums_lines() {
'@).Replace("`r`n", "`n")
Replace-Required $updaterPath $shaTest $shaTestWithGuard 'updater localized-only test'

if (-not (Read-Text $updaterPath).Contains("pub const REPO: &str = `"$ReleaseRepo`";")) {
  throw 'Could not point the updater at the Chinese release repository'
}

$workspace = Read-Text $workspacePath
if (-not $workspace.Contains('allowBuilds:')) {
  Write-Text $workspacePath ("allowBuilds:`n  esbuild: true`n" + $workspace)
}

Write-Host "Prepared Chinese overlay for $ReleaseRepo"
