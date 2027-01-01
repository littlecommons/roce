extends CanvasLayer
## Everything on top of an arcade race: place, lap, your power-up, short messages,
## first-time hints, pause and the results. Big, few, and out of the thumbs' way.

const D := preload("res://arcade/arcade_data.gd")
const R := preload("res://ui/roce.gd")
const FOOT := preload("res://ui/pause_foot.gd")

const HINTS := preload("res://ui/hints.gd")
const MINIMAP := preload("res://ui/race_minimap.gd")

var race
var _touch := false
var _paint: Node2D
var _place: Label
var _of: Label
var _lap: Label
var _say: Label
var _count: Label
var _hints: HINTS
var _map: MINIMAP
var _item: Control
var _what: Label                   # what it does, above it, the first time you hold one
var _what_for := 0
var _what_left := 0.0
var _pop := 0.0
var _pause_btn: Button
var _sheet: Control
var _say_left := 0.0
var _sheet_on := false
var _final: Array = []             # the order a season round was counted in


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_touch = OS.has_feature("mobile") or OS.has_environment("ROCE_TOUCH")
	_paint = Painter.new()
	_paint.race = race
	race.add_child(_paint)
	race.move_child(_paint, 1)          # above the road, below the ships' rings
	_paint.z_index = 1

	_place = R.label(self, "", 96, R.CREAM, true)
	_of = R.label(self, "", R.T_BODY, R.CREAM)
	_lap = R.label(self, "", R.T_BIG, R.CREAM)
	for l in [_place, _of, _lap]:
		_edge(l)
	_say = R.label(self, "", 40, R.CREAM, true)
	_say.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_edge(_say)
	_count = R.label(self, "", 190, R.CREAM, true)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_edge(_count)

	_hints = HINTS.new()
	_hints.touch = _touch
	add_child(_hints)

	_map = MINIMAP.new()
	add_child(_map)
	_map.setup(race.track)
	_map.boxes = race.waiting_boxes
	_map.racers = race.ships.map(func(s): return {"node": s, "color": s.tint, "is_player": s == race.you})

	_item = ItemButton.new()
	_item.hud = self
	_item.size = Vector2(150, 150)
	add_child(_item)

	_what = R.label(self, "", R.T_BODY, R.CREAM)
	_what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_what.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_edge(_what)

	_pause_btn = R.button(self, "", func(): pause(true), Color(R.NIGHT, 0.85), Vector2(R.TOUCH, R.TOUCH))
	_pause_btn.focus_mode = Control.FOCUS_NONE
	_pause_btn.name = "Pause"
	_pause_btn.accessibility_name = "pause"
	var bars := Bars.new()
	bars.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_btn.add_child(bars)

	race.said.connect(say)
	race.count.connect(_on_count)
	race.place_changed.connect(func(now, before): _pop = 1.0 if now < before else 0.0)
	race.drawing.connect(func(k):
		_hints.done("pick")
		_item.roll(k))
	race.picked.connect(func(_k): _item.pop())
	race.used.connect(func(k):
		_hints.done("use")
		if k == _what_for:
			_what_left = 0.0)
	race.nobody.connect(func():
		say("nobody to hit right now")
		Prefs.haptic(8))
	race.over.connect(_on_over)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _exit_tree() -> void:
	get_tree().paused = false


func _edge(l: Label) -> void:                # readable on any circuit, without a box
	l.add_theme_color_override("font_outline_color", R.NIGHT)
	l.add_theme_constant_override("outline_size", 12)


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	var s := R.safe(_item)
	var l := maxf(34.0, s.x + 8)
	var t := maxf(18.0, s.y + 6)
	var r := maxf(34.0, s.z + 8)
	_place.position = Vector2(l, t - 14)
	_of.position = Vector2(l + 4, t + 92)
	_lap.size = Vector2(300, 50)
	_lap.position = Vector2(vs.x * 0.5 - 150, t)
	_lap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_btn.position = Vector2(vs.x - r - R.TOUCH, t)
	_map.seat(vs.x * 0.5 + 130.0, _pause_btn.position.x, t)
	_say.size = Vector2(vs.x, 60)
	_say.position = Vector2(0, vs.y * 0.2)
	_count.size = vs
	var x := l + 70.0 if Prefs.use_left else vs.x - r - 70.0
	var c := Vector2(x, vs.y * (0.5 if not R.tall(_item) else 0.72))
	_item.position = c - _item.size * 0.5
	_what.size = Vector2(230, 70)
	_what.position = Vector2(l if Prefs.use_left else vs.x - r - 230.0, c.y - 80.0 - 70.0)
	_what.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if Prefs.use_left else HORIZONTAL_ALIGNMENT_RIGHT
	race.button_at = c
	race.button_r = 84.0
	_hints.seat()


