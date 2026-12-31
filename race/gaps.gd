extends RefCounted
## Who is how far from you in a race, in seconds: how long ago the one ahead was
## where the one behind is now. Every ship leaves the time at each step of the
## road, so all gaps are measured the same way and always add up.

const AGO := 5.0                   # "closer in 5 s" looks this far back
const EVERY := 0.25

class Road:
	var at := PackedFloat64Array()   # when this ship was here, for the last lap of road
	var far := -1                    # the furthest step it reached
	var first := 0
	var here := 0.0                  # where it is now, in steps
	var _when := 0.0

	func _init(steps: int) -> void:
		at.resize(steps)

	func note(u: float, now: float) -> void:
		var step := maxi(0, floori(u))
		if far < 0:
			far = step
			first = step
			at[step % at.size()] = now
		elif step > far:
			for k in range(far + 1, step + 1):       # it passed these since the last tick
				at[k % at.size()] = lerpf(_when, now, clampf((k - here) / maxf(0.001, u - here), 0.0, 1.0))
			far = step
		here = u
		_when = now

	## When it was at this place, INF: not on the lap of road it remembers.
	func when(u: float) -> float:
		var k := floori(u)
		if k < first or k > far or k <= far - at.size():
			return INF
		var a := at[k % at.size()]
		return a if k == far else lerpf(a, at[(k + 1) % at.size()], u - k)

var _past := {}                    # who -> [[when, seconds; ahead of you is negative]]
var _next := 0.0


func note(r: Dictionary, steps: int, now: float) -> void:
	if not r.has("road"):
		r["road"] = Road.new(steps)
	(r["road"] as Road).note(float(r["track_unwrapped"]), now)


## Seconds since `a` was where `b` is now. INF: not known yet, or a lap and more.
static func apart(a: Dictionary, b: Dictionary, now: float) -> float:
	var ra: Road = a.get("road")
	var rb: Road = b.get("road")
	var was := INF if ra == null or rb == null else ra.when(rb.here)
	return INF if was == INF else maxf(0.0, now - was)


static func laps(a: Dictionary, b: Dictionary) -> int:
	var ra: Road = a.get("road")
	var rb: Road = b.get("road")
	return 0 if ra == null or rb == null else maxi(0, int((ra.here - rb.here) / ra.at.size()))


func tick(order: Array, me: int, now: float) -> void:
	if now < _next:
		return
	_next = now + EVERY
	for k in order.size():
		if k == me:
			continue
		var v: float = -apart(order[k], order[me], now) if k < me else apart(order[me], order[k], now)
		var h: Array = _past.get_or_add(order[k]["driver_id"], [])
		h.append([now, v])
		while h.size() > 2 and h[1][0] <= now - AGO:
			h.pop_front()


## How many seconds nearer than five seconds ago, when it is `v` now (negative:
## ahead of you). INF: not known, or one of you has passed the other since.
func closer(id: int, v: float, now: float) -> float:
	var h: Array = _past.get(id, [])
	if absf(v) == INF or h.size() < 2 or h[0][0] > now - AGO:
		return INF
	for e in h:
		if absf(e[1]) == INF or signf(e[1]) != signf(v):
			return INF
	return absf(lerpf(h[0][1], h[1][1], clampf((now - AGO - h[0][0]) / (h[1][0] - h[0][0]), 0.0, 1.0))) - absf(v)
