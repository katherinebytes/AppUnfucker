# App Unfucker

[@bomberfish77 drew this](https://x.com/bomberfish77/status/2132007088952057995). I wanted the right-click option in Finder, so here it is.

[Download for Mac](https://github.com/katherinebytes/AppUnfucker/releases/latest/download/AppUnfucker-macOS-Universal.zip) · [appunfucker.k8i.xyz](https://appunfucker.k8i.xyz/)

<img src="Resources/Window.png" width="399" alt="App Unfucker with the slider at REALLY Fucked">

## Install

Unzip it, move App Unfucker to Applications and open it once. macOS 13 or newer, Apple silicon or Intel.

Yes, macOS might block App Unfucker too. The download is signed ad hoc and hasn’t been notarised. If you’re unsure about a download, leave it alone. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-gb/guide/mac-help/mh40616/mac)

## Use it

Right-click an executable in Finder and pick **Open With → App Unfucker**. For an app, use **Services → Open in App Unfucker**. You can also drop either on the window or press ⌘O. A binary that’s lost its execute bit might show up as a document in Finder.

Quit the app you’re fixing first. Pick a level, click **Unfuck** and check the path and changes. Only do this with software you trust. Selecting a file doesn’t run it.

| Level | What it adds |
| --- | --- |
| Lightly Fucked · ⌘1 | Clears the [Finder info and resource forks](https://developer.apple.com/library/archive/qa/qa1940/_index.html) that can break signing. |
| Fucked · ⌘2 | Signs unsigned code ad hoc, repairs broken ad hoc signatures and verifies the result. Keeps valid signatures. |
| REALLY Fucked · ⌘3 | Restores execute permissions. For apps with a unique bundle ID you can also move caches and saved state out of the way and reset privacy permissions. |
| Ultra · ⌘4 | Checks CPU, macOS and library requirements, repairs nested code and refreshes Finder registration. Fixes a wrong main executable name if there’s only one possible match. Checks script interpreters and fixes a Windows line ending on the first line. |

Click **REALLY Fucked** again for Ultra. You can also hold Option at the right end of the slider.

Ultra can’t put missing code back, fix a crash in the app or make an incompatible binary run. Quarantine stays on downloaded files. If a developer signature is broken, get another copy from the developer.

## Undo

**File → Show Repairs in Finder** opens the recovery folders. Quit the repaired app and move its original back to where you found it. If the original is on a different volume, read-only or owned by someone else, the repair folder holds the new copy instead.

Archived caches and saved state are under `State` in the same folder, with paths relative to `~/Library`. A privacy reset is separate, off by default and can’t be undone. The app will need to ask for access again.

## Build

With Xcode or the Command Line Tools installed, run `./Scripts/test.sh` and `./Scripts/build.sh`. The app, universal zip and SHA-256 checksum go in `build/`.

*AI-Assisted, Codex, GPT-6, macOS 27.2.1*
