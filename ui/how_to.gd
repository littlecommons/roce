extends Control
## How to play: three pictures and three short lines. The race teaches the rest.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const UPS := preload("res://ui/power_ups.gd")

var _t := 0.0
var _pics: Array = []


func _ready() -> void:
	var pg := R.page(self, "how to play", queue_free)
	var sc := R.scroll(pg["body"])
	var v := R.col(sc, 18)
	R.grow(v)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var s := R.split(v, 18)
	var touch := OS.has_feature("mobile") or OS.has_environment("ROCE_TOUCH")
	_card(s, "turn", "hold the left or right side of the screen. hold both sides to brake." if touch
		else "turn with a and d, or the arrow keys. s or space brakes.", _turn)
	_card(s, "ride the walls", "touch them with the smooth part of your ring. you go faster, but the smooth part shrinks.", _ride)
	_card(s, "keep the teeth off", "the part of the ring with teeth crashes. your nose and tail always have some.", _crash)
	R.words(v, "in arcade, drive over a striped coin to draw a power-up. the further back you are, the stronger they get, for you and for the rivals. nobody gets hidden speed. after a hit, a pale ring around a ship means no power-up can hit it for a few seconds.")
	R.link(v, "see all twelve power-ups", func(): UPS.open(self))
	R.words(v, "you always go forward. let go of the wall to fill the ring again: if it runs out completely, you have to wait three seconds, or less in arcade.")


func _process(dt: float) -> void:
	if not R.calm():
		_t += dt
	for p in _pics:
		p.queue_redraw()


func _card(parent: Node, title: String, text: String, pic: Callable) -> void:
	var a := R.area(parent)
	var g := P.Glyph.new(pic)
	g.custom_minimum_size = Vector2(240, 190)
	g.clip_contents = true
	a.add_child(g)
	_pics.append(g)
	R.label(a, title, 32, R.CREAM, true)
	R.words(a, text, R.T_SMALL + 2, R.CREAM)


func _ship(ci: Control, at: Vector2, ang: float, grip: float, flame := 0.3) -> void:
	ci.draw_set_transform(at, ang, Vector2(1.5, 1.5))
	P.paint_ship(ci, 18.0, 0, R.CREAM, grip, 0.0, flame, _t * 30.0)
	ci.draw_set_transform(Vector2.ZERO)


func _turn(ci: Control, c: Vector2) -> void:
	var side := 1.0 if fmod(_t, 3.0) < 1.5 else -1.0
	ci.draw_style_box(R.flat(R.NIGHT_LINE, 18), Rect2(c + Vector2(-150, -82), Vector2(300, 164)))
	ci.draw_style_box(R.flat(R.SUN, 18), Rect2(c + Vector2(0 if side > 0 else -150, -82), Vector2(150, 164)))
	_ship(ci, c, -PI * 0.5 + side * 0.5 * sin(PI * fmod(_t, 1.5) / 1.5), 0.62)


func _ride(ci: Control, c: Vector2) -> void:
	ci.draw_rect(Rect2(Vector2(0, c.y + 40), Vector2(c.x * 2, 10)), R.CREAM)
	var g := 0.34 + 0.32 * (0.5 + 0.5 * cos(_t * 1.6))
	for k in 5:
		var x := fposmod(c.x - 60 - k * 44 - _t * 260.0, c.x * 2)
		ci.draw_line(Vector2(x, c.y - 60 + k * 14), Vector2(x + 36, c.y - 60 + k * 14), R.NIGHT_LINE, 5.0, true)
	_ship(ci, c + Vector2(0, 5), 0.0, g, 0.8)


func _crash(ci: Control, c: Vector2) -> void:
	ci.draw_rect(Rect2(Vector2(c.x + 62, 0), Vector2(10, c.y * 2)), R.CREAM)
	var q := fmod(_t, 2.2)
	var x := lerpf(-80, 27, minf(1.0, q / 0.8)) - (maxf(0.0, q - 0.8) * 26.0)
	if _t == 0.0:
		x = 27
	_ship(ci, c + Vector2(x, 0), 0.0, 0.62)
	if q > 0.8 and q < 1.3 or _t == 0.0:
		for a in [-0.9, 0.0, 0.9]:
			ci.draw_line(c + Vector2(58, 0) - Vector2.from_angle(a) * 10, c + Vector2(58, 0) - Vector2.from_angle(a) * 34, R.CRASH, 5.0, true)
