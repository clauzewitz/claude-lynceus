---
name: setup-statusline
description: >
  Helps set up the always-visible session status bar. Use when the user wants
  to install, configure, or troubleshoot the claude-lynceus statusline.
disable-model-invocation: true
---

# Setup Session Status Statusline

This skill installs the claude-lynceus statusline so it always appears at the
bottom of the Claude Code terminal.

## What it displays

Up to four lines. Segments without data are hidden, and a line with nothing
to show is hidden entirely.

- **Line 1**: 👤 user (`CLAUDE_USER_NICK` → git user.name → whoami),
  📌 session name, 🤖 model with 🚀 fast mode, ⚡ effort level,
  🎭 agent name (with `--agent`), 💰 session cost
- **Line 2**: 🌿 git branch with 🌲 worktree marker and name, +/- lines changed,
  🔀 open PR / GitLab MR with review state, 📦 context tokens used / auto-compact window (%)
- **Line 3**: ⏱️ 5-hour and 7-day rate limits with reset times
- **Line 4**: 📁 owner/repo, ⏳ session elapsed time,
  📥 context breakdown (cache reads · new input),
  ♻️ prompt cache (warm time left or cold, hit ratio, misses with likely cause), 💭 extended thinking

On narrow terminals (Claude Code passes the width in `COLUMNS`), each line
hides its optional segments, settings and identifiers first, so it fits.

## Installation Steps

1. Run the installer bundled with this plugin:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh" < /dev/null
```

It copies the statusline script to `~/.claude/lynceus-statusline.sh` (the `jq`
version, or the Python 3 version when `jq` is missing), backs up
`~/.claude/settings.json`, and merges the `statusLine` setting into it. A
`statusLine` that belongs to another tool is not replaced without consent. With
`< /dev/null` the nickname prompt is skipped and an existing nickname is kept.

If the script is not found, ask the user for the plugin path.

2. Check the exit code.

   **Exit code 2** means another tool's `statusLine` was found and kept. Show the
   user the current setting the installer printed, explain that replacing it leaves
   that setting only in the backup file, and ask whether to replace it. Only if the
   user explicitly agrees, run:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh" --replace-statusline < /dev/null
   ```

   Never add `--replace-statusline` without that consent, not even to fix another
   error. If the user declines, leave the setting alone and say that this
   statusline is not active.

   If the installer says it could not update `settings.json` (exit code 1), relay
   the manual steps it printed. If it says neither `jq` nor Python 3 is available, tell the
   user to install one of them and run it again.

3. Restart Claude Code to apply changes.

## Troubleshooting

- **Statusline not showing**: Check that `~/.claude/settings.json` has the
  `statusLine` field and restart Claude Code.
- **Blank output**: Ensure `jq` or `python3` is installed. If you add or remove `jq`
  later, run the installer again so the matching script is copied.
- **Stale git info**: The script caches git data for 5 seconds. Wait a moment
  after switching branches.
- **To remove**: Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/uninstall.sh"` (or use
  `/claude-lynceus:uninstall`) and restart Claude Code.
