# Navigate

Navigation takes the user to one destination. It shows a maneuver banner and spoken directions, with arrival time and distance left at the bottom, and ends with an arrival card. In debug builds, `Simulate` drives a simulated car along the route, so a trip can be checked without moving. A slider sets how fast that car goes.

## Sub-features

- `nav-start`: `Start` begins navigation. `Getting directions…` shows first, then the banner.
- `nav-simulate`: `Simulate` drives the route with a simulated car, and the `Simulated drive` pill shows.
- `nav-speed`: the `Simulation speed` slider sets the simulated car from 1× to 10× (debug builds).
- `nav-mute`: `Mute voice` silences directions, and the button turns into `Turn voice on`.
- `nav-arrive`: arriving shows `You've arrived`, and `Done` returns to the map.
- `nav-background`: Back during a trip sends Herd to the background. The trip keeps running, with its notification.
- `nav-stop`: the X in the trip bar at the bottom ends the trip.

## How to get to it (user POV)

- The route card's `Start` button, or `Simulate` in debug builds.
- During a trip: the voice button, the recenter button, the X in the bottom bar, and the phone's Back button.

## Driving it with herd.sh

Preconditions:

- A route card is ready for a destination 1–3 km away. Follow `search-route.md` through **Pick it**.
- A debug build.

- **Simulate.** Tap `Simulate`. Run `herd.sh tap "Simulate"`, then `herd.sh wait "Simulated drive" 60`. The banner shows the first maneuver and the map tilts behind the car. Run `herd.sh shot navigate-simulating`.
- **Speed up.** Set the slider to 10×. Run `herd.sh ui navigate-slider`. The listing has a `SeekBar` under `Simulation speed · 2×`. Then run `herd.sh tapxy <right end x − 10> <middle y>`, using that `SeekBar`'s bounds, then `herd.sh wait "*10×"`. The label reads `Simulation speed · 10×`.
- **Mute.** Run `herd.sh tap "Mute voice"`, then `herd.sh wait "Turn voice on"`. The button now offers to turn the voice back on.
- **Arrive.** Wait for the end of the route. Run `herd.sh wait "You've arrived" 300`, then `herd.sh ui navigate-arrived` and `herd.sh shot navigate-arrived`. The card shows `You've arrived` and the destination's name.
- **Done.** Run `herd.sh tap "Done"`, then `herd.sh wait "Show my location"`. The map is level, faces north, and shows the browse screen.
- **Back during a trip.** Simulate again, then press Back. Run `herd.sh tap "Simulate"` (after picking a destination again), `herd.sh wait "Simulated drive" 60`, then `herd.sh key BACK`. Herd leaves the screen, and `herd.sh shot navigate-background` shows the home screen. Reopen Herd from the launcher or the notification, then run `herd.sh wait "Simulated drive" 30`. The trip is still running.
- **Stop.** End the trip with the X in the trip bar. Run `herd.sh ui navigate-tripbar` to find the X's label (Ferrostar draws it), then `herd.sh tap "<that label>"`, then `herd.sh wait "Show my location"`. The trip ends and the browse screen returns.

## Gotchas

- UI Automator can't capture the screen while the simulated car moves the map every frame. `wait` and `ui` retry, but use `shot` for proof during the drive. The arrival card is still, so `ui` works there.
- `Start` with real GPS on an emulator never arrives, because the position doesn't move. Use it only to prove that a trip begins (`Getting directions…`, then the banner).
- Spoken directions can't be captured over adb. The proof for mute is the button's label changing.
- `Simulate` and the speed slider exist only in debug builds.
