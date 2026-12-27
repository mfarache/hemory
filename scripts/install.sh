#!/bin/sh
# Installs hemory: builds the release binary, puts it in a bin directory, and copies the agent
# skill where agents look for it.
#
#   scripts/install.sh                    # binary to ~/.local/bin, skill to ~/.agents/skills
#   scripts/install.sh --bin-dir DIR      # binary elsewhere
#   scripts/install.sh --no-skill         # only the binary
#   scripts/install.sh --no-bin           # only the skill
#
# ~/.agents/skills is read by Devin CLI, GitHub Copilot CLI and OpenCode. The skill is also
# copied to ~/.claude/skills when ~/.claude exists. Pass --skill-dir DIR for another location
# (repeatable).
set -eu
cd "$(dirname "$0")/.."

BIN_DIR="$HOME/.local/bin"
DO_BIN=1
DO_SKILL=1
SKILL_DIRS=""

while [ $# -gt 0 ]; do
	case "$1" in
		--bin-dir) BIN_DIR=$2; shift 2 ;;
		--skill-dir) SKILL_DIRS="$SKILL_DIRS $2"; shift 2 ;;
		--no-skill) DO_SKILL=0; shift ;;
		--no-bin) DO_BIN=0; shift ;;
		-h|--help) sed -n '2,13p' "$0"; exit 0 ;;
		*) echo "install.sh: unknown argument: $1 (try --help)" >&2; exit 2 ;;
	esac
done

if [ $DO_BIN -eq 1 ]; then
	scripts/build.sh
	mkdir -p "$BIN_DIR"
	cp target/release/hemory "$BIN_DIR/hemory"
	chmod 755 "$BIN_DIR/hemory"
	echo "installed binary: $BIN_DIR/hemory"
	case ":$PATH:" in
		*":$BIN_DIR:"*) ;;
		*) echo "note: $BIN_DIR is not on PATH; add it so agents can run hemory" >&2 ;;
	esac
fi

if [ $DO_SKILL -eq 1 ]; then
	if [ -z "$SKILL_DIRS" ]; then
		SKILL_DIRS="$HOME/.agents/skills"
		[ -d "$HOME/.claude" ] && SKILL_DIRS="$SKILL_DIRS $HOME/.claude/skills"
	fi
	for dir in $SKILL_DIRS; do
		mkdir -p "$dir/hemory"
		cp skills/hemory/SKILL.md "$dir/hemory/SKILL.md"
		echo "installed skill:  $dir/hemory/SKILL.md"
	done
fi
