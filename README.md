# Hemory

**What's in your blood, you don't forget.**

Shared memory for AI agents, written in [Blood](https://blood-lang.org). One native binary: the
`hemory` command, its MCP server, and a background daemon that holds every memory in RAM and keeps
the log on disk. Several agents in several sessions share one memory; nothing is reloaded per call.

A memory is one fact, decision, preference, command, bug or dead end: **what**, optionally **why**,
where it came from, when, which project it belongs to, and which revision it is. Memories belong to
a repository, or to `global` for preferences about you and facts about this machine.

<a href="https://raw.githubusercontent.com/mfarache/hemory/main/docs/hemory.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/hemory-cover.jpg">
    <img src="docs/hemory-preview.gif" alt="Hemory dashboard: 115,464 memories and counting, 277 ms cold start, 470 µs · 7.8 ms recall p50/p99, 82 MB resident. Click to play the one-minute film with sound." width="800">
  </picture>
</a>

<sub>The film: why this project exists and how fast it is, in one minute, with sound
([video file](docs/hemory.mp4)). The numbers on screen are measured on this Mac
([benchmarks](#benchmarks)); the film itself is generated, not a screen recording — every frame is
drawn with [Bloodshot](https://github.com/anomalyco/bloodshot), the code-first film studio by
[Dax Raad](https://x.com/thdxr).</sub>

## Quick start

```sh
scripts/install.sh                       # builds and installs the binary and the agent skill
                                         # (or: scripts/build.sh writes target/release/hemory)
export PATH="$PWD/target/release:$PATH"  # if you skipped the installer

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
  The hint compares with at most 1,000 memories that share the new one's rarest words, so a save
  costs about the same in a large store as in a small one. In a very large store, an old memory
  written only in very common words can be missed.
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
  place. A second thread owns the log and its disk syncs, so a recall never waits for the disk.
  It does wait for the other requests' CPU work, including indexing a save and finding its hints.
  A client that connects before the log has loaded simply waits on the socket.
- **Concurrency:** the daemon takes a file lock at start (a second one exits), accepts only the same
  user (peer uid check), and rejects a save or replace while that memory has a change in flight.
  Each write carries a request id, so a retry (even after a restart) is answered from the log and
  never saved twice. A client from another build asks the old daemon to stop and starts the new one.
- **Secrets:** saves whose text matches clear secret shapes (private keys, AWS/GitHub/OpenAI/
  Anthropic/Slack/Stripe/Google/npm/GitLab tokens, JWTs) are refused with a message that never
  repeats the secret. It is a last line, not a guarantee: agents are told never to save secrets.

## For agents

**Read this before wiring it up: the tools do not make an agent use memory.** Neither the skill
nor MCP guarantees a recall ever happens — the agent still has to decide memory is relevant, and
it cannot recall what it does not know it forgot. Saving is a judgement call no tool can make
either. What each layer does:

- **The skill** ([`skills/hemory/SKILL.md`](skills/hemory/SKILL.md), installed by
  `scripts/install.sh` to `~/.agents/skills` and `~/.claude/skills`, which Devin, Copilot CLI and
  OpenCode read) teaches *how* to use memory well. The agent loads it when its description looks
  relevant — *if* it does. Cheapest in context: only the name and description sit in the prompt
  until then. Needs `hemory` on `PATH`. Once this repository is public, the standard installer
  also finds it: `npx skills add <owner>/hemory --skill hemory` (add `-g` for every project).
- **The MCP server** ([`docs/mcp.md`](docs/mcp.md)) exposes `remember`, `recall`, `forget` as
  tools. For apps without a shell, or whose sandbox blocks the CLI or `~/.hemory`. Costs a few
  hundred tokens of tool definitions where those load up front. Same caveat: exposure is not use.
- **The standing instruction** ([`docs/agent-instructions.md`](docs/agent-instructions.md)) pasted
  into `AGENTS.md`/`CLAUDE.md` is always in context — the only layer that is. This is what makes
  recall likely.
- **A hook** ([`docs/hooks.md`](docs/hooks.md)) makes recall *automatic* at session start — the
  strongest trigger, where the client supports it. It still cannot force saves.

So the honest setup is skill **or** MCP for the how, plus the instruction or a hook for the when.
Verified end-to-end: a fresh session given the skill recalled memories saved earlier. Not
verified: that agents spontaneously reach for it — that varies by client and model, and is the
part to watch.

## Benchmarks

Measured on this Mac (Apple silicon, 10 cores) with `scripts/bench.sh`, release build, a fresh
daemon per size over a generated log: 20 words per memory from a skewed vocabulary of 20,000, 80%
in one repo scope, 10% global, 10% another repo. One run; expect p99 to vary by a few times.

| memories | cold start | recall over socket p50 / p99 | recall as a command p50 / p99 | save p50 / p99 | daemon memory |
|---|---|---|---|---|---|
| 1,000 | 6 ms | 40 µs / 215 µs | 3.1 ms / 16 ms | 5.1 ms / 15 ms | 5 MB |
| 100,000 | 277 ms | 470 µs / 7.8 ms | 3.4 ms / 18 ms | 6.6 ms / 27 ms | 82 MB |
| 1,000,000 | 3.3 s | 1.6 ms / 18 ms | 5.4 ms / 24 ms | 7.3 ms / 21 ms | 726 MB |

Reading the numbers:

- Recall as a command is mostly process start: `hemory version`, which never reaches the daemon,
  measures about 2.6 ms at p50 and 12–17 ms at p99 on this machine. The MCP server is already
  running, so it skips that cost.
- A save waits for one `F_FULLFSYNC` on macOS, about 5 ms. That is the price of confirming only
  what is on disk; `.Ordered` sync measured 0.8 ms but is not the strongest guarantee.
- Cold start is paid once per daemon start: the log is replayed and indexed before the first
  answer.

Search quality: `pkg/memory/quality_tests.blood` runs 30 realistic questions over 30 memories; 30 of
30 find the right memory in the top five. Keyword search does not know synonyms ("how do I install
dependencies" may miss "Use pnpm for installs"); semantic search is the next thing to try if that
matters.

### Versus Memorix (same machine, same session)

[Memorix](https://github.com/AVIDS2/memorix) is the closest public alternative: local-first memory
for coding agents over MCP, in TypeScript on SQLite (BM25 full-text here; its optional embedding
mode was off). These rows feed it the same corpus shape `hemory bench` generates — a skewed
20,000-word vocabulary, 20 words per memory — through its own SDK (`createMemoryClient`,
`quality: 'fast'`). Hemory's numbers are socket round trips; memorix's are *in-process* calls —
the fastest path each has.

| at 100,000 memories | hemory | memorix 2.6.0 |
|---|---|---|
| recall p50 / p99 | 272 µs / 7.6 ms | 12.8 ms / 112 ms |
| broad query p50 / p99 | — | 143 ms / 275 ms |
| cold start on existing store | 374 ms | 339 ms |
| store per record | 5–7 ms (full disk sync) | 1.9 ms |
| resident memory | 83 MB | ~250 MB |
| on disk | ~25 MB | 177 MB |
| whole-command call | 5.2 ms | ~3.0 s |

What is and is not comparable:

- The latency gap is architectural: hemory's daemon holds the whole index in RAM and answers over
  a socket; memorix queries SQLite per call. That is also why memorix's memory stays flat — it
  pays latency where hemory pays RAM.
- Memorix's cheaper store is not a like-for-like durability comparison: hemory's 5–7 ms is a
  confirmed `F_FULLFSYNC` on every save; a WAL write can confirm without that.
- Memorix is a much bigger product — bi-temporal validity, supersede chains, team features, 21
  client integrations, a TUI. Hemory is deliberately a primitive; if you need those features they
  matter more than microseconds.
- Memorix's own benchmark reports similar retrieval numbers on Windows (p50 ~3.8 ms specific,
  ~15 ms broad over 1,000 records), so this run sits in the expected range.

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
- One scope can take 16.7 million saves and replacements; past that the daemon stops and cannot reload that log.
- The daemon answers only the user that started it, on a local socket in `~/.hemory`.
- Blood is pre-alpha and pins to `0.0.24` in `workspace.blood`; the MCP package it uses is marked
  early by its authors. The log is the contract: if Hemory is ever rewritten, the data stays.

## Development

```
scripts/test.sh        # blood check + blood test (49 tests)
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
