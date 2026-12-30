class_name LineSteer
extends RefCounted
## How a rival follows a recorded line (ai/race_lines.gd): WHERE to be on the
## road and WHICH WAY TO POINT at every step of the lap. Pointing matters because
## a ship that meets a wall inside its green keeps its full speed along it, so the
## quick way round is to aim across the corner and let the wall do the turning.
## Shared by ai/pilot.gd and ai/quali_sim.gd.

## On a line a rival drives its level's pace times today's form times this, and
## never above the level's pace. So only one on a very good day gets there, and
## the others spread out behind.
const DAY := 0.98

const GAIN := 0.008     # nose correction per px off the line, rad
const REACH := 0.9      # most that correction may turn the nose, rad
const NEAR := 14.0      # px from the wall where the gauge guard starts
const EDGE := 0.12      # rad kept between the touch and the red


## The heading to aim for. `i` is the nearest road point, `lim` how far from the
## middle the ship can get, `lat`/`nose` the line for this circuit and ship.
## `shift` moves the line sideways (arcade: to pass, or to fetch a power-up).
static func aim(pos: Vector2, i: int, pts: PackedVector2Array, normals: PackedVector2Array,
		lim: float, lat: PackedFloat32Array, nose: PackedFloat32Array,
		grip: float, lock: float, shift := 0.0) -> float:
	var n := pts.size()
	var nrm := normals[i]
	var tan_v := Vector2(-nrm.y, nrm.x)
	var rel := pos - pts[i]
	var along := rel.dot(tan_v)
	var j := (i + (1 if along >= 0.0 else -1) + n) % n
	var f := clampf(absf(along) / maxf(pts[i].distance_to(pts[j]), 1.0), 0.0, 1.0)
	var nj := normals[j]
	var road := tan_v.angle()
	road += wrapf(Vector2(-nj.y, nj.x).angle() - road, -PI, PI) * f
	var dev := rel.dot(nrm)
	# Godot's normals point the other way from a positive turn, so being too far
	# along +normal is corrected by turning positive.
	var off := lerpf(nose[i], nose[j], f) \
		+ clampf(GAIN * (dev - clampf(lerpf(lat[i], lat[j], f) + shift, -lim - 12.0, lim + 12.0)), -REACH, REACH)
	if absf(dev) > lim - NEAR:
		# Same ring as the player: never meet the wall outside the green.
		var side := 1.0 if dev > 0.0 else -1.0
		var most := maxf(grip * PI * 0.5 - EDGE, 0.0) if lock <= 0.0 and grip > 0.08 else -0.10
		if -off * side > most:
			off = -most * side
	return road + off