func say(text: String, col := R.CREAM) -> void:
	_say.text = text
	_say.add_theme_color_override("font_color", col)
	_say_left = 1.5


func _on_count(c: int) -> void:
	_count.text = str(c) if c > 0 else "go"
	_count.add_theme_color_override("font_color", R.SUN if c == 0 else R.CREAM)
	if not R.calm():
		_count.pivot_offset = _count.size * 0.5
		_count.scale = Vector2(1.25, 1.25)
		create_tween().tween_property(_count, "scale", Vector2.ONE, 0.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	if c == 0:
		create_tween().tween_property(_count, "modulate:a", 0.0, 0.5).set_delay(0.25)


func _process(dt: float) -> void:
	if get_tree().paused:
		return
	var p: int = race.place(race.you)
	_place.text = R.ordinal(p)
	_of.text = "of %d" % race.ships.size()
	_place.add_theme_color_override("font_color", R.SUN if p == 1 else R.CREAM)
	_pop = maxf(0.0, _pop - dt * 3.0)
	if not R.calm():
		_place.scale = Vector2.ONE * (1.0 + 0.18 * _pop)
	var lap := clampi(int(floorf(float(race.you.steps) / race.n)) + 1, 1, race.laps)
	_lap.text = "last lap" if lap == race.laps and race.laps > 1 else "lap %d of %d" % [lap, race.laps]
	_say_left -= dt
	_say.modulate.a = clampf(_say_left * 3.0, 0.0, 1.0)
	_item.queue_redraw()
	_explain(dt)
	_teach(dt)


## A few words above the power-up, the first time you hold that one.
func _explain(dt: float) -> void:
	var k: int = race.you.item if not race.ended else D.NONE
	if k != D.NONE and k != _what_for and not D.hint_seen("item%d" % k):
		_what_for = k
		_what_left = 6.0
		_what.text = D.ITEM_SHORT[k]
		D.hint_done("item%d" % k)
	_what_left = _what_left - dt if k == _what_for and k != D.NONE else 0.0
	_what.visible = _what_left > 0.0


func _teach(dt: float) -> void:
	if race.ended:
		_hints.visible = false
		return
	_hints.tick(dt, race.you.gripping)
	_hints.offer("steer")
	if race.going:
		if race.you.item != D.NONE:
			_hints.offer("use")
		if race.clock > 3.0:
			_hints.offer("wall")
		if race.clock > 9.0:
			_hints.offer("pick")


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT] and is_inside_tree() \
			and race != null and not race.ended and not OS.has_environment("ROCE_SHOT"):
		pause(true)


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed and e.index > 0 and not _sheet_on and _pause_btn.visible \
			and _pause_btn.get_global_rect().has_point(e.position):
		pause(true)
	if e.is_action_pressed("ui_cancel") and not race.ended and not FOOT.deeper(_sheet):
		get_viewport().set_input_as_handled()
		pause(not _sheet_on)


# --- Pause ----------------------------------------------------------------------

func pause(on: bool) -> void:
	if on == _sheet_on:
		return
	_sheet_on = on
	race.let_go()
	get_tree().paused = on
	Sfx.engine_stop()
	Sfx.grip_update(false, 0.0)
	if _sheet:
		_sheet.queue_free()
		_sheet = null
	if not on:
		return
	_sheet = Control.new()
	add_child(_sheet)
	var pg := R.page(_sheet, "paused")
	var body: VBoxContainer = pg["body"]
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	var mid := R.col(body, 14)
	mid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var g := R.go(mid, "keep racing", func(): pause(false), Vector2(420, 88))
	R.button(mid, "start again", again, R.NIGHT_UP, Vector2(420, R.TOUCH))
	R.button(mid, "back to the season" if Game.arcade_for > 0 else "leave the race", leave, R.NIGHT_UP, Vector2(420, R.TOUCH))
	FOOT.add(mid, _sheet, _layout)
	if not _touch:
		g.grab_focus()


func again() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://arcade/arcade.tscn")


func leave() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://season.tscn" if Game.arcade_for > 0 else "res://ui/setup.tscn")


# --- Results --------------------------------------------------------------------

func _on_over(res: Dictionary) -> void:
	_pause_btn.visible = false
	_map.visible = false
	_item.visible = false
	say("you win!" if res["place"] == 1 else "%s!" % R.ordinal(res["place"]), R.SUN)
	_say_left = 2.2
	var got: Dictionary = D.finish(String(Game.current_map()["name"]), res["place"], race.level)
	if Game.arcade_for == 1:
		# A season round counts as the road stands when you cross the line.
		_final = race.standings()
		var hits: Array = []
		for s in _final:
			hits.append(int(s.stats["hits"]))
		Game.season_award(_final.map(func(s): return s.id), -1, INF, {"hits": hits, "stars": got["won"]})
	await get_tree().create_timer(1.9).timeout
	if is_inside_tree():
		results(res, got)


