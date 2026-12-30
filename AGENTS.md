# Hemory: guide for coding agents

Hemory is shared memory for AI agents, written in [Blood](https://blood-lang.org) 0.0.24. One
binary, `hemory`, is the command line, the MCP server and the daemon. Read
[README.md](README.md) first for what it does; this file is for changing it.

## Commands

| When | Run |
|---|---|
| While editing one package | `blood check pkg/memory` (or `pkg/daemon`, `pkg/hemory`) and `blood test pkg/memory` |
| Before you say you are done | `scripts/test.sh` (`blood check` + `blood test`), `blood lint`, `scripts/build.sh` |
| Supply-chain scan | `scripts/scan.sh` (needs `blood-scanner` in `~/.blood/bin`; accepted findings live in `blood-scanner-baseline.toml`) |
| Under load | `scripts/crash_test.sh` (needs `jq`; starts daemons under `HEMORY_HOME` temp dirs) |
| Speed | `scripts/bench.sh` or `target/release/hemory bench --entries 100000 --samples 200` |

`$HOME/.blood/bin` holds the pinned toolchain; the scripts add it to `PATH`. `blood pkg fetch` once
fetches `mcp`, `mcp.stdio` and `jsonrpc` (pinned in `package.lock`).

## Layout

| Package | Owns | Start reading at |
|---|---|---|
| `pkg/memory` | Pure (`caps: []`): `Entry`, `Kind`, tokenizer, `Index` (postings, BM25, top-k), secret shapes | `types.blood`, `index.blood` |
| `pkg/daemon` | Log lines and reader, repo detection, wire protocol, daemon state and handlers, the poll loop and writer thread, the client | `protocol.blood`, `server.blood`, `serve.blood` |
| `pkg/hemory` | `main` (argument parsing, commands), `mcp.blood` (MCP tools), `bench.blood` | `main.blood` |

`docs/` holds what agents paste into their own configs, and `skills/hemory/SKILL.md` is the skill
`scripts/install.sh` installs; keep both in step with the commands.

## How it fits together

- `pkg/daemon/server.blood` holds `State`: one `memory.Index` per scope, id → scope, request id →
  outcome, aliases, pending writes, connections. `State.handle` validates a request and either
  answers now (recall, status) or queues a `WriteJob` for the writer thread and answers later.
- `pkg/daemon/serve.blood` is the daemon: one thread owns `State` and a `Poll` queue; a second
  thread (a `fork` inside a `scope`) owns the log: it writes batches, calls
  `Fs.sync(..., .Stable)`, and reports the durable byte offset. `drain_done` applies, and answers,
  every pending job whose end offset is covered. A change is never visible or confirmed before it
  is on disk.
- The log is append-only JSON Lines (`put`, `forget`, `alias`). Startup replays it, truncates an
  unfinished last line, and counts damaged lines. `compact` writes a fresh file with
  `Fs.write_durable` (temp, sync, rename, directory sync) and reopens.
- `pkg/daemon/repo.blood` reads `.git/config` directly (no `git` subprocess on the hot path) so a
  recall does not pay for spawning git. It spawns git only to write a new `hemory.id`.
- `pkg/daemon/client.blood` is one request line, one answer line per connection. It starts the
  daemon detached when it cannot connect, waits for it, and replaces a daemon of another version
  (except when `auto_start` is false, as for `stop`).

## Rules

1. **`pkg/memory` stays pure.** No I/O, no services. It is the part worth reusing.
2. **The log format is a contract.** Adding optional fields is fine; never change the meaning of
   `put`/`forget`/`alias` or the entry fields without bumping `daemon.VERSION` and writing the
   migration. A daemon of another version is replaced on the next call, and the log must still load.
3. **Confirmed means on disk.** Never answer a write before the sync that covers it has returned.
   On a write or sync failure, fail the pending jobs and stop the daemon; do not keep serving from
   memory that is ahead of the disk.
4. **Revision checks are enforced in the daemon**, against the state after pending writes. Keep the
   pending-id guard; two agents replacing the same memory at once must not both win.
5. **Request ids dedupe writes**, including across restarts (rebuilt from the log). A retried
   request returns the original result and saves nothing.
6. **Scopes:** repo memories are keyed by the normalized `origin` URL or `repo:local:<id>`; never
   by folder path. A repo memory hides a global one only on the same non-empty `topic`.
7. **The secret check refuses; it never redacts or echoes the secret.** Its messages name the shape
   only. Do not weaken it into a suggestion.
8. **Recall output is labelled as information, not instructions** in the CLI and MCP text. Keep it.
9. **A bug fix comes with a test** that fails without it. Daemon tests run an in-process daemon in
   a `fork` over a `TempDir`; see `pkg/daemon/server_tests.blood`.
10. **Comments are rare and say why.** No history.

## Things that are easy to get wrong

- `daemon_main` listens before it loads the log, on purpose: clients that connect early wait in the
  accept queue. `wait_loaded` in the bench relies on `status` only answering after the load.
- A Unix socket path must be under ~100 bytes; `home.socket_path` falls back to `/tmp/hemory-*.sock`
  derived from the home path. `std.test.TempDir` paths are too long for sockets — tests work only
  because of that fallback.
- The writer thread opens the log per batch (`append_sync`). An open costs far less than the sync
  and keeps the writer free of a long-lived linear fd.
- `Channel`, `Sink`, `Waker` and `Fd` are linear and cannot be moved into a `fork`: the writer
  borrows them and `daemon_main` releases them with `defer`.
- `std.sys.Env` is not reachable from a forked task; `socket_path` reads no environment.
- `index.blood` packs each entry's text into one string and interns repeated fields, and a
  posting is one `u32` (doc above, count in the low byte). Doc numbers only grow (a replace takes
  a new one), which keeps postings sorted and makes "newer" mean "higher". Keep both properties.
- Remove from a `Vec` of plain values with `remove_copy`; `try_remove` and `remove` move one item
  at a time and made forget several times slower at 1,000,000 memories.
- `similar` runs on every save, on the thread that answers recalls. Keep its work bounded
  (`SIMILAR_CANDIDATES`, `SIMILAR_SCAN`), and check hint quality as well as time when changing it.
- Measure before and after with `hemory bench`, several runs: p99 varies a few times between runs.
- The tokenizer splits `camelCase` but not letter/digit runs, so `topic7` and `sha256` are single
  tokens. The prefix fallback runs only for query words absent from the vocabulary.
- `blood lint` must stay at 0 findings; `blood lint --fix` handles most `needless_clone` advice.
- Never test against the user's real `~/.hemory`: set `HEMORY_HOME` to a temp dir in every script
  and manual check, and stop the daemon you started.
