import assert from 'node:assert/strict'
import test from 'node:test'
import {
  findUntranslated,
  shouldIgnoreText,
  summarizeFindings,
} from './localization-rules.mjs'

const allowed = [
  'VODKA v0.5.5 · 快速设置',
  'NVIDIA GeForce RTX 4060 笔记本 GPU · 8 GB 显存',
  'C:\\Users\\Re\\AppData\\Roaming\\app.skuza.vodka',
  'DLSS FG + MFG-Unlocker',
  'SHA-256 已验证',
  'LarpCity（AppData）',
  'Direct3D 12 Agility SDK 1.620.2',
  'Português (Brasil)',
  'Microsoft Basic Render Driver',
]

const rejected = [
  'Start Game',
  'All settings',
  'C:\\data · newest 2026/12/11',
  'The shader-replace folder has no VODKA shader files. Re-extract shader-replace from vodka-win64.zip.',
]

for (const text of allowed) {
  test(`allows localized or technical text: ${text}`, () => {
    assert.deepEqual(findUntranslated(text), [])
    assert.equal(shouldIgnoreText(text), true)
  })
}

for (const text of rejected) {
  test(`rejects untranslated text: ${text}`, () => {
    assert.deepEqual(findUntranslated(text), [text])
    assert.equal(shouldIgnoreText(text), false)
  })
}

test('summarizes findings without duplicates', () => {
  assert.deepEqual(
    summarizeFindings([
      { text: 'Start Game' },
      { text: 'Start Game' },
      { text: 'All settings' },
    ]),
    { total: 2, texts: ['Start Game', 'All settings'] },
  )
})
