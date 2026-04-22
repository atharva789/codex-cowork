# MCP Runtime Validation

Date: April 21, 2026  
Environment: `/Users/thorbthorb/Downloads/codex-cowork` on macOS, validated against the local Codex runtime and the live Codex Cowork store.

## Codex runtime inventory

Configured Codex marketplaces:

- `openai-bundled`

Enabled Codex plugins from `~/.codex/config.toml`:

- `build-web-apps@openai-curated`
- `computer-use@openai-bundled`
- `github@openai-curated`
- `gmail@openai-curated`
- `hugging-face@openai-curated`
- `vercel@openai-curated`

Configured Codex MCP servers:

- `computer-use`
- `supabase`

## Validation method

Validated with:

```bash
.build/arm64-apple-macosx/debug/CoworkImportCLI validate-mcp
```

The validator performs:

- a real `initialize` handshake against every configured Codex MCP server
- `tools/list`, `prompts/list`, and `resources/list` probes when the server advertises those capabilities
- launch validation for every imported Claude-compatible stdio server with a resolvable command

## Results

### Codex MCP servers

- `computer-use`
  Status: `failed`
  Reason: the bundled stdio server closed its output stream before replying to the MCP handshake.
  Impact: Codex Cowork cannot currently depend on the bundled Codex Computer Use MCP server for reliable automation on this Mac until the launch/runtime contract is fixed.

- `supabase`
  Status: `warning`
  Reason: the remote MCP endpoint returned HTTP `401`.
  Impact: Supabase automation is configured but not authenticated, so Codex Cowork must not claim live database side effects until auth is repaired.

### Imported Claude-compatible extensions

These launchable imported servers successfully completed the MCP handshake:

- `AWS API MCP Server`
  Healthy: yes
  Tools: 2

- `claude-code-connector`
  Healthy: yes
  Tools: 61

- `Control your Mac`
  Healthy: yes
  Tools: 1

- `Excel (By Anthropic)`
  Healthy: yes
  Tools: 11

- `gws-multiplugin`
  Healthy: yes
  Tools: 72

- `Kubernetes MCP Server`
  Healthy: yes
  Tools: 22
  Prompts: 1
  Resources: 5

- `PDF (By Anthropic)`
  Healthy: yes
  Tools: 3
  Resources: 1

- `Read and Send iMessages`
  Healthy: yes
  Tools: 4
  Resources: 1

- `whatsapp`
  Healthy: yes
  Tools: 13

## Interpretation

The most important result is not that "MCP works" in the abstract. It is that the live environment already has a strong imported MCP layer from Claude Desktop, and those imported stdio servers are healthier than the current Codex-native MCP inventory on this machine.

That means the near-term execution strategy for Codex Cowork should be:

1. Prefer imported healthy Claude-compatible stdio servers where available.
2. Treat Codex-native `supabase` as blocked until auth is fixed.
3. Treat bundled Codex `computer-use` as degraded until the stdio handshake issue is fixed.
4. Show this health data directly in the app so users can see which automation paths are truly live.

## Immediate follow-up work

- Add a first-class MCP health panel in the app and rerun validation from the UI.
- Route tasks toward healthy imported servers before falling back to draft-only execution.
- Repair `supabase` auth and add explicit login/token status to the runtime panel.
- Replace or patch the current `computer-use` Codex MCP launch path so it answers `initialize` correctly.
