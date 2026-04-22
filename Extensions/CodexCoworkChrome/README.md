# Codex Cowork Browser Connector

This is a Chromium Manifest V3 browser connector scaffold for Codex Cowork. It is designed to compete with the current Claude in Chrome model in three areas:

- background automation tabs grouped separately from the user's personal browsing
- broad browser permissions with an explicit `ask` vs `skip` execution mode
- a bridge point for native desktop orchestration so Codex Cowork can drive the browser without keeping automation tabs in focus

## What the scaffold already does

- Opens background automation tabs with `active: false`
- Creates and reuses a dedicated `Codex Cowork` tab group
- Reads page snapshots through `chrome.scripting`
- Writes text into focused or selector-targeted fields through a content script
- Clicks page elements by selector
- Attaches Chrome debugger sessions
- Downloads files
- Exposes a side panel for permission mode and tab-state inspection
- Supports optional native messaging with a desktop bridge

## Current boundary

This scaffold is real browser-side code, but it is not yet wired into a production native host executable. The extension can manage browser state and execute direct page actions today; the final desktop bridge still needs to be installed so Codex Cowork can issue commands into the extension automatically.

## Files

- `manifest.json`: broad-permission extension manifest
- `background.js`: service worker and browser action executor
- `content.js`: DOM write/click helpers
- `sidepanel.html`, `sidepanel.css`, `sidepanel.js`: operator UI for ask/skip mode and background tab visibility
- `native-host/com.openai.codex.cowork.json.template`: native messaging host manifest template

## Packaging

From the repo root:

```bash
./scripts/package-browser-extension.sh
```

This copies the extension into `dist/CodexCoworkChrome` and zips it as `dist/CodexCoworkChrome.zip`.

## Loading in Chrome

1. Open `chrome://extensions`
2. Turn on Developer mode
3. Click `Load unpacked`
4. Select `dist/CodexCoworkChrome` or the source folder `Extensions/CodexCoworkChrome`

## Native messaging bridge

To let Codex Cowork control the extension directly, install a native host manifest under one of:

- `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/`
- `~/Library/Application Support/Chromium/NativeMessagingHosts/`

Use the provided template and replace:

- `__CODEX_COWORK_BRIDGE_PATH__` with the absolute path to the desktop bridge executable
- `__CHROME_EXTENSION_ID__` with the installed extension ID from `chrome://extensions`

The bridge executable should speak Chrome native messaging over stdin/stdout and translate browser commands into app-local runs, approvals, and status events.
