# GitHub Copilot CLI

## Shared and local configuration

`nix/modules/home/workstation.nix` links the shared instructions and skills
into `~/.copilot` and merges `copilot/mcp-config.json` into
`~/.copilot/mcp-config.json` (`copilot/merge-mcp.py`). Copilot no longer reads
`~/.claude`, so skills synced from claude.ai are not available in it.

A personal preToolUse hook (`~/.copilot/hooks/guard.json`, from
`agents/guard/guard.py`) denies imperative installs, `docker`, `npx` without a
lockfile, `pkill -f`, and GitHub web fetches.

Add work-only servers with `copilot mcp add`. Keep credentials in fnox and use
`${VARIABLE_NAME}` in MCP headers or environment values; Copilot does not
accept OpenCode's `{env:VARIABLE_NAME}` syntax.

OAuth sign-ins belong to each client, not the shared config. If a remote
server needs authentication, use `/mcp auth SERVER-NAME` in Copilot; do not
copy OpenCode's token storage.

## Verify discovery

```sh
copilot instruction list
copilot skill list
copilot mcp list
```

For an existing session, use `/skills reload` after changing skill locations
and `/mcp` to check server connections. Start a new session to reload changed
custom instructions.

OpenCode's bundled `opencode` and `report` skills are not filesystem skills;
local exports were installed on the Mac with `copilot skill add`. They remain guides
for OpenCode, not Copilot. The bundled `browser` skill requires OpenCode's
desktop browser tools and cannot be ported to Copilot CLI. Use the shared
`agent-browser` skill instead.
