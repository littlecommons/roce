extends Control
## Cups: six short championships, from easy to hard. A medal opens the next one.
## Shows the running cup's table between races, and the medal at the end.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const MEDALS := ["no medal", "bronze", "silver", "gold"]
const METAL := [R.NIGHT_LINE, Color("d98a4e"), Color("d5d3e0"), R.SUN]

var _pg: Dictionary


func _ready() -> void:
	Sfx.music(true)
	if Game.cup_done():
		_ceremony()
	else:
		_build()


func _menu() -> void:
	get_tree().change_scene_to_file("res://main_menu.tscn")


## A medal: a disc with a ribbon, with one, two or three marks for bronze,
## silver, gold, so the metals differ by more than colour.
static func medal_sign(m: int) -> P.Glyph:
	var g := P.Glyph.new(func(ci: Control, c: Vector2):
		if m == 0:
			ci.draw_arc(c + Vector2(0, 10), 24, 0, TAU, 40, METAL[0], 5.0, true)
			return
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-20, -36), c + Vector2(-4, -36), c + Vector2(8, -8), c + Vector2(-8, -8)]), R.PINK)
		ci.draw_colored_polygon(PackedVector2Array([c + Vector2(20, -36), c + Vector2(4, -36), c + Vector2(-8, -8), c + Vector2(8, -8)]), R.TEAL)
		ci.draw_circle(c + Vector2(0, 12), 26, METAL[m], true, -1.0, true)
		for k in m:
			ci.draw_line(c + Vector2((k - (m - 1) * 0.5) * 11, 2), c + Vector2((k - (m - 1) * 0.5) * 11, 22), R.NIGHT, 6.0, true))
	g.set_anchors_preset(Control.PRESET_TOP_LEFT)
	g.custom_minimum_size = Vector2(84, 92)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return g


func _build() -> void:
	R.clear(self)
	_pg = R.page(self, "cups", _menu)
	if Game.cup_active >= 0:
		return _running(_pg["body"])
	R.words(_pg["body"], "short championships. finish in the first three to win a medal and open the next cup.")
	var sc := R.scroll(_pg["body"])
	var g := GridContainer.new()
	g.columns = 1 if R.tall(self) else 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g)
	sc.add_child(g)
	for i in Game.CUPS.size():
		_cup(g, i)