func results(res: Dictionary, got: Dictionary) -> void:
	for l in [_place, _of, _lap, _say, _count]:
		l.visible = false
	Sfx.engine_stop()
	var p: int = res["place"]
	var bg := R.SUN if p == 1 else (R.TEAL if p <= 3 else R.NIGHT)
	var ink := R.NIGHT if p <= 3 else R.CREAM
	_sheet = Control.new()
	add_child(_sheet)
	var pg := R.page(_sheet, "", null, bg)
	(pg["head"] as Control).visible = false
	var body: VBoxContainer = pg["body"]
	var box := BoxContainer.new()
	box.vertical = R.tall(_sheet)
	box.add_theme_constant_override("separation", 40)
	R.grow(box, true)
	body.add_child(box)

	var left := R.col(box, 4)
	R.grow(left, true)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	R.label(left, {1: "you win", 2: "so close", 3: "on the podium"}.get(p, "good race"), 44, ink)
	var big := R.label(left, R.ordinal(p), 170, ink, true)
	big.add_theme_constant_override("line_spacing", -30)
	R.label(left, "%s, %s" % [String(Game.current_map()["name"]), D.LEVELS[race.level]["name"]], R.T_BODY, ink)
	if Game.arcade_for == 1:
		R.label(left, R.points(p), R.T_BODY, ink, true)
	R.gap(left, 14)
	var stars := Stars.new()
	stars.won = got["won"]
	stars.ink = ink
	stars.custom_minimum_size = Vector2(230, 64)
	left.add_child(stars)
	R.label(left, _reason(got), R.T_BODY, ink)

	var right := R.col(box, 8)
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.custom_minimum_size.x = 420
	var i := 0
	for s in (race.standings() if _final.is_empty() else _final):
		i += 1
		var you: bool = s == race.you
		var row := R.row(right, 14)
		var n := R.label(row, str(i), R.T_BODY, ink, you)
		n.custom_minimum_size.x = 30
		var nm := R.label(row, ("• you" if you else String(s.label)), R.T_BODY, ink, you)
		R.grow(nm)
		R.label(row, "%d hit%s" % [s.stats["hits"], "" if s.stats["hits"] == 1 else "s"] if s.stats["hits"] > 0 else "", R.T_SMALL, ink)
	R.gap(right, 6)
	var counts := Game.arcade_for == 1
	var go := R.button(right, "continue" if counts else "race again", leave if counts else again,
		R.NIGHT if p <= 3 else R.SUN, Vector2(420, 88), R.T_BIG)
	var two := R.row(right, 12)
	var soft := bg.lerp(R.NIGHT, 0.14) if p <= 3 else R.NIGHT_UP
	if Game.arcade_for == 0:
		R.grow(R.button(two, "next circuit", _next, soft, Vector2(200, R.TOUCH)))
	if not counts:
		R.grow(R.button(two, "done" if Game.arcade_for == 0 else "back to the season", leave, soft, Vector2(200, R.TOUCH)))
	if not _touch:
		go.grab_focus()
	if got["opened"] >= 0:
		Sfx.play("unlock", -5.0)
	elif got["won"] > 0:
		Sfx.play("medal", -7.0)


func _reason(got: Dictionary) -> String:
	if got["opened"] >= 0:
		return "you opened the %s trail" % D.TRAILS[got["opened"]]["name"]
	var nx: Dictionary = D.next_trail()
	if got["won"] == 0:
		return "the first three win stars." + (" a slower level is fine too." if D.rank(race.level) > 0 else "")
	if got["new"] == 0:
		return "you already had these stars. try a faster level"
	if nx.is_empty():
		return "%d stars. you have every trail" % got["total"]
	return "%d stars. %d more opens the %s trail" % [got["total"], int(nx["stars"]) - int(got["total"]), nx["name"]]


func _next() -> void:
	Game.selected_map = (Game.selected_map + 1) % Game.MAPS.size()
	again()


# --- Drawn pieces -----------------------------------------------------------------

class Painter extends Node2D:
	var race
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		race.paint(self)


class Bars extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		for x in [-11, 4]:
			draw_rect(Rect2(c + Vector2(x, -13), Vector2(7, 26)), Color("f7ead2"))


