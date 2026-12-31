extends RefCounted
## Every lap this device knows on one circuit, and what happened along it.
## Nothing here is estimated: laps come from your record file, from the three
## fastest laps kept per ship (race/telemetry.gd), and from ghosts you chose.
##
## A lap is {name, who, ship, time, mine} and where it came from: "samples"
## (race/telemetry.gd) or "pos" and "rot" (a ghost, one place per 1/60 s).

const P := preload("res://ui/pieces.gd")
const TELEM := preload("res://race/telemetry.gd")
const OTHERS := preload("res://ui/others.gd")
const KEEP := "user://offline_ghosts/"
const STOPS := 240             # places along the lap where two laps are compared
const SAME := 0.03             # the two stores time the line a hair apart


# --- Which laps there are ------------------------------------------------------------

## Yours, fastest first.
static func yours(map: String) -> Array:
	var rec := Game.load_rec(map)
	var out: Array = []
	for c in Game.CHARACTERS.size():
		var seen_times := _official(rec, c)
		for l in TELEM.load_laps(map, String(Game.CHARACTERS[c]["name"])):
			if not _whole(l, float(rec["cls"][c]["p_best"]), float(rec["best_lap"])):
				continue
			out.append({"ship": c, "time": _nearest(seen_times, float(l["time"])), "samples": l["samples"], "mine": true, "who": "you"})
	var gp: PackedVector2Array = rec["ghost_pos"]
	var best := float(rec["best_lap"])
	if best < INF and absf(gp.size() / 60.0 - best) < 0.2 and not out.any(func(l): return absf(l["time"] - best) < SAME):
		out.append({"ship": maxi(0, int(rec["best_class"])), "time": best, "pos": gp, "rot": rec["ghost_rot"], "mine": true, "who": "you"})
	out.sort_custom(func(a, b): return a["time"] < b["time"])
	var seen := {}
	for i in out.size():
		var c: int = out[i]["ship"]
		seen[c] = int(seen.get(c, 0)) + 1
		out[i]["name"] = "your best lap" if i == 0 else ("your best with %s" % P.ship_name(c) if seen[c] == 1
			else "your %s best with %s" % [load("res://ui/roce.gd").ordinal(seen[c]), P.ship_name(c)])
	return out


## The recorder can take a cut lap for a whole one. A lap that is far too short,
## or quicker than the best the timing ever counted, is not shown.
static func _whole(l: Dictionary, best: float, over_all: float) -> bool:
	if best == INF:                          # older saves have no best for each ship
		best = over_all
	return float(l.get("overhead_pct", 0.0)) > -20.0 and (best == INF or float(l["time"]) > best - SAME)


## The time as the game showed it to you, when it still remembers that lap.
static func _official(rec: Dictionary, ship: int) -> Array:
	var out: Array = rec["history"].filter(func(h): return int(h["c"]) == ship).map(func(h): return float(h["t"]))
	for t in [float(rec["best_lap"]) if int(rec["best_class"]) == ship else INF, float(rec["cls"][ship]["p_best"])]:
		if t < INF and not out.any(func(o): return absf(o - t) < 0.0005):
			out.append(t)
	return out


## Takes it out of the list: two laps are never the same one.
static func _nearest(times: Array, t: float) -> float:
	var at := -1
	for i in times.size():
		if absf(times[i] - t) < (SAME if at < 0 else absf(times[at] - t)):
			at = i
	return t if at < 0 else times.pop_at(at)


