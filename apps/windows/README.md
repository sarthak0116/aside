# Aside for Windows

A small floating box for Windows 11. Press a shortcut, ask Claude a question, and read the answer in the same box.

**Status:** first version. It can chat. Files, screenshots, the lens, speech, abilities, recent chats and settings are only in the macOS app so far.

## Requirements

- Windows 11
- [Claude Code](https://code.claude.com), installed and logged in

## Use

| Keys | Action |
|---|---|
| Alt+Shift+Space | Open or hide the box |
| Enter | Send |
| Shift+Enter | New line |
| Ctrl+. | Stop the answer |
| Ctrl+N | New chat |
| Esc | Hide the box |

Aside keeps running when the box is hidden. To quit, right-click its icon near the clock.

## Build

You need the .NET 10 SDK.

```sh
dotnet publish src/Aside --configuration Release --output build/Aside
```

The folder `build/Aside` then has everything Aside needs, and `Aside.exe` in it starts the app.
