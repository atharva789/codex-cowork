# Codex Cowork Ultra Automation Spec

Date: April 21, 2026

This spec is grounded in:

- the current local Codex runtime inventory and MCP validation in [MCP_RUNTIME_VALIDATION_2026-04-21.md](./MCP_RUNTIME_VALIDATION_2026-04-21.md)
- Anthropic's current Cowork, Claude in Chrome, plugins, Dispatch, and computer-use docs
- current Chrome extension platform capabilities and the official MCP specification

## Product goal

Build a local-first automation system that does everything Claude Cowork does well, while also covering the execution classes Claude still constrains:

- private local MCP servers and loopback-only tools
- browser workflows that run in background tabs without stealing focus
- multi-account automation across Gmail and Google Workspace
- task execution that proves side effects instead of emitting placeholder markdown
- long-running, multi-step workflows that hop between MCP servers, browser tabs, shell, filesystem, and desktop actions

## Current external baseline

### What Anthropic's current stack already does

- Claude in Chrome can read pages, fill fields, click elements, create and organize tabs, and operate with either "ask before acting" or more autonomous behavior depending on permissions and mode.  
  Source: https://support.claude.com/en/articles/12012173-get-started-with-claude-in-chrome  
  Permissions detail: https://support.claude.com/en/articles/12902446-claude-in-chrome-permissions-guide

- Dispatch gives Cowork a continuous thread across phone and desktop.  
  Source: https://support.claude.com/en/articles/13947068-assign-tasks-from-anywhere-in-claude-cowork

- Cowork computer use prioritizes connectors, then browser control, then direct screen interaction.  
  Source: https://support.claude.com/en/articles/14128542-let-claude-use-your-computer-in-cowork

- Cowork scheduled tasks only run while the machine is awake and Claude Desktop is open.  
  Source: https://support.claude.com/en/articles/13854387-schedule-recurring-tasks-in-cowork

- Cowork plugins exist, but custom connectors must be reachable by Anthropic over the public internet. That excludes many local-only and private-network automation patterns.  
  Source: https://support.claude.com/en/articles/13837440-use-plugins-in-cowork

### What Chrome and MCP officially support today

- Chrome exposes first-class APIs for tabs, tab groups, side panel UI, debugger sessions, downloads, and native messaging.  
  Sources:  
  https://developer.chrome.com/docs/extensions/reference/api/tabs  
  https://developer.chrome.com/docs/extensions/reference/api/tabGroups  
  https://developer.chrome.com/docs/extensions/reference/api/sidePanel  
  https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging

- MCP natively models tools, prompts, resources, and multiple transports, and the official Inspector exists specifically to debug real server behavior rather than trusting config alone.  
  Sources:  
  https://modelcontextprotocol.io/docs/concepts/architecture  
  https://modelcontextprotocol.io/docs/tools/inspector  
  https://modelcontextprotocol.io/docs/concepts/transports

## Strategic thesis

Claude Cowork is strongest today at elegant user flow and polished connector/browser escalation. Codex Cowork can beat it by focusing on execution depth rather than just interaction polish.

The winning direction is:

- local/private MCP first
- browser extension plus native host for background browser control
- verified artifact and side-effect proofs
- multi-layer instruction scoping
- workflow state machines that survive long runs, app restarts, and partial failure

## The core differentiators

### 1. Private MCP fabric

Claude's plugin model still depends heavily on publicly reachable connector endpoints. Codex Cowork should treat local stdio, loopback HTTP, Tailscale-only services, lab VLAN services, and SSH-tunneled MCP servers as first-class.

Requirements:

- stdio, streamable HTTP, and local loopback MCP support
- per-server health checks
- auth state inspection
- per-project MCP allowlists
- fallback ordering based on live health, not just config presence

### 2. Browser automation that lives in its own tab universe

The browser connector should not require the user to keep automation tabs in the foreground.

Requirements:

- a dedicated `Codex Cowork` tab group
- background tab creation with `active: false`
- read/write/click form control through content scripts
- tab group management
- downloads
- debugger-backed network and console visibility
- native host messaging so the desktop app can orchestrate browser actions directly
- ask vs skip mode for mutating actions

### 3. Verified side effects

A completed task must provide proof.

Proof objects should include:

- Gmail draft ID or thread ID
- Google Docs or Sheets URL
- Supabase mutation receipt
- filesystem artifact path
- browser screenshot before/after
- DOM verification snapshot
- MCP tool call transcript

