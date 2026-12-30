# Security

Hemory is a local daemon and CLI. Its trust boundary is the Unix socket under
`HEMORY_HOME`: anything that can open the socket can read and write every
memory. Keep `HEMORY_HOME` private to your user.

The daemon refuses to store memories that look like secrets; it never redacts
or echoes them. The append-only log is the source of truth — treat a copy of it
as sensitive as the memories themselves.

## Reporting

Report a vulnerability by opening a private security advisory on GitHub
(**Security → Advisories → Report a vulnerability**) or, if none is available,
a private issue asking for contact. Please do not file a public issue for a
vulnerability.

## Scope

In scope: the `hemory` binary (CLI, MCP server, daemon), its log format and the
repo detection that keys repo memories. Out of scope: the Blood compiler and
standard library — report those upstream at
[blood-lang.org](https://blood-lang.org).

## Verification

`scripts/scan.sh` runs [HOL Blood Scanner](https://github.com/hashgraph-online/blood-scanner)
with `blood-scanner-baseline.toml`, which accepts the intentional findings
(secret-shaped test fixtures, process spawning, native code).
