<img src="Sweep/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Sweep icon">

# Sweep

A Mac app that finds the files deleted apps leave behind.

Dragging an app to the Trash leaves its settings, caches, logs and background items in your Library folders. Sweep compares those folders with the apps on your Mac and lists what no longer belongs to anything, grouped by app.

You tick what to clean and confirm the list. Nothing is ticked for you.

## Cleaning and Undo

- Cleaned files move to a holding folder, `~/Library/Application Support/Sweep/Removed`. They still take up space there.
- **History** lists every cleaning. **Undo** puts files back where they were and never overwrites a newer file. **Delete** removes them for good, after asking. Both work on a whole cleaning or on one app in it.
- Sweep warns when a leftover seems to contain game saves or documents. It goes by file and folder names, so it can miss some.
- Sweep scans again right before it moves anything. If an app was installed or opened in the meantime, its files stay.
- Files that need an administrator password are listed but can't be cleaned yet.
- A cleaned startup item that is already running keeps running until you log out.

## Requirements

- macOS 13 or later, on Apple silicon or Intel
- Xcode 16 or later to build it

## Build

Open `Sweep.xcodeproj` in Xcode and press Run, or use the command line:

```sh
xcodebuild -project Sweep.xcodeproj -scheme Sweep -configuration Release -destination 'generic/platform=macOS' build
```

If signing fails with "detritus not allowed", the build folder is inside a synced folder such as Documents. Use Xcode's default build location instead.

There are also command-line tools:

```sh
cd SweepCore
swift run sweep-scan            # what was found
swift run sweep-scan --skipped  # also what was left alone, and why
swift run sweep-clean "App Name"  # clean one app's leftovers, after asking
swift run sweep-clean --history   # past cleanings
swift run sweep-clean --undo <id> ["App Name"]  # put a cleaning back, or one app of it
```

## How it decides

| Label | Meaning |
|---|---|
| **Strong match** | The file carries an app identifier that nothing installed uses, or matches a hand-checked rule |
| **Check this** | Only the name matched, a copy of the app exists somewhere else, or a startup item's program is still present |

Sweep leaves files alone when they belong to macOS, to an installed app, to another app from the same developer, or to a library or tool that many apps share. This means it can miss leftovers when you removed one app but kept another from the same developer. Everything it kept is listed under **Left alone**, with the reason.

## Full Disk Access

macOS hides some folders, such as app containers, from other apps. To let Sweep check them, turn it on in **System Settings > Privacy & Security > Full Disk Access**. Sweep works without it, but shows some sizes as hidden and can't clean those folders.

Locally built copies are signed for your Mac only, so macOS may ask for this again after each build.

## Planned

- Uninstall an app together with its files
- Clean files that need an administrator password

## Tests

```sh
cd SweepCore && swift test
```