If there is no proof, the run is not complete.

### 4. Instruction stack

Codex Cowork should keep four explicit layers:

1. general system instructions
2. project instructions
3. task-specific instructions
4. ephemeral run directives

This stack should be visible, editable, and injected into every orchestration prompt and workflow plan.

### 5. Workflow engine for multi-step automation

The product should execute directed graphs, not one-shot prompts.

Every complex task needs:

- decomposition into steps
- typed checkpoints
- side-effect verification between steps
- retry semantics at the step level
- resumption after interruption
- durable thread history with the reasoning and tool trail

## Feature programs

### Program A: Multi-account recruiting autopilot

Goal:

- monitor multiple school Gmail accounts
- discover candidate/company context from Google Docs, Sheets, Drive, and LinkedIn
- look up recruiter activity in background tabs
- draft tailored outreach variants
- log send state and follow-up cadence to Supabase
- create calendar follow-up placeholders

Required building blocks:

- `gws-multiplugin`
- Gmail plugin
- Supabase MCP
- browser connector
- schedule engine
- proof objects for draft creation and logging

### Program B: Research radar to action loop

Goal:

- poll arXiv, Hugging Face papers, GitHub repos, and lab sites
- cluster changes by project
- produce a weekly ranked brief
- update a Sheet or Doc
- draft outreach emails to relevant professors or labs

Required building blocks:

- Hugging Face plugin
- GitHub plugin
- browser connector for lab sites
- Google Workspace MCP
- Gmail draft creation
- scheduled workflows

### Program C: Browser-native ops worker

Goal:

- reserve a background tab group
- log into sites with stored profiles or human approval
- open issue trackers, dashboards, admin portals, and documentation in parallel
- scrape, fill, and submit with verifiable checkpoints
- keep all activity out of the user's active tabs

Required building blocks:

- Chromium connector
- native host bridge
- ask vs skip policy engine
- screenshot and DOM verification
- downloads and upload helpers

### Program D: Coding automation orchestrator

Goal:

- use MCP servers, shell, git, browser docs, and curated plugins together
- run deep codebase workflows from a project thread
- preserve plan, execution, and artifact history in-thread

Required building blocks:

- claude-code-connector equivalent powered by Codex
- GitHub plugin
- build-web-apps plugin
- local filesystem and git proof objects
- thread-level reply/continue support

## Browser connector architecture

## Extension layer

- MV3 service worker
- side panel operator UI
- content script for DOM reads/writes
- debugger attach/detach
- tab and tab-group orchestration

## Native bridge layer

- Chrome native messaging host
- JSON message contract between browser and desktop app
- browser-state push from extension to desktop
- desktop-issued browser commands back to extension

## Desktop orchestration layer

- background run state machine
- policy gate for ask vs skip
- artifact capture and verification
- thread transcript persistence

## Command contract examples

- `browser.open_tab { url, active=false, group="codex-cowork" }`
- `browser.snapshot_page { tab_id }`
- `browser.fill { tab_id, selector, value }`
- `browser.click { tab_id, selector }`
- `browser.create_group { tab_ids, title }`
- `browser.attach_debugger { tab_id }`
- `browser.download { url, filename }`

## Acceptance criteria

### MCP runtime

- every configured MCP server has a health state: healthy, warning, failed, unsupported
- the app shows tool, prompt, and resource counts when validation succeeds
- tasks route toward healthy servers first

### Browser connector

- Codex Cowork can open and manage its own background tab group without stealing focus
- ask mode returns approval requests for destructive browser actions
- skip mode performs the same actions without prompting
- the extension can read and write forms on non-focused tabs
- the extension can attach the Chrome debugger and expose network/console metadata

### Workflow execution

- every run produces a readable thread history
- every mutating step records proof of side effect
- tasks do not complete in seconds unless the side effect is actually verified
- failures are classified by auth, transport, tool, browser, or policy cause

## Immediate implementation order

1. Fix live MCP health and routing in the app using the validator.
2. Repair the failing Codex-native MCPs on this machine: `computer-use` and `supabase`.
3. Finish the browser native-host bridge so the new Chromium connector is app-addressable.
4. Replace draft-only communication recipes with real Gmail and Google Workspace tool execution.
5. Add proof objects and side-effect verification to every mutating task type.
6. Add schedule creation/editing and approval checkpoints for complex browser workflows.
