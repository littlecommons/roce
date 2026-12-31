extends RefCounted
## The corners of a circuit, and what a lap did in each of them.
##
## A corner's stretch runs from halfway down the straight before it to halfway
## down the straight after it, so all of them together are the whole lap. The
## reasons given here are measured, never guessed: when no single one explains
## most of the time, there is none.

const LAPS := preload("res://ui/laps.gd")
const TELEM := preload("res://race/telemetry.gd")
const TURN := 0.35             # radians: less than this is a bend you hardly notice
const NEAR := 4                # road points between two bends that make one corner
const LEAST := 0.015           # seconds: less than this is not worth a word
## Less than this isn't worth trying for: a steady driver's laps differ by less in
## every corner, while most laps people drove had one corner that cost more.
const WORTH := 0.05

static var _known := {}


## [{from, to, a, b, mid}]: places on the road, 0..1 around the lap. The bend
## itself is a..b; from..to is its stretch.
static func all(map: Dictionary) -> Array:
	var nm := String(map["name"])
	if _known.has(nm):
		return _known[nm]
	var p := Game.gen_centerline(map["wp"])
	var n := p.size()
	var bends: Array = []                    # [first point, last point, how far it turns]
	for i in n:
		var t := (p[i] - p[(i - 1 + n) % n]).angle_to(p[(i + 1) % n] - p[i])
		if absf(t) < 0.004:
			continue
		if not bends.is_empty() and i - bends[-1][1] <= NEAR and signf(t) == signf(bends[-1][2]):
			bends[-1][1] = i
			bends[-1][2] += t
		else:
			bends.append([i, i, t])
	bends = bends.filter(func(b): return absf(b[2]) >= TURN)
	var out: Array = []
	for k in bends.size():
		var from: float = 0.0 if k == 0 else (bends[k - 1][1] + bends[k][0]) * 0.5 / n
		var to: float = 1.0 if k == bends.size() - 1 else (bends[k][1] + bends[k + 1][0]) * 0.5 / n
		out.append({"from": from, "to": to, "a": float(bends[k][0]) / n, "b": float(bends[k][1]) / n,
			"mid": (bends[k][0] + bends[k][1]) * 0.5 / n})
	_known[nm] = out
	return out


## Which corner a place belongs to.
static func at(map: Dictionary, x: float) -> int:
	var c := all(map)
	for k in c.size():
		if x < c[k]["to"]:
			return k
	return c.size() - 1


## Seconds in each corner. Together they are the lap. Empty if it can't be read.
static func times(lap: Dictionary, map: Dictionary) -> PackedFloat32Array:
	var t: PackedFloat32Array = LAPS.along(lap, map)["t"]
	var out := PackedFloat32Array()
	if t.is_empty():
		return out
	for c in all(map):
		out.append(_when(t, c["to"]) - _when(t, c["from"]))
	return out


static func _when(t: PackedFloat32Array, x: float) -> float:
	var u := clampf(x, 0.0, 1.0) * LAPS.STOPS
	var i := mini(int(u), LAPS.STOPS - 1)
	return lerpf(t[i], t[i + 1], u - i)


## Everything about one corner of one lap: {time, dist (metres), into, slow, out
## (km/h), wall (seconds on it, -1 = not known), hits (-1 = not known), empty}.
static func facts(lap: Dictionary, map: Dictionary, k: int) -> Dictionary:
	var c: Dictionary = all(map)[k]
	var road := LAPS.along(lap, map)
	var t0 := _when(road["t"], c["from"])
	var t1 := _when(road["t"], c["to"])
	var pts := path(lap, t0, t1)
	var px := 0.0
	for i in range(1, pts.size()):
		px += pts[i].distance_to(pts[i - 1])
	var out := {"time": t1 - t0, "dist": px * Game.KMH / 3.6, "wall": -1.0, "hits": -1, "empty": false, "brake": 0.0,
		"into": _when(road["v"], c["from"]), "slow": INF, "out": _when(road["v"], c["to"])}
	for i in range(ceili(c["from"] * LAPS.STOPS), int(c["to"] * LAPS.STOPS) + 1):
		out["slow"] = minf(out["slow"], road["v"][i])
	if lap.has("samples"):
		var on := TELEM.COLS.find("gripping")
		var lock := TELEM.COLS.find("grip_lock")
		var foot := TELEM.COLS.find("braking")
		var s: Array = lap["samples"]
		var hit := hits(lap)
		out["wall"] = 0.0
		out["hits"] = hit.filter(func(h): return h >= t0 and h < t1).size()
		for i in range(1, s.size()):
			if float(s[i][0]) >= t0 and float(s[i][0]) < t1:
				var dt := float(s[i][0]) - float(s[i - 1][0])
				out["wall"] += float(s[i][on]) * dt
				out["brake"] += float(s[i][foot]) * dt
				out["empty"] = out["empty"] or float(s[i][lock]) > 0.0
	return out


