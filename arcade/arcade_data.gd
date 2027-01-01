extends RefCounted
## Arcade mode: its settings, its power-ups and its own save file. Nothing here
## or anywhere in arcade/ touches records, ghosts, lap history or the online
## boards: those belong to normal racing.

const PATH := "user://arcade.dat"
const R := preload("res://ui/roce.gd")
const PT := preload("res://ui/word_points.gd")

const NONE := 0
const BOLT := 1
const SHIELD := 2
const DASH := 3
const GREEN := 4
const INSIDE := 5
const PAINT := 6
const GOLD := 7
const BORROW := 8
const BIRD := 9
const PASS := 10
const UNDERTOW := 11
const MAGNET := 12
const ITEMS := [BOLT, SHIELD, DASH, GREEN, INSIDE, PAINT, GOLD, BORROW, BIRD, PASS, UNDERTOW, MAGNET]
const ITEM_NAME := ["", "zap", "shield", "dash", "all green", "inside out", "wet paint", "gold wall",
	"borrow", "bird", "pass it on", "undertow", "magnet"]
const ITEM_WHAT := ["",
	"spins the next ship, or the one behind if nobody is ahead",
	"blocks one hit",
	"a burst of speed",
	"your whole ring is smooth: ride any wall",
	"swaps the smooth part and the teeth of the next ship, or of the one behind",
	"your trail turns into a kerb: speed for smooth sides, a crash for teeth",
	"the walls beside you turn gold: much more speed, for anyone close too",
	"part of the smooth ring of the next ship, or the one behind, is yours for a while",
	"a bird flies ahead and draws a fast line. stay on it",
	"counts down on the nearest ship. a bump hands it over",
	"ships close behind you slow down, and you gain a little",
	"holds you to the nearest wall, smooth side first"]
## The same in a few words, for the first time you hold one, while you drive.
const ITEM_SHORT := ["", "spins the next ship", "blocks one hit", "a burst of speed", "ride any wall",
	"flips the next ship's ring", "leaves a kerb behind you", "gold walls, more speed", "takes a rival's smooth ring",
	"follow its line", "bump a ship to pass it on", "slows ships behind you", "pulls you to the wall"]
const ITEM_COL := [Color.WHITE, Color("ef2f6b"), Color("8fb4ff"), Color("ffb81c"), Color("38e0c2"),
	Color("a77bff"), Color("ff8a3d"), Color("ffdf6b"), Color("7ddc6a"), Color("f7ead2"),
	Color("ff9fce"), Color("3d9be0"), Color("ff5a4f")]
const ITEM_SOUND := ["", "bolt", "shield", "dash", "green", "inside", "paint", "gold", "borrow",
	"bird", "pass", "undertow", "magnet"]
## Taps for the hand, as [milliseconds, pause before the next].
const ITEM_FEEL := [[], [[18, 0]], [[10, 60], [10, 0]], [[40, 0]], [[10, 50], [10, 50], [10, 0]],
	[[26, 70], [12, 0]], [[8, 40], [8, 40], [8, 40], [8, 0]], [[12, 60], [30, 0]], [[8, 90], [24, 0]],
	[[6, 70], [6, 70], [6, 0]], [[14, 110], [14, 0]], [[34, 60], [8, 0]], [[8, 30], [30, 0]]]

## What a box gives, in percent. "front" is the leader; "back" is the last ship
## when it is also far behind. In between, the two nearest columns are mixed.
## The same table for you and for the rivals, and nobody gets hidden speed.
##                     front middle back
const ODDS := {
	SHIELD:            [28,   5,    0],
	UNDERTOW:          [20,   4,    0],
	PAINT:             [24,   4,    0],
	MAGNET:            [20,   8,    0],
	GREEN:             [ 4,  14,   22],
	DASH:              [ 0,  18,   34],
	PASS:              [ 4,   6,    3],
	BOLT:              [ 0,  16,    5],
	BORROW:            [ 0,  11,    4],
	INSIDE:            [ 0,   9,    2],
	GOLD:              [ 0,   3,   15],
	BIRD:              [ 0,   2,   15],
}
const MIDDLE := 0.4            # where the middle column sits between front (0) and back (1)
const FAR_BEHIND := 1700.0     # this far from the leader counts as fully behind
const SECOND := 0.6            # the second ship already draws like the middle, to have a go at the leader
const TIGHT := 0.55            # how much place alone counts, when everyone is close
const ROAD_WIDE := [PAINT, GOLD, BIRD]   # these change the road for everyone:
const ROAD_MOST := 2                     # never more than two at once
const ALONE := [PAINT, GOLD, BIRD, PASS] # and none of these while another like it runs
const DRAW_TIME := 1.0         # seconds the draw takes

