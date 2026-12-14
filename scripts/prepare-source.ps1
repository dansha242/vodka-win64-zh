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

$main = Read-Text $mainPath
if (-not $main.Contains("from './zh-overlay'")) {
  Replace-Required $mainPath `
    "import { setLanguage, t } from './i18n'`n" `
    "import { setLanguage, t } from './i18n'`nimport { installChineseOverlay } from './zh-overlay'`n" `
    'main.ts Chinese overlay import'
}

$main = Read-Text $mainPath
if (-not $main.Contains('installChineseOverlay()')) {
  $initAnchor = "  await setLanguage(state.config.language, state.boot.systemLanguage).catch(() => setLanguage('en', null))`n"
  Replace-Required $mainPath $initAnchor ($initAnchor + "  installChineseOverlay()`n") 'main.ts overlay initialization'
}

$updatesPath = Join-Path $SourceRoot 'launcher\src\updates.ts'
$oldUpdateState = (@'
  const info = state.updateInfo
  const available = state.boot.platform?.updateMode !== 'manual' && info?.updateAvailable ? info : null
  const version = state.boot.appVersion
  const rail = el<HTMLButtonElement>('rail-update-btn')
  if (rail) {
    rail.disabled = state.updateInstalling
    rail.classList.toggle('has-update', !!available)
    const label = state.updateInstalling ? t('Updating…') : state.updateChecking ? t('Checking…')
      : available ? t('Update v{0}', available.latestVersion) : t('Updates')
    rail.innerHTML = `<bdi dir="ltr" class="rail-update-ver">v${esc(version)}</bdi><span class="rail-update-label">${esc(label)}</span>
      ${available ? `<span class="compact-update">${icons.download}<bdi dir="ltr">v${esc(available.latestVersion)}</bdi></span>` : ''}`
    rail.title = `VODKA v${version} · ${available ? t('Update v{0}', available.latestVersion) : label}`
    rail.setAttribute('aria-label', rail.title)
  }
'@).Replace("`r`n", "`n")
$newUpdateState = (@'
  const info = state.updateInfo
  const updateMode = state.boot.platform?.updateMode !== 'manual'
  const pending = updateMode && info?.official && info.updateAvailable ? info : null
  const available = updateMode && info?.updateAvailable && !info.official ? info : null
  const notice = available ?? pending
  const version = state.boot.appVersion
  const rail = el<HTMLButtonElement>('rail-update-btn')
  if (rail) {
    rail.disabled = state.updateInstalling
    rail.classList.toggle('has-update', !!notice)
    const label = state.updateInstalling ? t('Updating…') : state.updateChecking ? t('Checking…')
      : pending ? t('Chinese build pending')
      : available ? t('Update v{0}', available.latestVersion) : t('Updates')
    rail.innerHTML = `<bdi dir="ltr" class="rail-update-ver">v${esc(version)}</bdi><span class="rail-update-label">${esc(label)}</span>
      ${notice ? `<span class="compact-update">${icons.download}<bdi dir="ltr">v${esc(notice.latestVersion)}</bdi></span>` : ''}`
    rail.title = pending
      ? t('Official VODKA v{0} is available. The Chinese build has not been published yet.', pending.latestVersion)
      : `VODKA v${version} · ${available ? t('Update v{0}', available.latestVersion) : label}`
    rail.setAttribute('aria-label', rail.title)
  }
'@).Replace("`r`n", "`n")
Replace-Required $updatesPath $oldUpdateState $newUpdateState 'updates.ts official build rail state'

$oldUpdateBanner = (@'
  const banner = el('update-banner')
  if (!banner) return
  banner.hidden = !available || !state.ready || !!state.process?.active || state.updateInstalling ||
    available.latestVersion === state.dismissedVersion
  if (!available || banner.hidden) return
  if (banner.dataset.version !== available.latestVersion) {
    banner.dataset.version = available.latestVersion
    banner.innerHTML = `
      <div class="update-banner-head">
        ${icons.download}
        <div class="update-banner-copy">
          <strong>${tx('VODKA {0} is available', available.latestVersion)}</strong>
          <small>${esc(releaseSummary(available))}</small>
        </div>
        <div class="update-banner-actions">
          <button type="button" class="btn sm ghost" data-action="dismiss-update">${tx('Later')}</button>
          <button type="button" class="btn sm primary" data-action="review-update">${tx('Update')}</button>
        </div>
      </div>`
  }
  banner.querySelector<HTMLButtonElement>('[data-action="review-update"]')!.disabled = updateBusy() || state.updateChecking
'@).Replace("`r`n", "`n")
$newUpdateBanner = (@'
  const banner = el('update-banner')
  if (!banner) return
  banner.hidden = !notice || !state.ready || !!state.process?.active || state.updateInstalling ||
    notice.latestVersion === state.dismissedVersion
  if (!notice || banner.hidden) return
  if (banner.dataset.version !== notice.latestVersion) {
    banner.dataset.version = notice.latestVersion
    banner.innerHTML = pending
      ? `
      <div class="update-banner-head">
        ${icons.refresh}
        <div class="update-banner-copy">
          <strong>${tx('Official VODKA v{0} is available. The Chinese build has not been published yet.', pending.latestVersion)}</strong>
          <small>${tx('If automatic publishing has not started, open GitHub Actions to check or start the build. This launcher will not install the English package.')}</small>
        </div>
        <div class="update-banner-actions">
          <button type="button" class="btn sm ghost" data-action="dismiss-update">${tx('Later')}</button>
          <button type="button" class="btn sm" data-action="open-link" data-link="vodka-zh-actions">${tx('Build status')}</button>
          <button type="button" class="btn sm primary" data-action="check-update">${tx('Recheck')}</button>
        </div>
      </div>`
      : `
      <div class="update-banner-head">
        ${icons.download}
        <div class="update-banner-copy">
          <strong>${tx('VODKA {0} is available', notice.latestVersion)}</strong>
          <small>${esc(releaseSummary(notice))}</small>
        </div>
        <div class="update-banner-actions">
          <button type="button" class="btn sm ghost" data-action="dismiss-update">${tx('Later')}</button>
          <button type="button" class="btn sm primary" data-action="review-update">${tx('Update')}</button>
        </div>
      </div>`
  }
  const reviewButton = banner.querySelector<HTMLButtonElement>('[data-action="review-update"]')
  if (reviewButton) reviewButton.disabled = updateBusy() || state.updateChecking
'@).Replace("`r`n", "`n")
Replace-Required $updatesPath $oldUpdateBanner $newUpdateBanner 'updates.ts official build pending banner'

$oldUpdateCheck = (@'
    const info = await invoke<UpdateInfo>('check_update')
    state.updateInfo = info
    if (!state.dismissedVersion) {
      try { state.dismissedVersion = localStorage.getItem(laterKey) ?? '' } catch { /* session only */ }
    }
    if (manual) showCheckResult(info.updateAvailable
      ? t('VODKA {0} is available', info.latestVersion)
      : t("You're up to date"))
'@).Replace("`r`n", "`n")
$newUpdateCheck = (@'
    const info = await invoke<UpdateInfo>('check_update')
    state.updateInfo = info
    if (!state.dismissedVersion) {
      try { state.dismissedVersion = localStorage.getItem(laterKey) ?? '' } catch { /* session only */ }
    }
    if (manual && info.updateAvailable && state.dismissedVersion === info.latestVersion) {
      state.dismissedVersion = ''
      try { localStorage.removeItem(laterKey) } catch { /* session only */ }
    }
    if (manual) showCheckResult(info.updateAvailable
      ? info.official
        ? t('Official VODKA v{0} is available. The Chinese build has not been published yet.', info.latestVersion)
        : t('VODKA {0} is available', info.latestVersion)
      : t("You're up to date"))
'@).Replace("`r`n", "`n")
Replace-Required $updatesPath $oldUpdateCheck $newUpdateCheck 'updates.ts official build check result'

$oldUpdateDialog = "  if (!info?.updateAvailable || state.updateChecking || updateBusy() || document.querySelector('dialog.version-picker')) return"
$newUpdateDialog = "  if (!info?.updateAvailable || info.official || state.updateChecking || updateBusy() || document.querySelector('dialog.version-picker')) return"
Replace-Required $updatesPath $oldUpdateDialog $newUpdateDialog 'updates.ts official build install guard'

$localePath = Join-Path $SourceRoot 'launcher\src\locales\zh-CN.ts'
if (Test-Path -LiteralPath $localePath -PathType Leaf) {
  $locale = Read-Text $localePath
  foreach ($pair in @(
    @('"Game Default (TAAU)": "游戏默认 (TAAU)"', '"Game Default (TAAU)": "游戏默认（TAAU）"'),
    @('"Texture distance, HD models": "纹理显示距离（HD 模型）"', '"Texture distance, HD models": "纹理显示距离（高清模型）"'),
    @('"Texture distance, lone HD": "纹理显示距离（独立 HD）"', '"Texture distance, lone HD": "纹理显示距离（独立高清）"'),
    @(
      '还需按住 RightStickMouse（默认 Alt）',
      '还需按住右摇杆鼠标模式（默认 Alt）'
    ),
    @(
      '"Save extra details in launcher.log after a GPU crash. May reduce performance.": "GPU 崩溃时将更多信息保存到 launcher.log。可能会降低性能。"',
      '"Save extra details in launcher.log after a GPU crash. May reduce performance.": "GPU 崩溃时会将更多信息写入启动器日志。可能会降低性能。"'
    ),
    @(
      '"AMD shader compiler crashed (0xC0000005). Update your Radeon driver. If it happens again, share launcher.log.": "AMD 着色器编译器崩溃（0xC0000005）。请更新 Radeon 驱动程序。如果再次崩溃，请分享 launcher.log。"',
      '"AMD shader compiler crashed (0xC0000005). Update your Radeon driver. If it happens again, share launcher.log.": "AMD 着色器编译器崩溃（0xC0000005）。请更新 Radeon 驱动程序。如果再次崩溃，请分享启动器日志。"'
    ),
    @(
      '"Crash (0xC0000005 in AMD shader compiler): Update your AMD Radeon driver, try Series S, and share launcher.log if the crash repeats.": "AMD 着色器编译器崩溃（0xC0000005）。请更新 AMD Radeon 驱动程序并尝试使用 Series S 配置。如果再次崩溃，请分享 launcher.log。"',
      '"Crash (0xC0000005 in AMD shader compiler): Update your AMD Radeon driver, try Series S, and share launcher.log if the crash repeats.": "AMD 着色器编译器崩溃（0xC0000005）。请更新 AMD Radeon 驱动程序并尝试使用 Series S 配置。如果再次崩溃，请分享启动器日志。"'
    ),
    @(
      '"VODKA v{0} is available": "VODKA v{0} 已发布",',
      ('"VODKA v{0} is available": "VODKA v{0} 已发布",' + "`n" +
        '  "Chinese build pending": "中文版准备中",' + "`n" +
        '  "Official VODKA v{0} is available. The Chinese build has not been published yet.": "官方 VODKA v{0} 已发布，中文增强版尚未发布。",' + "`n" +
        '  "Build status": "构建状态",' + "`n" +
        '  "If automatic publishing has not started, open GitHub Actions to check or start the build. This launcher will not install the English package.": "自动构建若未启动，可打开在线构建页查看状态或手动运行；本启动器不会安装英文包。",')
    ),
    @('"VODKA v{0} — check for updates (GitHub, mirror git.gtahub.st)": "VODKA v{0} · 检查更新（GitHub 或 git.gtahub.st 镜像）"', '"VODKA v{0} — check for updates (GitHub, mirror git.gtahub.st)": "VODKA v{0} · 检查更新（中文更新通道）"')
  )) {
    $locale = $locale.Replace($pair[0], $pair[1], [System.StringComparison]::Ordinal)
  }
  Write-Text $localePath $locale
}

$mainRsPath = Join-Path $SourceRoot 'launcher\src-tauri\src\main.rs'
$mainRs = Read-Text $mainRsPath
$linkAnchor = '    ("larpcity-releases", "https://github.com/larpcity/larp/releases"),'
$linkWithBuildStatus = $linkAnchor + "`n" +
  '    ("vodka-zh-actions", "https://github.com/dansha242/vodka-win64-zh/actions/workflows/release.yml"),'
if (-not $mainRs.Contains('("vodka-zh-actions"')) {
  Replace-Required $mainRsPath $linkAnchor $linkWithBuildStatus 'main.rs Chinese build status link'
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

if (-not (Read-Text $updaterPath).Contains("pub const REPO: &str = `"$ReleaseRepo`";")) {
  throw 'Could not point the updater at the Chinese release repository'
}

$workspace = Read-Text $workspacePath
if (-not $workspace.Contains('allowBuilds:')) {
  Write-Text $workspacePath ("allowBuilds:`n  esbuild: true`n" + $workspace)
}

Write-Host "Prepared Chinese overlay for $ReleaseRepo"
