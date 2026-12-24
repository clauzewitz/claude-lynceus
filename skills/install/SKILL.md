---
description: Install the claude-lynceus statusline to always display at the bottom of your terminal
---

# Install Session Status Statusline

Follow these steps to install the claude-lynceus statusline:

## Step 1: Run the installer

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/install.sh" < /dev/null
```

It copies the statusline script to `~/.claude/lynceus-statusline.sh` (the `jq`
version, or the Python 3 version when `jq` is missing), backs up
`~/.claude/settings.json`, and merges the `statusLine` setting into it. A
`statusLine` that belongs to another tool is not replaced without consent. With
`< /dev/null` the nickname prompt is skipped and an existing nickname is kept.

If the script is not found, ask the user for the plugin path.

## Step 2: Check the exit code and output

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

Otherwise:

- If it says it could not update `settings.json` (exit code 1), relay the manual steps it
  printed. Do not report the install as complete.
- If it says neither `jq` nor Python 3 is available, tell the user to install
  one of them and run the installer again. For `jq`:
  - macOS: `brew install jq`
  - Ubuntu/Debian: `sudo apt-get install jq`
  - Arch: `sudo pacman -S jq`

## Step 3: Confirm

Tell the user:
- The statusline has been installed.
- They need to **restart Claude Code** for changes to take effect.
- After restart, the status bar will appear at the bottom of the terminal.
