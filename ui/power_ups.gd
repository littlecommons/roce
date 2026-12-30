extends RefCounted
## The page with every arcade power-up and what it does. Before a race it is also
## where you choose what the coins give.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const D := preload("res://arcade/arcade_data.gd")


## choose = opened before a race, so that can be changed.
static func open(host: Node, choose := false, leave := Callable()) -> void:
	var pg := R.over(host, "power-ups", leave)
	var v := R.col(R.scroll(pg["body"]), 14)
	R.grow(v)
	var cards: Array = []
	var say := {}
	var paint := func():
		var just_one: bool = choose and int(D.data()["boxes"]) == 2
		if choose:
			say["what"].text = D.BOXES_WHAT[D.data()["boxes"]]
		for i in cards.size():
			cards[i].call(just_one, just_one and int(D.data()["one"]) == D.ITEMS[i])
	if choose:
		R.label(v, "what do the coins give?", R.T_BODY, R.SOFT)
		R.choice(v, D.BOXES, int(D.data()["boxes"]), func(i):
			D.data()["boxes"] = i
			D.save()
			paint.call(), 170.0)
		say["what"] = R.words(v, "", R.T_BODY, R.CREAM)
	else:
		R.words(v, "every coin looks the same. in front you mostly get protection; further back, stronger ones. it goes by your place and by how far the leader is, and the rivals draw from the same table.", R.T_BODY, R.CREAM)
	R.gap(v, 2)
	var g := GridContainer.new()
	g.columns = clampi(int((host.get_viewport().get_visible_rect().size.x - 90.0) / 350.0), 1, 4)
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g)
	v.add_child(g)
	for k in D.ITEMS:
		cards.append(_card(g, k, func():
			if choose and int(D.data()["boxes"]) == 2:
				D.data()["one"] = k
				D.save()
				paint.call()))
	paint.call()


## A sign, a name, what it does and where in the race it turns up.
static func _card(parent: Node, k: int, cb: Callable) -> Callable:
	var b := R.button(parent, "", cb, R.NIGHT_UP, Vector2(0, 222))
	b.tooltip_text = D.ITEM_NAME[k]
	R.grow(b)
	var v := R.col(b, 4)
	R.fill(v, 20, 14, 16, 12)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := R.row(v, 14)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := P.Glyph.new(func(ci: Control, c: Vector2):
		ci.draw_circle(c, 27.0, D.ITEM_COL[k], true, -1.0, true)
		D.draw_item(ci, k, c, 16.0, R.CREAM if k == D.BOLT else R.NIGHT))
	s.custom_minimum_size = Vector2(56, 56)
	h.add_child(s)
	var n := R.label(h, D.ITEM_NAME[k], 30, R.CREAM, true)
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var w := R.words(v, D.ITEM_WHAT[k], R.T_SMALL, R.CREAM)
	w.size_flags_vertical = Control.SIZE_EXPAND_FILL
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.add_theme_constant_override("line_spacing", -2)
	var o := R.label(v, _where(k), R.T_SMALL, R.SOFT)
	return func(can_pick: bool, on: bool):
		R.style_button(b, R.SUN if on else R.NIGHT_UP)
		b.focus_mode = Control.FOCUS_ALL if can_pick else Control.FOCUS_NONE
		for l in [n, w, o]:
			l.add_theme_color_override("font_color", R.NIGHT if on else (R.SOFT if l == o else R.CREAM))
		o.text = ("chosen" if on else "tap to choose") if can_pick else _where(k)


## In words, from the table itself, so it can never say something else.
static func _where(k: int) -> String:
	var o: Array = D.ODDS[k]
	var top: float = maxf(o[0], maxf(o[1], o[2]))
	const SPOT := ["in front", "in the middle", "at the back"]
	var often: Array = []
	var rare: Array = []
	for i in 3:
		(often if o[i] >= top * 0.6 else rare).append(SPOT[i])
	return "most often " + often[0] if often.size() == 1 else ("anywhere but " + rare[0] if often.size() == 2 else "anywhere")


## What the setup screen calls it.
static func choice_name() -> String:
	match int(D.data()["boxes"]):
		1: return "same for all"
		2: return "just %s" % D.ITEM_NAME[D.data()["one"]]
	return "power-ups"