## The moments a lap hit the wall with the teeth. Off the wall, extra speed only
## fades at the ship's own rate, so a sudden loss of it can be nothing else.
static func hits(lap: Dictionary) -> Array:
	var out: Array = []
	if not lap.has("samples"):
		return out
	var red := TELEM.COLS.find("red")
	var extra := TELEM.COLS.find("boost")
	var fade := float(Game.CHARACTERS[lap["ship"]]["decay"])
	var s: Array = lap["samples"]
	for i in range(1, s.size()):
		var dt := float(s[i][0]) - float(s[i - 1][0])
		if float(s[i][red]) > 0.0 or float(s[i - 1][extra]) - float(s[i][extra]) > fade * dt + 4.0:
			if out.is_empty() or float(s[i][0]) - out[-1] > 0.3:
				out.append(float(s[i][0]))
	return out


## The way it drove between two moments.
static func path(lap: Dictionary, t0: float, t1: float) -> PackedVector2Array:
	var g := LAPS.as_ghost(lap)
	var p: PackedVector2Array = g[0]
	var out := PackedVector2Array()
	if p.size() < 2:
		return out
	out.append(place(p, t0))
	for i in range(maxi(0, ceili(t0 * 60.0 - 0.5)), mini(p.size(), floori(t1 * 60.0 - 0.5) + 1)):
		out.append(p[i])
	out.append(place(p, t1))
	return out


## Where a ghost is at a moment.
static func place(p: PackedVector2Array, t: float) -> Vector2:
	var u := t * 60.0 - 0.5
	var i := clampi(floori(u), 0, p.size() - 2)
	return p[i].lerp(p[i + 1], clampf(u - i, -2.0, 2.0))


## Why lap a is slower here than lap b, or "" when it isn't clear. The time of a
## corner is its length over its speed, so the loss splits exactly in two: the
## longer way, and the lower speed. One of them has to explain most of it.
static func why(a: Dictionary, b: Dictionary) -> String:
	var loss := float(a["time"]) - float(b["time"])
	if loss < LEAST or a["dist"] < 1.0 or b["dist"] < 1.0:
		return ""
	var va := float(a["dist"]) / float(a["time"])
	var vb := float(b["dist"]) / float(b["time"])
	var longer := (float(a["dist"]) - float(b["dist"])) * (1.0 / va + 1.0 / vb) * 0.5
	if longer > loss * 0.65:
		return "you drove %d m further." % maxi(1, roundi(a["dist"]) - roundi(b["dist"]))
	if loss - longer < loss * 0.65:
		return ""
	if a["hits"] >= 0 and b["hits"] >= 0 and a["hits"] > b["hits"]:
		return "you hit the wall."
	if a["empty"] and not b["empty"]:
		return "your ring ran out."
	if a["brake"] - b["brake"] > 0.1:        # laps from before 1.4 never say they braked
		return "you braked for %.1f s." % a["brake"]
	var slower := (vb - va) * 3.6                                  # km/h, all the way through
	var into := float(b["into"]) - float(a["into"])
	var out := float(b["out"]) - float(a["out"])
	if into > 4.0 and into > slower * 0.8 and out < into * 0.7:     # it was already lost before
		return "you came in %d km/h slower." % (roundi(b["into"]) - roundi(a["into"]))
	if into < slower * 0.5 and a["wall"] >= 0.0 and b["wall"] - a["wall"] > 0.1:
		return "you rode the wall %.1f s less." % (b["wall"] - a["wall"])
	if slower >= 2.0:
		return "you were %d km/h slower." % roundi(slower)
	return ""


