# Localization Completeness Gate

## Intent

Every Chinese VODKA release must be blocked unless the built launcher has no
untranslated user-facing English text. The gate protects future upstream
releases from silently publishing new English UI in the Chinese package.

## Goal

After building the Chinese launcher and before publishing, launch it with
Simplified Chinese enabled, inspect all major UI surfaces and UI attributes,
and fail the workflow with a concrete report when a non-technical English
string remains.

## Non-goals

- Automatically translating new strings.
- Translating console logs, paths, internal configuration values, keyboard
  key names, product names, units, or language autonyms.
- Validating native file-picker dialogs outside the WebView DOM.

## Approach

1. Run the built frontend bundle in headless Edge with a Tauri IPC mock
   populated from fixtures captured from the real launcher. GitHub-hosted
   Windows runners do not provide a desktop WebView2 window.
2. Visit Play, Setup, Settings, all five Settings tabs, Runtimes, Console, and
   the Palette drawer.
3. Collect visible text nodes and the `placeholder`, `title`, `aria-label`,
   `aria-description`, `aria-placeholder`, and `alt` attributes.
4. Remove allowlisted technical/proper names, paths, versions, filenames,
   controller/keyboard tokens, units, and language names.
5. If any generic Latin text remains, write a JSON and Markdown report and
   fail before the release packaging step.

## Constraints

- Existing hand-written translations always take precedence.
- The check must fail closed: an incomplete report or scanner error blocks
  publication.
- The workflow must upload the report even when the check fails.
- The scanner must use Node built-ins only; no new package dependency.

## Success Criteria

- The current `v0.5.5` build passes after translating the remaining dynamic
  “newest” path label.
- A synthetic untranslated string is rejected by the scanner self-test.
- The GitHub Actions release workflow runs the gate before packaging and a
  failing gate prevents a release.