const BOXES := ["everything", "same for all", "just one"]
const BOXES_WHAT := [
	"each coin draws from all twelve. the further back you are, the stronger they get",
	"in each row of coins, everyone gets the same one",
	"you choose one, and every coin gives it"]

## pace: how fast the best rival cruises (share of their ship's own speed, never
## above 1); the others trail down to `tail` below that, so there is always
## somebody to race. These six are the owner's numbers. At 1 nothing holds a rival
## back. They steer with thumbs like yours, as on race levels 11-15 (ai/hands.gd), and
## `hands` is how many seconds the best driver's need. Dodging takes quicker ones than
## a race does: with slower thumbs they meet the walls too often.
## slip: mistakes per second for an average driver. wits: how well they use power-ups.
## Saves and seasons remember a level by its place in this list, so never move one:
## add new ones at the end, and say in ORDER where they belong.
const LEVELS := [
	{"name": "gentle", "pace": 0.75, "tail": 0.07, "slip": 0.10, "wits": 0.35, "room": 26.0},
	{"name": "steady", "pace": 0.80, "tail": 0.04, "slip": 0.075, "wits": 0.50, "room": 21.0},
	{"name": "quick", "pace": 0.85, "tail": 0.035, "slip": 0.055, "wits": 0.65, "room": 17.0},
	{"name": "fast", "pace": 0.90, "tail": 0.035, "slip": 0.036, "wits": 0.80, "room": 13.0},
	{"name": "wild", "pace": 1.0, "tail": 0.0, "slip": 0.024, "wits": 0.95, "room": 9.0, "hands": 0.025},
	{"name": "beginner", "pace": 0.70, "tail": 0.08, "slip": 0.13, "wits": 0.25, "room": 30.0},
]
const GENTLE := 0
const FAST := 3
const BEGINNER := 5
const ORDER := [BEGINNER, GENTLE, 1, 2, FAST, 4]       # easiest to hardest, as the screens show them

## Who the rivals are, by driver id 1..7. bump: how much they lean on others.
## nerve: how little they slip when chased. use: what they do with a power-up.
const CAST := [
	{"bump": 0.9, "nerve": 0.8, "use": "aim", "says": "leans on everyone"},
	{"bump": 0.5, "nerve": 0.3, "use": "now", "says": "fast, but cracks when chased"},
	{"bump": 0.1, "nerve": 0.9, "use": "keep", "says": "saves a shield for later"},
	{"bump": 0.4, "nerve": 0.6, "use": "aim", "says": "patient with a zap"},
	{"bump": 0.0, "nerve": 1.0, "use": "wall", "says": "never leaves the wall"},
	{"bump": 0.7, "nerve": 0.4, "use": "now", "says": "uses everything at once"},
	{"bump": 0.3, "nerve": 0.5, "use": "now", "says": "loves a dash"},
]

## Flat, bright and far apart, so a ship is easy to follow. Yours is cream.
const CAST_COL := ["ff5a4f", "ff9a3d", "ffd93b", "7ddc6a", "59b8ff", "b088ff", "ff8fc4"]

