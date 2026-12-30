extends RefCounted
## The page with every circuit, for one choice or for several.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")


## opts: note(i) -> String under the name; lit(i) -> bool; pick(i);
## stay = keep it open after a pick; done() when it closes; foot(row) = extra
## buttons in the header.
static func open(host: Node, title: String, opts: Dictionary) -> Dictionary:
	var pg := R.over(host, title, opts.get("done", Callable()))
	if opts.has("foot"):
		opts["foot"].call(pg["head"])
	var sc := R.scroll(pg["body"])
	var g := GridContainer.new()
	g.columns = clampi(int((host.get_viewport().get_visible_rect().size.x - 90.0) / 300.0), 1, 5)
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g)
	sc.add_child(g)
	var paint := {}
	for i in Game.MAPS.size():
		var m: Dictionary = Game.MAPS[i]
		var b := R.button(g, "", func():
			opts["pick"].call(i)
			if opts.get("stay", false):
				paint["all"].call()
			else:
				pg["close"].call(), R.NIGHT_UP, Vector2(0, 176))
		R.grow(b)
		var t := P.Track.new(m, R.CREAM, 7.0)
		t.set_anchors_preset(Control.PRESET_FULL_RECT)
		t.offset_left = 14
		t.offset_right = -14
		t.offset_top = 10
		t.offset_bottom = -70
		b.add_child(t)
		var v := R.col(b, -6)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		v.offset_top = -66
		v.offset_left = 18
		v.offset_right = -10
		var n := R.label(v, String(m["name"]), R.T_BODY, R.CREAM, true)
		var l := R.label(v, "", R.T_SMALL, R.SOFT)
		l.clip_text = true
		paint[i] = func():
			var on: bool = opts["lit"].call(i)
			var ink := R.NIGHT if on else R.CREAM
			R.style_button(b, R.SUN if on else R.NIGHT_UP)
			t.ink = ink
			t.queue_redraw()
			n.add_theme_color_override("font_color", ink)
			l.add_theme_color_override("font_color", ink if on else R.SOFT)
			l.text = opts["note"].call(i)
	paint["all"] = func():
		for i in Game.MAPS.size():
			paint[i].call()
	paint["all"].call()
	pg["paint"] = paint["all"]
	return pg