## The lap picked to race, the ones you kept, and the fastest rivals here.
static func others(map: String) -> Array:
	var out: Array = []
	if Game.dl_ghost.has("ghost_pos") and Game.dl_ghost_map == map and not Game.dl_ghost_mine:
		out.append(_ghost(Game.dl_ghost, Game.dl_ghost_who if Game.dl_ghost_who != "" else "someone"))
	for f in kept(map):
		var l := _ghost(f["lap"], f["who"])
		if not out.any(func(o): return o["who"] == l["who"] and absf(o["time"] - l["time"]) < 0.001):
			out.append(l)
	var rec := Game.load_rec(map)
	var ai: Array = []
	for c in Game.CHARACTERS.size():
		var whole := TELEM.load_laps(map, String(Game.CHARACTERS[c]["name"]), "ai").filter(func(l): return _whole(l, float(rec["cls"][c]["any_best"]), float(rec["any_best_lap"])))
		for l in whole.slice(0, 1):
			var t := float(l["time"])
			var who := "a rival"
			for e in rec["board"]:
				if int(e["c"]) == c and String(e["name"]) != "YOU" and absf(float(e["t"]) - t) < SAME:
					who = String(e["name"])
			ai.append({"ship": c, "time": t, "samples": l["samples"], "mine": false, "who": who,
				"name": "%s with %s" % [who, P.ship_name(c)]})
	ai.sort_custom(func(a, b): return a["time"] < b["time"])
	out.append_array(ai.slice(0, 3))
	return out.filter(func(l): return l["time"] < INF)


static func _ghost(d: Dictionary, who: String) -> Dictionary:
	var sound: bool = d.get("ghost_pos") is PackedVector2Array and d.get("ghost_rot") is PackedFloat32Array and d.get("best_lap") is float
	return {"ship": clampi(int(d.get("best_class", 0)), 0, Game.CHARACTERS.size() - 1) if sound else 0, "time": d["best_lap"] if sound else INF,
		"pos": d["ghost_pos"] if sound else PackedVector2Array(), "rot": d["ghost_rot"] if sound else PackedFloat32Array(), "mine": false, "who": who,
		"name": "%s's lap" % who}


## Laps kept on this device for this circuit: [{file, who, lap}].
static func kept(map: String) -> Array:
	var out: Array = []
	var tail := "_%s.dat" % map.to_lower().replace(" ", "_")
	if DirAccess.dir_exists_absolute(KEEP):
		for file in DirAccess.get_files_at(KEEP):
			if file.ends_with(tail) and not OTHERS.is_hidden(OTHERS.owner(file)):
				out.append({"file": file, "who": Game.ghost_label(file), "lap": read(FileAccess.get_file_as_bytes(KEEP + file))})
	return out