## Trails you open with stars. Colours run from the left stripe to the right.
const TRAILS := [
	{"name": "roce", "stars": 0, "cols": ["0fa697", "ffb81c", "ef2f6b"]},
	{"name": "kerb", "stars": 5, "cols": ["f7ead2", "ef2f6b"], "dash": true},
	{"name": "sun", "stars": 12, "cols": ["ffb81c", "f7ead2", "ffb81c"]},
	{"name": "sea", "stars": 22, "cols": ["0fa697", "8fb4ff", "4fd0c1"]},
	{"name": "berry", "stars": 35, "cols": ["ef2f6b", "b06bff", "ef2f6b"]},
	{"name": "everything", "stars": 50, "cols": ["ef2f6b", "ffb81c", "f7ead2", "0fa697", "8fb4ff"]},
]

static var level := BEGINNER
static var fresh := true      # never touched arcade before today
static var _d: Dictionary = {}


## How hard a level is, from 0.
static func rank(lvl: int) -> int:
	return maxi(0, ORDER.find(lvl))


## All level names, easiest first.
static func level_names() -> Array:
	return ORDER.map(func(l): return LEVELS[l]["name"])


static func data() -> Dictionary:
	if _d.is_empty():
		_d = {"stars": {}, "places": {}, "races": 0, "wins": 0, "streak": 0,
			"best_streak": 0, "trail": 0, "hints": {}, "level": BEGINNER, "boxes": 0, "one": BOLT, "levels": LEVELS.size()}
		if FileAccess.file_exists(PATH):
			var f := FileAccess.open(PATH, FileAccess.READ)
			var v = f.get_var() if f else null
			if v is Dictionary:
				var old: bool = not v.has("levels")     # before there was a beginner level
				if old:
					_d["level"] = GENTLE
				for k in _d:
					if v.has(k) and typeof(v[k]) == typeof(_d[k]):
						_d[k] = v[k]
				fresh = not _touched(GENTLE if old else BEGINNER)
				if old and fresh:
					_d["level"] = BEGINNER
				_d["levels"] = LEVELS.size()
		level = clampi(int(_d["level"]), 0, LEVELS.size() - 1)
		_d["boxes"] = clampi(int(_d["boxes"]), 0, BOXES.size() - 1)
		_d["one"] = clampi(int(_d["one"]), 1, ITEMS.size())
	return _d


## The file is there for everyone, because all modes keep their hints in it. So look
## for a race, a power-up, or a choice that is not the one you start with.
static func _touched(start: int) -> bool:
	return int(_d["races"]) > 0 or int(_d["level"]) != start or int(_d["boxes"]) != 0 \
		or int(_d["one"]) != BOLT \
		or _d["hints"].keys().any(func(k): return k in ["pick", "use"] or String(k).begins_with("item"))


static func save() -> void:
	data()["level"] = level
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_var(_d)


## Settings, erase everything.
static func erase() -> void:
	_d = {}
	fresh = true
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)


static func stars(map := "") -> int:
	if map != "":
		return int(data()["stars"].get(map, 0))
	var n := 0
	for k in data()["stars"]:
		n += int(_d["stars"][k])
	return n


static func trail() -> Dictionary:
	var t := clampi(int(data()["trail"]), 0, TRAILS.size() - 1)
	return TRAILS[t] if stars() >= int(TRAILS[t]["stars"]) else TRAILS[0]


## One star for a top-three finish, two for a win, three for a win on fast or wild.
static func stars_for(place: int, lvl: int) -> int:
	if place == 1:
		return 3 if rank(lvl) >= rank(FAST) else 2
	return 1 if place <= 3 else 0


## Store a result. Returns what changed, for the results screen.
static func finish(map: String, place: int, lvl: int) -> Dictionary:
	var d := data()
	var before := stars()
	var won := stars_for(place, lvl)
	d["stars"][map] = maxi(int(d["stars"].get(map, 0)), won)
	d["races"] += 1
	if place == 1:
		d["wins"] += 1
		d["streak"] += 1
		d["best_streak"] = maxi(d["best_streak"], d["streak"])
	else:
		d["streak"] = 0
	var after := stars()
	var opened := -1
	for i in TRAILS.size():
		if before < int(TRAILS[i]["stars"]) and after >= int(TRAILS[i]["stars"]):
			opened = i
			d["trail"] = i
	save()
	return {"won": won, "new": after - before, "total": after, "opened": opened, "streak": d["streak"]}


