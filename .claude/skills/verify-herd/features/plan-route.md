# Plan a route

Planning turns a route into an editable plan: an ordered list of up to 9 points that the route goes through. Each point is a stop or a pass-through point. The user can add, reorder, switch and remove points, save the plan on the phone, and reopen, rename or delete it from the saved routes list.

## Sub-features

- `plan-new`: `Add stop` on the route card opens the plan editor. It starts with the start point (`Start`, renamed to its address) and the destination. The plan's name defaults to `To <destination>`.
- `plan-add-stop`: searching while a plan is open adds a stop before the destination. The search field then says `Search to add a stop`.
- `plan-pass-through`: a long-press on the map adds a `Pass-through point` in the stretch of the route nearest to it.
- `plan-point-menu`: `Options for <point>` offers `Move up`, `Move down`, `Pass through without stopping`, `Make it a stop` and `Remove`.
- `plan-limit`: a 10th point shows `A route can have up to 9 points on the free routing server.`
- `plan-save`: `Save` stores the plan, and the button turns into `Saved`.
- `plan-saved-list`: the `Saved routes` button in the empty search field lists saved plans. Tapping one reopens it.
- `plan-rename-delete`: `Route options` offers `Rename` and `Delete`. Delete asks first.
- `plan-discard`: closing a plan with unsaved changes asks `Discard` or `Keep editing`.

## How to get to it (user POV)

- `Add stop` on the route card.
- The search field while a plan is open.
- A long-press on the map while a plan is open.
- The ⋮ on each point row, and the ⋮ in the plan's header.
- The `Saved routes` button in the empty search field.

## Driving it with herd.sh

Preconditions:

- A route card is ready for a destination 2–5 km away. Follow `search-route.md` through **Pick it**.

- **Open the editor.** Run `herd.sh tap "Add stop"`, then `herd.sh wait "Route options"`, then `herd.sh ui plan-route-new`. The list shows two rows: the start (`Start`, or its address) with the label `Start`, and the destination with `End`.
- **Add a stop.** Search for a place between the start and the destination. Run `herd.sh tap class:EditText`, then `herd.sh type "<query>"`, then `herd.sh ui plan-route-suggest`, then `herd.sh tap "<suggestion>"`. A third row appears just before the destination, and the distance and time are recalculated.
- **Add a pass-through point.** Run `herd.sh longpress center`, then `herd.sh wait "*Pass through*" 30`. A row labelled `Pass through` appears in the stretch nearest to the press, and a small hollow marker appears on the map.
- **Reorder.** Move the added stop up. Run `herd.sh tap "Options for <stop name>"`, then `herd.sh tap "Move up"`. The row moves up one place, and `herd.sh ui plan-route-moved` shows the new order.
- **Switch a point.** Make the pass-through point a stop. Run `herd.sh tap "Options for <pass-through name>"`, then `herd.sh tap "Make it a stop"`. Its label changes from `Pass through` to `Stop`.
- **Save.** Run `herd.sh tap "Save"`, then `herd.sh wait "Saved"`. The button turns into `Saved`.
- **Proof of saving.** Run `herd.sh db plan-route`, then `herd.sh sql plan-route "SELECT r.name, p.position, p.name, p.pass_through FROM planned_route r JOIN plan_point p ON p.route_id = r.id ORDER BY r.id, p.position"`. The rows match the editor's list, in order, with `pass_through` 1 only on pass-through points.
- **Reopen.** Run `herd.sh tap "Close route"`, then `herd.sh wait "Show my location"`, then `herd.sh tap "Saved routes"`, then `herd.sh tap "<plan name>"`, then `herd.sh wait "Route options"`. The editor shows the same points as before.
- **Rename.** Run `herd.sh tap "Route options"`, then `herd.sh tap "Rename"`, then `herd.sh tap class:EditText`, then `herd.sh type "Verify trip"`, then `herd.sh tap "Done"`, then `herd.sh tap "Save"`. The header reads `Verify trip`.
- **Delete.** Run `herd.sh tap "Route options"`, then `herd.sh tap "Delete"`, then `herd.sh tap "Delete"` (the dialog's confirm button), then `herd.sh wait "Show my location"`. Then run `herd.sh db plan-route-deleted` and `herd.sh sql plan-route-deleted "SELECT count(*) FROM planned_route WHERE name = 'Verify trip'"`. The count is 0.

## Gotchas

- `Start` is both the start point's name (until its address arrives) and the `Start` button. `herd.sh tap "Start"` picks the button. Use `Options for Start` to reach the row.
- `Saved routes` is both the button's description and the title of the sheet it opens. Tap the plan by its name.
- `Delete` appears twice in a row: in the menu, then as the dialog's confirm button.
- A long-press position is in screen pixels. Where the point lands on the route depends on the view, so assert that a `Pass through` row appeared, not where.
- Closing a plan with unsaved changes asks first. Expect `Discard` / `Keep editing`, or save before closing.
- On a phone, delete the plans a run saved. They're real data.
