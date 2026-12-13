# SafeClean

[![Build and test](https://github.com/BuddhikaSandaruwan/SafeClean/actions/workflows/ci.yml/badge.svg)](https://github.com/BuddhikaSandaruwan/SafeClean/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-black.svg)
[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-safeclean-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/safeclean)

A free, open-source Mac app that finds files you can remove to free disk space, and before anything
is removed, it tells you **what each item is** and **what will happen** if you remove it.

[![SafeClean](https://buddhikasandaruwan.github.io/safeclean/assets/img/og.jpg)](https://buddhikasandaruwan.github.io/safeclean/)

**[Download SafeClean](https://buddhikasandaruwan.github.io/safeclean/download/)** (macOS 14 or
later, Apple silicon and Intel, notarized by Apple) · [Website](https://buddhikasandaruwan.github.io/safeclean/)
· [Support](https://buddhikasandaruwan.github.io/safeclean/support/)

SafeClean has no account and doesn't connect to the internet. Everything it finds stays on your Mac.

## Build from source

Needs macOS 14 or newer and Xcode 15 or newer (or the Swift command-line tools). No Apple Developer
account is needed: local builds get a local (ad-hoc) signature.

```bash
./scripts/build-app.sh
open build/SafeClean.app
```

To install it in Applications (and update it after later changes):

```bash
./scripts/build-app.sh --install
```

Then open SafeClean from Launchpad, Spotlight or the Applications folder.

You can also open `Package.swift` in Xcode and run the **SafeClean** scheme.

## Make a release DMG

```bash
./scripts/make-dmg.sh
```

This makes `dist/SafeClean-1.0.dmg`, which runs on Apple Silicon and Intel Macs with macOS 14 or later.
On the other Mac, open the DMG and drag SafeClean to Applications.

**Without a Developer ID certificate** (the default here), the app isn't notarized by Apple, so the first
launch needs one extra step, which is explained in *How to open SafeClean.txt* inside the DMG
(on macOS 15 and later: System Settings › Privacy & Security › Open Anyway).

**With a Developer ID certificate** (official releases), the script signs the app and the DMG, sends the DMG to Apple for
notarization and staples the result, so other Macs open SafeClean without any warning:

1. The team's Account Holder creates a *Developer ID Application* certificate (Xcode › Settings ›
   Accounts › Manage Certificates › +). To build on another Mac, they export it from Keychain Access
   (with its private key) as a password-protected .p12, and you double-click it there to install it.
2. Save a notary login once. Either an App Store Connect API key (App Store Connect › Users and Access ›
   Integrations › Team Keys, Access: Developer; Admins can make one):
   ```bash
   xcrun notarytool store-credentials "SafeClean" --key "<AuthKey_….p8>" --key-id "<Key ID>" --issuer "<Issuer ID>"
   ```
   or an Apple Account on the developer team, with an app-specific password from account.apple.com:
   ```bash
   xcrun notarytool store-credentials "SafeClean" --apple-id "<Apple Account email>" --team-id "<Team ID>"
   ```
3. Run `./scripts/make-dmg.sh`. It finds the certificate by itself; if there's more than one, it lists
   them and you choose with `SAFECLEAN_SIGN_IDENTITY=<SHA-1>`. `SAFECLEAN_SIGN_IDENTITY=-` makes an
   unsigned DMG anyway.

To pin the team releases are signed as, copy `Packaging/Signing.env.example` to
`Packaging/Signing.env` (git ignores it) and fill in the Team ID. The build then only uses a Developer
ID certificate from that team, and makes a local build if there is none.

Every build uses the hardened runtime (required for notarization), including local ones.

## How it works

1. **Scan.** It only reads your disk. Nothing is changed.
2. **Inspect.** Each category shows *What is it?*, *What happens if you remove it?* and *Can you get it
   back?*. Each item also has its own note, for example "Google Chrome is open right now, quit it
   first" or "This project no longer exists, so this build data is just leftover".
3. **Review and confirm.** The review sheet lists every selected item again, with warnings (open apps,
   files you can't get back) and the free space you'll have afterwards. By default items go to the
   **Trash**, so you can still use *Put Back*. Permanent delete is optional and asks a second time.

🔒 = system files. Cleaning them needs your administrator password, which you type into macOS's own
password window (SafeClean never sees it). They are erased directly instead of going to the Trash.
Folders protected by macOS (System Integrity Protection, such as `/System/Library/Caches`) can't be
removed by any app and are not listed.

Only low-risk items are selected automatically. System categories are never pre-selected. Anything marked *Review carefully* (Downloads,
Xcode archives, iPhone backups) is never pre-selected.

| Category | Label | What removing it means |
|---|---|---|
| App Caches (`~/Library/Caches`) | Safe | Apps re-create them; first launch may be slower |
| Log Files (`~/Library/Logs`) | Safe | Only troubleshooting history is lost |
| Hidden System Caches (`/var/folders/…/C`) | Caution | macOS re-creates them; restart afterwards |
| System Caches (`/Library/Caches`) 🔒 | Caution | macOS re-creates them; restart afterwards |
| System Log Files (`/Library/Logs`) 🔒 | Safe | Only troubleshooting history is lost |
| Xcode Build Data (DerivedData) | Safe | Next build is a full build |
| Simulator & Preview Caches | Safe | Next simulator start/preview is slower |
| Developer Package Caches (npm, Gradle, Cargo, `~/.cache`) | Caution | Packages are downloaded again |
| Device Support Files | Caution | Xcode copies symbols again when a device is connected |
| Trash | Caution | Erased permanently |
| Xcode Archives | Review | Can't re-upload builds or read crash reports for them |
| Old Downloads (30+ days unused) | Review | Your own files; gone after the Trash is emptied |
| iPhone & iPad Backups | Review | Can't restore the device from that backup |

## What's Using Space

The **What's Using Space** page measures every part of the disk and lists it biggest first:
Applications, App data, Homebrew, hidden developer folders, Xcode and Android data, caches, swap,
macOS itself and more. Each part says what it is and how to make it smaller safely. Click any
folder to look inside it, as many levels deep as you like. Apps show when they were last opened.

This page only measures. It never deletes anything; use **Show in Finder** if you decide to remove
something yourself. Documents, Desktop, Downloads, app containers (where Docker keeps its disk),
iCloud Drive, Mail, Messages and the Trash are measured only after you click **Measure Private
Folders…**, because macOS asks before an app may read them. Space that isn't in any listed part is
shown as *Everything else*.

## Safety

- Nothing can be removed outside the folders listed above. Before each item is removed,
  `SafetyGuard` checks that it sits exactly where its category expects. It refuses the folder itself,
  anything nested deeper, `..` path tricks and protected folders (home, Documents, Desktop, `/System`…).
- Symbolic links are removed as links. They are never followed.
- Every removal is written to `~/Library/Application Support/SafeClean/cleanup-history.txt`
  (menu **Cleanup › Open Cleanup History**).

## Permissions

- **Downloads:** macOS asks the first time you scan. Click *Allow* if you want old downloads included.
- **Trash and iPhone backups:** these need **Full Disk Access**. Open System Settings › Privacy &
  Security › Full Disk Access, turn on SafeClean, then scan again. The app has a button that opens
  this page. After you rebuild the app you may have to turn it on again, because the locally signed
  app changes with each build.

## Dry run from Terminal

Prints what the app would find. It never deletes anything.

```bash
swift run SafeCleanReport            # top 5 items per category
swift run SafeCleanReport --all      # every item
swift run SafeCleanReport --skip downloads,trash
swift run SafeCleanReport --storage  # what uses the disk (add --private for Documents, Desktop…)
```

## Tests

```bash
swift test
```

The tests run only inside temporary folders. They cover the safety guard, the scanner and the
remover (including "Put Back" from the Trash).

## Project layout

```
Sources/SafeCleanCore/   scanning, explanations, safety guard, remover (no UI)
Sources/SafeClean/       the SwiftUI app
Sources/SafeCleanReport/ command-line dry run
Tests/                   unit tests
Packaging/               Info.plist, app icon, notes placed in the DMG
scripts/                 build-app.sh, make-dmg.sh, signing.sh, make-icon.sh
```

## Contributing

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first:
anything that removes files has extra rules. Report safety problems privately, as described in
[SECURITY.md](SECURITY.md).

## Support SafeClean

SafeClean is free. If it helps you and you'd like to say thanks, you can
[buy me a coffee](https://buymeacoffee.com/safeclean). Starring the repository, telling a friend and
reporting bugs help too.

## License

SafeClean is released under the [MIT License](LICENSE).

Apple, Mac, macOS, iPhone, iPad and Xcode are trademarks of Apple Inc. SafeClean is not affiliated
with Apple Inc.
