# Drive a plan

Driving a planned route navigates one leg at a time. Each stop pauses the trip with an `Arrived at` card until the user carries on. Pass-through points show a short countdown and the trip keeps going. The stretch already driven turns dark blue. Leaving the route leads back onto the plan without skipping a stop, and the trip ends only at the final point.

## Sub-features

- `drive-join`: starting more than 500 m from the plan's first point asks `From the start` or `Join nearest`.
- `drive-stop`: arriving at a stop pauses the trip. The card shows `Arrived at <stop>`, `<n> more stops` or `Last stop ahead`, and `Continue to <next stop>`.
- `drive-continue`: `Continue to <next stop>` starts the next leg.
- `drive-pass-through`: passing a pass-through point shows `Passing through <point> · <seconds>` for 5 seconds, without stopping.
- `drive-done-color`: the driven stretch and the points behind the car are drawn dark blue.
- `drive-detour`: in debug builds, while simulating, a long-press sends the car off route to that spot. An orange ring marks the spot, `Rerouting…` shows, and the new route leads back onto the plan.
- `drive-finish`: the final point shows `You've arrived`.

## How to get to it (user POV)

- `Start` or `Simulate` in the plan editor.
- A long-press on the map while simulating (debug builds).

## Driving it with herd.sh

Preconditions:

- A saved plan, open in the editor, with 4 points in this order: the start, a pass-through point, a stop, and the destination. Build it with `plan-route.md`: open the editor, add a stop, then add a pass-through point between the start and that stop. Save it.
- On an emulator, the GPS fix is at the plan's start, which is where it was when the plan was made, so no join dialog appears.
- A debug build.

- **Simulate the plan.** Run `herd.sh tap "Simulate"`, then `herd.sh wait "Simulated drive" 60`. Set the speed to 10× as in `navigate.md` (**Speed up**).
- **Drive-through countdown.** Run `herd.sh wait "Passing through*" 120`, then `herd.sh shot drive-plan-pass-through` right away. The chip reads `Passing through <point> · <n>` and the car keeps moving; nothing needs tapping.
- **Pause at the stop.** Run `herd.sh wait "Arrived at*" 300`, then `herd.sh ui drive-plan-stop` and `herd.sh shot drive-plan-stop`. The card reads `Arrived at <stop>`, `Last stop ahead` and `Continue to <destination>`. On the map, the route behind the car is dark blue.
- **Carry on.** Run `herd.sh tap "Continue to*"`, then `herd.sh wait "Simulated drive" 60`. The next leg starts towards the destination.
- **Detour.** Long-press a spot well off the route while the car moves. Run `herd.sh longpress 200 400`, `herd.sh shot drive-plan-detour`, then `herd.sh wait "Rerouting…" 60`. An orange ring marks the long-pressed spot, and the car heads there. The new route leads back onto the plan, ahead of where the car left it.
- **Finish.** Run `herd.sh wait "You've arrived" 300`, `herd.sh ui drive-plan-finished` and `herd.sh shot drive-plan-finished`. The card shows `You've arrived`. If `Arrived at <destination>` shows instead, that's a bug: the final point must end the trip.
- **Join dialog.** On an emulator, move the GPS more than 500 m from the plan's start, then start it. Run `herd.sh geo -119.6700 34.4200`, `herd.sh tap "Saved routes"`, `herd.sh tap "<plan name>"`, `herd.sh tap "Simulate"`, then `herd.sh wait "From the start"`. The dialog asks how to join. Run `herd.sh tap "Join nearest"`, then `herd.sh wait "Simulated drive" 60`. The trip starts towards the nearest part of the plan still ahead.

## Gotchas

- The trip pauses at every stop, and nothing more happens until `Continue to…` is tapped. A recipe that only waits will stall at the first stop.
- The drive-through chip lasts 5 seconds. A slow screen capture can miss it, so take the `shot` right after `wait` sees it.
- UI Automator can't capture while the car moves the map every frame. The paused card is still, so capture `ui` there.
- A detour can loop back past the finish. The trip must still stop at the remaining stop first; if it ends instead, that's the bug this feature exists to catch.
- The dark blue of the driven stretch, against the plan's faint blue, shows only in screenshots.
