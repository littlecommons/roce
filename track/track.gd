extends Node2D
## A large, winding closed circuit generated procedurally from the selected map.
## Inner/outer walls are offset from the generated centerline. Rendering is a
## flat: each map keeps its own two wall colours on a night-blue road, with a
## striped kerb behind the walls of slow corners, a faint racing line and a
## checkered start/finish.

@export var track_width: float = 210.0   # set from the map's half-width * 2
var samples: int = 0                      # number of centerline points (computed)

const R := preload("res://ui/roce.gd")
const FIELD := Color("15102a")               # everything that is not road
const GRID := Color("211a3d")
const RACING_LINE := Color(1, 1, 1, 0.09)
const ZONE_COUNT := 4                        # matches grand_prix.ZONES
const ZONE_LINE := Color(1, 1, 1, 0.10)      # subtle divider across the track

var wall_outer := Color(1.00, 0.28, 0.58)   # per-map theme (fallback: magenta)
var wall_inner := Color(0.28, 0.85, 1.00)   # per-map theme (fallback: cyan)
var road_color := Color(0.085, 0.095, 0.135)

var _center_pts: PackedVector2Array
var _normals: PackedVector2Array
var _wp: Array = []
var _built: bool = false
var _min := Vector2.ZERO
var _max := Vector2.ZERO
var _speed_factors: PackedFloat32Array


func _apply_map() -> void:
	var m: Dictionary = Game.current_map()
	_wp = m["wp"]
	track_width = float(m["hw"]) * 2.0
	if m.has("theme"):
		var th: Dictionary = m["theme"]
		wall_outer = th["out"]
		wall_inner = th["in"]
	road_color = R.NIGHT_UP


func _ready() -> void:
	_ensure_built()
	_make_road()
	_make_racing_line()
	_make_wall(_offset(1.0), wall_outer)
	_make_wall(_offset(-1.0), wall_inner)
	_make_kerbs()
	_make_start_line()
	_make_zone_lines()
	queue_redraw()


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_apply_map()

	_center_pts = Game.gen_centerline(_wp)
	samples = _center_pts.size()

	_normals = PackedVector2Array()
	_min = _center_pts[0]
	_max = _center_pts[0]
	for i in samples:
		var a := _center_pts[(i - 1 + samples) % samples]
		var b := _center_pts[(i + 1) % samples]
		_normals.append((b - a).normalized().orthogonal())
		var p: Vector2 = _center_pts[i]
		_min.x = min(_min.x, p.x); _min.y = min(_min.y, p.y)
		_max.x = max(_max.x, p.x); _max.y = max(_max.y, p.y)


