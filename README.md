<div align="center">

<img src="Sweep/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Sweep icon">

# Sweep

**Finds and removes the files deleted apps leave behind.**

![macOS 13 or later](https://img.shields.io/badge/macOS-13%2B-0B7285) ![Apple silicon and Intel](https://img.shields.io/badge/Mac-Apple_silicon_%26_Intel-0B7285) ![Swift and SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-F05138) ![No dependencies](https://img.shields.io/badge/dependencies-none-37875D) [![MIT license](https://img.shields.io/badge/license-MIT-66768A)](LICENSE)

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-0B7285?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/Eportela99/Sweep/releases/latest/download/Sweep.zip)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/leftovers-dark.png">
  <img src="docs/images/leftovers-light.png" alt="Sweep listing 1.03 GB of leftovers from four deleted apps">
</picture>

</div>

Dragging an app to the Trash leaves its settings, caches, logs and background items in your Library folders. Sweep compares those folders with the apps on your Mac, shows what no longer belongs to anything, and cleans only what you choose.

## What it does

- **Finds leftovers** and groups them by the app they came from.
- **Uninstalls apps** together with the files only they use.
- **Asks first.** Leftovers are never ticked for you, and you confirm the list before anything moves.
- **Can undo.** Files go to a holding folder, not straight to deletion.
- **Warns you** when files seem to contain game saves or documents.
- **Explains itself.** Every file shows why it was listed, and everything left alone shows why too.

## Screenshots

| Pick an app to uninstall | See every file that goes with it |
|---|---|
| <picture>  <source media="(prefers-color-scheme: dark)" srcset="docs/images/uninstall-dark.png">  <img src="docs/images/uninstall-light.png" alt="A grid of installed apps"></picture> | <picture>  <source media="(prefers-color-scheme: dark)" srcset="docs/images/uninstall-app-dark.png">  <img src="docs/images/uninstall-app-light.png" alt="An app with its files, ticked and ready to uninstall"></picture> |

**Undo a cleaning from History, or delete it for good**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/history-dark.png">
  <img src="docs/images/history-light.png" alt="Past cleanings with Undo and Delete buttons">
</picture>

<sub>The apps in these pictures are made up.</sub>

## Run or install

Sweep needs macOS 13 or later, on Apple silicon or Intel. One app covers both. It uses Liquid Glass on macOS 26 and later, and a frosted look with the same layout before that.

### Run it without installing

Open Terminal, paste this and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/Eportela99/Sweep/main/run.sh | bash
```

Sweep opens from a temporary folder, and the app is deleted when you quit it. Keep the Terminal window open until then. Files you clean stay in Sweep's holding folder, so you can still undo the next time you run or install it.

### Install with one command

Open Terminal, paste this and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/Eportela99/Sweep/main/install.sh | bash
```

It downloads the newest version, checks it, puts it in your Applications folder and opens it. Run it again to update. You can read [install.sh](install.sh) first to see what it does.

### Install with the download button

