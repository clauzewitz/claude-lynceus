---
description: Remove the claude-lynceus statusline and clean up configuration
---

Run the uninstall script to remove the claude-lynceus statusline:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/uninstall.sh"
```

If the script is not found, ask the user for the plugin path.

This will:
1. Back up `~/.claude/settings.json`, then remove the `statusLine` entry and the
   nickname (`env.CLAUDE_USER_NICK`) from it. A `statusLine` that belongs to
   another tool is left alone, and one that was replaced during install is not
   restored: it is in the `~/.claude/settings.json.backup.*` made at that time.
2. Delete `~/.claude/lynceus-statusline.sh` (and older names: `session-statusline.sh`, `claude-lynceusline.sh`)
3. Clean up any cache files

If it says it could not remove the settings (exit code 1), nothing was deleted.
Relay the manual steps it printed, and do not report the uninstall as complete.

After running, restart Claude Code for changes to take effect.
