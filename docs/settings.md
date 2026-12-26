# Settings

Aside keeps its settings in `~/.config/aside/settings.json`. To open the file, choose Settings from the menu bar icon.

Changes apply as soon as you save. Changes made in the app, such as picking another model, are written to the file. Delete a line to go back to its default.

```json
{
  "glassTint": 0.5,
  "model": "sonnet",
  "saveChats": true,
  "shortcut": "option+shift+space",
  "textSize": 13,
  "typingAnimation": true
}
```

| Setting | Values | Default |
|---|---|---|
| `glassTint` | `0` (clear glass) to `1` (solid). Aside uses at least `0.85` when Increase Contrast or Reduce Transparency is on in System Settings | `0.5` |
| `model` | `sonnet`, `opus` or `haiku` | `sonnet` |
| `saveChats` | `true` keeps the last 20 chats on this Mac, `false` saves nothing new. Chats that are already saved stay until you choose Recent Chats > Clear Recent Chats | `true` |
| `shortcut` | `cmd`, `option` or `control`, with `shift` if you like, and one key: a letter, a number, `f1` to `f12`, `space`, `return`, `tab` or `delete` | `option+shift+space` |
| `textSize` | `11` to `20`. In the box, press Cmd and `+`, `-` or `0` | `13` |
| `typingAnimation` | `true` types answers out, `false` shows text as it arrives | `true` |

If the file has a mistake, Aside tells you what is wrong and keeps using the last working value.
