import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const sourceRoot = process.argv[2];
if (!sourceRoot) {
  throw new Error('usage: node scripts/core-localization.test.mjs <source-root>');
}

const settings = readFileSync(
  join(sourceRoot, 'crates', 'larp-game', 'src', 'settings.rs'),
  'utf8',
);
const translations = readFileSync(
  join(sourceRoot, 'crates', 'larp-game', 'src', 'settings', 'zh.rs'),
  'utf8',
);
const menu = readFileSync(
  join(sourceRoot, 'crates', 'larp-hle', 'src', 'settings', 'menu.rs'),
  'utf8',
);
const look = readFileSync(
  join(sourceRoot, 'crates', 'larp-hle', 'src', 'settings', 'look.rs'),
  'utf8',
);
const mnk = readFileSync(
  join(sourceRoot, 'crates', 'larp-hle', 'src', 'modules', 'gameinput', 'mnk.rs'),
  'utf8',
);
const statusSources = [
  ['crates', 'larp-gpu', 'src', 'cardmem.rs'],
  ['crates', 'larp-gpu', 'src', 'dlss.rs'],
  ['crates', 'larp-gpu', 'src', 'dlssfg.rs'],
  ['crates', 'larp-gpu', 'src', 'hdr.rs'],
  ['crates', 'larp-gpu', 'src', 'host.rs'],
  ['crates', 'larp-gpu', 'src', 'reflex.rs'],
  ['crates', 'larp-gpu', 'src', 'rr.rs'],
  ['crates', 'larp-gpu', 'src', 'sharpen.rs'],
  ['crates', 'larp-hle', 'src', 'population.rs'],
].map((parts) => readFileSync(join(sourceRoot, ...parts), 'utf8'));
const font = readFileSync(
  join(sourceRoot, 'crates', 'larp-gpu', 'src', 'overlay', 'font.rs'),
  'utf8',
);

const keys = new Set();
for (const match of settings.matchAll(/key:\s*"([^"]+)"/g)) keys.add(match[1]);
for (const match of settings.matchAll(/untested\(\s*"([^"]+)"/g)) keys.add(match[1]);

const missing = [...keys].filter((key) => !translations.includes(`"${key}" =>`));
if (missing.length) {
  throw new Error(`Missing in-game translations (${missing.length}): ${missing.join(', ')}`);
}
for (const required of ['"设置"', '"画面"', '"未测试"', '"控制"']) {
  if (!menu.includes(required)) throw new Error(`Missing localized menu text ${required}`);
}
if (!menu.includes('经典')) throw new Error('Missing localized Classic preset name');
for (const tab of ['"显示"', '"性能"', '"超分"', '"控制"', '"未测试"']) {
  if (!look.includes(tab)) throw new Error(`Missing LarpCity menu tab ${tab}`);
}
if (/["']look\.tab\./.test(look) || /["']look\.tab\./.test(menu)) {
  throw new Error('The LarpCity menu still exposes raw look.tab.* localization keys');
}
for (const footer of ['"Q / E  切页"', '"Enter  修改"', '"Esc  返回"', '"F10  隐藏"']) {
  if (!look.includes(footer)) throw new Error(`Missing localized LarpCity footer ${footer}`);
}
for (const legacy of ['"(unbound)"', '"(off)"', '"(unknown)"']) {
  if (mnk.includes(legacy)) throw new Error(`Missing localized binding state ${legacy}`);
}
for (const status of [
  '未生效：',
  '由 DLSS 处理',
  '需要先启用渲染层的超分器',
  '已启用：HDR10',
  '当前：无边框全屏',
  '驱动拒绝了该模式',
  '不可用（缺少 NGX',
  '使用 FSR 自带的锐化',
  '此版本不支持人群密度钩子',
]) {
  if (!statusSources.some((source) => source.includes(status))) {
    throw new Error(`Missing localized runtime status ${status}`);
  }
}
if (!font.includes('Microsoft YaHei UI')) {
  throw new Error('The in-game font has no CJK glyph source');
}

console.log(`Core localization map: ${keys.size} settings, 0 missing.`);
