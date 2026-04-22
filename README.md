# Codex Cowork

<p align="center">
  <img src="docs/assets/codex-cowork-logo.png" alt="Codex Cowork logo" width="160" height="160">
</p>

<p align="center">
  <strong>A native macOS automation workspace built for Codex, MCP, and long-running local agent work.</strong>
</p>

<p align="center">
  Claude-style project workflows, Codex-compatible execution, MCP-native runtime management, and import paths for existing Claude Cowork setups.
</p>

<p align="center">
  <img alt="CI" src="https://img.shields.io/github/actions/workflow/status/atharva789/codex-cowork/ci.yml?branch=main&label=CI">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-14%2B-black">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.1-F05138">
  <img alt="Codex Compatible" src="https://img.shields.io/badge/Codex-compatible-white">
  <img alt="MCP" src="https://img.shields.io/badge/MCP-native-1f1f1f">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-8a8a8a">
</p>

## What It Is

Codex Cowork is a local-first desktop app for people who want Claude Cowork-style project organization, scheduled automation, and thread-based agent workflows, but powered by Codex-compatible runtime execution and open MCP integrations.

This repo is focused on a specific goal:

- Keep the ergonomics of a serious agent workspace.
- Let Codex drive execution, not just chat.
- Make MCP servers, imported tools, and local automation first-class.
- Recover existing Cowork context from Claude Desktop instead of forcing a cold restart.

## Why It Exists

Most desktop AI tools stop at one of these layers:

- good UI but weak execution
- strong CLI runtime but no usable workspace
- MCP support without project memory or schedule semantics
- browser automation without durable local artifacts or thread history

Codex Cowork is trying to close that gap with one opinionated stack:

- native SwiftUI macOS shell
- local SQLite store with run history and artifacts
- Codex CLI runtime detection and execution
- MCP inventory, validation, and marketplace plumbing
- Claude Cowork import for projects, schedules, extensions, and transcript recovery

## Current Capabilities

- Native macOS app shell with project, schedule, dispatch, and thread views.
- Local persistence for projects, task specs, runs, schedules, permissions, events, and compatible extensions.
- Codex runtime integration for account detection, MCP registry inspection, marketplace state, and task execution.
- Claude Cowork importer for projects, scheduled tasks, permissions, extensions, and recovered local session transcripts.
- MCP validation pipeline for configured Codex servers and imported Claude-compatible stdio servers.
- Chromium connector scaffold for sidepanel/browser-assisted automation.
- Packaged `.app` build flow and repeatable local verification CLI.

## Codex Compatibility

Codex Cowork is designed to sit on top of a locally installed Codex runtime instead of inventing a private execution protocol.

That means:

- Codex account status is surfaced inside the app.
- Codex MCP servers and marketplaces are inspectable from the UI.
- Codex CLI is used as the execution bridge for supported task flows.
- The app can import Claude-style extensions and normalize them into Codex-facing launch records.

This repo is intentionally marketed as **Codex-compatible**, not “Codex-themed”:

- it expects a real Codex installation
- it targets real MCP inventories
- it is structured so the desktop UX and runtime layer can evolve independently

## Repo Layout

- `Sources/CoworkCore`
  Shared models, persistence, scheduler, permission logic, importer code, and MCP validation.
- `Sources/CoworkDesktop`
  Native SwiftUI desktop shell, Codex runtime bridge, presentation state, and thread UI.
- `Sources/CoworkImportCLI`
  Migration and validation CLI for importing Claude data and checking runtime state.
- `Extensions/CodexCoworkChrome`
  Chromium connector scaffold for browser-side automation and background-tab workflows.
- `docs/`
  Product specs, runtime validation notes, and automation design documents.

## Importing From Claude Cowork

Codex Cowork can import:

- Claude Cowork-derived projects
- scheduled task definitions
- compatible Claude extensions / MCP launch records
- scoped permissions
- recovered local Claude session threads from app storage

Run the importer:

```bash
env CLANG_MODULE_CACHE_PATH=$PWD/.swift-cache/clang \
  SWIFTPM_MODULECACHE_OVERRIDE=$PWD/.swift-cache/swiftpm \
  swift run CoworkImportCLI
```

## Build And Run

Run tests:

```bash
env HOME=$PWD/.tmp-home \
  CLANG_MODULE_CACHE_PATH=$PWD/.swift-cache/clang \
  SWIFTPM_MODULECACHE_OVERRIDE=$PWD/.swift-cache/swiftpm \
  swift test
```

Package the app:

```bash
./scripts/package-app.sh release
```

Launch the packaged build:

```bash
./launch-codex-cowork.sh release
```

## Validation Utilities

Seed repeatable verification tasks:

```bash
.build/arm64-apple-macosx/debug/CoworkImportCLI verify-seed
```

Read back run results and artifacts:

```bash
.build/arm64-apple-macosx/debug/CoworkImportCLI verify-report
```

Validate Codex MCP servers and imported stdio servers:

```bash
.build/arm64-apple-macosx/debug/CoworkImportCLI validate-mcp
```

## Roadmap

- Wire more imported MCP tools into real task execution instead of draft-only fallbacks.
- Add a stronger Claude session parser for richer historical thread reconstruction.
- Expand browser automation from scaffolded connector support into end-to-end task execution.
- Add helper/service boundaries for more reliable background scheduling and wake behavior.
- Ship a tighter project/thread UX that matches the execution depth of the runtime.

## Status

This is an active, local-first macOS prototype with real runtime and importer work already in place. It is not yet a complete replacement for every Cowork behavior, but it already covers enough of the architecture to serve as a serious Codex-native automation base.

## License

MIT
