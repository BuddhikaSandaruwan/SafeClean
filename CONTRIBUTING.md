# Contributing to SafeClean

Thanks for helping. SafeClean removes files from people's Macs, so the bar for changes that touch
what can be removed is high: being careful matters more than being fast.

## Reporting a bug or asking for a feature

Open an [issue](https://github.com/BuddhikaSandaruwan/SafeClean/issues/new/choose). For bugs, include
your macOS version, your Mac (Apple silicon or Intel), the SafeClean version and the steps that lead
to the problem.

Found a way SafeClean could remove something it shouldn't? Please don't open a public issue. Follow
[SECURITY.md](SECURITY.md) instead.

## Building

Needs macOS 14 or later and Xcode 15 or later (or the Swift command-line tools).

```bash
swift build
swift test
./scripts/build-app.sh          # makes build/SafeClean.app with a local (ad-hoc) signature
open build/SafeClean.app
```

You can also open `Package.swift` in Xcode and run the **SafeClean** scheme. `swift run SafeCleanReport`
prints what the app would find without removing anything, which is handy while you work on scanning.

You don't need an Apple Developer account. Signing and notarization are only for official releases.

## Making a change

1. Fork the repository and create a branch.
2. Keep the change focused: one fix or feature per pull request.
3. Add or update tests in `Tests/SafeCleanCoreTests` for anything in `SafeCleanCore`.
4. Run `swift test` and make sure it passes.
5. Open a pull request that says what changed and why.

## Rules for anything that removes files

- Every removal goes through `SafetyGuard`. Don't add another way to delete files.
- A new cleanable category needs a description that says what it is, what happens if it's removed and
  whether it can come back, plus an honest risk level (Safe, Use caution or Review carefully).
- Only Safe items may be selected automatically. Never pre-select system items or anything marked
  Review carefully.
- Moving to the Trash stays the default.
- Tests may only create and remove files inside temporary folders.
- SafeClean doesn't connect to the internet or collect data. Changes that add networking, analytics
  or tracking won't be accepted.

## Style

Follow the style of the surrounding code. User-facing text should be short and plain: say what
something is and what will happen, in words anyone can follow.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
