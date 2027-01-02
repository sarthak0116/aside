# Settings

Choose Settings from the menu bar icon, or press Cmd+comma in the box. Changes apply at once.

## The settings file

Aside keeps its settings in `~/.config/aside/settings.json`, except Start at login, which macOS keeps. To edit the file, press Open settings.json in the settings window.

Changes apply as soon as you save, and the settings window shows them. Changes made in the app are written to the file. Delete a line to go back to its default.

```json
{
  "glassTint": 0.5,
  "height": 0,
  "hideInScreenshots": false,
  "instructions": "",
  "model": "sonnet",
  "saveChats": true,
  "shortcut": "option+shift+space",
  "textSize": 13,
  "typingAnimation": true,
  "width": 520,
  "x": 0,
  "y": 0
}
```

| Setting | Values | Default |
|---|---|---|
| `glassTint` | `0` (clear glass) to `1` (solid). Aside uses at least `0.85` when Increase Contrast or Reduce Transparency is on in System Settings | `0.5` |
| `height` | `120` to `2000`, or `0` to fit the chat. You can also drag the top or bottom edge of the box | `0` |
| `hideInScreenshots` | `true` leaves the box, and what you dragged out of it, out of screenshots, recordings and shared screens. After you change it to `false`, quit Aside and open it again. Apple does not guarantee that hiding works, and on some macOS versions other apps can still capture the box. The menu bar menu, with the names of recent chats, and the settings window are always visible | `false` |
| `instructions` | What Claude should know in every new chat, up to 2000 characters, such as `"I live in Delhi. Keep answers short."` It goes to Claude with your questions | empty |
| `model` | `sonnet`, `opus` or `haiku` | `sonnet` |
| `saveChats` | `true` keeps the last 200 chats on this Mac, `false` saves nothing new. Chats that are already saved stay until you delete them in Search Chats or with Recent Chats > Clear Recent Chats | `true` |
| `shortcut` | `cmd`, `option` or `control`, with `shift` if you like, and one key: a letter, a number, `f1` to `f12`, `space`, `return`, `tab` or `delete` | `option+shift+space` |
| `textSize` | `11` to `20`. In the box, press Cmd and `+`, `-` or `0` | `13` |
| `typingAnimation` | `true` types answers out, `false` shows text as it arrives | `true` |
| `width` | `360` to `2000`. You can also drag the left or right edge of the box | `520` |
| `x`, `y` | How far the box is to the right of its usual place and above it, in points, from `-10000` to `10000`. You can also drag the box. It always opens on the screen | `0` |

If the file has a mistake, Aside tells you what is wrong and keeps using the last working value. Until you fix it, the settings window cannot change the settings in the file, so nothing you wrote is lost.
