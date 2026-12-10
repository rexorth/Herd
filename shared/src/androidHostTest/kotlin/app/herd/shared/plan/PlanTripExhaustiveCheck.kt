package app.herd.shared.plan

import app.herd.shared.geo.distanceMeters
import app.herd.shared.geo.distanceToLineMeters
import app.herd.shared.routing.MAX_LOCATIONS
import app.herd.shared.routing.Route
import app.herd.shared.routing.RouteOptions
import app.herd.shared.search.Place
import java.lang.reflect.Modifier
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import org.maplibre.spatialk.geojson.BoundingBox
import org.maplibre.spatialk.geojson.Position

/**
 * Explores every state the real [PlanTrip] can reach while a plan is driven, on small plans in the
 * shapes that break progress tracking: a straight road, a loop that ends where it began, an
 * out-and-back on a road 40 m beside itself, and a route that crosses itself. Every plan of 2 to 5
 * points is checked, with each middle point as a stop and as a pass-through point. See the
 * verify-plan-trip skill.
 *
 * The driver and the navigation engine act the way Navigator.kt drives PlanTrip: each fix goes to
 * [PlanTrip.advance], leaving the route calls [PlanTrip.rejoin] at the last fix, the engine reports
 * arrival ([PlanTrip.reachTarget]) and the trip pauses, and carrying on calls [PlanTrip.nextLeg] at
 * the last fix. Here the engine reports arrival whenever the last fix is within 100 m of the leg's
 * stop, which is more often than Ferrostar does, so a pass here holds for the real engine too.
 *
 * Properties, checked on every step:
 * - P1 Never finishes early: the trip is complete only right after arriving at the final point.
 * - P2 Stops in order, none skipped: each arrival, and each leg after a stop, is at the next stop
 *   still owed (every stop ahead of where the trip started, in order).
 * - P3 A fix never ticks off a stop: driving past or near any point marks only pass-through points
 *   before the leg's stop as reached. Only arrival marks a stop.
 * - P4 Every leg routes through what's left: each leg ends at its stop and goes through every
 *   pass-through point not yet reached, in order, within the server's location limit.
 */
class PlanTripExhaustiveCheck {
  @Test
  fun snapshotCoversAllOfPlanTripsState() {
    val mutable =
      PlanTrip::class.java.declaredFields
        .filter { !Modifier.isStatic(it.modifiers) && !Modifier.isFinal(it.modifiers) }
        .map { it.name }
        .toSet()
    assertEquals(
      setOf("reachedIndex", "targetIndex", "legAlong"),
      mutable,
      "PlanTrip has state this check doesn't save and restore. Add it to State, snapshot() and restore().",
    )
  }

  @Test
  fun everyReachableStateKeepsTheTripsPromises() {
    var states = 0
    var plans = 0
    for (shape in SHAPES) {
      for (size in 2..5) {
        for (mask in 0 until (1 shl (size - 2))) {
          val passThrough = List(size) { i -> i != 0 && i != size - 1 && (mask shr (i - 1)) and 1 == 1 }
          states += explore(shape, passThrough)
          plans++
        }
      }
    }
    println("PlanTrip exhaustive check: $plans plans, $states states, every property held")
  }

  private class Shape(val name: String, val corners: List<Pair<Double, Double>>)

  private class Spot(val name: String, val position: Position)

  private enum class Phase {
    Driving,
    AtStop,
    Finished,
  }

  /** The trip as Navigator holds it: where the trip is, and the last fix the driver gave. */
  private data class State(
    val phase: Phase,
    val lastFix: Int,
    val reachedIndex: Int,
    val targetIndex: Int,
    val legAlong: Double,
    /** The last stop arrived at, or where the trip started. */
    val lastArrived: Int,
  )

