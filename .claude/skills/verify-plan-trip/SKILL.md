---
name: verify-plan-trip
description: Exhaustively check Herd's planned-route progress logic (PlanTrip, and how Navigator drives it) so a planned trip can't finish early, skip a stop, tick a stop off on a passing fix, or route around a pass-through point. Use before merging any change to shared/.../plan/PlanTrip.kt or to the PlanTrip calls in androidApp/.../nav/Navigator.kt, and whenever a planned-trip bug report mentions skipped stops, early arrival, loops, or detours.
---

# Verify PlanTrip

`PlanTrip` decides which stops of a planned route are done while the driver follows it. A bug there sends a group past a stop they planned, or ends the trip before the last stop. That happened once: a detour near the finish of a looped plan jumped progress forward and ended the trip early. This check exists so it can't come back unnoticed.

## The promise and the harm

- **P1. Never finishes early.** The trip is complete only right after arriving at the final point. If broken, navigation ends while stops are still ahead.
- **P2. Stops in order, none skipped.** Each arrival is at the next stop still owed, and so is each leg after a stop. Owed means every stop ahead of where the trip started, in order. If broken, the driver is sent past a planned stop.
- **P3. A fix never ticks off a stop.** Driving past or near any point marks only pass-through points before the leg's stop as reached. Only arrival marks a stop. If broken, a loop, a parallel road or a detour silently marks a stop done.
- **P4. Every leg routes through what's left.** Each leg ends at its stop and goes through every pass-through point not yet reached, in order. It also fits the routing server's 10-location limit, with the driver's position as one location. If broken, rerouting drops the road the user pinned the route to, or the server rejects the request.

## Run it

```
./gradlew :shared:testAndroidHostTest --tests "app.herd.shared.plan.PlanTripExhaustiveCheck"
```

It runs in under a second inside the normal JVM host tests, so CI runs it too, as part of `:shared:testAndroidHostTest`. It needs JDK 21 and the Android SDK (`sdk.dir` in `local.properties`, or `ANDROID_HOME`).

- **Pass:** the test's stdout says `PlanTrip exhaustive check: 60 plans, <N> states, every property held`. N was 9712 at the sync commit. A big drop in N means the search covers less than it used to, so find out why.
- **Fail:** the assertion starts `PlanTrip broke P<n> (...) on the "<shape>" plan (<points>)`, then lists numbered steps from the start of the trip to the step that broke it, in PlanTrip's own words. Read it in `shared/build/test-results/testAndroidHostTest/TEST-app.herd.shared.plan.PlanTripExhaustiveCheck.xml`, or in the HTML report under `shared/build/reports/tests/testAndroidHostTest/`.

## How it works

The check is `shared/src/androidHostTest/kotlin/app/herd/shared/plan/PlanTripExhaustiveCheck.kt`. Kotlin has no practical verifier for this code, so the check runs the real `PlanTrip`. It searches every state `PlanTrip` can reach on a set of small plans, with no depth limit. It saves and restores `PlanTrip`'s three private fields (`reachedIndex`, `targetIndex`, `legAlong`) by reflection, so each state is explored once. It checks P1–P4 after every step.

The driver and the engine act the way `Navigator` drives `PlanTrip`:

| Event in the check | What Navigator does (androidApp/.../nav/Navigator.kt) |
| --- | --- |
| A fix at a spot → `advance(here, 5.0)` | `followPlan` calls `advance` on every fix while navigating |
| Leaving the route → `rejoin(lastFix)` | `core.deviationHandler` calls `rejoin(lastFix)` |
| Arrival → `reachTarget()`, then finished or paused | `onCoreState`, on `TripState.Complete`: `reachTarget()`, then `arriveFinal` or `pauseAtStop` |
| Carrying on → `nextLeg(lastFix)` | `continueToNextStop` calls `nextLeg(lastFix)` |
| No fixes while paused | `pauseAtStop` stops Ferrostar's navigation |

Arrival is allowed whenever the last fix is within 100 m of the leg's stop (Navigator's `WaypointWithinRange(100.0)`). Ferrostar is stricter, so a pass here also holds for the real engine.

## Scope

**Verified, exhaustively within these bounds:**
- **Plans:** 60 in total. There are 4 shapes:
  - a straight 4 km road
  - a loop that ends 30 m from its start
  - an out-and-back whose return road is 40 m beside the way out
  - a route that crosses itself

  Each shape gets 2 to 5 points, spaced evenly along the route, with every mix of stop and pass-through for the middle points.
- **Fixes:** at every plan point, halfway between points, and 300 m off each point.
- **Starts:** every one of those spots, in both `JoinMode`s.

**Assumed:**
- Fixes are accurate. A vague fix (over `MAX_USABLE_ACCURACY_M`) is ignored by `advance`, so it can't change the outcome.
- `rejoin` happens at the last fix.

