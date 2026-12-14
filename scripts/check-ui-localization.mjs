import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { findUntranslated, summarizeFindings } from './localization-rules.mjs'

const args = process.argv.slice(2)
const option = (name, fallback) => {
  const index = args.indexOf(name)
  return index >= 0 && args[index + 1] ? args[index + 1] : fallback
}

const port = Number(option('--port', '9333'))
const outputDir = resolve(option('--output-dir', 'dist/ui-check'))
const timeoutMs = Number(option('--timeout-ms', '30000'))
const pageUrl = option('--url', '')
const fixturesPath = option('--fixtures', '')
const sleep = ms => new Promise(resolveSleep => setTimeout(resolveSleep, ms))

function buildMockScript(fixtures) {
  return `(() => {
    const fixtures = ${JSON.stringify(fixtures)};
    const callbacks = new Map();
    let nextCallback = 1;
    let nextEvent = 1;
    const transformCallback = (callback, once = false) => {
      const id = nextCallback++;
      callbacks.set(id, { callback, once });
      return id;
    };
    const runCallback = (id, data) => {
      const entry = callbacks.get(id);
      if (!entry) return;
      if (entry.once) callbacks.delete(id);
      entry.callback(data);
    };
    window.__TAURI_EVENT_PLUGIN_INTERNALS__ = { unregisterListener() {} };
    window.__TAURI_INTERNALS__ = {
      metadata: {
        currentWindow: { label: 'main' },
        currentWebview: { label: 'main' },
      },
      plugins: {},
      callbacks,
      transformCallback,
      unregisterCallback(id) { callbacks.delete(id); },
      runCallback,
      postMessage() {},
      convertFileSrc(value) { return value; },
      async invoke(command) {
        if (Object.hasOwn(fixtures, command)) return fixtures[command];
        if (command === 'plugin:event|listen') return nextEvent++;
        if (command === 'plugin:event|unlisten') return null;
        if (command === 'plugin:window|is_maximized') return false;
        if (command === 'plugin:window|inner_size') return { width: 1040, height: 700 };
        if (command === 'plugin:window|scale_factor') return 1;
        if (command === 'check_path' || command === 'save_config' || command === 'save_settings' ||
            command === 'save_bindings' || command === 'reset_bindings' || command === 'open_link' ||
            command === 'open_logs' || command === 'stop_process' || command === 'pc_fix' ||
            command === 'import_saves') return null;
        if (command.startsWith('plugin:window|') || command.startsWith('plugin:webview|')) return null;
        return null;
      },
    };
  })();`
}

class CdpClient {
  constructor(url) {
    this.socket = new WebSocket(url)
    this.nextId = 0
    this.pending = new Map()
  }

  async connect() {
    await new Promise((resolveOpen, rejectOpen) => {
      this.socket.onopen = resolveOpen
      this.socket.onerror = rejectOpen
    })
    this.socket.onmessage = event => {
      const message = JSON.parse(event.data)
      const pending = this.pending.get(message.id)
      if (!pending) return
      this.pending.delete(message.id)
      if (message.error) pending.reject(new Error(JSON.stringify(message.error)))
      else pending.resolve(message.result)
    }
  }

  call(method, params = {}) {
    const id = ++this.nextId
    return new Promise((resolveCall, rejectCall) => {
      this.pending.set(id, { resolve: resolveCall, reject: rejectCall })
      this.socket.send(JSON.stringify({ id, method, params }))
    })
  }

  async evaluate(expression) {
    const result = await this.call('Runtime.evaluate', {
      expression,
      returnByValue: true,
      awaitPromise: true,
    })
    if (result.exceptionDetails) {
      throw new Error(
        result.exceptionDetails.exception?.description
          ?? result.exceptionDetails.text
          ?? 'Runtime.evaluate failed',
      )
    }
    return result.result.value
  }

  close() {
    this.socket.close()
  }
}

async function waitForPage() {
  const deadline = Date.now() + timeoutMs
  while (Date.now() < deadline) {
    try {
      const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json()
      const page = targets.find(target =>
        target.type === 'page' && (pageUrl || target.url?.includes('tauri.localhost')),
      )
      if (page?.webSocketDebuggerUrl) return page
    } catch {
      // The app is still starting.
    }
    await sleep(500)
  }
  throw new Error(`WebView2 debug endpoint did not become ready on port ${port}`)
}

async function waitForShell(client) {
  const deadline = Date.now() + timeoutMs
  while (Date.now() < deadline) {
    const ready = await client.evaluate(
      `Boolean(document.querySelector('[data-tab="Play"]') && document.querySelector('#app')?.children.length)`,
    )
    if (ready) return
    await sleep(500)
  }
  throw new Error('VODKA shell did not finish rendering')
}

async function collectSurface(client, surface) {
  return client.evaluate(`(() => {
    const skip = 'script, style, textarea, pre, code, #console-lines'
    const visible = element => {
      if (!element || element.closest(skip)) return false
      if (element.tagName === 'OPTION') return true
      const style = getComputedStyle(element)
      return style.display !== 'none' && style.visibility !== 'hidden' &&
        style.opacity !== '0' && element.getClientRects().length > 0
    }
    const entries = []
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
    let node
    while ((node = walker.nextNode())) {
      if (!visible(node.parentElement)) continue
      const text = node.data.trim()
      if (text) entries.push({ surface: ${JSON.stringify(surface)}, kind: 'text', text })
    }
    for (const element of document.querySelectorAll('*')) {
      if (!visible(element)) continue
      for (const name of ['placeholder', 'title', 'aria-label', 'aria-description', 'aria-placeholder', 'alt']) {
        const text = element.getAttribute(name)?.trim()
        if (text) entries.push({ surface: ${JSON.stringify(surface)}, kind: 'attribute:' + name, text })
      }
    }
    return entries
  })()`)
}

