# Localization Completeness Gate Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Block Chinese VODKA releases when any user-facing English UI remains.

**Architecture:** A Node built-in CDP scanner launches the built Tauri app,
walks every major UI surface, classifies collected strings through a small
allowlist, and writes reports. GitHub Actions runs the scanner after build and
before packaging; any remaining generic English fails the job.

**Tech Stack:** Node.js 24, WebView2 CDP, PowerShell, GitHub Actions

**Spec:** `docs/superpowers/specs/2026-12-11-localization-completeness-gate-design.md`

## Global Constraints

- Existing hand-written translations always take precedence.
- Scanner errors and incomplete reports block publication.
- Upload the localization report even when the gate fails.
- Do not add npm dependencies.
- Ignore paths, versions, filenames, keys, units, language autonyms, and
  VODKA/DLSS/FSR/XeSS/NVIDIA/RTX/DirectStorage technical names.

## Review Focus

- A legitimate mixed Chinese/technical string must not fail the gate.
- A new generic English sentence must fail the gate.
- Paths and GPU names containing many Latin characters must remain allowed.
- App startup or CDP timeouts must fail closed.
- The current build must pass only after the remaining “newest” label is
  translated.

---

### Task 1: Add the remaining dynamic translation

**Files:**
- Modify: `overlay/launcher/src/zh-overlay.ts`

**Interfaces:**
- Produces: `DYNAMIC_RULES` behavior for `<path> · newest <date>`.

- [ ] **Step 1: Add a failing scanner fixture**

Add `"C:\\\\data · newest 2026/12/11"` to the localization-rule test from
Task 2 and expect one untranslated candidate.

- [ ] **Step 2: Run the test and confirm the fixture fails**

Run: `node scripts/localization-rules.test.mjs`

Expected: FAIL because `newest` remains untranslated.

- [ ] **Step 3: Add the dynamic rule**

Add a rule matching `^(.+) · newest (.+)$` and returning
`${m[1]} · 最新 ${m[2]}`.

- [ ] **Step 4: Re-run the test**

Run: `node scripts/localization-rules.test.mjs`

Expected: PASS.

### Task 2: Add the pure localization classifier and self-test

**Files:**
- Create: `scripts/localization-rules.mjs`
- Create: `scripts/localization-rules.test.mjs`

**Interfaces:**
- Produces: `findUntranslated(text: string): string[]`
- Produces: `shouldIgnoreText(text: string): boolean`
- Produces: `summarizeFindings(findings): { total: number, texts: string[] }`

- [ ] **Step 1: Write failing assertions**

Assert that these pass:

```js
findUntranslated("VODKA v0.5.5 · 快速设置")
findUntranslated("NVIDIA GeForce RTX 4060 笔记本 GPU · 8 GB 显存")
findUntranslated("C:\\Users\\Re\\AppData\\Roaming\\app.skuza.vodka")
findUntranslated("DLSS FG + MFG-Unlocker")
```

Assert that these fail:

```js
findUntranslated("Start Game")
findUntranslated("All settings")
findUntranslated("C:\\data · newest 2026/12/11")
```

- [ ] **Step 2: Run the test and verify it fails**

Run: `node scripts/localization-rules.test.mjs`

Expected: FAIL because the module does not exist.

- [ ] **Step 3: Implement the classifier**

Use exact allowlisted technical values, path/version/filename regexes, and
generic Latin-word residue detection. Treat strings containing CJK as valid
only when the remaining Latin content is allowlisted.

- [ ] **Step 4: Re-run the test**

Run: `node scripts/localization-rules.test.mjs`

Expected: PASS.

### Task 3: Add the CDP UI scanner

**Files:**
- Create: `scripts/check-ui-localization.mjs`

**Interfaces:**
- Consumes: `findUntranslated` and `summarizeFindings` from
  `scripts/localization-rules.mjs`
- Produces: `localization-report.json`
- Produces: `localization-report.md`
- Exit code: `0` when complete, `1` when findings exist or startup fails.

- [ ] **Step 1: Add an argument and startup contract**

Accept `--port <number>` and `--output-dir <path>`. Poll
`http://127.0.0.1:<port>/json` until a Tauri page appears or a 30-second
timeout expires.

- [ ] **Step 2: Implement WebView traversal**

Click each top-level tab, each Settings sub-tab, and the Palette trigger.
Collect text nodes and the six UI attributes listed in the spec.

- [ ] **Step 3: Classify and write reports**

Write every finding with its surface, kind, and text. Write a Markdown summary
and exit nonzero when any finding remains.

- [ ] **Step 4: Test against the current local launcher**

Run the installed launcher with `--remote-debugging-port=9888`, point the
scanner at port `9888`, and confirm `0` findings after Task 1.

### Task 4: Gate the release workflow

**Files:**
- Modify: `.github/workflows/release.yml`

**Interfaces:**
- Consumes: built
  `src/launcher/src-tauri/target/release/larp-launcher.exe`
- Produces: uploaded `localization-report` artifact

- [ ] **Step 1: Create a Chinese portable config**

Before launch, write `{ "language": "zh-CN" }` to
`launcher-config.json` beside the built launcher.

- [ ] **Step 2: Run the scanner before packaging**

Start the launcher with
`WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9333`,
run `node scripts/check-ui-localization.mjs --port 9333 --output-dir dist/ui-check`,
and stop the process in `finally`.

- [ ] **Step 3: Upload the report on success and failure**

Use a pinned `actions/upload-artifact` step with `if: always()` and
`dist/ui-check`.

- [ ] **Step 4: Preserve fail-closed ordering**

Keep the scanner step before `Package release`; no release asset may be
produced when the scanner exits nonzero.

### Task 5: Verify the complete flow

**Files:**
- Modify only if verification finds a known translation gap.

**Interfaces:**
- Verifies all previous interfaces together.

- [ ] **Step 1: Run the classifier self-test**

Run: `node scripts/localization-rules.test.mjs`

Expected: PASS.

- [ ] **Step 2: Run the local full UI scan**

Expected: PASS with zero untranslated findings.

- [ ] **Step 3: Commit and push the gate**

Commit the overlay, scripts, workflow, spec, and plan.

- [ ] **Step 4: Run the GitHub Actions workflow manually**

Trigger `v0.5.5` with `force=true`.

Expected: every step succeeds and the localization report artifact is present.

- [ ] **Step 5: Confirm fail-closed behavior**

Run the classifier test containing the synthetic English sentence and confirm
it exits nonzero.