static func next_trail() -> Dictionary:
	for t in TRAILS:
		if stars() < int(t["stars"]):
			return t
	return {}


## 0 in front, 1 for the last ship when it is far behind. Place counts, and so
## does the distance: last in a tight pack is not showered with the strongest ones.
static func how_far_back(place: int, of: int, behind: float) -> float:
	if place <= 1:
		return 0.0
	return lerpf(SECOND, 1.0, float(place - 2) / maxf(1.0, of - 2.0)) * lerpf(TIGHT, 1.0, clampf(behind / FAR_BEHIND, 0.0, 1.0))


## Percent for every power-up, by how far back a ship is.
static func odds(back: float) -> Dictionary:
	var out := {}
	for k in ODDS:
		var o: Array = ODDS[k]
		out[k] = lerpf(o[0], o[1], back / MIDDLE) if back < MIDDLE else lerpf(o[1], o[2], (back - MIDDLE) / (1.0 - MIDDLE))
	return out


static func deal(back: float, never: Array) -> int:
	var o := odds(back)
	var sum := 0.0
	for k in o:
		sum += 0.0 if k in never else float(o[k])
	var x := randf() * sum
	for k in o:
		if not k in never:
			x -= float(o[k])
			if x <= 0.0 and o[k] > 0.0:
				return k
	return SHIELD


static func laps_for(m: Dictionary) -> int:
	return clampi(roundi(45000.0 / float(m["len"])), 2, 5)


static func hint_seen(k: String) -> bool:
	return bool(data()["hints"].get(k, false))


static func hint_done(k: String) -> void:
	if not hint_seen(k):
		data()["hints"][k] = true
		save()