class Stars extends Control:
	var won := 0
	var ink := Color.WHITE
	func _draw() -> void:
		for i in 3:
			var c := Vector2(34 + i * 74, 32)
			var pts := PackedVector2Array()
			for k in 10:
				pts.append(c + Vector2.from_angle(-PI * 0.5 + k * PI / 5.0) * (31.0 if k % 2 == 0 else 13.5))
			if i < won:
				draw_colored_polygon(pts, ink)
			else:
				pts.append(pts[0])
				draw_polyline(pts, Color(ink, 0.55), 2.5, true)


class ItemButton extends Control:
	var hud
	var _s := 0.0
	var _reel: Array = []             # the signs that roll past, the last one is yours
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func pop() -> void:
		_s = 1.0
	func roll(k: int) -> void:
		var all: Array = hud.D.ITEMS.duplicate()
		all.shuffle()
		all.erase(k)
		_reel = all.slice(0, 7) + [k]
	func _process(dt: float) -> void:
		_s = maxf(0.0, _s - dt * 4.0)
	## What is running now, as rings that empty; the ones nearest the end inside.
	func _running(you) -> Array:
		var out := []
		for w in [[you.shield / you.SHIELD_TIME, hud.D.SHIELD], [you.green / you.GREEN_TIME, hud.D.GREEN],
				[you.dash / you.DASH_TIME, hud.D.DASH], [you.painting / you.PAINT_TIME, hud.D.PAINT],
				[you.golden / you.GOLD_TIME, hud.D.GOLD], [you.birding / you.BIRD_TIME, hud.D.BIRD],
				[you.more / you.BORROW_TIME, hud.D.BORROW], [you.tow / you.TOW_TIME, hud.D.UNDERTOW],
				[you.magnet / you.MAGNET_TIME, hud.D.MAGNET]]:
			if w[0] > 0.0:
				out.append(w)
		return out
	func _draw() -> void:
		var DD = hud.D
		var RR = hud.R
		var you = hud.race.you
		var k: int = you.item
		var c := size * 0.5
		var r := 71.0
		for w in _running(you):
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * clampf(w[0], 0, 1), 48, DD.ITEM_COL[w[1]], 6.0, true)
			r += 8.0
		if you.drawing > 0.0 and _reel.size() > 1:
			var t: float = clampf(1.0 - you.drawing / DD.DRAW_TIME, 0.0, 1.0)
			draw_circle(c, 62.0, RR.NIGHT, true, -1.0, true)
			if RR.calm():                    # calm motion: the coin and a ring that fills
				DD.draw_box(self, c, 34.0, 0.4)
				draw_arc(c, 54.0, -PI * 0.5, -PI * 0.5 + TAU * t, 48, RR.CREAM, 5.0, true)
				return
			var at := (_reel.size() - 1) * (1.0 - pow(1.0 - t, 2.2))
			for i in _reel.size():
				var y := (at - i) * 62.0
				if absf(y) < 60.0:
					var see := 1.0 - absf(y) / 60.0
					DD.draw_item(self, _reel[i], c + Vector2(0, y), 32.0 * (0.55 + 0.45 * see), Color(DD.ITEM_COL[_reel[i]], see))
			draw_arc(c, 60.0, 0, TAU, 48, RR.CREAM, 4.0, true)
			return
		if k == DD.NONE:
			draw_arc(c, 58.0, 0, TAU, 48, Color(RR.CREAM, 0.28), 3.0, true)
			return
		var g: float = 1.0 + (0.22 * _s if not RR.calm() else 0.0)
		var to = hud.race.aim()
		var idle: bool = k in hud.race.AIMED and to == null
		draw_circle(c, 62.0 * g, Color(DD.ITEM_COL[k], 0.35 if idle else 1.0), true, -1.0, true)      # pale: nobody in reach
		DD.draw_item(self, k, c, 34.0 * g, RR.CREAM if k == DD.BOLT else RR.NIGHT)
		var f: Font = RR.serif()
		var nm: String = DD.ITEM_NAME[k]
		draw_string_outline(f, c + Vector2(-75, 94), nm, HORIZONTAL_ALIGNMENT_CENTER, 150, 24, 10, RR.NIGHT)
		draw_string(f, c + Vector2(-75, 94), nm, HORIZONTAL_ALIGNMENT_CENTER, 150, 24, RR.CREAM)
		if to != null:                       # and on whom: the ship with the corners around it
			nm = "%s %s" % [{DD.INSIDE: "flips", DD.BORROW: "from", DD.PASS: "to"}.get(k, "hits"), to.label]
			draw_string_outline(f, c + Vector2(-85, 121), nm, HORIZONTAL_ALIGNMENT_CENTER, 170, 24, 10, RR.NIGHT)
			draw_string(f, c + Vector2(-85, 121), nm, HORIZONTAL_ALIGNMENT_CENTER, 170, 24, DD.ITEM_COL[k].lerp(RR.CREAM, 0.45))
