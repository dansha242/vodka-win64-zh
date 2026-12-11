import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const overlay = readFileSync(
  new URL('../overlay/launcher/src/zh-overlay.ts', import.meta.url),
  'utf8',
)

const requiredFragments = [
  'The shader-replace folder has no VODKA shader files',
  'Missing shader-replace folder next to vodka',
  'ReVictory shader pack detected',
  'unrecognized extra file',
  'VODKA shader files, no foreign shader packs',
  '· newest',
]

for (const fragment of requiredFragments) {
  test(`overlay covers PC Setup text: ${fragment}`, () => {
    assert.ok(overlay.includes(fragment), `missing overlay coverage for ${fragment}`)
  })
}