**Not covered:**
- Navigator's threading (`planLock`, Ferrostar calling the deviation handler on its own thread).
- Ferrostar itself, and real Valhalla routes.
- Plans with more than 5 points (`MAX_PLAN_POINTS` is 9), uneven point spacing, and other geometries.
- Drawing (`completedGeometry`, `joinLeg`).
- `JoinMode.Nearest` choosing the wrong pass of a loop to join at. That's by design: stops count as owed from wherever the trip starts.

## Coverage record

Last confirmed in step with the code at **`912f09a`** (Sign debug builds with a fixed key so updates install over each other).

| Covered code | What the check relies on |
| --- | --- |
| `shared/src/commonMain/kotlin/app/herd/shared/plan/PlanTrip.kt` | `start`, `reachTarget`, `upcomingStop`, `nextLeg`, `rejoin`, `advance`, `isComplete`, the private `nextStop` and `legTo`, and the constants `ON_PLAN_M`, `AT_START_M`, `REJOIN_AHEAD_M`, `SAME_SPOT_M`, `MAX_USABLE_ACCURACY_M`. All of the file except `completedGeometry` and `joinLeg`. |
| `androidApp/src/main/kotlin/app/herd/android/nav/Navigator.kt` | The `PlanTrip` calls in `followPlan`, `deviationHandler`, `onCoreState` (`TripState.Complete`), `pauseAtStop` and `continueToNextStop`, and `WaypointWithinRange(100.0)` in `navigationConfig`. |
| `shared/src/commonMain/kotlin/app/herd/shared/plan/PlannedRoute.kt` | `PlanPoint.passThrough`, and the rule that the first and last points are stops. |
| `shared/src/commonMain/kotlin/app/herd/shared/routing/ValhallaClient.kt` | `MAX_LOCATIONS`. |

To see whether a change needs another look:

```
git diff --stat 912f09a..HEAD -- shared/src/commonMain/kotlin/app/herd/shared/plan/PlanTrip.kt shared/src/commonMain/kotlin/app/herd/shared/plan/PlannedRoute.kt androidApp/src/main/kotlin/app/herd/android/nav/Navigator.kt
```

If that shows changes, rerun the check. Then read the changed code against the table above, Navigator's calls especially. Update the sync commit in this file only after you've confirmed the check still describes the code at the new commit. A passing run alone isn't enough if Navigator now drives `PlanTrip` differently.

## Real bug or modeling error?

- **A P1–P4 failure whose steps are plausible driving** is a real bug. Fix the code, not the check. To keep it fixed, turn the steps into an ordinary test in `shared/src/commonTest/kotlin/app/herd/shared/plan/PlanTripTest.kt`, with the same shape, points and steps.
- **A failure whose steps Navigator can't produce** is a modeling error. An example is an arrival with no fix near the stop. Check the event table against Navigator before changing anything.
- **`snapshotCoversAllOfPlanTripsState` fails:** `PlanTrip` gained a field. Add it to `State`, `snapshot()` and `restore()`.
- **`NoSuchFieldException` on `reachedIndex`, `targetIndex` or `legAlong`:** a field was renamed. Rename it in `REACHED`, `TARGET` and `LEG_ALONG`.
- **"no trip ever finished", "not every stop could be arrived at", or "no fix ever ticked off a pass-through point":** the search went vacuous. The spots or shapes no longer reach the case, so it would pass without testing anything. Fix the spots or shapes.

**When a behavior change is intended:**
- Update the matching property and the event table together.
  - A new driver action, such as a "skip this stop" button, needs its own event in the check and a decision about which property it may relax.
  - A new `JoinMode` is picked up automatically (`JoinMode.entries`).
- Rerun the four broken variants below to confirm the check still fails on them.
- Record the new sync commit.

## The check can fail: broken variants

Each of these was applied to `PlanTrip.kt` at the sync commit and caught, then reverted. Rerun them after any big change to the check:

| Variant (change in PlanTrip.kt) | Caught as |
| --- | --- |
| In `advance`, tick everything driven past, stops included: `(reachedIndex + 1..targetIndex).filter { pointAlong[it] <= match.along }` | P3: a fix ticked off stop 1 |
| `nextStop` heads for the farthest stop: `.last { !points[it].passThrough }` | P2: arrived at point 1 while stop 0 is still owed |
| In `legTo`, drop pass-through points behind the driver's nearest spot on the whole line: `&& pointAlong[it] > (line.nearest(here)?.along ?: 0.0)` | P4: the leg goes through `[]`, but `[1]` are not yet reached |
| `isComplete` is true once the last leg starts: `get() = targetIndex >= points.lastIndex` | P1: the trip is complete before it began |

To bring this check back in line after changes that didn't recheck it, use `/pstack:maintain-formal-verification-skill`.
