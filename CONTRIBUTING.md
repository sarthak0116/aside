# Contributing

## Structure

Each system has its own app in `apps/`. The macOS app has two parts:

- `Aside`: the window, menu bar and shortcut
- `AsideCore`: the logic, which can be tested without opening a window

## Workflow

1. Create a branch from `main`, such as `feat/glass-box` or `fix/stop-button`.
2. Use [Conventional Commits](https://www.conventionalcommits.org), such as `feat(macos): add glass box`.
3. Run the tests.
4. Open a pull request. Nothing is pushed directly to `main`, and pull requests are squash merged.

## Build and test on macOS

You need macOS 26 or later and Swift 6.2 or later. Full Xcode is not required.

```sh
cd apps/macos
swift build
swift test --no-parallel
```

The tests open real windows off the screen, which share the keyboard focus. In parallel, some of them fail now and then.
