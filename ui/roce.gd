extends RefCounted
## roce's look, in one place: colours, type, buttons and page layout for every
## menu. Consumers preload this script as R (no class_name, same as uix.gd).
##
## Flat areas of colour, no glow, lowercase except names. The canvas is 648 units
## tall and an iPhone in landscape is about 390 points, so 1 point = 1.66 units:
## 24 units of text read as 14 points and 74 units is a 44-point touch target.

# --- Change the menu colours here and nowhere else ---------------------------
const NIGHT := Color("1c1633")
const CREAM := Color("f7ead2")
const PINK := Color("ef2f6b")
const TEAL := Color("0fa697")
const SUN := Color("ffb81c")
const NIGHT_UP := Color("2b2349")      # a raised area on night
const NIGHT_LINE := Color("4a4070")    # hairlines, empty tracks
const SOFT := Color("bdb2c4")          # quieter text on night (8:1)
const TEAL_TEXT := Color("4fd0c1")     # teal light enough to read on night

# In the race: safe and crash. They also differ in SHAPE (see draw_ring), so
# nobody has to tell the two colours apart.
const SAFE := Color("38e0c2")
const CRASH := Color("ff4d5e")

const T_SMALL := 22
const T_BODY := 26
const T_BIG := 36
const T_TITLE := 52
const TOUCH := 76.0
const ROW := 96.0             # rows in settings
const EDGE := 44.0

static var _serif: SystemFont
static var _serif_bold: SystemFont
static var _figures: Array = []


static func serif(bold := false) -> Font:
	if _serif == null:
		_serif = SystemFont.new()
		_serif.font_names = PackedStringArray(["New York", "ui-serif", "Iowan Old Style", "Georgia", "Noto Serif", "serif"])
		_serif.font_weight = 500
		_serif_bold = _serif.duplicate()
		_serif_bold.font_weight = 700
	return _serif_bold if bold else _serif


## The same letters with figures of one width, so running clocks stand still.
static func figures(bold := false) -> Font:
	if _figures.is_empty():
		for b in [false, true]:
			var v := FontVariation.new()
			v.base_font = serif(b)
			v.opentype_features = {"tnum": 1, "lnum": 1}
			_figures.append(v)
	return _figures[int(bold)]


## Text that reads well on a given flat colour.
static func on(bg: Color) -> Color:
	return NIGHT if contrast(NIGHT, bg) > contrast(CREAM, bg) else CREAM


static func contrast(a: Color, b: Color) -> float:
	var l := func(c: Color) -> float:
		var k := c.srgb_to_linear()
		return 0.2126 * k.r + 0.7152 * k.g + 0.0722 * k.b + 0.05
	return maxf(l.call(a), l.call(b)) / minf(l.call(a), l.call(b))


static func calm() -> bool:
	return Prefs.reduce_motion or (DisplayServer.has_method("accessibility_should_reduce_animation")
		and DisplayServer.call("accessibility_should_reduce_animation") == 1)


