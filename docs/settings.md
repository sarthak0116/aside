# Settings

Aside keeps its settings in `~/.config/aside/settings.json`. To open the file, choose Settings from the menu bar icon.

Changes apply as soon as you save. Changes made in the app, such as picking another model, are written to the file. Delete a line to go back to its default.

```json
{
  "model": "sonnet",
  "shortcut": "option+shift+space",
  "typingAnimation": true
}
```

| Setting | Values | Default |
|---|---|---|
| `model` | `sonnet`, `opus` or `haiku` | `sonnet` |
| `shortcut` | `cmd`, `option` or `control`, with `shift` if you like, and one key: a letter, a number, `f1` to `f12`, `space`, `return`, `tab` or `delete` | `option+shift+space` |
| `typingAnimation` | `true` types answers out, `false` shows text as it arrives | `true` |

If the file has a mistake, Aside tells you what is wrong and keeps using the last working value.