1. [Download Sweep.zip](https://github.com/Eportela99/Sweep/releases/latest/download/Sweep.zip), open it and drag **Sweep** to your Applications folder.
2. Open Sweep. macOS stops it the first time, because the app is not notarized by Apple.
3. Go to **System Settings > Privacy & Security**, scroll down and press **Open Anyway**. You only do this once for each version.

### Build it from the source code

You need Xcode 16 or later.

```sh
git clone https://github.com/Eportela99/Sweep.git
```

Open `Sweep.xcodeproj` and press Run.

<details>
<summary>Build from the command line</summary>

```sh
xcodebuild -project Sweep.xcodeproj -scheme Sweep -configuration Release -destination 'generic/platform=macOS' build
```

If signing fails with "detritus not allowed", the build folder is inside a synced folder such as Documents. Use Xcode's default build location instead.

</details>

### Full Disk Access

macOS hides some folders, such as app containers, from other apps. To let Sweep check them, turn it on in **System Settings > Privacy & Security > Full Disk Access**. Sweep works without it, but shows some sizes as hidden and can't clean those folders.

macOS may ask for this again after you update or rebuild Sweep.

## How it works

### Cleaning and Undo

- Cleaned files move to a holding folder, `~/Library/Application Support/Sweep/Removed`. They still take up space there.
- **History** lists every cleaning. **Undo** puts files back where they were and never overwrites a newer file. **Delete** removes them for good, after asking. Both work on a whole cleaning or on one app in it.
- Sweep warns when a leftover seems to contain game saves or documents. It goes by file and folder names, so it can miss some.
- Sweep scans again right before it moves anything. If an app was installed or opened in the meantime, its files stay.
- Startup items and background services are stopped before their files move, and started again by Undo.

### Uninstalling an app

Choose **Uninstall** in the sidebar and pick an app. Sweep lists every file that only this app uses. Files that carry the app's own ID or name are ticked. Files that only look related, contain saves or documents, or that macOS hides are not.

- If the app is open, Sweep asks it to quit, and stops if it doesn't. It never forces an app to close.
- If the app itself can't be moved, its files stay too.
- The app goes to the same holding folder, so **Undo** in History brings it back.
- Files that other installed apps may use are not listed, such as folders shared by one developer's apps.
- Sweep won't uninstall apps that add a login screen plugin or have an active system extension. Those need their own uninstaller, or Finder. Sweep can clean up afterwards.
- Before opening an app's own uninstaller, Sweep checks that the background helper it depends on is running. If it isn't, Sweep explains how to turn it on.
- Audio and kernel drivers are named but left in place.
- Apple's apps and Steam games are not listed.

### How it decides

| Label | Meaning |
|---|---|
| **Strong match** | The file carries an app identifier that nothing installed uses, or matches a hand-checked rule |
| **Check this** | Only the name matched, a copy of the app exists somewhere else, or a startup item's program is still present |

Sweep leaves files alone when they belong to macOS, to an installed app, to another app from the same developer, or to a library or tool that many apps share. This means it can miss leftovers when you removed one app but kept another from the same developer. Everything it kept is listed under **Left alone**, with the reason.

### Administrator password

Apps from an installer or the App Store, and files in the system-wide Library, belong to the system. To move them, macOS shows its own password window, once per cleaning. Sweep never sees or stores the password, and saying no changes nothing.

The password runs one short script, built in `AdminMove.swift`. It can only move files into `/Library/Application Support/Sweep/Removed`, put them back where they came from, or delete them from there, and stop or start the background services among them. That folder belongs to the administrator, so another program can't swap a file before you undo.

## For developers

The app and the engine are separate. `SweepCore` does the work and has no windows, so it can be tested and used from the command line.

| Folder | What is inside |
|---|---|
| `Sweep/` | The app: pages, colors and what is on screen |
| `SweepCore/Sources/SweepCore/Scanning` | Finds apps and files, and decides who owns what |
| `SweepCore/Sources/SweepCore/Cleaning` | Moves files, undo, history and the password step |
| `SweepCore/Sources/SweepCore/Uninstalling` | Removes an app with its files |
| `SweepCore/Tests` | Automatic checks |

Run the tests:

```sh
cd SweepCore && swift test
```

<details>
<summary>Command-line tools</summary>

```sh
cd SweepCore
swift run sweep-scan            # what was found
swift run sweep-scan --skipped  # also what was left alone, and why
swift run sweep-scan --app "App Name"  # what uninstalling an app would remove
swift run sweep-clean "App Name"  # clean one app's leftovers, after asking
swift run sweep-clean --history   # past cleanings
swift run sweep-clean --undo <id> ["App Name"]  # put a cleaning back, or one app of it
```

</details>

## License

[MIT](LICENSE). You can use, change and share Sweep, as long as you keep the copyright notice.

---

<div align="center">Developed by Enrique P.F</div>