## Where lap a wins or loses most against lap b: {k, loss, text}. k is -1 when
## they are the same everywhere.
static func said(a: Dictionary, b: Dictionary, map: Dictionary) -> Dictionary:
	var x := times(a, map)
	var y := times(b, map)
	var out := {"k": -1, "loss": 0.0, "text": ""}
	if x.is_empty() or y.is_empty():
		return out
	var most_lost := 0
	var most_won := 0
	for k in x.size():
		if x[k] - y[k] > x[most_lost] - y[most_lost]:
			most_lost = k
		if x[k] - y[k] < x[most_won] - y[most_won]:
			most_won = k
	var lost := x[most_lost] - y[most_lost]
	var won := y[most_won] - x[most_won]
	if lost < LEAST and won < LEAST:
		out["text"] = "the same almost everywhere."
		return out
	var you: bool = a["mine"]
	if lost >= LEAST and (a["time"] > b["time"] or lost > won):
		var because := why(facts(a, map, most_lost), facts(b, map, most_lost)) if you else ""
		return {"k": most_lost, "loss": lost, "text": "%s most in corner %d: %.2f s.%s" % ["you lose" if you else "it loses", most_lost + 1, lost, " " + because if because != "" else ""]}
	return {"k": most_won, "loss": -won, "text": "%s most in corner %d: %.2f s." % ["you gain" if you else "it gains", most_won + 1, won]}


# --- What to try next -----------------------------------------------------------------

## The corner where lap `one` has the most to win: {k, loss, by}, or {}. First
## against your own laps with the same ship, because what you have done once you
## can do again. Only then against somebody quicker.
static func most(one: Dictionary, laps: Array, map: Dictionary, least := WORTH) -> Dictionary:
	var t := times(one, map)
	if t.is_empty():
		return {}
	var own := laps.filter(func(l): return l["mine"] and l["ship"] == one["ship"])
	var others := laps.filter(func(l): return not l["mine"] and l["time"] < one["time"])
	others.sort_custom(func(a, b): return a["time"] > b["time"])     # the nearest one first
	for set in [own, others.slice(0, 1)]:
		var out := {}
		for l in set:
			if is_same(l, one):
				continue
			var o := times(l, map)
			for k in o.size():
				var loss := t[k] - o[k]
				if loss >= least and (out.is_empty() or loss > out["loss"]):
					out = {"k": k, "loss": loss, "by": l}
		if not out.is_empty():
			return out
	return {}


## That, in words.
static func tip(q: Dictionary) -> String:
	if q["by"]["mine"]:
		return "corner %d: you have done it %.2f s quicker" % [q["k"] + 1, q["loss"]]
	return "corner %d: %s is %.2f s quicker there" % [q["k"] + 1, q["by"]["who"], q["loss"]]


## Your quickest time in every corner, from laps ({ship, ...}) and from the
## corner times kept with older laps.
static func bests(laps: Array, history: Array, ship: int, map: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(all(map).size())
	out.fill(INF)
	var sets: Array = laps.filter(func(l): return l["mine"] and l["ship"] == ship).map(func(l): return times(l, map))
	sets.append_array(kept(history, ship, map))
	for s in sets:
		for k in mini(s.size(), out.size()):
			out[k] = minf(out[k], s[k])
	return out


## The corner times saved with your laps, oldest first.
static func kept(history: Array, ship: int, map: Dictionary) -> Array:
	var n := all(map).size()
	return history.filter(func(h): return int(h["c"]) == ship and h.get("k") is PackedFloat32Array and h["k"].size() == n).map(func(h): return h["k"])


## What you usually lose in each corner against your own best there, over your
## last laps: {lost: [...], laps: n}, or {} with fewer than five.
static func habits(laps: Array, history: Array, ship: int, map: Dictionary, last := 20) -> Dictionary:
	var sets := kept(history, ship, map).slice(-last)
	if sets.size() < 5:
		return {}
	var best := bests(laps, history, ship, map)
	var lost: Array = []
	for k in best.size():
		var v := sets.map(func(s): return s[k])
		v.sort()
		lost.append(v[v.size() / 2] - best[k])
	return {"lost": lost, "laps": sets.size()}
