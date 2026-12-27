# MCP setup

`hemory mcp` is a stdio MCP server offering three tools that talk to the same daemon as the
command line:

| Tool | Arguments | What it does |
|---|---|---|
| `recall` | `query` (optional; leave out for recent), `limit` (1–50, default 5), `global` (bool), `repo` (path) | Searches this repository plus global memories; returns the best few, labelled as information |
| `remember` | `what`, `why`, `kind` (`decision`, `preference`, `fact`, `command`, `bug`, `dead_end`), `topic`, `source`, `global` (bool), `replaces` (`ID@REV`), `repo` (path) | Saves a memory (repo by default) and prints similar ones already saved |
| `forget` | `id`, `rev`, `repo` (path) | Forgets a memory at the revision recall showed |

**Which repository?** Each call detects the project from its `repo` argument, else from the
server's working directory. If neither gives a repository, `remember` fails with a message
instead of saving to the wrong scope, and `recall` searches global only. Two safeguards follow:

- **Never put `--repo` in a user-level (global) config.** It would file every project's memories
  under that one repository. In user-level config, omit it: the agent passes `repo` per call, or
  the server's working directory identifies the project.
- In a **project-level** config you may pass `--repo` with that project's own path; it protects
  against an app that starts MCP servers with a different working directory.

Replace `/full/path/to/hemory` below with the installed binary (`scripts/install.sh` puts it in
`~/.local/bin`).

## Devin CLI / Devin Desktop

User-level `~/.config/devin/mcp_config.json` (merge into `mcpServers`):

```json
{
  "mcpServers": {
    "hemory": {
      "command": "/full/path/to/hemory",
      "args": ["mcp"],
      "transport": "stdio"
    }
  }
}
```

Project-level `.devin/config.json` accepts the same `mcpServers` block; only there may
`args` be `["mcp", "--repo", "/path/to/this/project"]`.

## GitHub Copilot CLI

User-level `~/.copilot/mcp-config.json` (merge into `mcpServers`):

```json
{
  "mcpServers": {
    "hemory": {
      "type": "stdio",
      "command": "/full/path/to/hemory",
      "args": ["mcp"],
      "tools": ["*"]
    }
  }
}
```

The same block works in VS Code's Copilot MCP configuration (`mcp.json`) with `"servers"` instead of
`"mcpServers"` if your editor uses that schema.

## OpenCode

`~/.config/opencode/opencode.json` (or a project `opencode.json`), merge into `mcp`:

```json
{
  "mcp": {
    "hemory": {
      "type": "local",
      "command": ["/full/path/to/hemory", "mcp"],
      "enabled": true
    }
  }
}
```

## Checking it

```sh
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"check","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  | hemory mcp
```

should print an `initialize` result whose `instructions` describe the three tools, then a tool list
containing `recall`, `remember` and `forget`. The server speaks both the handshake-era protocol
(`initialize`) and the newer handshake-free one through Blood's `mcp` package.

**MCP alone will not be used reliably.** Exposing the tools is not the same as the agent calling
them: the model still has to decide to recall and remember, and it cannot recall what it does not
know it forgot. Pair it with the standing instruction in
[`agent-instructions.md`](agent-instructions.md) (always in context) or a hook from
[`hooks.md`](hooks.md) (automatic recall), per the layering explained in the README's
[For agents](../README.md#for-agents) section. The skill (`skills/hemory/SKILL.md`) is not needed
for MCP users — the tool descriptions carry the same guidance.
