<img src="Sweep/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Sweep icon">

# Sweep

A Mac app that finds the files deleted apps leave behind, and uninstalls apps together with their files.

Dragging an app to the Trash leaves its settings, caches, logs and background items in your Library folders. Sweep compares those folders with the apps on your Mac and lists what no longer belongs to anything, grouped by app.

You tick what to clean and confirm the list. Leftovers are never ticked for you.

## Cleaning and Undo

- Cleaned files move to a holding folder, `~/Library/Application Support/Sweep/Removed`. They still take up space there.
- **History** lists every cleaning. **Undo** puts files back where they were and never overwrites a newer file. **Delete** removes them for good, after asking. Both work on a whole cleaning or on one app in it.
- Sweep warns when a leftover seems to contain game saves or documents. It goes by file and folder names, so it can miss some.
- Sweep scans again right before it moves anything. If an app was installed or opened in the meantime, its files stay.
- Startup items and background services are stopped before their files move, and started again by Undo.

## Requirements

- macOS 13 or later, on Apple silicon or Intel. One app covers both.
- On macOS 26 and later the app uses Liquid Glass. Earlier versions get a frosted look with the same layout.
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
swift run sweep-scan --app "App Name"  # what uninstalling an app would remove
swift run sweep-clean "App Name"  # clean one app's leftovers, after asking
swift run sweep-clean --history   # past cleanings
swift run sweep-clean --undo <id> ["App Name"]  # put a cleaning back, or one app of it
```

## Uninstalling an app

Choose **Uninstall** in the sidebar and pick an app. Sweep lists every file that only this app uses. Files that carry the app's own ID or name are ticked. Files that only look related, contain saves or documents, or that macOS hides are not.

- If the app is open, Sweep asks it to quit, and stops if it doesn't. It never forces an app to close.
- If the app itself can't be moved, its files stay too.
- The app goes to the same holding folder, so **Undo** in History brings it back.
- Files that other installed apps may use are not listed, such as folders shared by one developer's apps.
- Sweep won't uninstall apps that add a login screen plugin or have an active system extension. Those need their own uninstaller, or Finder. Sweep can clean up afterwards.
- Before opening an app's own uninstaller, Sweep checks that the background helper it depends on is running. If it isn't, Sweep explains how to turn it on.
- Audio and kernel drivers are named but left in place.
- Apple's apps and Steam games are not listed.

## Administrator password

Apps from an installer or the App Store, and files in the system-wide Library, belong to the system. To move them, macOS shows its own password window, once per cleaning. Sweep never sees or stores the password, and saying no changes nothing.

The password runs one short script, built in `AdminMove.swift`. It can only move files into `/Library/Application Support/Sweep/Removed`, put them back where they came from, or delete them from there, and stop or start the background services among them. That folder belongs to the administrator, so another program can't swap a file before you undo.

## How it decides

| Label | Meaning |
|---|---|
| **Strong match** | The file carries an app identifier that nothing installed uses, or matches a hand-checked rule |
| **Check this** | Only the name matched, a copy of the app exists somewhere else, or a startup item's program is still present |

Sweep leaves files alone when they belong to macOS, to an installed app, to another app from the same developer, or to a library or tool that many apps share. This means it can miss leftovers when you removed one app but kept another from the same developer. Everything it kept is listed under **Left alone**, with the reason.

## Full Disk Access

macOS hides some folders, such as app containers, from other apps. To let Sweep check them, turn it on in **System Settings > Privacy & Security > Full Disk Access**. Sweep works without it, but shows some sizes as hidden and can't clean those folders.

Locally built copies are signed for your Mac only, so macOS may ask for this again after each build.

## Tests

```sh
cd SweepCore && swift test
```