func _cup(parent: Node, i: int) -> void:
	var cup: Dictionary = Game.CUPS[i]
	var open := Game.cup_unlocked(i)
	var r := R.line(parent, func():
		if not open:
			return
		Game.cup_start(i)
		_build(), 136 if not R.tall(self) else 148)
	var b: Button = r.get_parent()
	b.disabled = not open
	r.add_child(medal_sign(Prefs.cup_medal(i)))
	var v := R.col(r, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.grow(v)
	R.label(v, P.cup_name(i), 32, R.CREAM if open else R.SOFT, true)
	var races: Array = cup["races"]
	R.label(v, "%d races, level %d" % [races.size(), int(cup["lvl"])], R.T_SMALL, R.SOFT)
	var gift := int(cup.get("reward_ship", -1))
	var last := String(cup["tag"]).to_lower()
	if not open:
		last = "win a medal in %s first" % P.cup_name(i - 1)
	elif gift >= 0 and not Game.ship_unlocked(gift):
		last = "a medal here gives you the ship %s" % P.ship_name(gift)
	R.label(v, last, R.T_SMALL, R.SUN if gift >= 0 and open and not Game.ship_unlocked(gift) else R.SOFT).clip_text = true
	if open:
		var a := P.arrow(1.0)
		a.custom_minimum_size.x = 30
		r.add_child(a)


## The running cup: the table on one side, the next race on the other.
func _running(body: Node) -> void:
	var i := Game.cup_active
	var races: Array = Game.CUPS[i]["races"]
	var two := R.split(body, 18)
	var a := R.area(two)
	(a.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	R.label(a, P.cup_name(i), 32, R.CREAM, true)
	_table(a, Game.cup_standings())
	var next: Dictionary = Game.MAPS[int(races[Game.cup_race])]
	var n := R.area(two, R.TEAL)
	(n.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	R.label(n, "race %d of %d" % [Game.cup_race + 1, races.size()], R.T_BODY, R.NIGHT, true)
	var t := P.Track.new(next, R.CREAM, 13.0)
	t.custom_minimum_size = Vector2(240, 110)
	R.grow(t, true)
	n.add_child(t)
	R.label(n, String(next["name"]), R.T_BIG, R.NIGHT, true)
	var ship := R.row(n, 14)
	var s := P.Ship.new(Game.character, 64)
	ship.add_child(s)
	var sn := R.label(ship, P.ship_name(Game.character), R.T_BODY, R.NIGHT, true)
	sn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.grow(sn)
	R.button(ship, "change ship", func():
		Game.character = Game.next_unlocked_ship(Game.character)
		Prefs.save_prefs()
		s.show_ship(Game.character)
		sn.text = P.ship_name(Game.character), R.NIGHT, Vector2(190, R.TOUCH))
	var foot := R.row(body, 14)
	foot.alignment = BoxContainer.ALIGNMENT_END
	var stop := R.button(foot, "stop this cup", func(): pass, R.NIGHT, Vector2(200, 88))
	stop.pressed.connect(func():
		if stop.text == "stop this cup" and Game.cup_race > 0:
			stop.text = "yes, stop it"
			return
		Game.cup_active = -1
		_build())
	R.focus(R.go(foot, "race", _launch))


static func _table(parent: Node, st: Array) -> void:
	var rows: Array = []
	for k in st.size():
		var id := int(st[k]["id"])
		var c := R.SUN if id == 0 else R.CREAM
		rows.append([["%d  %s" % [k + 1, "you" if id == 0 else Game.driver_name(id)], c], ["%d" % int(st[k]["pts"]), c]])
	R.table(parent, ["", "points"], rows, R.T_BODY - 2).add_theme_constant_override("v_separation", 0)


func _launch() -> void:
	var cup: Dictionary = Game.CUPS[Game.cup_active]
	Game.selected_map = int((cup["races"] as Array)[Game.cup_race])
	Game.difficulty = clampi(int(cup["lvl"]) - 1, 0, Game.DIFF_NAMES.size() - 1)
	Game.mode = Game.QUICK
	Game.session_only = false
	Game.in_cup = true
	Game.cfg_laps = 0
	Game.cfg_quali_laps = 0
	Game.quick_grid = []
	Game.roll_race_chars()
	get_tree().change_scene_to_file("res://main.tscn")


## The cup is over: your medal, the final table, and a new ship if you won one.
func _ceremony() -> void:
	var ci := Game.cup_active
	var cup: Dictionary = Game.CUPS[ci]
	var st := Game.cup_standings()
	var place := 1
	for i in st.size():
		if int(st[i]["id"]) == 0:
			place = i + 1
			break
	var medal := Game.cup_medal_for_place(place)
	var gift := int(cup.get("reward_ship", -1))
	var had := gift < 0 or Game.ship_unlocked(gift)
	Prefs.record_cup_medal(ci, medal)
	var fresh := not had and Game.ship_unlocked(gift)
	Game.cup_active = -1
	Sfx.play("medal" if medal > 0 else "lockout", -4.0)
	if fresh:
		Sfx.play("unlock", -4.0)

	var bg := R.SUN if medal == 3 else (R.TEAL if medal > 0 else R.NIGHT)
	var pg := R.page(self, "", null, bg)
	pg["head"].queue_free()
	var ink := R.on(bg)
	var two := R.split(pg["body"], 30)
	var a := R.col(two, 6)
	R.grow(a)
	a.alignment = BoxContainer.ALIGNMENT_CENTER
	if medal > 0:
		var disc := P.Glyph.new(func(c2: Control, c: Vector2):
			c2.draw_circle(c, 70, R.NIGHT, true, -1.0, true)
			c2.draw_circle(c, 60, METAL[medal], true, -1.0, true)
			for k in medal:
				c2.draw_line(c + Vector2((k - (medal - 1) * 0.5) * 24, -22), c + Vector2((k - (medal - 1) * 0.5) * 24, 22), R.NIGHT, 13.0, true))
		disc.custom_minimum_size = Vector2(150, 160)
		disc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		a.add_child(disc)
	R.label(a, MEDALS[medal] if medal > 0 else R.ordinal(place) + " place", 72, ink, true)
	R.label(a, P.cup_name(ci), R.T_BIG, ink, true)
	if fresh:
		var s := R.row(a, 16)
		s.add_child(P.Ship.new(gift, 96))
		R.label(s, "a new ship for you: %s" % P.ship_name(gift), R.T_BODY, ink, true).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	elif medal == 0:
		R.words(a, "the first three win a medal. try again?", R.T_BODY, ink)
	var t := R.area(two, R.NIGHT if medal > 0 else R.NIGHT_UP)
	(t.get_parent() as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_table(t, st)
	var foot := R.row(pg["body"], 14)
	foot.alignment = BoxContainer.ALIGNMENT_END
	R.button(foot, "race it again", func():
		Game.cup_start(ci)
		_build(), R.NIGHT if bg != R.NIGHT else R.NIGHT_UP, Vector2(230, 88))
	var on := R.button(foot, "done", _build, R.CREAM if bg != R.NIGHT else R.SUN, Vector2(230, 88), R.T_BIG)
	R.focus(on)
