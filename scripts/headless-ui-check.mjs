import { existsSync, mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { spawn, spawnSync } from 'node:child_process'

const args = process.argv.slice(2)
const option = (name, fallback) => {
  const index = args.indexOf(name)
  return index >= 0 && args[index + 1] ? args[index + 1] : fallback
}

const dist = resolve(option('--dist', 'src/launcher/dist'))
const fixtures = resolve(option('--fixtures', 'scripts/mock-fixtures.json'))
const outputDir = resolve(option('--output-dir', 'dist/ui-check'))
const httpPort = Number(option('--http-port', '4173'))
const debugPort = Number(option('--debug-port', '9333'))
const profile = mkdtempSync(join(tmpdir(), 'vodka-ui-'))
const edgeCandidates = [
  join(process.env['ProgramFiles(x86)'] ?? 'C:\\Program Files (x86)', 'Microsoft\\Edge\\Application\\msedge.exe'),
  join(process.env.ProgramFiles ?? 'C:\\Program Files', 'Microsoft\\Edge\\Application\\msedge.exe'),
]
const edge = edgeCandidates.find(existsSync)

async function waitFor(url, label) {
  const deadline = Date.now() + 30000
  while (Date.now() < deadline) {
    try {
      const response = await fetch(url)
      if (response.ok) return
    } catch {
      // Service is still starting.
    }
    await new Promise(resolveWait => setTimeout(resolveWait, 500))
  }
  throw new Error(`${label} did not become ready`)
}

if (!edge) throw new Error('Microsoft Edge was not found')

const server = spawn(process.execPath, [
  'scripts/serve-static.mjs',
  dist,
  String(httpPort),
], {
  cwd: resolve('.'),
  stdio: 'ignore',
  windowsHide: true,
})

const browser = spawn(edge, [
  '--headless=new',
  `--remote-debugging-port=${debugPort}`,
  `--user-data-dir=${profile}`,
  '--no-first-run',
  '--disable-gpu',
  '--disable-extensions',
  'about:blank',
], {
  stdio: 'ignore',
  windowsHide: true,
})

try {
  await waitFor(`http://127.0.0.1:${httpPort}/`, 'Static server')
  await waitFor(`http://127.0.0.1:${debugPort}/json`, 'Edge CDP')
  const result = spawnSync(process.execPath, [
    'scripts/check-ui-localization.mjs',
    '--port', String(debugPort),
    '--url', `http://127.0.0.1:${httpPort}/`,
    '--fixtures', fixtures,
    '--output-dir', outputDir,
  ], {
    cwd: resolve('.'),
    stdio: 'inherit',
    windowsHide: true,
  })
  process.exitCode = result.status ?? 1
} finally {
  server.kill()
  browser.kill()
  try {
    rmSync(profile, { recursive: true, force: true })
  } catch {
    // Edge may still hold a profile file briefly; the OS temp cleaner handles it.
  }
}