static func read(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 8:
		return {}
	var d = bytes_to_var(bytes.slice(4))
	return d if d is Dictionary else {}


# --- A lap as a ghost -----------------------------------------------------------------

## Put one of your own laps on the road as the ghost you picked.
static func race(lap: Dictionary, map: String) -> void:
	var g := as_ghost(lap)
	var f := FileAccess.open(Game._dl_ghost_path(map), FileAccess.WRITE)
	if f:
		f.store_var({"timing_schema": 2, "best_lap": lap["time"], "best_class": lap["ship"],
			"zone_best": [INF, INF, INF, INF], "ghost_pos": g[0], "ghost_rot": g[1]})
		f.close()
	Game.load_dl_ghost(map)
	Game.dl_ghost_who = "you with %s" % P.ship_name(lap["ship"]) if lap["mine"] else String(lap["who"])
	Game.dl_ghost_mine = bool(lap["mine"])
	Prefs.ghost_pick = true                 # you asked for it, so it shows
	Prefs.save_prefs()


## [places, headings] 60 times a second, as ghosts are played back.
static func as_ghost(lap: Dictionary) -> Array:
	if lap.has("pos"):
		return [lap["pos"], lap["rot"]]
	var s: Array = lap["samples"]
	var at := PackedVector2Array()
	var rot := PackedFloat32Array()
	var ch := TELEM.COLS.find("heading")
	var k := 0
	for i in int(float(lap["time"]) * 60.0):
		var t := (i + 0.5) / 60.0
		while k < s.size() - 2 and float(s[k + 1][0]) < t:
			k += 1
		var a: Array = s[k]
		var b: Array = s[mini(k + 1, s.size() - 1)]
		var f := clampf((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.001), -1.0, 2.0)
		at.append(Vector2(a[1], a[2]).lerp(Vector2(b[1], b[2]), f))
		rot.append(lerp_angle(float(a[ch]), float(b[ch]), f))
	return [at, rot]


# --- Along the lap --------------------------------------------------------------------

## When the lap passed each of STOPS + 1 places, and how fast: {t, v}. Place 0 is
## the line, place STOPS is the line again. The four parts are equal quarters.
static func along(lap: Dictionary, map: Dictionary) -> Dictionary:
	if lap.has("along"):
		return lap["along"]
	var road := Game.gen_centerline(map["wp"])
	var at := PackedVector2Array()
	var t := PackedFloat32Array()
	var v := PackedFloat32Array()
	if lap.has("samples"):
		var ck := TELEM.COLS.find("kmh")
		for s in lap["samples"]:
			at.append(Vector2(s[1], s[2]))
			t.append(float(s[0]))
			v.append(float(s[ck]))
	else:
		at = lap["pos"]
		for i in at.size():
			t.append((i + 0.5) / 60.0)
			var a := maxi(0, i - 2)
			var b := mini(at.size() - 1, i + 2)
			v.append(at[a].distance_to(at[b]) * 60.0 / maxi(1, b - a) * Game.KMH)
	var ot := PackedFloat32Array()
	var ov := PackedFloat32Array()
	if at.size() < 20:
		return {"t": ot, "v": ov}
	var n := road.size()
	var i := 0
	var best := INF                          # the first place can lie just before the line
	for k in range(-6, 30):
		var d := at[0].distance_squared_to(road[posmod(k, n)])
		if d < best:
			best = d
			i = k
	var total := float(lap["time"])
	ot.append(0.0)
	ov.append(v[0])
	var was := 0.0
	var was_t := 0.0
	var was_v := v[0]
	for j in at.size():
		best = INF
		var to := i
		for k in range(-4, 24):
			var d := at[j].distance_squared_to(road[posmod(i + k, n)])
			if d < best:
				best = d
				to = i + k
		i = to
		var step := road[posmod(i + 1, n)] - road[posmod(i, n)]
		var u := (i + clampf((at[j] - road[posmod(i, n)]).dot(step) / maxf(step.length_squared(), 1.0), -0.6, 0.6)) / n * STOPS
		if u <= was:
			continue
		while ot.size() < STOPS and ot.size() <= u:
			var f := (ot.size() - was) / (u - was)
			ot.append(lerpf(was_t, t[j], f))
			ov.append(lerpf(was_v, v[j], f))
		was = u
		was_t = t[j]
		was_v = v[j]
	while ot.size() <= STOPS:          # the last steps up to the line
		var f := clampf((ot.size() - was) / maxf(STOPS - was, 0.001), 0.0, 1.0)
		ot.append(lerpf(was_t, total, f))
		ov.append(was_v)
	lap["along"] = {"t": ot, "v": ov}
	return lap["along"]


## How far lap a is behind lap b at every place. Below zero: a is ahead.
static func behind(a: Dictionary, b: Dictionary, map: Dictionary) -> PackedFloat32Array:
	var x: PackedFloat32Array = along(a, map)["t"]
	var y: PackedFloat32Array = along(b, map)["t"]
	var out := PackedFloat32Array()
	if x.size() != y.size() or x.is_empty():
		return out
	for i in x.size():                       # places are known to a few thousandths: smooth that away
		var k := mini(4, mini(i, x.size() - 1 - i))
		var sum := 0.0
		for j in range(i - k, i + k + 1):
			sum += x[j] - y[j]
		out.append(sum / (2 * k + 1))
	return out


## What each of the four parts cost lap a.
static func parts(d: PackedFloat32Array) -> Array:
	var out: Array = []
	for z in 4:
		out.append(d[(z + 1) * STOPS / 4] - d[z * STOPS / 4])
	return out


## The one thing to know, in a sentence. `you`: lap a is yours.
static func said(d: PackedFloat32Array, you := true) -> String:
	if d.is_empty():
		return ""
	var z := parts(d)
	var worst: float = z.max()
	var top: float = z.min()
	if worst < 0.01 and top > -0.01:
		return "the same almost everywhere."
	if d[-1] > 0.0005 or worst > -top:
		return "%s most in part %d: %.2f s." % ["you lose" if you else "it loses", z.find(worst) + 1, worst]
	return "%s most in part %d: %.2f s." % ["you gain" if you else "it gains", z.find(top) + 1, -top]