func _offset(side: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var hw := track_width * 0.5
	for i in samples:
		pts.append(_center_pts[i] + _normals[i] * hw * side)
	return pts


# --- Background grid (drawn behind the child nodes) ---------------------------

func _draw() -> void:
	RenderingServer.set_default_clear_color(FIELD)
	var pad := 260.0
	var step := 300.0
	var x: float = floor((_min.x - pad) / step) * step
	while x < _max.x + pad:
		draw_line(Vector2(x, _min.y - pad), Vector2(x, _max.y + pad), GRID, 3.0)
		x += step
	var y: float = floor((_min.y - pad) / step) * step
	while y < _max.y + pad:
		draw_line(Vector2(_min.x - pad, y), Vector2(_max.x + pad, y), GRID, 3.0)
		y += step


# --- Visual pieces -----------------------------------------------------------

func _make_road() -> void:
	var road := Polygon2D.new()
	road.polygon = _offset(1.0)
	road.color = road_color
	add_child(road)
	var infield := Polygon2D.new()
	infield.polygon = _offset(-1.0)
	infield.color = FIELD
	add_child(infield)

func _make_racing_line() -> void:
	# The REAL ideal line (curvature-limited shortest path), not the
	# centerline: faint, but readable if you go looking for it.
	var lats := get_racing_line(19.0)
	var pts := PackedVector2Array()
	for i in samples:
		pts.append(_center_pts[i] + _normals[i] * lats[i])
	var l := Line2D.new()
	l.points = pts
	l.closed = true
	l.width = 2.0
	l.default_color = RACING_LINE
	l.antialiased = true
	add_child(l)

func _make_wall(pts: PackedVector2Array, color: Color) -> void:
	var body := StaticBody2D.new()
	var poly := CollisionPolygon2D.new()
	poly.polygon = pts
	poly.build_mode = CollisionPolygon2D.BUILD_SEGMENTS
	body.add_child(poly)
	add_child(body)

	var core := Line2D.new()
	core.points = pts
	core.closed = true
	core.width = 7.0
	core.default_color = color
	core.joint_mode = Line2D.LINE_JOINT_ROUND
	core.antialiased = true
	add_child(core)

## Kerbs behind the inside wall of slow corners: read the turns at a glance.
## They sit off the road, so they never mix with the ring's own signals.
func _make_kerbs() -> void:
	var facs := get_speed_factors()
	var off := track_width * 0.5 + 15.0
	var slow := PackedByteArray()
	slow.resize(samples)
	for i in samples:
		if facs[i] < 0.66:
			for k in range(-3, 4):
				slow[(i + k + samples) % samples] = 1
	var stripe := 0
	var line: Line2D = null
	var left := 0.0
	var side := 1.0
	for i in samples:
		if slow[i] == 0:
			line = null
			continue
		if line == null:
			var turn := 0.0                  # which way does this whole corner go?
			var j := i
			while slow[j % samples] == 1 and j < i + samples:
				var a := _center_pts[(j - 2 + samples) % samples]
				var b := _center_pts[j % samples]
				turn += (b - a).cross(_center_pts[(j + 2) % samples] - b)
				j += 1
			side = -1.0 if turn > 0.0 else 1.0
			left = 0.0
		var p := _center_pts[i] + _normals[i] * off * side
		var q := _center_pts[(i + 1) % samples] + _normals[(i + 1) % samples] * off * side
		var d := p.distance_to(q)
		if (q - p).dot(_center_pts[(i + 1) % samples] - _center_pts[i]) <= 0.0:
			continue                         # a very tight inside: nothing to paint
		var done := 0.0
		while done < d:
			if left <= 0.0 or line == null:
				line = Line2D.new()
				line.width = 20.0
				line.default_color = R.PINK if stripe % 2 == 0 else R.CREAM
				line.add_point(p.lerp(q, done / d))
				add_child(line)
				stripe += 1
				left = 34.0
			var s := minf(left, d - done)
			done += s
			left -= s
			line.add_point(p.lerp(q, minf(1.0, done / d)))


## Thin markers across the track at each zone boundary (Z1..Z3; Z0 is the start
## line). Zones split the lap by progress, matching the race timing zones.
func _make_zone_lines() -> void:
	var hw := track_width * 0.5
	for z in range(1, ZONE_COUNT):
		var i := int(round(float(z) / float(ZONE_COUNT) * float(samples))) % samples
		var c: Vector2 = _center_pts[i]
		var n: Vector2 = _normals[i]
		var line := Line2D.new()
		line.points = PackedVector2Array([c - n * hw, c + n * hw])
		line.width = 3.0
		line.default_color = ZONE_LINE
		add_child(line)


func _make_start_line() -> void:
	var p: Vector2 = _center_pts[0]
	var tang: Vector2 = (_center_pts[1] - _center_pts[samples - 1]).normalized()
	var n: Vector2 = tang.orthogonal()
	var hw := track_width * 0.5
	var cols := 8
	var rows := 2
	var depth := 30.0
	var acell := (2.0 * hw) / float(cols)   # across the track
	var lcell := depth / float(rows)        # along the track
	for c in cols:
		for row in rows:
			var across0 := -hw + c * acell
			var along0 := -depth * 0.5 + row * lcell
			var col := Color(0.92, 0.94, 1.0) if (c + row) % 2 == 0 else Color(0.10, 0.11, 0.15)
			var quad := Polygon2D.new()
			quad.polygon = PackedVector2Array([
				p + n * across0 + tang * along0,
				p + n * (across0 + acell) + tang * along0,
				p + n * (across0 + acell) + tang * (along0 + lcell),
				p + n * across0 + tang * (along0 + lcell),
			])
			quad.color = col
			add_child(quad)


# --- Queries (unchanged) -----------------------------------------------------

func _marker_at(idx: int) -> Dictionary:
	var a := _center_pts[(idx - 1 + samples) % samples]
	var b := _center_pts[(idx + 1) % samples]
	return {"pos": _center_pts[idx], "tangent": (b - a).normalized()}

func get_centerline() -> PackedVector2Array:
	_ensure_built()
	return _center_pts

func get_start() -> Dictionary:
	_ensure_built()
	return _marker_at(0)

func get_zone_markers(n: int) -> Array:
	_ensure_built()
	var out: Array = []
	for k in n:
		out.append(_marker_at((k * samples) / n))
	return out

func get_normals() -> PackedVector2Array:
	_ensure_built()
	return _normals

func point_count() -> int:
	_ensure_built()
	return samples

## The racing line as lat offsets (px along +normal) per centerline point:
## the curvature-limited shortest path through the corridor, solved once and
## cached per margin. Shared by every AI pilot, the quali sim and the ideal-
## line overlay so they all agree on what "the line" is.
var _rline_cache: Dictionary = {}

func get_racing_line(margin: float) -> PackedFloat32Array:
	_ensure_built()
	var key := "%s|%.0f" % [String(Game.current_map()["name"]), margin]
	if not _rline_cache.has(key):
		_rline_cache[key] = QualiSim.racing_line_cached(key,
			_center_pts, _normals, track_width * 0.5, margin)
	return _rline_cache[key]

func get_speed_factors() -> PackedFloat32Array:
	_ensure_built()
	if _speed_factors.size() == samples:
		return _speed_factors
	_speed_factors = PackedFloat32Array()
	var r_ref := 650.0
	for i in samples:
		var a := _center_pts[(i - 4 + samples) % samples]
		var b := _center_pts[i]
		var c := _center_pts[(i + 4) % samples]
		_speed_factors.append(clampf(sqrt(_menger_radius(a, b, c) / r_ref), 0.42, 1.0))
	return _speed_factors

func _menger_radius(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	var area := absf((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) * 0.5
	if area < 0.001:
		return 100000.0
	return ab * bc * ca / (4.0 * area)

func slot(i: int, lateral_frac: float) -> Dictionary:
	_ensure_built()
	var idx := ((i % samples) + samples) % samples
	var pos: Vector2 = _center_pts[idx] + _normals[idx] * (track_width * 0.5 * lateral_frac)
	return {"pos": pos, "heading": _marker_at(idx)["tangent"].angle()}

func progress_at(pos: Vector2) -> float:
	_ensure_built()
	return float(nearest_index(pos)) / float(samples)

func nearest_index(pos: Vector2) -> int:
	_ensure_built()
	var best := 0
	var best_d := INF
	for i in samples:
		var d := pos.distance_squared_to(_center_pts[i])
		if d < best_d:
			best_d = d
			best = i
	return best
