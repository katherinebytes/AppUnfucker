# App Unfucker

[@bomberfish77 drew this](https://x.com/bomberfish77/status/2132007088952057995). I wanted the right-click option in Finder, so here it is.

[Download for Mac](https://github.com/katherinebytes/AppUnfucker/releases/latest/download/AppUnfucker-macOS-Universal.zip) · [appunfucker.k8i.xyz](https://appunfucker.k8i.xyz/)

<img src="Resources/Window.png" width="399" alt="App Unfucker with the slider at Repair">

## Install

Unzip it, move App Unfucker to Applications and open it once. macOS 13 or newer, Apple silicon or Intel.

Yes, macOS might block App Unfucker too. The download is signed ad hoc and hasn’t been notarised. If you’re unsure about a download, leave it alone. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-gb/guide/mac-help/mh40616/mac)

## Use it

Right-click an executable in Finder and pick **Open With → App Unfucker**. For an app, use **Services → Open in App Unfucker**. You can also drop either on the window or press ⌘O.

A binary that’s lost its execute bit might show up as a document in Finder. Use **Services → Open in App Unfucker** for that too.

## How fucked is it?

Click a label, drag the slider or use the arrow keys. **Recommended** takes you back to **Repair**. The list under the slider updates for the app, executable or script you picked.

| Level | What it does |
| --- | --- |
| Check · ⌘0 | Checks permissions, quarantine, signatures, compatibility, libraries and helpers. Looks for a matching crash report. |
| Permissions · ⌘1 | Makes the main file and its helpers executable. Handy for “permission denied”. |
| Repair · ⌘2 | Fixes permissions, clears [Finder info and resource forks](https://developer.apple.com/library/archive/qa/qa1940/_index.html), fixes script headers and signs unsigned or broken code. Asks before replacing a developer signature. |
| Ultra · ⌘3 | Runs Repair, fixes app entries, embedded code, helper scripts and framework links, then registers the app with Finder. Checks the result and looks up the last crash. |

Quit the app you’re fixing and click **Unfuck**. Check the path and the list of changes. In Repair and Ultra you can also archive caches and saved windows, reset privacy permissions or request quarantine removal for a trusted download. Tick the options you want.

<img src="Resources/Ultra.png" width="399" alt="Ultra showing its repair list and keyboard shortcut">

## What Ultra can fix

A framework can have all its files and still fail to load because the links to them went missing. If there’s one version and its name, executable and metadata agree, Ultra rebuilds those links. It also fixes stray UTF-8 byte order marks and Windows line endings on interpreter lines. The rest of the script stays as it was.

If the report says a library is missing, it’ll tell you which file needs it. An incompatible build or missing code usually means you need another copy.

Check and Ultra look for matching .ips and .crash files in `~/Library/Logs/DiagnosticReports`. Crash reports stay on your Mac. An old crash can still show up after you fix the problem. Check **Needs attention** for current issues.

## Downloads

If the developer signature fails, **Repair** and **Ultra** give you a second choice. **Sign Locally** replaces the broken signatures on the app and its helpers, then checks the whole thing. Valid signatures stay put. You get a backup and it skips the resets.

Only do this if you know why the signature broke and trust that exact copy. Anyone could’ve changed it. Local signing drops the developer’s hardened runtime flags and team identity. Things like Keychain access and updates can break.

After **Sign Locally**, click **Launch App**. If macOS blocks it, check [Privacy & Security](https://support.apple.com/en-gb/guide/mac-help/mh40616/mac) for **Open Anyway**.

**Remove quarantine after Gatekeeper approval** applies to the selected item. Gatekeeper checks the repaired copy before App Unfucker swaps it in. If the check fails, the repair stops. The backup keeps its quarantine marker. Local signing preserves quarantine.

## Undo

**File → Show Repairs in Finder** opens the recovery folders. Quit the repaired app and move its original back to where you found it. If the original is on a different volume, read-only or owned by someone else, the repair folder holds the new copy instead.

Archived caches and saved state are under `State` in the same folder, with paths relative to `~/Library`. A privacy reset is separate, off by default and can’t be undone. The app will need to ask for access again.

## Build

With Xcode or the Command Line Tools installed, run `./Scripts/test.sh` and `./Scripts/build.sh`. Use `./Scripts/preview.sh` to test the four window layouts. The app, universal zip and SHA-256 checksum go in `build/`.

To test the approval path, run `./Scripts/test.sh --gatekeeper "/path/to/a notarised.app"`. The tests work on temporary copies.

*AI-Assisted, Codex, GPT-6, macOS 27.2.1*