  /** Explores one plan from every start; returns how many states it reached. */
  private fun explore(shape: Shape, passThrough: List<Boolean>): Int {
    val metres = densify(shape.corners)
    val along = cumulative(metres)
    val total = along.last()
    val pointsM = passThrough.indices.map { i -> pointAlong(metres, along, total * i / passThrough.lastIndex) }
    val points = pointsM.mapIndexed { i, (e, n) -> PlanPoint(Place("point $i", null, at(e, n)), passThrough[i]) }
    val geometry = metres.map { (e, n) -> at(e, n) }
    val plan =
      PlannedRoute(
        name = shape.name,
        points = points,
        options = RouteOptions(),
        route = Route(geometry, total, total / 20, BoundingBox(-180.0, -90.0, 180.0, 90.0)),
      )
    val last = points.lastIndex
    val label = points.mapIndexed { i, p -> "$i ${if (p.passThrough) "pass-through" else "stop"}" }.joinToString(", ")

    // Where fixes can come from: each point, halfway between points, and 300 m off each point.
    val spots = buildList {
      pointsM.forEachIndexed { i, (e, n) -> add(Spot("point $i", at(e, n))) }
      for (i in 1..last) {
        val (e, n) = pointAlong(metres, along, total * (i - 0.5) / last)
        add(Spot("halfway from point ${i - 1} to $i", at(e, n)))
      }
      pointsM.forEachIndexed { i, (e, n) ->
        OFFSETS.map { (de, dn) -> at(e + de, n + dn) }
          .firstOrNull { distanceToLineMeters(it, geometry) > 100.0 }
          ?.let { add(Spot("300 m off point $i", it)) }
      }
    }

    val trip = PlanTrip(plan)
    val parent = HashMap<State, Pair<State?, String>>()
    val queue = ArrayDeque<State>()
    val arrivedAt = HashSet<Int>()
    var finished = 0
    var ticked = 0

    fun broke(property: String, from: State?, step: String, why: String): Nothing {
      val steps = arrayListOf("$step: $why")
      var s = from
      while (s != null) {
        val (previous, how) = parent.getValue(s)
        steps += how
        s = previous
      }
      val story = steps.asReversed().mapIndexed { i, how -> "  ${i + 1}. $how" }.joinToString("\n")
      fail("PlanTrip broke $property on the \"${shape.name}\" plan ($label):\n$story")
    }

    fun restore(s: State) {
      REACHED.setInt(trip, s.reachedIndex)
      TARGET.setInt(trip, s.targetIndex)
      LEG_ALONG.setDouble(trip, s.legAlong)
    }

    fun snapshot(phase: Phase, lastFix: Int, lastArrived: Int) =
      State(phase, lastFix, trip.reachedIndex, trip.targetIndex, LEG_ALONG.getDouble(trip), lastArrived)

    fun enqueue(from: State?, step: String, next: State) {
      if (parent.containsKey(next)) return
      parent[next] = from to step
      queue.addLast(next)
    }

    fun nextStopAfter(index: Int) = (index + 1..last).firstOrNull { !points[it].passThrough }

    fun name(waypoint: TripWaypoint) =
      points.indices.firstOrNull { points[it].place.position == waypoint.position }?.let { "point $it" } ?: "a rejoin spot"

    fun describe(leg: TripLeg) =
      "leg to point ${leg.targetIndex}" +
        leg.waypoints.dropLast(1).let { through -> if (through.isEmpty()) "" else " through ${through.joinToString { name(it) }}" }

    // P4, for a leg PlanTrip just built.
    fun legProblem(leg: TripLeg): String? {
      val target = trip.targetIndex
      if (leg.targetIndex != target) return "the leg says point ${leg.targetIndex}, but the trip heads for point $target"
      if (points[target].passThrough) return "the leg ends at point $target, a pass-through point, not a stop"
      val end = leg.waypoints.last()
      if (end.passThrough || end.position != points[target].place.position) return "the leg doesn't end at stop $target"
      val owed = (trip.reachedIndex + 1 until target).filter { points[it].passThrough }
      val through =
        leg.waypoints.dropLast(1).mapNotNull { wp ->
          points.indices.firstOrNull { points[it].passThrough && points[it].place.position == wp.position }
        }
      if (through != owed) return "the leg goes through pass-through points $through, but $owed are not yet reached"
      if (leg.waypoints.size + 1 > MAX_LOCATIONS) {
        return "the leg has ${leg.waypoints.size} waypoints, over the server's $MAX_LOCATIONS locations with the driver"
      }
      return null
    }

    for ((index, spot) in spots.withIndex()) {
      for (mode in JoinMode.entries) {
        val leg = trip.start(spot.position, mode)
        val step = "start(${mode.name}) at ${spot.name}, ${describe(leg)}"
        legProblem(leg)?.let { broke("P4 (every leg routes through what's left)", null, step, it) }
        if (trip.isComplete) broke("P1 (never finishes early)", null, step, "the trip is complete before it began")
        enqueue(null, step, snapshot(Phase.Driving, index, lastArrived = trip.reachedIndex))
      }
    }

    while (queue.isNotEmpty()) {
      val s = queue.removeFirst()
      when (s.phase) {
        Phase.Driving -> {
          for ((index, spot) in spots.withIndex()) {
            restore(s)
            val crossed = trip.advance(spot.position, GOOD_FIX_M)
            val step = "fix at ${spot.name}, advance ticked off $crossed"
            crossed.firstOrNull { !points[it].passThrough }?.let {
              broke("P3 (a fix never ticks off a stop)", s, step, "a fix ticked off stop $it")
            }
            if (trip.reachedIndex >= s.targetIndex) {
              broke("P3 (a fix never ticks off a stop)", s, step, "a fix moved progress to point ${trip.reachedIndex}, at or past the leg's stop ${s.targetIndex}")
            }
            if (trip.isComplete) broke("P1 (never finishes early)", s, step, "a fix completed the trip; only arriving at the final point may")
            if (trip.targetIndex != s.targetIndex) {
              broke("P2 (stops in order, none skipped)", s, step, "a fix changed the stop being headed for from ${s.targetIndex} to ${trip.targetIndex}")
            }
            if (crossed.isNotEmpty()) ticked++
            enqueue(s, step, snapshot(Phase.Driving, index, s.lastArrived))
          }

          // Leaving the route: Navigator's deviation handler rejoins from the last fix.
          restore(s)
          val leg = trip.rejoin(spots[s.lastFix].position)
          val rejoined = "left the route at ${spots[s.lastFix].name}, rejoin gave a ${describe(leg)}"
          legProblem(leg)?.let { broke("P4 (every leg routes through what's left)", s, rejoined, it) }
          if (trip.targetIndex != s.targetIndex) {
            broke("P2 (stops in order, none skipped)", s, rejoined, "rejoining changed the stop being headed for from ${s.targetIndex} to ${trip.targetIndex}")
          }
          enqueue(s, rejoined, snapshot(Phase.Driving, s.lastFix, s.lastArrived))

          // Arrival: the engine reports reaching the leg's stop when the last fix is near it.
          if (distanceMeters(spots[s.lastFix].position, points[s.targetIndex].place.position) <= ARRIVE_M) {
            val arrived = "arrived at point ${s.targetIndex}"
            val owed = nextStopAfter(s.lastArrived)
            if (s.targetIndex != owed) {
              broke("P2 (stops in order, none skipped)", s, arrived, "arrived at point ${s.targetIndex} while stop $owed is still owed")
            }
            restore(s)
            trip.reachTarget()
            arrivedAt += s.targetIndex
            if (trip.isComplete) {
              if (s.targetIndex != last) {
                broke("P1 (never finishes early)", s, arrived, "arriving at point ${s.targetIndex} completed the trip, but the final point is $last")
              }
              finished++
              enqueue(s, "$arrived, the trip is complete", snapshot(Phase.Finished, s.lastFix, s.targetIndex))
            } else {
              enqueue(s, "$arrived, the trip pauses", snapshot(Phase.AtStop, s.lastFix, s.targetIndex))
            }
          }
        }

        Phase.AtStop -> {
          restore(s)
          val owed = nextStopAfter(s.lastArrived)
          val leg = trip.nextLeg(spots[s.lastFix].position)
          val step = "carried on from point ${s.lastArrived}, nextLeg gave ${leg?.let(::describe) ?: "no leg"}"
          if (leg == null) broke("P1 (never finishes early)", s, step, "no next leg, but stop $owed is still owed")
          if (trip.targetIndex != owed) {
            broke("P2 (stops in order, none skipped)", s, step, "the next leg heads for point ${trip.targetIndex}, skipping stop $owed")
          }
          legProblem(leg)?.let { broke("P4 (every leg routes through what's left)", s, step, it) }
          enqueue(s, step, snapshot(Phase.Driving, s.lastFix, s.lastArrived))
        }

        Phase.Finished -> Unit
      }
    }

    // Not vacuous: the trip can finish, every stop can be arrived at, and pass-through points get
    // ticked off. A check that never reaches these would pass without testing them.
    assertTrue(finished > 0, "\"${shape.name}\" plan ($label): no trip ever finished, so the check tested nothing")
    val stops = points.indices.filter { !points[it].passThrough }.toSet()
    assertEquals(stops, arrivedAt, "\"${shape.name}\" plan ($label): not every stop could be arrived at")
    if (passThrough.any { it }) assertTrue(ticked > 0, "\"${shape.name}\" plan ($label): no fix ever ticked off a pass-through point")
    return parent.size
  }