async function click(client, selector) {
  return client.evaluate(`(() => {
    const element = document.querySelector(${JSON.stringify(selector)})
    if (!element) return false
    element.click()
    return true
  })()`)
}

async function scan(client) {
  const surfaces = []
  const entries = []
  const paletteOpen = await client.evaluate(
    `document.querySelector('#palette-drawer')?.getAttribute('aria-hidden') === 'false'`,
  )
  if (paletteOpen && !await click(client, '[data-action="close-palette"]')) {
    throw new Error('Could not reset an already-open Palette Studio')
  }
  const capture = async surface => {
    await sleep(450)
    surfaces.push(surface)
    entries.push(...await collectSurface(client, surface))
  }

  for (const tab of ['Play', 'System', 'Saves', 'Mods', 'Logs']) {
    if (!await click(client, `[data-tab="${tab}"]`)) {
      throw new Error(`Could not open ${tab} tab`)
    }
    await capture(tab)
  }

  if (!await click(client, '[data-tab="Settings"]')) {
    throw new Error('Could not open Settings tab')
  }
  await sleep(450)
  for (const settingsTab of ['graphics', 'upscaling', 'quality', 'effects', 'keybinds', 'controller', 'game', 'folders', 'advanced', 'experimental']) {
    if (!await click(client, `[data-settings-tab="${settingsTab}"]`)) {
      throw new Error(`Could not open Settings/${settingsTab}`)
    }
    await capture(`Settings/${settingsTab}`)
    if (settingsTab === 'game') {
      if (!await click(client, '[data-action="open-palette"]')) {
        throw new Error('Could not open Palette Studio')
      }
      await capture('Palette')
      if (!await click(client, '[data-action="close-palette"]')) {
        throw new Error('Could not close Palette Studio')
      }
    }
  }

  if (entries.length < 1000 || surfaces.length < 10) {
    throw new Error(
      `UI scan coverage was unexpectedly small (${entries.length} entries across ${surfaces.length} surfaces)`,
    )
  }

  const findingsByKey = new Map()
  for (const entry of entries) {
    if (findUntranslated(entry.text).length === 0) continue
    const key = `${entry.kind}\0${entry.text}`
    const finding = findingsByKey.get(key) ?? {
      text: entry.text,
      kind: entry.kind,
      surfaces: new Set(),
    }
    finding.surfaces.add(entry.surface)
    findingsByKey.set(key, finding)
  }

  const findings = [...findingsByKey.values()]
    .map(finding => ({ ...finding, surfaces: [...finding.surfaces] }))
    .sort((a, b) => a.text.localeCompare(b.text))

  return { surfaces, entryCount: entries.length, findings }
}

function writeReport(report) {
  mkdirSync(outputDir, { recursive: true })
  writeFileSync(
    join(outputDir, 'localization-report.json'),
    `${JSON.stringify(report, null, 2)}\n`,
    'utf8',
  )

  const lines = [
    '# Localization completeness report',
    '',
    `- Language: \`${report.language ?? 'unknown'}\``,
    `- Surfaces checked: ${report.surfaces?.join(', ') || 'none'}`,
    `- Entries checked: ${report.entryCount ?? 0}`,
    `- Untranslated findings: ${report.findings?.length ?? 0}`,
    '',
  ]
  if (report.error) {
    lines.push('## Error', '', report.error, '')
  }
  if (report.findings?.length) {
    lines.push('## Findings', '', '| Kind | Surface | Text |', '|---|---|---|')
    for (const finding of report.findings) {
      lines.push(
        `| ${finding.kind.replaceAll('|', '\\|')} | ${finding.surfaces.join(', ').replaceAll('|', '\\|')} | ${finding.text.replaceAll('|', '\\|').replaceAll('\n', ' ')} |`,
      )
    }
    lines.push('')
  }
  writeFileSync(join(outputDir, 'localization-report.md'), `${lines.join('\n')}\n`, 'utf8')
}

let client
let latestReport
try {
  const page = await waitForPage()
  client = new CdpClient(page.webSocketDebuggerUrl)
  await client.connect()
  await client.call('Runtime.enable')
  if (pageUrl) {
    await client.call('Page.enable')
    if (fixturesPath) {
      const fixtures = JSON.parse(readFileSync(fixturesPath, 'utf8'))
      await client.call('Page.addScriptToEvaluateOnNewDocument', {
        source: buildMockScript(fixtures),
      })
    }
    await client.call('Page.navigate', { url: pageUrl })
    await sleep(750)
  }
  await waitForShell(client)
  const language = await client.evaluate('document.documentElement.lang')
  const scanResult = await scan(client)
  const summary = summarizeFindings(scanResult.findings)
  latestReport = {
    generatedAt: new Date().toISOString(),
    language,
    surfaces: scanResult.surfaces,
    entryCount: scanResult.entryCount,
    findings: scanResult.findings,
    summary,
  }
  writeReport(latestReport)
  if (language !== 'zh-CN') {
    console.error(`Expected zh-CN but launcher reported ${language}`)
    process.exitCode = 1
  }
  if (summary.total > 0) {
    console.error(`Found ${summary.total} untranslated UI strings`)
    process.exitCode = 1
  } else if (language === 'zh-CN') {
    console.log(`Localization complete: ${scanResult.entryCount} entries checked`)
  }
} catch (error) {
  const message = error instanceof Error ? error.message : String(error)
  writeReport({
    ...latestReport,
    generatedAt: latestReport?.generatedAt ?? new Date().toISOString(),
    error: message,
    findings: latestReport?.findings ?? [],
  })
  console.error(message)
  process.exitCode = 1
} finally {
  client?.close()
}