static func flat(col: Color, radius := 20, pad := 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 12
	if pad > 0.0:
		sb.set_content_margin_all(pad)
	return sb


static func label(parent: Node, text: String, size := T_BODY, col := CREAM, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", serif(bold))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


static func style_button(b: Button, bg: Color, radius := 22) -> void:
	var fg := on(bg)
	b.add_theme_font_override("font", serif())
	for st in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var c := bg
		if st == "hover":
			c = bg.lerp(fg, 0.10)
		elif st.ends_with("pressed"):
			c = bg.lerp(fg, 0.20)
		b.add_theme_stylebox_override(st, flat(c, radius, 14))
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(st, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg, 0.5))
	var f := StyleBoxFlat.new()            # keyboard focus: a clear outline
	f.draw_center = false
	f.set_corner_radius_all(radius + 5)
	f.set_border_width_all(4)
	f.set_expand_margin_all(6)
	f.border_color = CREAM
	b.add_theme_stylebox_override("focus", f)


static func button(parent: Node, text: String, cb: Callable, bg := NIGHT_UP,
		size := Vector2(200, TOUCH), fs := T_BODY) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.add_theme_font_size_override("font_size", fs)
	style_button(b, bg)
	b.pressed.connect(func():
		Sfx.ui()
		cb.call())
	parent.add_child(b)
	return b


## Enter starts the main action, where there are keys. Touch screens get no outline.
static func focus(b: Control) -> void:
	if not DisplayServer.is_touchscreen_available():
		b.grab_focus()


## The one main action of a screen.
static func go(parent: Node, text: String, cb: Callable, size := Vector2(280, 88)) -> Button:
	return button(parent, text, cb, SUN, size, T_BIG)


static func gap(parent: Node, h := 12.0) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(h, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


static func row(parent: Node, sep := 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h


static func col(parent: Node, sep := 14) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	parent.add_child(v)
	return v


static func grow(c: Control, v := false) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


## Safe-area insets in canvas units: left, top, right, bottom.
static func safe(node: CanvasItem) -> Vector4:
	var vs := node.get_viewport_rect().size
	var w := Vector2(node.get_window().size)
	if not OS.get_name() in ["Android", "iOS"] or w.x < 1.0 or w.y < 1.0:
		return Vector4.ZERO
	var r := Rect2(DisplayServer.get_display_safe_area())
	var k := vs / w
	return Vector4(maxf(0, r.position.x * k.x), maxf(0, r.position.y * k.y),
		maxf(0, (w.x - r.end.x) * k.x), maxf(0, (w.y - r.end.y) * k.y))


## Phone held upright: narrow screens stack what wide ones put side by side.
static func tall(node: CanvasItem) -> bool:
	var vs := node.get_viewport_rect().size
	return vs.y > vs.x * 1.05


## What a place is worth in a season.
static func points(place: int) -> String:
	var n: int = Game.POINTS[place - 1] if place <= Game.POINTS.size() else 0
	return "+%d point%s" % [n, "" if n == 1 else "s"]


## A page: flat background, safe margins, a header with a way back, a body.
## Returns {"root", "head", "body"}; body is a VBox that fills what is left.
static func page(host: Control, title: String, back = null, bg := NIGHT) -> Dictionary:
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var r := ColorRect.new()
	r.color = bg
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(r)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := MarginContainer.new()
	host.add_child(m)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit := func():
		if not m.is_inside_tree():
			return
		var s := safe(m)
		m.add_theme_constant_override("margin_left", int(maxf(EDGE, s.x + 10)))
		m.add_theme_constant_override("margin_top", int(maxf(26.0, s.y + 8)))
		m.add_theme_constant_override("margin_right", int(maxf(EDGE, s.z + 10)))
		m.add_theme_constant_override("margin_bottom", int(maxf(26.0, s.w)))
	fit.call()
	host.get_viewport().size_changed.connect(fit)
	host.tree_exiting.connect(func():
		if host.get_viewport().size_changed.is_connected(fit):
			host.get_viewport().size_changed.disconnect(fit))
	var v := col(m, 18)
	var head := row(v, 18)
	if back is Callable:
		var b := button(head, "", back, NIGHT_UP, Vector2(TOUCH, TOUCH))
		b.name = "Back"
		b.tooltip_text = "back"
		var a := Arrow.new()
		a.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(a)
	if title != "":
		var t := label(head, title, T_TITLE, on(bg))
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t.clip_text = true
	var body := col(v, 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.add_child(Keys.new(host))
	return {"root": m, "head": head, "body": body}


static func scroll(parent: Node, sideways := false) -> ScrollContainer:
	var s: ScrollContainer = load("res://ui/drag_scroll.gd").new()
	s.scroll_deadzone = 24
	if sideways:
		s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	else:
		s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grow(s, true)
	if sideways:
		parent.add_child(s)
		return s
	var hold := MarginContainer.new()
	grow(hold, true)
	parent.add_child(hold)
	hold.add_child(s)
	var again := func(): trim.call_deferred(hold, s)
	hold.resized.connect(again)
	s.child_entered_tree.connect(func(c: Node):
		if c is Control:
			c.resized.connect(again)
			c.minimum_size_changed.connect(again))
	return s


## A list longer than the screen ends between two rows, not through one.
static func trim(hold: MarginContainer, s: ScrollContainer) -> void:
	if not is_instance_valid(hold) or not is_instance_valid(s) or not s.is_visible_in_tree() or s.scroll_vertical > 0:
		return
	var h := hold.size.y
	var top := hold.get_global_rect().position.y
	var rows: Array = []
	var low := 0.0
	for c in s.find_children("*", "Control", true, false):
		if not (c is Button or c is Label or c is TextureRect) or not c.is_visible_in_tree() or c.size.y < 4.0:
			continue
		var a: float = c.get_global_rect().position.y - top
		rows.append(Vector2(a, a + c.size.y))
		low = maxf(low, a + c.size.y)
	var cut := h
	if low > h + 1.0:
		var moved := true
		while moved:
			moved = false
			for r in rows:
				if r.x < cut - 1.0 and r.y > cut + 1.0:
					cut = r.x - 4.0
					moved = true
		if cut < h * 0.55:
			cut = h
	hold.add_theme_constant_override("margin_bottom", int(ceilf(h - cut)))


## One choice out of a few. The chosen one is filled and has a dot, so it does
## not rely on colour alone.
static func choice(parent: Node, options: Array, chosen: int, on_pick: Callable,
		w := 110.0, colour := SUN) -> Array:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 10)
	f.add_theme_constant_override("v_separation", 10)
	parent.add_child(f)
	var bs: Array = []
	var paint := func(k: int):
		for i in bs.size():
			style_button(bs[i], colour if i == k else NIGHT_UP)
			bs[i].text = ("• " if i == k else "") + str(options[i])
	for i in options.size():
		var b := button(f, str(options[i]), func():
			paint.call(i)
			on_pick.call(i), NIGHT_UP, Vector2(w, TOUCH), T_BODY)
		bs.append(b)
	paint.call(chosen)
	return bs


## Text that wraps to the width it is given.
static func words(parent: Node, text: String, size := T_BODY, col := SOFT) -> Label:
	var l := label(parent, text, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 160
	grow(l)
	return l


## Side by side on wide screens, one above the other on narrow ones.
static func split(parent: Node, sep := 18) -> BoxContainer:
	var b := BoxContainer.new()
	b.vertical = tall(parent)
	b.add_theme_constant_override("separation", sep)
	grow(b, true)
	parent.add_child(b)
	return b


## A whole-width button with whatever you put in its row.
static func line(parent: Node, cb: Callable, h := TOUCH, bg := NIGHT_UP) -> HBoxContainer:
	var b := button(parent, "", cb, bg, Vector2(0, h))
	grow(b)
	var r := row(b, 18)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill(r, 24, 0, 20, 0)
	return r


## A whole-width button with one line of text.
static func link(parent: Node, text: String, cb: Callable) -> Label:
	var l := label(line(parent, cb, ROW), text)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grow(l)
	return l


## Fills its parent, minus these margins.
static func fill(c: Control, left := 0.0, top := 0.0, right := 0.0, bottom := 0.0) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.offset_left = left
	c.offset_top = top
	c.offset_right = -right
	c.offset_bottom = -bottom
	return c


## A flat area to group things that belong together.
static func area(parent: Node, bg := NIGHT_UP, pad := 24) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", flat(bg, 26, pad))
	grow(p)
	parent.add_child(p)
	return col(p, 10)


## On or off. The knob moves and the word changes, so colour is never alone.
## `sign` is a small drawing in front of the words.
static func toggle(parent: Node, text: String, on: bool, cb: Callable, note := "", sign: Control = null) -> void:
	var h := {"on": on}
	var parts := {}
	var r := line(parent, func():
		h["on"] = not h["on"]
		parts["word"].text = "on" if h["on"] else "off"
		parts["knob"].queue_redraw()
		cb.call(h["on"])
		Prefs.save_prefs(), ROW)
	if sign:
		r.add_child(sign)
	var v := col(r, -2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grow(v)
	label(v, text)
	if note != "":
		label(v, note, T_SMALL, SOFT).clip_text = true
	parts["word"] = label(r, "on" if on else "off", T_BODY, SOFT)
	parts["word"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var k := Control.new()
	k.custom_minimum_size = Vector2(76, 44)
	k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	k.mouse_filter = Control.MOUSE_FILTER_IGNORE
	k.draw.connect(func():
		k.draw_style_box(flat(TEAL if h["on"] else NIGHT_LINE, 22), Rect2(Vector2.ZERO, Vector2(76, 44)))
		k.draw_circle(Vector2(54 if h["on"] else 22, 22), 16, CREAM, true, -1.0, true))
	r.add_child(k)
	parts["knob"] = k


static func field(parent: Node, text: String, most := 15) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.max_length = most
	e.custom_minimum_size = Vector2(280, TOUCH)
	e.add_theme_font_override("font", serif())
	e.add_theme_font_size_override("font_size", T_BODY)
	e.add_theme_color_override("font_color", NIGHT)
	e.add_theme_color_override("caret_color", NIGHT)
	e.add_theme_color_override("selection_color", Color(PINK, 0.35))
	e.add_theme_color_override("font_placeholder_color", Color(NIGHT, 0.65))
	for st in ["normal", "focus", "read_only"]:
		e.add_theme_stylebox_override(st, flat(CREAM, 20, 18))
	parent.add_child(e)
	return e


## Rows of plain text in columns. A cell is a String or [String, Color].
static func table(parent: Node, heads: Array, rows: Array, size := T_SMALL) -> GridContainer:
	var g := GridContainer.new()
	g.columns = heads.size()
	g.add_theme_constant_override("h_separation", 26)
	g.add_theme_constant_override("v_separation", 10)
	grow(g)
	parent.add_child(g)
	for r in [heads] + rows:
		for i in heads.size():
			var c = r[i] if i < r.size() else ""
			var l := label(g, String(c[0]) if c is Array else String(c), size,
				SOFT if is_same(r, heads) else (c[1] if c is Array else CREAM))
			l.add_theme_font_override("font", figures())
			if i == 0 or heads.size() > 2:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				l.size_flags_stretch_ratio = 1.5 if i == 0 else 1.0
			if i > 0:
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return g


static func slider(parent: Node, lo: float, hi: float, step: float, value: float, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(200, 56)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grow(s)
	var bar := flat(NIGHT_LINE, 7)
	bar.content_margin_top = 7
	bar.content_margin_bottom = 7
	var full := flat(SUN, 7)
	full.content_margin_top = 7
	full.content_margin_bottom = 7
	s.add_theme_stylebox_override("slider", bar)
	s.add_theme_stylebox_override("grabber_area", full)
	s.add_theme_stylebox_override("grabber_area_highlight", full)
	for k in ["grabber", "grabber_highlight", "grabber_disabled"]:
		s.add_theme_icon_override(k, knob())
	s.value_changed.connect(cb)
	parent.add_child(s)
	return s


static var _knob: ImageTexture

static func knob() -> ImageTexture:
	if _knob == null:
		var im := Image.create_empty(44, 44, false, Image.FORMAT_RGBA8)
		for y in 44:
			for x in 44:
				im.set_pixel(x, y, Color(CREAM, clampf(21.0 - Vector2(x - 21.5, y - 21.5).length(), 0.0, 1.0)))
		_knob = ImageTexture.create_from_image(im)
	return _knob


## A full page on top of this one. `leave` runs after it closes.
static func over(host: Node, title: String, leave := Callable()) -> Dictionary:
	var c := Control.new()
	host.add_child(c)
	cover(c)
	var close := func():
		c.queue_free()
		if leave.is_valid():
			leave.call()
	var pg := page(c, title, close)
	pg["close"] = close
	pg["self"] = c
	return pg


## Hides what is under a full page, so keys and fingers cannot reach it.
static func cover(c: Control) -> void:
	var under: Array = []
	for o in c.get_parent().get_children():
		if o != c and o is Control and o.visible:
			under.append(o)
			o.visible = false
	c.tree_exiting.connect(func():
		for o in under:
			if is_instance_valid(o):
				o.visible = true)


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


static func ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]:
		return "%dth" % n
	return "%d%s" % [n, ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]]


## The grip ring. Safe = thick and smooth. Crash = thin, with teeth.
static func draw_ring(ci: CanvasItem, r: float, grip: float, lock := 0.0) -> void:
	var gw := grip * PI * 0.5
	if gw > 0.01:
		for side in [PI * 0.5, -PI * 0.5]:
			ci.draw_arc(Vector2.ZERO, r, side - gw, side + gw, 24, SAFE, 5.0, true)
	var rw := PI * 0.5 - gw
	if rw > 0.03:
		for side in [0.0, PI]:
			ci.draw_arc(Vector2.ZERO, r - 1.0, side - rw, side + rw, 16, CRASH, 2.0, true)
			var teeth := maxi(1, int(rw * 2.0 * r / 9.0))
			for k in teeth:
				var a: float = side - rw + (k + 0.5) * 2.0 * rw / teeth
				var d := Vector2.from_angle(a)
				var t := d.orthogonal() * 2.6
				ci.draw_colored_polygon(PackedVector2Array([d * (r - 1.0) + t, d * (r + 5.0), d * (r - 1.0) - t]), CRASH)
	if lock > 0.0:
		ci.draw_arc(Vector2.ZERO, r + 9.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(lock, 0, 1), 32, CREAM, 3.0, true)


class Arrow extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		draw_polyline(PackedVector2Array([c + Vector2(7, -14), c + Vector2(-8, 0), c + Vector2(7, 14)]),
			Color("f7ead2"), 5.0, true)


## Arrow keys and game controllers: the first press puts the focus somewhere,
## and escape goes back.
class Keys extends Node:
	var host: Control
	func _init(h: Control) -> void:
		host = h
	func _unhandled_input(e: InputEvent) -> void:
		if not host.is_visible_in_tree() or not e.is_pressed():
			return
		if e.is_action("ui_cancel"):
			var b := host.find_child("Back", true, false) as Button
			if b and b.is_visible_in_tree():
				get_viewport().set_input_as_handled()
				b.pressed.emit()
		elif get_viewport().gui_get_focus_owner() == null:
			for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_accept"]:
				if e.is_action(a):
					for b in host.find_children("*", "Button", true, false):
						if b.is_visible_in_tree() and b.name != "Back" and not b.disabled:
							b.grab_focus()
							get_viewport().set_input_as_handled()
							return