## Each power-up has its own shape, so colour is never the only clue.
static func draw_item(ci: CanvasItem, kind: int, at: Vector2, r: float, col: Color) -> void:
	match kind:
		BOLT:
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0.25, -1.0) * r,
				at + Vector2(-0.62, 0.18) * r, at + Vector2(-0.06, 0.18) * r]), col)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.25, 1.0) * r,
				at + Vector2(0.62, -0.18) * r, at + Vector2(0.06, -0.18) * r]), col)
			ci.draw_line(at + Vector2(-0.1, 0.1) * r, at + Vector2(0.1, -0.1) * r, col, r * 0.3)
		SHIELD:
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -0.95) * r,
				at + Vector2(0.75, -0.62) * r, at + Vector2(0.68, 0.2) * r, at + Vector2(0, 0.95) * r,
				at + Vector2(-0.68, 0.2) * r, at + Vector2(-0.75, -0.62) * r]), col)
		DASH:
			for k in 2:
				var x := -0.72 + 0.62 * k
				ci.draw_colored_polygon(PackedVector2Array([at + Vector2(x, -0.72) * r,
					at + Vector2(x + 0.8, 0) * r, at + Vector2(x, 0.72) * r, at + Vector2(x + 0.26, 0) * r]), col)
		GREEN:
			ci.draw_arc(at, r * 0.72, 0.0, TAU, 32, col, r * 0.3, true)
			ci.draw_circle(at, r * 0.2, col)
		INSIDE:                     # the ring, with teeth where the smooth part goes
			for a in [-PI * 0.5, PI * 0.5]:
				ci.draw_arc(at, r * 0.62, a - 0.75, a + 0.75, 14, col, r * 0.26, true)
			for sd in [-1.0, 1.0]:
				for q in [-0.42, 0.0, 0.42]:
					var y: float = q * r
					ci.draw_colored_polygon(PackedVector2Array([at + Vector2(sd * r * 0.42, y - r * 0.2),
						at + Vector2(sd * r * 0.98, y), at + Vector2(sd * r * 0.42, y + r * 0.2)]), col)
		PAINT:                      # a drop over a striped kerb
			ci.draw_circle(at + Vector2(0, -0.22) * r, r * 0.36, col, true, -1.0, true)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.33, -0.36) * r, at + Vector2(0, -1.05) * r, at + Vector2(0.33, -0.36) * r]), col)
			for q in 3:
				ci.draw_rect(Rect2(at + Vector2(-0.9 + 0.66 * q, 0.42) * r, Vector2(0.44, 0.36) * r), col)
		GOLD:                       # a wall with a spark on it
			ci.draw_rect(Rect2(at + Vector2(-0.95, 0.36) * r, Vector2(1.9, 0.42) * r), col)
			var st := PackedVector2Array()
			for q in 8:
				st.append(at + Vector2(0, -0.3) * r + Vector2.from_angle(q * PI / 4.0) * r * (0.66 if q % 2 == 0 else 0.2))
			ci.draw_colored_polygon(st, col)
		BORROW:                     # a piece of ring on its way from one to the other
			ci.draw_arc(at + Vector2(0.5, 0) * r, r * 0.5, -1.9, 1.9, 18, col, r * 0.22, true)
			ci.draw_line(at + Vector2(0.45, 0) * r, at + Vector2(-0.5, 0) * r, col, r * 0.24)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-1.0, 0) * r, at + Vector2(-0.4, -0.48) * r, at + Vector2(-0.4, 0.48) * r]), col)
		BIRD:
			draw_bird(ci, at, r * 1.35, col, 1.0)
		PASS:                       # a clock with its hand
			ci.draw_arc(at + Vector2(0, 0.1) * r, r * 0.68, 0.0, TAU, 32, col, r * 0.2, true)
			ci.draw_line(at + Vector2(0, 0.1) * r, at + Vector2(0, -0.36) * r, col, r * 0.2)
			ci.draw_line(at + Vector2(0, 0.1) * r, at + Vector2(0.32, 0.1) * r, col, r * 0.2)
			ci.draw_rect(Rect2(at + Vector2(-0.24, -1.0) * r, Vector2(0.48, 0.24) * r), col)
		UNDERTOW:                   # waves going backwards
			for q in 3:
				var y2 := (-0.6 + 0.6 * q) * r
				var w := PackedVector2Array()
				for e in 13:
					w.append(at + Vector2((-0.9 + 0.15 * e) * r, y2 + sin(e * PI / 3.0) * r * 0.17))
				ci.draw_polyline(w, col, r * 0.2, true)
		MAGNET:
			ci.draw_arc(at + Vector2(0, -0.12) * r, r * 0.6, PI, TAU, 20, col, r * 0.4, true)
			for sd in [-1.0, 1.0]:
				ci.draw_rect(Rect2(at + Vector2(sd * 0.6 - 0.2, -0.14) * r, Vector2(0.4, 0.44) * r), col)
				ci.draw_rect(Rect2(at + Vector2(sd * 0.6 - 0.2, 0.44) * r, Vector2(0.4, 0.34) * r), col)


## The little commons bird, `high` units high, facing right (1) or left (-1).
static func draw_bird(ci: CanvasItem, at: Vector2, high: float, col: Color, way: float) -> void:
	var k := high / 42.0
	var pts := PackedVector2Array()
	for i in range(0, PT.BIRD.size(), 3):
		var q: Vector2 = PT.BIRD[i] - Vector2(32.2, 32.9)
		pts.append(at + Vector2(q.x * way, q.y) * k)
	ci.draw_polyline(pts, col, 5.0 * k, true)


## Every box looks the same: a coin with roce's three stripes rolled up on it.
static func draw_box(ci: CanvasItem, at: Vector2, r: float, turn := 0.0) -> void:
	ci.draw_circle(at, r + 3.0, R.NIGHT, true, -1.0, true)
	ci.draw_circle(at, r, R.CREAM, true, -1.0, true)
	for q in 3:
		var a := turn + q * 0.5
		ci.draw_arc(at, r * (0.72 - 0.22 * q), a, a + 4.6, 22, [R.TEAL, R.SUN, R.PINK][q], r * 0.18, true)
