# Hooks: automatic recall

Hooks make an agent recall without deciding to. Nothing here is installed by Hemory; these are
recipes to add yourself. The Copilot example follows the format already in
`~/.copilot/settings.json` on this machine and the hook reference; the OpenCode plugin follows the
plugin API of OpenCode 1.15 and is **untested** (it was not run against a live session).

What hooks can and cannot do:

- **Recall at session start** works in both agents: the hook prints recent memories for the
  session's directory and the agent starts with them in context.
- **Recall on every prompt** is not available as a plain command hook in Copilot CLI: its
  `userPromptSubmitted` command hooks have their output dropped (only SDK programmatic hooks can
  rewrite or add context). The model calling the `recall` tool, plus the standing instruction, is
  the per-prompt path there.
- **Remembering** stays a judgement call. A stop hook that nags the agent to save something costs
  more tokens than it usually returns; the standing instruction and `remember`'s duplicate hints
  do more.

## GitHub Copilot CLI

Create `~/.copilot/hooks/hemory-session.sh`:

```sh
#!/bin/sh
# Prints recent Hemory memories for the session's directory as Copilot session context.
# Input: JSON on stdin (cwd, source, ...). Output: {"additionalContext": "..."} or nothing.
input=$(cat 2>/dev/null)
dir=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$dir" ] && cd "$dir" 2>/dev/null || exit 0
out=$(hemory recall 2>/dev/null) || exit 0
case "$out" in
  ""|"No matching memories.") exit 0 ;;
esac
printf '%s' "$out" | jq -Rs '{additionalContext: .}'
```

Make it executable (`chmod +x ~/.copilot/hooks/hemory-session.sh`) and add it to the
`sessionStart` list in `~/.copilot/settings.json` (keep any existing entries):

```json
{
  "hooks": {
    "sessionStart": [
      {
        "type": "command",
        "bash": "sh '/Users/you/.copilot/hooks/hemory-session.sh'",
        "timeoutSec": 10
      }
    ]
  }
}
```

The hook needs `hemory` on the `PATH` Copilot runs hooks with, and `jq`. If the session starts
outside a repository, `hemory recall` searches global memories only.

## OpenCode

OpenCode 1.15 loads `.js` plugins from `~/.config/opencode/plugins/` or `.opencode/plugins/`. A
plugin can add the Hemory tools to the agent's tool list and prepend recent memories to the first
user message of a session. This example is **untested**; adjust it to your OpenCode version.

```js
// ~/.config/opencode/plugins/hemory.js
import { execFile } from "node:child_process";
import { promisify } from "node:util";

const run = promisify(execFile);
const hemory = async (cwd, args) => {
  const { stdout } = await run("hemory", args, { cwd, timeout: 4000 }).catch(() => ({ stdout: "" }));
  return stdout.trim();
};

export const HemoryPlugin = async ({ directory }) => {
  const seen = new Set();
  return {
    tool: {
      hemory_recall: {
        description: "Search project memories (decisions, preferences, facts, commands, bugs, dead ends) for this repository and global.",
        args: { query: { type: "string", description: "What to look for" } },
        async execute(args, ctx) {
          return (await hemory(ctx.directory ?? directory, ["recall", args.query ?? ""])) || "No matching memories.";
        },
      },
      hemory_remember: {
        description: "Save a memory for this repository (or global=true for preferences about the user).",
        args: {
          what: { type: "string", description: "One clear sentence" },
          why: { type: "string", description: "Why it matters" },
          kind: { type: "string", enum: ["decision", "preference", "fact", "command", "bug", "dead_end"] },
          topic: { type: "string", description: "Short tag" },
          global: { type: "boolean", description: "Save for every project" },
        },
        async execute(args, ctx) {
          const argv = ["remember", args.what];
          if (args.why) argv.push("--why", args.why);
          if (args.kind) argv.push("--kind", args.kind);
          if (args.topic) argv.push("--topic", args.topic);
          if (args.global) argv.push("--global");
          return (await hemory(ctx.directory ?? directory, argv)) || "Saved.";
        },
      },
    },
    "chat.message": async (input, output) => {
      if (!input.sessionID || seen.has(input.sessionID)) return;
      seen.add(input.sessionID);
      const recent = await hemory(directory, ["recall"]);
      if (!recent || recent === "No matching memories.") return;
      output.parts.push({ type: "text", text: recent, synthetic: true });
    },
  };
};
```

Simpler alternative: configure the MCP server (see [`mcp.md`](mcp.md)) so OpenCode exposes
`recall`, `remember` and `forget` without a plugin, and rely on
[`agent-instructions.md`](agent-instructions.md) for the trigger.

## Why not a hook for everything

A hook that runs on every prompt costs a process start (about 3 ms for `hemory recall` on this
machine, more under load) and tokens for whatever it injects. Session-start recall plus a model
that calls `recall` when it needs more is the cheaper default. Measure with real sessions before
adding more hooks.
