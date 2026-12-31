extends RefCounted
## Which laps drive along with you in time trial: your best, your best since you
## started, and one you choose, your own or someone else's.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const GHOST := preload("res://race/ghost.gd")
const LAPS := preload("res://ui/laps.gd")
const CHART := preload("res://ui/chart.gd")
const COMPARE := preload("res://ui/compare.gd")


## Fills a page. `since`: your best since you started, INF before a run.
## `picked` runs once another lap is chosen.
static func fill(v: Node, on: Node, map: int, today: Color, since: float, picked: Callable) -> void:
	var nm := String(Game.MAPS[map]["name"])
	var rec := Game.load_rec(nm)
	var mine := float(rec["best_lap"])
	R.toggle(v, "your best lap", Prefs.ghost_best, func(x): Prefs.ghost_best = x,
		"%s%s, in yellow" % [Game.fmt_time(mine), " with %s" % P.ship_name(rec["best_class"]) if int(rec["best_class"]) >= 0 else ""] if mine < INF
			else "you have no lap here yet", _sign(R.SUN))
	R.toggle(v, "your best lap since you started", Prefs.ghost_sess, func(x): Prefs.ghost_sess = x,
		"%s, in purple" % Game.fmt_time(since) if since < INF else "it comes after your first lap, in purple", _sign(today))
	var g := Game.dl_ghost if Game.dl_ghost_map == nm else {}
	var other := float(g.get("best_lap", INF))
	var gap := " (%s)" % CHART.signed(other - mine, 3) if other < INF and mine < INF else ""
	R.toggle(v, "a lap you choose", Prefs.ghost_pick, func(x): Prefs.ghost_pick = x,
		"%s%s%s, in cream" % ["%s, " % Game.dl_ghost_who if Game.dl_ghost_who != "" else "", Game.fmt_time(other), gap] if other < INF
			else "none chosen yet", _sign(R.CREAM))
	var r := BoxContainer.new()
	r.vertical = R.tall(v)
	r.add_theme_constant_override("separation", 14)
	v.add_child(r)
	var own := R.button(r, "choose one of your laps", func():
		COMPARE.pick(on, "one of your laps", LAPS.yours(nm), {}, func(l):
			LAPS.race(l, nm)
			picked.call()), R.NIGHT_LINE, Vector2(330, R.TOUCH))
	own.disabled = mine == INF
	R.grow(own)
	R.grow(R.button(r, "choose someone else's", func():
		load("res://ui/best_times.gd").open(on, map, func():
			Game.load_dl_ghost(nm)
			picked.call()), R.NIGHT_LINE, Vector2(330, R.TOUCH)))


## Before a run.
static func open(on: Node, map: int, left: Callable) -> void:
	var pg := R.over(on, "ghosts", left)
	var v := R.col(R.scroll(pg["body"]), 14)
	R.grow(v)
	var again := {}
	again["fill"] = func():
		R.clear(v)
		fill(v, on, map, Color("c3a6ff"), INF, again["fill"])
	again["fill"].call()


## A ghost as it looks on the road.
static func _sign(col: Color) -> Control:
	var s := P.Glyph.new(func(ci: Control, c: Vector2): GHOST.paint(ci, c, 17.0, col))
	s.custom_minimum_size = Vector2(44, 44)
	return s
