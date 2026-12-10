---
name: verify-herd
description: "Draft, not yet run end to end on a device. Drive the Herd Android app on a connected phone or emulator, with adb and UI Automator, the way a user taps through it. Proves that search, routing, turn-by-turn navigation, planned routes and saved routes work, capturing screenshots, UI trees, logs and Herd's database as evidence. Use before claiming that a user-facing change under androidApp/ or shared/ works."
---

# Verify Herd on a device

Herd is an Android app: a MapLibre map, search, routing, Ferrostar turn-by-turn navigation, and planned multi-stop routes. Its only user-facing surface is the app on a phone. The `shared/` module is a library: its logic is covered by JVM tests and, for planned-trip progress, by the `verify-plan-trip` skill. This skill drives the real app through `herd.sh`, a helper in this folder, and saves proof of what it saw.

> **Status: draft.** This skill was written in a cloud container with no device, and has never driven a real phone or emulator. See [What's proven so far](#whats-proven-so-far). The first agent with a device should run one journey end to end, then fix what fails. Remove "Draft" from the description and that section once it works.

## Needs

- **Tools:** `adb` (Android SDK platform-tools) and `python3`. Building also needs JDK 21 and the Android SDK, the same as for the app itself (`README.md`, Build and run).
- **One device**, either of these:
  - An emulator, API 25 or newer, using a **Google APIs** or **Google Play** system image. Herd gets its location from Google Play services. Create it in Android Studio's Device Manager. The emulator needs hardware acceleration (KVM on Linux, HVF on a Mac), so it won't run in a cloud container.
  - A phone with USB debugging on.

  If several are connected, set `ANDROID_SERIAL` to choose one.
- **Internet on the device**, for map tiles (`tiles.openfreemap.org`), search (`photon.komoot.io`) and routing (`valhalla1.openstreetmap.de`).

Run every command from the repo root as `.claude/skills/verify-herd/herd.sh <command>`. Run `herd.sh` with no arguments to list the commands.

## Launch

```
.claude/skills/verify-herd/herd.sh launch --fresh   # emulator: starts with empty data
.claude/skills/verify-herd/herd.sh launch           # your own phone: keeps its data
```

`launch` does all of this:
1. Builds the debug APK (`./gradlew :androidApp:assembleDebug`).
2. Installs it over the existing app.
3. Grants location, plus notifications on API 33 and up.
4. Starts `app.herd/app.herd.android.MainActivity`.
5. Waits until the search field is on screen. That means usable, not just started.

It also starts a run. Evidence goes to `.verify-herd/evidence/<UTC time>-<device>/` (gitignored), and `run.txt` there records the commit, the APK's SHA-256 and the device. `--fresh` wipes Herd's data first. It does that on an emulator, but refuses on a physical phone unless `HERD_VERIFY_ALLOW_RESET=1` is set, because it would delete that person's saved routes and recents.

On an emulator, set the GPS fix before anything that routes. The baseline position is Stearns Wharf, Santa Barbara:

```
.claude/skills/verify-herd/herd.sh geo -119.6853 34.4103
```

To tear down, run `herd.sh cleanup` (see Cleanup).

## Doctor

```
.claude/skills/verify-herd/herd.sh doctor
```

Doctor is read-only. Run it first, and again whenever something looks off. It checks:
- there's exactly one device, at API 25 or newer
- Herd is installed, as a debug build (Simulate and `db` need one)
- location is granted
- the installed APK is this checkout's build (SHA-256 match)
- whether Herd is running
- where the current run's evidence goes

Fix every `PROBLEM:` line before driving.

## Drive

| Command | Does |
| --- | --- |
| `herd.sh ui <name>` | Saves the screen's UI tree as evidence and lists every labelled element, marking the tappable ones. Read this before tapping when labels depend on search results. |
| `herd.sh tap "<label>" [n]` | Taps the element with that text or content description, preferring tappable ones. When several match, it lists them; pass `n` to pick one. |
| `herd.sh wait "<label>" [seconds]` | Waits for a label (default 30 s). Use it instead of fixed sleeps. |
| `herd.sh type "<text>"` | Types into the focused field. Tap the field first. |
| `herd.sh key ENTER` / `BACK` | Presses a key. |
| `herd.sh longpress <x> <y>` / `center` | Long-presses the screen in pixels. The map has no accessible elements, so map actions go by position. |
| `herd.sh tapxy <x> <y>` | Taps at pixels, for the end of a slider. |

A label is one of:
- exact text: `"Add stop"`
- a prefix: `"Continue to*"`
- a substring: `"*Mission*"`
- a class: `class:EditText`

Labels are case-sensitive and use the app's own characters, such as the ellipsis in `Rerouting…`.

Stable handles, from `androidApp/src/main/res/values/strings.xml`:

| Where | Handles |
| --- | --- |
| Browse screen | The search field is `class:EditText` (the only one; Compose doesn't expose its placeholder). Also `Saved routes`, `Show my location`. |
| Search list | Suggestion names; `Recent`; `Remove <name> from recents` |
| Route card | `Start`, `Simulate` (debug builds), `Add stop`, `Avoid highways`, `Avoid tolls`, `Close route`, `Finding a route…` |
| Plan editor | `Route options` (then `Rename`, `Delete`), `Options for <point>` (then `Move up`, `Move down`, `Pass through without stopping`, `Make it a stop`, `Remove`), `Save` / `Saved`, `Close route`, `Start`, `Simulate`. Point names, including the placeholders `Start` and `Pass-through point`. |
| Dialogs | `From the start`, `Join nearest`, `Discard`, `Keep editing`, `Delete`, `Cancel` |
| Navigating | `Simulated drive`, `Rerouting…`, `Passing through <point>*`, `Mute voice` / `Turn voice on`, `Simulation speed*` (debug). Ferrostar draws the maneuver banner and the trip bar; read their labels from `herd.sh ui`. |
| Paused at a stop | `Arrived at <stop>`, `<n> more stops` / `Last stop ahead`, `Continue to <stop>`, `Done` |
| Arrived | `You've arrived`, `Done` |

The [feature map](features/README.md) has the recipe for each feature.

## Evidence

Everything goes in the run's folder. Prefix each name with the feature ID, such as `plan-route-saved`.

| Command | Saves |
| --- | --- |
| `herd.sh shot <name>` | A screenshot |
| `herd.sh ui <name>` | The UI tree |
| `herd.sh log <name>` | Herd's logcat |
| `herd.sh db <name>` | A copy of Herd's SQLite database, with its write-ahead log |
| `herd.sh sql <name> "<query>"` | Queries that copy. Tables: `planned_route`, `plan_point`, `recent_place`. |

What counts as proof:
- Drive the user's path: taps, typing and long-presses on the real screens. Never `am start` straight into an inner screen.
- Capture the action and the state it led to: a `ui` and a `shot` after each step that changes the screen.
- Check side effects as well as the screen. A saved route must appear in `planned_route` and `plan_point`, and a picked place in `recent_place`.
- Simulate is Herd's own debug way to drive without moving. It replaces GPS only: search, routing and the trip logic all run for real. Real Start on an emulator proves only that a trip begins.
- When a public server fails (`Couldn't reach the routing server…`, `Search isn't available right now.`), report the step as blocked by the environment, with the screenshot. It's neither a pass nor a fail.

## Cleanup

```
.claude/skills/verify-herd/herd.sh cleanup
```

Cleanup force-stops Herd, which this run started, deletes the scratch UI file on the device and ends the run. Evidence stays, and cleanup prints where. It never uninstalls Herd, wipes its data or kills the adb server. If you started an emulator for the run, close it yourself (`adb -s <serial> emu kill`). On a personal phone, delete any routes the run saved (`plan-route.md` says how).

## Isolation

There's one Herd per device, since it's a single package. To run two verifications at once, use two devices or emulators, each with its own `ANDROID_SERIAL`. Never drive a phone someone is using at the same time.

## Gotchas

- **UI Automator waits for the screen to go still**, and the map redraws every frame during a simulated drive. `herd.sh` retries 5 times, then says so. Use `shot` for proof while the car moves. The paused and arrived cards are still, so `ui` works there.
- **A build signed with another key can't be installed over** (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). Builds from this repo share `androidApp/debug.keystore` since `912f09a`. An older install needs a one-time uninstall, which wipes its data, so ask first on a phone.
- **No GPS fix** makes the route card say `Turn on location to get directions from where you are.` Run `herd.sh geo` on an emulator.
- **The servers are free and public**, and can be slow or rate-limited. Wait for labels, and don't hammer search: it waits for a pause in typing and needs 3 or more characters.

## What's proven so far

Proven in a cloud container with no device:
- The script's syntax.
- `doctor`'s no-device error, finding `adb` on PATH or through `local.properties`.
- The build step (`./gradlew :androidApp:assembleDebug`).
- Against a stand-in `adb` that answers like an emulator with Herd installed, and returns a sample Compose UI tree:
  - `doctor`'s full report, including the APK checksum match
  - `launch --fresh`: wiping, installing, granting, starting, the ready check, and `run.txt`
  - `geo`, `shot`, `log`, `db` with `sql`, and a `cleanup` that keeps the evidence
  - on a physical phone, refusing `--fresh` before building (unless `HERD_VERIFY_ALLOW_RESET=1`) and refusing `geo`
  - listing the UI tree, and matching labels (exact, prefix, substring, class)
  - choosing a `Start` button over a `Start` row that isn't tappable
  - the ambiguity and missing-label errors
  - escaping text for typing
  - key, tap-at and long-press commands

Not yet run on a device. The first real run must check:
- install, permission grants, launch and the ready check
- whether real Compose trees show the labels above as text or content descriptions, and the search field as the only `EditText`
- UI Automator's behavior over the live map
- the emulator GPS fix reaching Google Play services location
- `run-as` database copies
- screenshots
- every journey in `features/`
