# MCP setup

`hemory mcp` is a stdio MCP server offering three tools that talk to the same daemon as the
command line:

| Tool | Arguments | What it does |
|---|---|---|
| `recall` | `query` (optional; leave out for recent), `limit` (1–50, default 5), `global` (bool), `repo` (path) | Searches this repository plus global memories; returns the best few, labelled as information |
| `remember` | `what`, `why`, `kind` (`decision`, `preference`, `fact`, `command`, `bug`, `dead_end`), `topic`, `source`, `global` (bool), `replaces` (`ID@REV`), `repo` (path) | Saves a memory (repo by default) and prints similar ones already saved |
| `forget` | `id`, `rev`, `repo` (path) | Forgets a memory at the revision recall showed |

`repo` is an optional path inside the project. Use it when the app starts MCP servers outside your
working directory (or with `~/.config` as the working directory): without a detectable repository,
`remember` fails with a message instead of saving to the wrong scope, and `recall` searches global
only. Better still, pass `--repo /path/to/project` when the app lets you set arguments, or point
`HEMORY_HOME` at the same directory the CLI uses if you override it.

Replace `/full/path/to/hemory` below with the built binary (for example
`~/Documents/workspaces/learn/blood/hemory/target/release/hemory`, or a copy in `~/.local/bin`).

## Devin CLI / Devin Desktop

User-level `~/.config/devin/mcp_config.json` (merge into `mcpServers`):

```json
{
  "mcpServers": {
    "hemory": {
      "command": "/full/path/to/hemory",
      "args": ["mcp", "--repo", "/path/to/project"],
      "transport": "stdio"
    }
  }
}
```

Project-level `.devin/config.json` accepts the same `mcpServers` block. Omit `--repo` when the
session's working directory is inside the project.

## GitHub Copilot CLI

User-level `~/.copilot/mcp-config.json` (merge into `mcpServers`):

```json
{
  "mcpServers": {
    "hemory": {
      "type": "stdio",
      "command": "/full/path/to/hemory",
      "args": ["mcp", "--repo", "/path/to/project"],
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
      "command": ["/full/path/to/hemory", "mcp", "--repo", "/path/to/project"],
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
  | hemory mcp --repo /path/to/project
```

should print an `initialize` result whose `instructions` describe the three tools, then a tool list
containing `recall`, `remember` and `forget`. The server speaks both the handshake-era protocol
(`initialize`) and the newer handshake-free one through Blood's `mcp` package.

After wiring it up, the standing instruction in [`agent-instructions.md`](agent-instructions.md)
still matters: MCP exposes the tools, but the model has to choose to recall and remember.
