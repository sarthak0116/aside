# Aside for Windows

A small floating box for Windows 11. Press a shortcut, ask Claude a question, and read the answer in the same box.

**Status:** first version. It can chat, also about files and screenshots. The lens, speech, abilities, recent chats and settings are only in the macOS app so far.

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
| Ctrl+O | Add files |
| Ctrl+V | Paste text, files or an image |
| Ctrl+Shift+S | Take a screenshot to ask about |
| Esc | Hide the box |

You can also drop files on the box. Images, PDFs and text files fit, up to five for each question. Aside reads them once and keeps them in memory only.

Aside keeps running when the box is hidden. To quit, right-click its icon near the clock.

## Build

You need the .NET 10 SDK.

```sh
dotnet publish src/Aside --configuration Release --output build/Aside
```

The folder `build/Aside` then has everything Aside needs, and `Aside.exe` in it starts the app.
