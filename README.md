# claude-menubar

A lightweight macOS menu bar app that shows how much of your current Claude session you've used.

The menu bar shows a small gauge and your 5-hour session percentage. Click it to see when the session resets, how much time is left, and your weekly limits.

## Requirements

- macOS 14 or later
- Xcode or the Xcode Command Line Tools
- [Claude Code](https://code.claude.com/docs), signed in with a Claude subscription

The app looks for `claude` in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.

## Install

```bash
git clone https://github.com/pawfox/claude-menubar.git
cd claude-menubar
./install.sh
```

This builds `ClaudeUsage.app`, installs it to `~/Applications` and opens it. Run it again after pulling changes to update.

To start it automatically, choose **Open at Login** from the menu.

## How it works

The app runs `claude -p "/usage"` in the background and reads the percentages and reset times it prints. Claude Code handles the login, so the app never reads your token. Checking usage doesn't consume any of it.

To keep resource use low:

- It's native Swift with no dependencies, and is idle between checks.
- It checks every 5 minutes while your usage is changing, and slows to every 20 minutes when it isn't.
- It pauses while the Mac or its display is asleep.
- Opening the menu refreshes numbers that are more than a minute old.

The intervals are set at the top of `Sources/AppDelegate.swift`.

## Troubleshooting

- **"Claude Code CLI not found"**: install Claude Code, or make sure `claude` is in one of the folders listed above.
- **The menu shows another error**: run `claude -p "/usage"` in a terminal. If that works, a Claude Code update may have changed the output format, which is parsed in `Sources/UsageParser.swift`.

## Uninstall

Turn off **Open at Login**, quit the app from its menu, then delete `~/Applications/ClaudeUsage.app`.

---

This is an unofficial project and is not affiliated with Anthropic.
