extends Control
## The season between races: the table on one side, what comes next on the
## other. Everything is saved, so you can stop and go on another day.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const CUPS := preload("res://ui/cup_hub.gd")
const D := preload("res://arcade/arcade_data.gd")
const ALL := preload("res://ui/seasons.gd")

var _k: Dictionary                 # how this kind of season looks and speaks


func _ready() -> void:
	Sfx.music(true)
	Game.level_back()
	if not Game.season_exists():
		_leave.call_deferred()
		return
	_k = ALL.kind(Game.season)
	# No qualifying in this season: the start order comes from the table.
	if not Game.season_done() and int(Game.season["stage"]) == 0 and Game.season_kind() == "race" \
			and float(Game.season.get("quali_time", 0.0)) <= 0.0:
		Game.season["grid"] = Game.standings_grid()
		Game.season["stage"] = 1
		Game.season_save()
	if Game.season_done():
		_end()
	else:
		_next()


func _leave() -> void:
	get_tree().change_scene_to_file("res://ui/seasons.tscn")


func _next() -> void:
	var rounds: Array = Game.season["rounds"]
	var at := int(Game.season["round"])
	var grid_set := int(Game.season["stage"]) == 1
	var m := Game.season_map()
	var pg := R.page(self, "%s season" % _k["name"], _leave)
	R.button(pg["head"], "season data", _data, R.NIGHT_UP, Vector2(200, R.TOUCH))
	var stop := {}
	stop["b"] = R.button(pg["head"], "stop this season", func():
		if stop["b"].text != "yes, stop it":
			stop["b"].text = "yes, stop it"
			return
		Game.season_clear()
		_leave(), R.NIGHT, Vector2(220, R.TOUCH))

	var two := R.split(pg["body"], 18)
	var a := R.area(two)
	(a.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	(a.get_parent() as Control).size_flags_stretch_ratio = 0.8
	var left := rounds.size() - at
	R.label(a, "one %s to go" % _k["one"] if left == 1 else "%d %ss to go" % [left, _k["one"]], R.T_SMALL, R.SOFT)
	CUPS._table(a, Game.season_standings())

	var ink := R.on(_k["col"])
	var n := R.area(two, _k["col"])
	(n.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var h := R.row(n, 18)
	R.grow(h, true)
	var t := P.Track.new(m, R.CREAM, 13.0)
	t.custom_minimum_size = Vector2(200, 150)
	R.grow(t, true)
	h.add_child(t)
	if grid_set:
		_grid(h)
	R.label(n, String(m["name"]), R.T_BIG, ink, true)
	var q := float(Game.season.get("quali_time", 0.0))
	var how := "%d laps" % Game.season_race_laps()
	var then := "" if grid_set else "first %s of qualifying, to decide the start" % Game.fmt_quali(q)
	match Game.season_kind():
		"arcade":
			how = "%d laps" % D.laps_for(m)
			then = "you start sixth, with power-ups on the road"
		"quali":
			how = "%s of driving" % Game.fmt_quali(q)
			then = "your best lap against theirs gives the points"
	var about := R.row(n, 14)
	about.add_child(P.Ship.new(int(Game.season["ai_chars"][0]), 58))
	var says := R.col(about, 0)
	says.alignment = BoxContainer.ALIGNMENT_CENTER
	R.grow(says)
	R.label(says, "%s %d of %d, %s, %s" % [_k["one"], at + 1, rounds.size(), how, ALL.level(Game.season)],
		R.T_SMALL, ink, true).clip_text = true
	if then != "":
		R.label(says, then, R.T_SMALL, ink, true).clip_text = true

	var foot := R.row(pg["body"], 14)
	foot.alignment = BoxContainer.ALIGNMENT_END
	R.button(foot, "practice here", _practice, R.NIGHT_UP, Vector2(210, 88))
	R.focus(R.go(foot, _k["go"] if Game.season_kind() != "race" else ("race" if grid_set else "qualifying"), _start, Vector2(290, 88)))


## Who starts where, two by two like on the road.
func _grid(parent: Node) -> void:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 2)
	parent.add_child(g)
	var ids: Array = Game.season["grid"]
	for k in ids.size():
		var you := int(ids[k]) == 0
		R.label(g, "%d  %s" % [k + 1, "you" if you else Game.driver_name(int(ids[k]))], R.T_BODY - 2,
			R.CREAM if you else R.NIGHT, true)


func _end() -> void:
	var st := Game.season_standings()
	var place := 1
	for i in st.size():
		if int(st[i]["id"]) == 0:
			place = i + 1
	var won := place == 1
	var bg := R.SUN if won else (R.TEAL if place <= 3 else R.NIGHT)
	var pg := R.page(self, "", null, bg)
	pg["head"].queue_free()
	var ink := R.on(bg)
	var two := R.split(pg["body"], 30)
	var a := R.col(two, 6)
	R.grow(a)
	a.alignment = BoxContainer.ALIGNMENT_CENTER
	R.label(a, "champion" if won else R.ordinal(place) + " place", 72, ink, true)
	R.words(a, ("you won the %s season." % _k["name"]) if won else "%s won the %s season." % [Game.driver_name(int(st[0]["id"])), _k["name"]], R.T_BIG, ink)
	var mine: Dictionary = Game.season_agg()[0]
	R.words(a, "%d %ss, %d win%s, %d time%s in the first three" % [(Game.season["rounds"] as Array).size(), _k["one"],
		mine["wins"], "" if mine["wins"] == 1 else "s", mine["podiums"], "" if mine["podiums"] == 1 else "s"], R.T_BODY, ink)
	var t := R.area(two, R.NIGHT if bg != R.NIGHT else R.NIGHT_UP)
	(t.get_parent() as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	CUPS._table(t, st)
	var foot := R.row(pg["body"], 14)
	foot.alignment = BoxContainer.ALIGNMENT_END
	var b2 := R.NIGHT if bg != R.NIGHT else R.NIGHT_UP
	R.button(foot, "done", func():
		Game.season_clear()
		_leave(), b2, Vector2(150, 88))
	R.button(foot, "season data", _data, b2, Vector2(210, 88))
	R.focus(R.button(foot, "new season", func():
		Game.season_clear()
		get_tree().change_scene_to_file("res://ui/season_setup.tscn"),
		R.CREAM if bg != R.NIGHT else R.SUN, Vector2(290, 88), R.T_BIG))


# --- Going to the road -----------------------------------------------------------------

func _go(mode: int) -> void:
	Game.selected_map = (Game.season["rounds"] as Array)[int(Game.season["round"])]
	Game.race_chars = (Game.season["ai_chars"] as Array).duplicate()
	Game.session_only = false
	Game.in_cup = false
	Game.mode = mode
	Game.borrow_level(int(Game.season["difficulty"]))
	Game.season_forms()
	Game.season_save()
	get_tree().change_scene_to_file("res://main.tscn")


func _start() -> void:
	if Game.season_kind() == "arcade":
		_arcade(1)
	else:
		_go(Game.SEASON_RACE if int(Game.season["stage"]) == 1 else Game.SEASON_QUALI)


func _arcade(what_for: int) -> void:
	Game.selected_map = (Game.season["rounds"] as Array)[int(Game.season["round"])]
	Game.arcade_for = what_for
	get_tree().change_scene_to_file("res://arcade/arcade.tscn")


## Free laps on the next circuit in your season ship, then back here. In an
## arcade season it is an arcade race that gives no points, so records stay out of it.
func _practice() -> void:
	if Game.season_kind() == "arcade":
		_arcade(2)
		return
	Game.tt_return_season = true
	_go(Game.TIME_TRIAL)


func _data() -> void:
	load("res://ui/season_data.gd").past = false
	get_tree().change_scene_to_file("res://ui/season_data.tscn")
