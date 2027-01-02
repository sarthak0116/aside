# Abilities

Claude cannot see or change your Mac by itself. When you ask for something it cannot do, such as "What's on my calendar today?", it can build an ability: a small script that Aside keeps and uses in every chat.

## You decide

Before an ability is saved, Aside shows its name, what it can and cannot do, and its code. Nothing runs until you press Allow, or Cmd+Return. If Claude changes an ability, Aside asks again.

Settings lists all abilities. Press Delete… to remove one.

## What an ability can use

An ability gets only the access that Aside showed you:

| Access | When Aside asks |
|---|---|
| Facts about this Mac, such as battery and disk space | When it is added |
| Your calendar and reminders | When it is added, and before each change |
| One app, such as Music | When it is added, and at each use |
| Files in one folder | When it is added, and at each use if it can change them |
| One website | When it is added |
| Opening an app or a link, or starting a timer | Each time |

macOS asks you once more the first time Aside needs the calendar, reminders, notifications, a folder or another app.

What an ability reads goes to Claude, like the text you type.

## What no ability can do

- Change Aside, its settings, its source code or another ability.
- Use hidden folders, the Library folder, passwords or keys.
- Control apps that can run commands or scripts, such as Terminal, Finder, System Events or a browser.
- Use a website together with your calendar, reminders, apps or folders, because it could send them out.
- Run for longer than 20 seconds.

## Code that runs without a question

When you ask how an algorithm works, Claude can show it as a player: code that runs one step at a time, with your own values. For that, Aside runs a small script that Claude wrote, without asking you. So the script is locked in more tightly than an ability. It cannot read or write files, use the internet, start programs, or reach other apps or your abilities. It ends after 3 seconds at the latest. What it writes goes only to the player and never to Claude. To read the script, press the { } button above the code.

## How it works

The script runs in the macOS sandbox, which forbids everything except what you allowed. It has no network. For the calendar, reminders and websites it asks Aside, so the text you see before a change comes from Aside and not from the script. Aside cannot see what a script changes in an app or a folder, so it asks at each use instead.

Abilities are in `~/Library/Application Support/Aside/abilities.json`.
