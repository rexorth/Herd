# Search and route

Search lets a user find a place by name or address, or long-press a spot on the map. They then see the route there from where they are, with its distance and time, and can avoid highways or tolls. Picked places come back as recent destinations in the empty search box.

## Sub-features

- `search-suggest`: typing 3 or more characters shows suggestions after a short pause.
- `search-pick`: picking a suggestion shows the route card with `<distance> · <time>`.
- `search-enter`: pressing Enter goes to the top result.
- `route-options`: `Avoid highways` and `Avoid tolls` recalculate the route.
- `route-close`: `Close route` clears the destination.
- `recents`: the empty, focused search box lists recent destinations, and `Remove <name> from recents` removes one.
- `drop-pin`: a long-press on the map routes to that spot as `Dropped pin`, renamed when its address arrives. It isn't added to recents.

## How to get to it (user POV)

- Tap the search field at the top of the map and type.
- Press Enter on the keyboard while typing.
- Tap the empty search field to see recents.
- Long-press anywhere on the map.

## Driving it with herd.sh

Preconditions:

- The baseline from `README.md`: the browse screen, with the position set.
- On an emulator with fresh data, there are no recents yet.

- **Type a query.** Tap the search field and type. Run `herd.sh tap class:EditText`, then `herd.sh type "Mission Santa Barbara"`, then `herd.sh wait "*Mission*"`. A list of suggestions appears under the field.
- **Read the results.** Run `herd.sh ui search-route-suggestions`. The listing names each suggestion. Pick one, such as the Old Mission.
- **Pick it.** Tap the suggestion. Run `herd.sh tap "<suggestion name>"`, then `herd.sh wait "Add stop" 30`. The route card shows the place's name, `<n> mi · <n> min`, `Start`, `Simulate` and `Add stop`. `Add stop` appears only once the route is ready.
- **Avoid highways.** Tap the chip. Run `herd.sh tap "Avoid highways"`, then `herd.sh wait "Add stop" 30`. The route is recalculated; compare the distance and time with the previous step's screenshot.
- **Close it.** Run `herd.sh tap "Close route"`, then `herd.sh wait "Show my location"`. The card is gone.
- **Recents.** Tap the empty search field. Run `herd.sh tap class:EditText`, then `herd.sh wait "Recent"`. The picked place is listed under `Recent`.
- **Remove a recent.** Run `herd.sh tap "Remove <suggestion name> from recents"`. That row disappears.
- **Enter.** Type a query and press Enter. Run `herd.sh type "Stearns Wharf"`, then `herd.sh key ENTER`, then `herd.sh wait "Add stop" 30`. The route card shows the top result.
- **Dropped pin.** Close the card, then long-press the map. Run `herd.sh tap "Close route"`, then `herd.sh longpress center`, then `herd.sh wait "Add stop" 30`. The card is titled `Dropped pin`, or the spot's address once it arrives.
- **Proof.** Copy the database. Run `herd.sh db search-route`, then `herd.sh sql search-route "SELECT name FROM recent_place ORDER BY used_at DESC"`. The Enter result is listed. The removed place and the dropped pin are not.

## Gotchas

- Compose doesn't expose the search field's placeholder (`Search for a place`). It's the only `EditText` on the browse screen, so use `class:EditText`.
- Suggestions need 3 or more characters and arrive after a short pause. Wait for one; don't tap blindly.
- `Start` shows on the card before the route is ready, but disabled. Wait for `Add stop`.
- A dropped pin's name changes when its address arrives, so assert either name. Dropped pins are never recents by design: one in `recent_place` is a bug.
- Without a GPS fix, the card says `Turn on location to get directions from where you are.` Set `herd.sh geo` on an emulator.
