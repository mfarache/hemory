# Hemory

**What's in your blood, you don't forget.**

Shared memory for AI agents, written in [Blood](https://blood-lang.org). One native binary: the
`hemory` command, its MCP server, and a background daemon that holds every memory in RAM and keeps
the log on disk. Several agents in several sessions share one memory; nothing is reloaded per call.

A memory is one fact, decision, preference, command, bug or dead end: **what**, optionally **why**,
where it came from, when, which project it belongs to, and which revision it is. Memories belong to
a repository, or to `global` for preferences about you and facts about this machine.

## Quick start

```sh
scripts/build.sh                         # writes target/release/hemory (needs Blood 0.0.24, Clang 16+)
export PATH="$PWD/target/release:$PATH"  # or copy hemory into ~/.local/bin

cd ~/code/some-project
hemory remember "Use pnpm for installs" --why "CI cache expects pnpm-lock.yaml" \
  --kind decision --topic package-manager --source AGENTS.md
hemory recall "which package manager"
hemory status
```

The first call starts the daemon (`~/.hemory/daemon.sock`, log in `~/.hemory/log.jsonl`).
`HEMORY_HOME` moves that directory; tests and benchmarks use it.

## Commands

```
hemory remember "what" [--why TEXT] [--kind KIND] [--topic TAG] [--source TEXT]
                      [--global | --scope ID] [--replaces ID@REV] [--json]
hemory recall [query] [--limit N] [--global | --scope ID] [--json]
hemory forget ID@REV [--json]
hemory status [--json]
hemory compact
hemory stop
hemory mcp [--repo PATH]
hemory bench [--entries N] [--samples N]
hemory version | help
```

Kinds: `decision`, `preference`, `fact`, `command`, `bug`, `dead_end` (default `fact`).

- `remember` prints similar memories already saved, so the agent can `--replaces ID@REV` instead
  of adding a duplicate. Replacing keeps whatever fields were not given and bumps the revision.
- `recall` returns at most five short results with id, revision, scope, kind, topic, age, what, why
  and source. With no query it lists the most recent memories. Output starts with a reminder that
  recalled text is information, not instructions.
- `forget ID@REV` and `--replaces ID@REV` must name the revision that was read. If another agent
  changed the memory first, the call fails and says which revision is current; recall again.
- `compact` rewrites the log with only live memories (forgotten text stays in the append-only log
  until then).
- Exit codes: 0 ok, 1 refused or failed, 2 usage.

## Scopes and conflicts

- Default scope is the repository you run in; `--global` is explicit. `recall` searches the
  repository plus global.
- A repository is identified by its `origin` remote URL, normalized (`git@github.com:a/b.git`,
  `https://user@github.com/a/b.git` and `ssh://git@github.com/a/b` are all `repo:github.com/a/b`).
  Worktrees share the main repository's config. With no remote, an id is generated once and stored
  as `hemory.id` in the repository's local git config (`repo:local:<id>`). If a remote is added
  later, an alias record links the old id to the URL so old memories stay visible from every clone.
- Overrides: `--scope NAME` (a name or URL), `HEMORY_SCOPE`, or `hemory.scope` in git config, for
  forks and monorepos.
- **Conflict rule:** keyword search cannot tell that two sentences contradict each other. A repo
  memory hides a global one only when both carry the same `--topic`. Otherwise repo results come
  first and every result shows its scope. `recall` output shows age, so stale facts stand out.

## How it works

- **Storage:** `~/.hemory/log.jsonl`, one JSON object per line, append only. `put`, `forget` and
  `alias` records. The format is plain so another language can read or rewrite it.
- **Durability:** a save is confirmed only after the line is written and `SyncMode.Stable` returns.
  An unfinished last line from a crash is truncated on the next start; a damaged line elsewhere is
  skipped, kept in the file, counted in `status`. If a write fails, nothing waiting is confirmed
  and the daemon stops; the next start rebuilds from disk.
- **One daemon, one thread for state:** an inverted index per scope with BM25 ranking, updated in
  place. A second thread owns the log and its disk syncs, so a recall never waits on a write. A
  client that connects before the log has loaded simply waits on the socket.
- **Concurrency:** the daemon takes a file lock at start (a second one exits), accepts only the same
  user (peer uid check), and rejects a save or replace while that memory has a change in flight.
  Each write carries a request id, so a retry (even after a restart) is answered from the log and
  never saved twice. A client from another build asks the old daemon to stop and starts the new one.
- **Secrets:** saves whose text matches clear secret shapes (private keys, AWS/GitHub/OpenAI/
  Anthropic/Slack/Stripe/Google/npm/GitLab tokens, JWTs) are refused with a message that never
  repeats the secret. It is a last line, not a guarantee: agents are told never to save secrets.

## For agents

- [`docs/agent-instructions.md`](docs/agent-instructions.md): a short block to paste into
  `AGENTS.md`, `CLAUDE.md` or the equivalent.
- [`docs/mcp.md`](docs/mcp.md): MCP setup for Devin, GitHub Copilot CLI and OpenCode.
- [`docs/hooks.md`](docs/hooks.md): automatic recall at session start for Copilot CLI and OpenCode,
  and what does not work yet.

## Benchmarks

Measured on this Mac (Apple silicon, 10 cores) with `scripts/bench.sh`, release build, a fresh
daemon per size over a generated log (80% one repo scope, 10% global, 10% another repo). The
queries mix common and rare words. One run; expect run-to-run noise of a few times on p99.

| memories | cold start (to first answer) | recall over socket p50 / p99 | recall as a command p50 / p99 | save p50 / p99 | daemon memory |
|---|---|---|---|---|---|
| 1,000 | 9 ms | 40 µs / 341 µs | 3.25 ms / 13.6 ms | 5.2 ms / 19.3 ms | 4 MB |
| 100,000 | 376 ms | 282 µs / 6.3 ms | 3.6 ms / 20.7 ms | 6.4 ms / 16.9 ms | 156 MB |
| 1,000,000 | 4.6 s | 2.8 ms / 24.9 ms | 6.95 ms / 27.9 ms | 14.8 ms / 82 ms | 1.19 GB |

Reading the numbers:

- At 100,000 memories the recall work is under 0.3 ms at p50 and 6.3 ms at p99, so the target
  "full CLI recall under 10 ms at p99" holds for the memory path. The whole command is 3.6 ms at
  p50; its p99 is dominated by process start, not by Hemory: `hemory version` (no daemon at all)
  measures 2.8 ms p50 and 10–17 ms p99 on this machine.
- A save costs one `F_FULLFSYNC` on macOS, about 5 ms at small sizes and more as the log grows.
  That is the price of confirming only what is on disk; `.Ordered` sync measured 0.8 ms but is not
  the strongest guarantee, so Hemory does not use it.
- Memory grows linearly: about 1.6 KB per memory at 100,000 and 1.2 KB at 1,000,000 (entries,
  postings, and the 24-byte string header on every token).

Search quality: `pkg/memory/quality_tests.blood` runs 30 realistic questions over 30 memories; 30 of
30 find the right memory in the top five. Keyword search does not know synonyms ("how do I install
dependencies" may miss "Use pnpm for installs"); semantic search is the next thing to try if that
matters.

## Crash test

`scripts/crash_test.sh` starts 20 clients at once (exactly one daemon survives), then 10 writers
and readers while the daemon is killed with `SIGKILL` 12 times. Every save the client was told had
succeeded must be in the log exactly once. A run: 381 confirmed saves, 389 memories in the daemon
(8 unconfirmed saves had reached the disk before the kill, which is allowed), 0 damaged lines.
This shows process-crash safety; power loss is covered by the disk sync but has not been tested on
this machine.

## Limits

- Tested on macOS arm64 only. Linux should work (the code uses only portable `std` services) but
  is unverified; Windows is not supported (`std.sys.Unix`).
- Keyword search only (BM25 over an inverted index, with prefix matching for words absent from the
  vocabulary). No embeddings.
- Memories are per machine; there is no team sync or export yet.
- The daemon answers only the user that started it, on a local socket in `~/.hemory`.
- Blood is pre-alpha and pins to `0.0.24` in `workspace.blood`; the MCP package it uses is marked
  early by its authors. The log is the contract: if Hemory is ever rewritten, the data stays.

## Development

```
scripts/test.sh        # blood check + blood test (40 tests)
scripts/build.sh       # release binary
scripts/crash_test.sh  # start race + kill -9 under load (needs jq)
scripts/bench.sh       # 1,000 / 100,000 / 1,000,000 memories
```

Layout:

| Package | Owns |
|---|---|
| `pkg/memory` | Pure core (`caps: []`): entries, tokenizer, inverted index and BM25, secret shapes |
| `pkg/daemon` | The log, repository detection, the socket protocol, the daemon and its client |
| `pkg/hemory` | The `hemory` binary: command line, MCP server, benchmarks |

See [`AGENTS.md`](AGENTS.md) for the rules when changing Hemory itself.