  private companion object {
    /** Navigator's WaypointWithinRange: a stop counts as reached within this. */
    const val ARRIVE_M = 100.0
    const val GOOD_FIX_M = 5.0

    // PlanTrip's whole mutable state, read and written directly so each state is explored once.
    // snapshotCoversAllOfPlanTripsState fails if PlanTrip gains another field.
    val REACHED = PlanTrip::class.java.getDeclaredField("reachedIndex").apply { isAccessible = true }
    val TARGET = PlanTrip::class.java.getDeclaredField("targetIndex").apply { isAccessible = true }
    val LEG_ALONG = PlanTrip::class.java.getDeclaredField("legAlong").apply { isAccessible = true }

    /** Corners in metres east and north. Lines get a vertex every 100 m, like a real route. */
    val SHAPES =
      listOf(
        Shape("straight road", listOf(0.0 to 0.0, 0.0 to 4_000.0)),
        Shape("loop back to the start", listOf(0.0 to 0.0, 0.0 to 1_500.0, 1_500.0 to 1_500.0, 1_500.0 to 0.0, 30.0 to 0.0)),
        Shape("out and back 40 m apart", listOf(0.0 to 0.0, 0.0 to 2_000.0, 40.0 to 2_000.0, 40.0 to 0.0)),
        Shape("crosses itself", listOf(0.0 to 0.0, 0.0 to 2_000.0, 800.0 to 1_200.0, -800.0 to 1_200.0, -800.0 to 2_400.0)),
      )

    val OFFSETS = listOf(300.0 to 0.0, -300.0 to 0.0, 0.0 to 300.0, 0.0 to -300.0)

    const val LAT = 34.40
    const val LON = -119.70
    const val METRES_PER_DEGREE = 111_195.0

    fun at(east: Double, north: Double) =
      Position(longitude = LON + east / (METRES_PER_DEGREE * cos(LAT * PI / 180.0)), latitude = LAT + north / METRES_PER_DEGREE)

    fun densify(corners: List<Pair<Double, Double>>): List<Pair<Double, Double>> = buildList {
      add(corners.first())
      for (i in 1 until corners.size) {
        val (ax, ay) = corners[i - 1]
        val (bx, by) = corners[i]
        val steps = maxOf(1, (hypot(bx - ax, by - ay) / 100.0).toInt())
        for (s in 1..steps) add(Pair(ax + (bx - ax) * s / steps, ay + (by - ay) * s / steps))
      }
    }

    fun cumulative(line: List<Pair<Double, Double>>): List<Double> {
      var total = 0.0
      return line.indices.map { i ->
        if (i > 0) total += hypot(line[i].first - line[i - 1].first, line[i].second - line[i - 1].second)
        total
      }
    }

    fun pointAlong(line: List<Pair<Double, Double>>, along: List<Double>, target: Double): Pair<Double, Double> {
      val i = along.indexOfFirst { it >= target }.takeIf { it > 0 } ?: return if (target <= 0.0) line.first() else line.last()
      val t = (target - along[i - 1]) / (along[i] - along[i - 1])
      return Pair(line[i - 1].first + (line[i].first - line[i - 1].first) * t, line[i - 1].second + (line[i].second - line[i - 1].second) * t)
    }
  }
}
