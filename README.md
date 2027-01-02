# Aside

A small floating box for macOS. Press a shortcut, ask Claude a question, and read the answer in the same box. The main Claude window never opens.

**Status:** early version for macOS.

## How it works

Aside runs the `claude` command-line tool in the background and shows the answer as it is written. It uses your existing Claude login, so it needs no API key. Questions count towards your normal Claude usage limits.

Formulas show as real math. Copy gives their LaTeX source.

When a picture says more than text, Claude makes a small interface for the task: your day as a list, the weather with a chart, a loan calculator with sliders, a checklist or a countdown. Aside draws it with its own glass controls. When you ask how an algorithm works, you can watch its code run step by step and change the numbers. That code runs in a lock, without files, the internet or other apps. A button in it sends the next question for you. Point at it to see which one.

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

The first time, a short tour shows what Aside can do. To see it again, choose Show Tour from the menu bar icon.

## Use

| Keys | Action |
|---|---|
| Option+Shift+Space | Open or hide the box |
| Cmd+Shift+T | Bring back the last chat |
| Enter | Send. While Claude is still answering, your question is sent after that |
| Shift+Enter | New line |
| Hold Space | Speak your question |
| Cmd+. | Stop the answer |
| Cmd+Shift+C | Copy the last answer |
| Cmd+N | New chat |
| Cmd+O | Add files |
| Cmd+Shift+S | Take a screenshot to ask about |
| Cmd+L | Lay a lens over the screen |
| Cmd+F | Find words in the open chat |
| Cmd+Shift+F | Search all your chats |
| Cmd+Return | Allow what Claude asks for, or copy a rewrite to replace your selection |
| Cmd++, Cmd+-, Cmd+0 | Bigger, smaller or default text |
| Cmd+comma | Settings |
| Page Up, Page Down | Scroll the chat |
| Esc, Cmd+W | Hide the box, or cancel an edit |
| Down Arrow | Copy the result or open the chat that Aside offers above the input |
| Up Arrow in an empty box | Edit your last question and ask it again |

You can also edit your last question with the pencil that appears when you point at it. The new answer replaces the old one. The same happens when you press Try Again. To get the old answer back, press the curved arrow beside Try Again, before you ask the next question.

To resize the box, drag its edges or corners. Hold Option to move the opposite edge too. Aside remembers the size. Until you change the height, the box fits its chat. To move the box, drag its background. It opens in that place again, on every screen. To go back to the usual size and place, press Reset in Settings.

To change the shortcut, the model, the text size and more, or to start Aside at login, choose Settings from the menu bar icon. See [Settings](docs/settings.md).

To keep a countdown, a checklist or a calculator in view, drag it out of the chat by its title. It becomes its own piece of glass that floats over your apps and stays when you close the box or start a new chat. It works without Claude, so it uses nothing of your limits until you press a button that asks something. Close it to put it back. If its chat is still open, your ticks and values are there too. Quitting Aside closes it.

When an answer is a list of steps, press the numbered list button to see one step at a time in a small box over the app you need them in.

## Recent chats

Aside keeps your last 200 chats on this Mac, in `~/Library/Application Support/Aside/Chats`. Open one of the newest from Recent Chats in the menu bar menu, or press Cmd+Shift+F to search all of them and to delete single ones. Clear Recent Chats in the menu deletes them all. Files and images are not saved, only their names. To save nothing, turn off Save recent chats in Settings.

## Answers without a question

Type a sum, such as `18% of 4200` or `3 * (4 + 5)`, and the result appears above the input. If you type a question that you have asked before, Aside offers that chat, with its date. Press Down Arrow or click the line to copy the result or open the chat. Return sends your question as always. Both happen on your Mac and use nothing of your limits.

## Ask about selected text

Select text in any app, then choose Services > Ask Aside from the right-click menu or the app's menu. The box opens with the text above the input. Type a question and press Enter. Nothing is sent before that.

Ask for a change, such as "make this friendlier", and Aside marks what is different: struck words are gone, underlined words are new. Click a change to take it back. Then press Copy to Replace or Cmd+Return. The box closes, and Cmd+V in your app replaces the text if it is still selected. If it is not, select it again first. The new text is plain, so bold and links in the original are lost. Copy to Replace works once for each selection, and not for text over 20,000 characters, because Claude gets only the first part of it.

To give it a key, open System Settings > Keyboard > Keyboard Shortcuts > Services > Text, and double-click the space to the right of Ask Aside. If Ask Aside is missing, log out of your Mac and back in.

## Ask about files

Drag files onto the box, copy them and press Cmd+V, or choose them with the + button or Cmd+O. You can add images, PDFs and text files, up to 5 for each question.

To ask about something on the screen, press Cmd+Shift+S in the box, or choose Ask About a Screenshot from the menu bar icon. Then drag over a part of the screen, or press Space and click a window. The first time, macOS asks you to allow Aside to record the screen. Aside takes a picture only when you ask for one.

Aside reads only the files you add. Claude receives their contents and cannot open any other file on your Mac, unless you allow an ability to.

## Lay a lens over anything

A lens is a piece of glass that you give a question, such as "What's the catch?", and lay over a contract, an email or some code. Press Cmd+L in the box, or choose Open a Lens from the menu bar icon. Drag the bar to move the lens and its lower right corner to resize it, then press Return. Numbered marks appear on the page itself, with a note for each under the lens. You can click and scroll the page through the lens.

Your Mac reads the text under the lens, and only that text goes to Claude, not the picture. Press the eye button to see exactly what Claude got. A lens looks only when you press Return. The marks go away when you scroll, click or type in another app, because they could then be in the wrong place. Press Return to look again.

A lens needs the same permission as a screenshot. After an update of Aside, the first look can take about a minute, because macOS prepares its text recognition.

## Speak your question

Hold the space bar, speak, and let go. The words appear in the input, where you can change them before you send them. You can also press the microphone button, and Enter when you are done. Esc cancels.

The first time, macOS asks you to let Aside use the microphone. Your speech becomes text on this Mac, in the language of macOS. The sound is not saved and not sent anywhere.

## Ask about a web page

Paste its link with your question. Claude opens only pages whose link you wrote or selected.

## Tell Claude about you

Write what Claude should always know in Settings > About you, such as your city or how you like your answers.

## Let Claude do more

Ask for something Claude cannot do yet, such as "What's on my calendar today?", "How much battery is left?" or "Set a timer for 5 minutes". Claude builds an ability for it, and Aside shows you what it can do and asks if you allow it. Abilities run locked in, can never change Aside, and ask before they change anything. See [Abilities](docs/abilities.md).

Aside is an unofficial project and is not affiliated with Anthropic.
