extends RefCounted
## The end of every pause menu: sound, settings, and who made the game.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const SETTINGS := preload("res://ui/settings.gd")


## `sheet` is the pause page itself: settings open on top of it and come back to
## it. `changed` runs then, for whatever settings may have moved on screen.
static func add(parent: Node, sheet: Control, changed := Callable()) -> void:
	var r := R.row(parent, 14)
	r.alignment = BoxContainer.ALIGNMENT_CENTER
	var ear := P.Glyph.new(func(ci, c): _speaker(ci, c, _loud()))
	var snd := _icon(r, ear, "", func(): pass)
	var paint := func():
		snd.accessibility_name = "sound is on" if _loud() else "sound is off"
		snd.tooltip_text = snd.accessibility_name
		ear.queue_redraw()
	snd.pressed.connect(func():
		if _loud():
			_had = [Prefs.sound_on, Prefs.music_on]
		var on := not _loud()
		Prefs.sound_on = on and _had[0]
		Prefs.music_on = on and _had[1]
		Prefs.save_prefs()
		Sfx.refresh()
		Sfx.music(Prefs.music_on, Sfx.mood)
		paint.call())
	paint.call()
	_icon(r, P.Glyph.new(_gear), "settings", func():
		SETTINGS.open(sheet, func():
			paint.call()
			if changed.is_valid():
				changed.call()))
	P.made_by(parent)


static var _had := [true, true]            # sounds and music, as they were before "off"

static func _loud() -> bool:
	return Prefs.sound_on or Prefs.music_on


## A page is open on top of the pause menu, so "back" belongs to that page.
static func deeper(sheet: Control) -> bool:
	return sheet != null and sheet.find_child("Back", true, false) != null


static func _icon(parent: Node, sign: Control, words: String, cb: Callable) -> Button:
	var b := R.button(parent, "", cb, R.NIGHT_UP, Vector2(110, R.TOUCH))
	b.accessibility_name = words
	b.tooltip_text = words
	b.add_child(sign)
	return b


static func _speaker(ci: Control, c: Vector2, on: bool) -> void:
	var col := R.CREAM if on else R.SOFT
	var o := c - Vector2(8, 0)
	ci.draw_colored_polygon(PackedVector2Array([o + Vector2(-14, -7), o + Vector2(-6, -7), o + Vector2(5, -17),
		o + Vector2(5, 17), o + Vector2(-6, 7), o + Vector2(-14, 7)]), col)
	if on:
		for r in [11.0, 20.0]:
			ci.draw_arc(o + Vector2(5, 0), r, -0.8, 0.8, 16, col, 4.0, true)
	else:
		for d in [1.0, -1.0]:
			ci.draw_line(o + Vector2(13, -8 * d), o + Vector2(29, 8 * d), col, 4.0, true)


static func _gear(ci: Control, c: Vector2) -> void:
	for k in 8:
		var d := Vector2.from_angle(k * TAU / 8.0)
		ci.draw_line(c + d * 10.0, c + d * 19.0, R.CREAM, 7.0, true)
	ci.draw_arc(c, 10.5, 0, TAU, 32, R.CREAM, 8.0, true)
