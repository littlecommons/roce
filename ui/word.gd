extends Control
## The word "roce" written by a ship: three stripes with a dark edge, so the
## line stays readable where it crosses itself. One mesh, drawn up to any point,
## which is how the opening writes it and how the menu shows it finished.

const R := preload("res://ui/roce.gd")
const PT := preload("res://ui/word_points.gd")

const BAND := 1.5
const GAP := 0.26
const BOX := Rect2(-1.0, 16.0, 101.0, 31.0)   # what the word covers, in its own units

static var _v := PackedVector2Array()
static var _c := PackedColorArray()
static var _edge: Array = []         # indices, one block per piece
static var _stripe: Array = []
static var _order := PackedInt32Array()
static var _until := PackedInt32Array()     # how much of _order belongs to the first n pieces
static var _part := PackedByteArray()       # what each corner belongs to: 0 edge, 1 teal, 2 sun, 3 pink
static var _made_for := Vector2.ZERO

var ink := []                        # empty = the three colours; [c] = one colour
var edge := R.NIGHT
var shown := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## How big the word gets inside this control.
func fit() -> float:
	return minf(size.x / BOX.size.x, size.y / BOX.size.y)


func _draw() -> void:
	var k := fit()
	paint(self, size * 0.5 - BOX.get_center() * k, k, PT.LINE.size() - 1, ink, edge)


static func count() -> int:
	return PT.LINE.size()


## The piece the ship has reached when `u` (0..1) of the writing time has passed.
static func at(u: float) -> int:
	return mini(PT.WHEN.bsearch(u), PT.LINE.size() - 1)


## Draws the first `n` pieces with the word's origin at `o` and `k` pixels a unit.
static func paint(ci: CanvasItem, o: Vector2, k: float, n: int, cols: Array, edge_col: Color) -> void:
	if n < 1:
		return
	_make(k)
	var idx := _order.slice(0, _until[n])
	for i in range(PT.BEHIND[n] + 1, n + 1):
		idx.append_array(_stripe[i])
	var c := _c
	if not cols.is_empty() or edge_col != R.NIGHT:
		c = _c.duplicate()
		for q in _v.size():
			var part := _part[q]
			var want: Color = edge_col if part == 0 else (cols[(part - 1) % cols.size()] if not cols.is_empty() else _c[q])
			c[q] = Color(want, _c[q].a)
	ci.draw_set_transform(o, 0.0, Vector2(k, k))
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, _v, c)
	ci.draw_set_transform(Vector2.ZERO)


## Every strip is a flat middle with a soft half-pixel border, so it is smooth
## at any size without asking anything of the renderer.
static func _make(k: float) -> void:
	var px := snappedf(0.5 / maxf(k, 0.05), 0.01)
	if is_equal_approx(px, _made_for.x):
		return
	_made_for.x = px
	_v.clear()
	_c.clear()
	_part.clear()
	_edge.clear()
	_stripe.clear()
	_order.clear()
	_until.clear()
	var m := PT.LINE.size()
	# The dark edge, the three stripes, and half an edge for where the pink rests.
	for s in [[0, 0, R.NIGHT], [2, 1, R.TEAL], [4, 2, R.SUN], [6, 3, R.PINK], [0, 0, R.NIGHT]]:
		var half := _v.size() == 4 * m * 4
		for i in m:
			var d: Vector2 = PT.DIR[i]
			var nr := Vector2(d.y, -d.x)
			var l: float = PT.REACH[s[0]][i]
			var r: float = 0.0 if half else PT.REACH[s[0] + 1][i]
			var full := clampf((l - r) / (2.0 * px), 0.0, 1.0)     # thinner than its border: fade, don't fold
			var soft := px * full
			for h in [l + soft, l - soft, r + soft, r - soft]:
				_v.append(PT.LINE[i] + nr * h)
				_c.append(Color(s[2], 0.0 if _v.size() % 4 in [1, 0] else full))
				_part.append(s[1])
	_edge.append(PackedInt32Array())
	_stripe.append(PackedInt32Array())
	for i in range(1, m):
		var rest: bool = PT.TIPS.any(func(z): return i > z[0] and i <= z[1])
		var e := PackedInt32Array()
		var t := PackedInt32Array()
		for s in ([4, 1, 2] if rest else [0, 1, 2, 3]):
			for q in 3:
				var a: int = s * m * 4 + (i - 1) * 4 + q
				(e if s in [0, 4] else t).append_array(PackedInt32Array([a, a + 4, a + 5, a, a + 5, a + 1]))
		_edge.append(e)
		_stripe.append(t)
	for z in PT.TIPS:                      # the pink starts again with a round end
		var d: Vector2 = PT.DIR[z[1]]
		var c: Vector2 = PT.LINE[z[1]] - Vector2(d.y, -d.x) * (BAND + GAP)
		_edge[z[1]].append_array(_disc(c, BAND * 0.5 + GAP, px, R.NIGHT, 0))
		_stripe[z[1]].append_array(_disc(c, BAND * 0.5, px, R.PINK, 3))
	_until.append(0)
	for j in range(1, m):
		_order.append_array(_edge[j])
		for q in range(PT.BEHIND[j - 1] + 1, PT.BEHIND[j] + 1):     # the edge runs ahead, so it never cuts fresh stripes
			_order.append_array(_stripe[q])
		_until.append(_order.size())


## A dot with the same soft border as the stripes. Returns its triangles.
static func _disc(c: Vector2, r: float, px: float, col: Color, part: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var o := _v.size()
	_v.append(c)
	_c.append(col)
	_part.append(part)
	for i in 48:
		var d := Vector2.from_angle(TAU * i / 48.0)
		_v.append(c + d * (r - px))
		_c.append(col)
		_v.append(c + d * (r + px))
		_c.append(Color(col, 0.0))
		_part.append(part)
		_part.append(part)
		var a := o + 1 + i * 2
		var b := o + 1 + (i + 1) % 48 * 2
		out.append_array(PackedInt32Array([o, a, b, a, a + 1, b + 1, a, b + 1, b]))
	return out
