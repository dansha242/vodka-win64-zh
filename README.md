# VODKA 中文增强版

这个仓库跟随官方 [`skuza-oss/vodka`](https://github.com/skuza-oss/vodka) 的正式版本，生成带简体中文补充层的 Windows 发布包。

## 工作方式

- 每 5 分钟检查一次官方最新稳定 Release；发现新版本后自动构建并发布。
- 修改发布工作流时会立即触发一次最新版本检查，便于修复同步逻辑后自动补齐遗漏版本。
- 从官方标签构建启动器，并应用 `overlay/launcher/src/zh-overlay.ts`。
- 下载同版本官方 `vodka-win64.zip`，保留官方 `vodka.exe`、运行库和着色器文件。
- 只替换包内的 `vodka-launcher.exe`，重新生成 `SHA256SUMS.txt`。
- 以相同版本标签发布 `vodka-win64.zip`，启动器的更新器只指向本仓库。

## 手动构建

```powershell
git clone --branch <tag> https://github.com/skuza-oss/vodka.git src
./scripts/prepare-source.ps1 -SourceRoot ./src
Push-Location ./src/launcher
pnpm install --frozen-lockfile
pnpm tauri build --no-bundle
Pop-Location
./scripts/package-release.ps1 `
  -Tag <tag> `
  -LauncherExe ./src/launcher/src-tauri/target/release/larp-launcher.exe `
  -OutputRoot ./dist
```

## 翻译维护

官方从 `v0.5.5` 起已有完整语言框架和简体中文基础翻译。本仓库的
`zh-overlay.ts` 只补充官方尚未覆盖或尚未接入 `t()` 的界面文本。官方新增文案若仍是英文，会由发布前的人工检查和后续补丁补充。

品牌名、文件路径、按键名和技术名称（VODKA、DLSS、FSR、XeSS、NVIDIA、RTX、DirectStorage 等）保持原样。
