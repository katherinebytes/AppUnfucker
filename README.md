# App Unfucker

[@bomberfish77 drew this](https://x.com/bomberfish77/status/2132007088952057995). I wanted the right-click option in Finder, so here it is.

[Download for Mac](https://github.com/katherinebytes/AppUnfucker/releases/latest/download/AppUnfucker-macOS-Universal.zip) · [appunfucker.k8i.xyz](https://appunfucker.k8i.xyz/)

<img src="Resources/Window.png" width="399" alt="App Unfucker with the slider at REALLY Fucked">

## Install

Unzip it, move App Unfucker to Applications and open it once. macOS 13 or newer, Apple silicon or Intel.

Yes, macOS might block App Unfucker too. The download is signed ad hoc and hasn’t been notarised. If you’re unsure about a download, leave it alone. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-gb/guide/mac-help/mh40616/mac)

## Use it

Right-click an executable in Finder and pick **Open With → App Unfucker**. For an app, use **Services → Open in App Unfucker**. You can also drop either on the window or press ⌘O.

A binary that’s lost its execute bit might show up as a document in Finder. Use **Services → Open in App Unfucker** for that too.

## How fucked is it?

Click **Recommended** under the slider or press **⌘3** for the usual signing and permissions fix. That’s where the slider starts. To see what’s wrong before changing anything, press **⌘0**.

Drag the slider, use the arrow keys or open the Mode menu to pick a different level.

| Level | What it does |
| --- | --- |
| Check only · ⌘0 | Checks the app and its helpers, follows library dependencies and looks for a matching crash report. |
| Lightly Fucked · ⌘1 | Clears the [Finder info and resource forks](https://developer.apple.com/library/archive/qa/qa1940/_index.html) that can break signing. |
| Permissions · ⌘P | Restores execute permission on the main file and recognised helpers. Leaves signatures and app data alone. |
| Fucked · ⌘2 | Cleans up signing metadata, signs unsigned code ad hoc and repairs broken ad hoc signatures. Keeps valid signatures. |
| REALLY Fucked · ⌘3 | Fixes signing and permissions together. You can also archive caches and saved windows, or reset privacy permissions. |
| Ultra · ⌘4 | Adds CPU, macOS and library checks. Fixes the main executable name when there’s one possible match, repairs embedded code, checks script interpreters and updates Finder’s app list. |
| Ultra+ · ⌘5 | Adds the option to remove quarantine from a trusted download after Gatekeeper approves the repaired copy. |
| Ultra++ · ⌘6 | Runs Ultra+, repairs embedded app entries, missing framework links and broken script headers, then checks the result and looks up the last matching crash. |

Quit the app you’re fixing, click **Unfuck** and check the path and changes. Only do this with software you trust. Selecting a file doesn’t run it.

<img src="Resources/Ultra.png" width="399" alt="Ultra++ showing its repair list and keyboard shortcut">

## What Ultra++ can fix

A framework can have all its files and still fail to load because the links to them went missing. If there’s one version and its name, executable and metadata agree, Ultra++ rebuilds those links. It also fixes stray UTF-8 byte order marks and Windows line endings on interpreter lines. The rest of the script stays as it was.

If the report says a library is missing, it’ll tell you which file needs it. An incompatible build, missing code or a broken developer signature usually means you need another copy.

Check only and Ultra++ look for matching .ips and .crash files in `~/Library/Logs/DiagnosticReports`. Crash reports stay on your Mac. An old crash can still show up after you fix the problem. Check **Needs attention** for current issues.

## Downloads

In Ultra+ and Ultra++, **Repair & Remove Quarantine** applies to the selected item only. If Gatekeeper refuses the copy or the check fails, the original stays put and the resets don’t run. The backup keeps its quarantine marker. Files inside an app keep their own markers too.

## Undo

**File → Show Repairs in Finder** opens the recovery folders. Quit the repaired app and move its original back to where you found it. If the original is on a different volume, read-only or owned by someone else, the repair folder holds the new copy instead.

Archived caches and saved state are under `State` in the same folder, with paths relative to `~/Library`. A privacy reset is separate, off by default and can’t be undone. The app will need to ask for access again.

## Build

With Xcode or the Command Line Tools installed, run `./Scripts/test.sh` and `./Scripts/build.sh`. Use `./Scripts/preview.sh` to test the eight window layouts. The app, universal zip and SHA-256 checksum go in `build/`.

To test the approval path, run `./Scripts/test.sh --gatekeeper "/path/to/a notarised.app"`. The tests work on temporary copies.

*AI-Assisted, Codex, GPT-6, macOS 27.2.1*
