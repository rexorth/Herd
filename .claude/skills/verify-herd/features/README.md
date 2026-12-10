# Herd verification map

This folder is the maintained source for verifying Herd's user-facing behavior on a device. Read this index before driving the app, then use the matching feature file as the recipe. `herd.sh` means `.claude/skills/verify-herd/herd.sh`, run from the repo root.

## Baseline preconditions

- A device or emulator as in `SKILL.md` (Needs), and `herd.sh doctor` shows no `PROBLEM:` lines.
- Launch:
  - **On an emulator:** `herd.sh launch --fresh`, so the data starts empty.
  - **On a phone:** `herd.sh launch`. First record what's already saved: run `herd.sh db baseline`, then `herd.sh sql baseline "SELECT id, name FROM planned_route"`.
- Position:
  - **On an emulator:** `herd.sh geo -119.6853 34.4103` (Stearns Wharf, Santa Barbara). The destinations below are near it.
  - **On a phone:** use wherever it is, pick destinations 2–5 km away, and note them in the report.
- The browse screen is showing: `herd.sh wait "Show my location"`.
- A debug build, for `Simulate`, the speed slider, detours and `herd.sh db`.

## Driving conventions

- Start each recipe on the browse screen: no destination, no plan open, no trip. To get there, run `herd.sh key BACK` until `herd.sh wait "Show my location" 3` passes, or launch again.
- Use labels exactly as listed in `SKILL.md`, including characters such as `…`. Use `Prefix*` or `*part*` for labels that contain a place name.
- Search results come from a public server, so never hardcode a result's name. Run `herd.sh ui <step>`, pick from what it lists, then assert on those names.
- Wait for labels with `herd.sh wait`, never fixed sleeps.
- The map has no accessible elements: map actions are `herd.sh longpress` or `herd.sh tapxy` at a screen position.
- After a recipe saves something on a phone, delete it again (see `plan-route.md`). Proof artifacts stay.

## Proof and skip reporting

- After each step that changes the screen, run `herd.sh ui <feature-id>-<step>` and `herd.sh shot <feature-id>-<step>`. While a simulated car moves, `ui` may fail, so use `shot`.
- Prove persistence from a copy of the database: run `herd.sh db <feature-id>`, then `herd.sh sql <feature-id> "<query>"`.
- Name every artifact with its feature ID: `search-route`, `navigate`, `plan-route` or `drive-plan`.
- When a public server fails, report the step as blocked by the environment, with the screenshot. It's neither a pass nor a fail.
- Report an unreachable path with the command tried and the unmet precondition. Don't report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, then exactly four H2 sections, in this order:

1. `Sub-features`: short IDs, one line per behavior.
2. `How to get to it (user POV)`: every user entry point.
3. `Driving it with herd.sh`: starts with `Preconditions:`, then labeled bullets that each pair a user action with an exact command and its observable result.
4. `Gotchas`: traps that can waste or invalidate a run.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands and observable proof.

## Features

- [Search and route](./search-route.md): search, suggestions, Enter, the route card, avoid options, closing, recents, dropped pins.
- [Navigate](./navigate.md): Start and Simulate on a single route, simulation speed, mute, arrival, Back during a trip.
- [Plan a route](./plan-route.md): Add stop, adding stops and pass-through points, the point menu, the 9-point limit, saving, saved routes, rename, delete, discard.
- [Drive a plan](./drive-plan.md): the join dialog, pausing at each stop, Continue, the drive-through countdown, detours and rejoining, finishing.
