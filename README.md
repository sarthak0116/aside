# Aside

A small floating box for macOS. Press a shortcut, ask Claude a question, and read the answer in the same box. The main Claude window never opens.

**Status:** early version for macOS.

## How it works

Aside runs the `claude` command-line tool in the background and shows the answer as it is written. It uses your existing Claude login, so it needs no API key. Questions count towards your normal Claude usage limits.

## Requirements

- macOS 26 or later
- [Claude Code](https://code.claude.com), installed and logged in

Windows and Linux versions are planned.

## Install

You need Swift 6.2 or later. Full Xcode is not required.

```sh
apps/macos/scripts/build-app.sh --install
open /Applications/Aside.app
```

## Use

| Keys | Action |
|---|---|
| Option+Shift+Space | Open or hide the box |
| Enter | Send |
| Shift+Enter | New line |
| Cmd+N | New chat |
| Esc | Hide the box |

The menu bar icon has options to change the shortcut and start Aside at login.

When an answer is a list of steps, press Follow to see one step at a time in a small box over the app you need them in.

Other settings are in a file. See [Settings](docs/settings.md).

Aside is an unofficial project and is not affiliated with Anthropic.
