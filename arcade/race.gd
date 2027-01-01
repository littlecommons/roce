extends Node2D
## One arcade race: the grid, bumps, boxes, what the power-ups do on the road,
## places and the finish. The screen on top is hud.gd. Everyone plays by the same
## rules. Boxes are kinder further back (the table is in arcade_data.gd, and the
## game says so), and there is no hidden catch-up speed.

const D := preload("res://arcade/arcade_data.gd")
const R := preload("res://ui/roce.gd")
const SHIP := preload("res://arcade/ship.gd")
const BRAIN := preload("res://arcade/brain.gd")

const YOUR_SLOT := 5          # you start sixth of eight
const GRAB := 36.0            # how close is close enough to pick up
const PAD_BACK := 2.2         # seconds until a taken power-up returns
const BOLT_SPEED := 620.0     # on top of nothing: a bolt's own speed is this plus the ship's
const BOLT_LIFE := 2.4
const BOLT_SWERVE := 150.0    # sideways, px/s: a good move dodges it
const REACH := {D.BOLT: 1400.0, D.INSIDE: 1100.0, D.BORROW: 1100.0}      # a zap gets there in its life
const PASS_TIME := 6.5
const PASS_REACH := 900.0
const AIMED := [D.BOLT, D.INSIDE, D.BORROW, D.PASS]      # these need somebody to land on
const PASS_GIFT := 0.6         # handing it over gives a push
const PAINT_LIFE := 7.0
const KERB_HALF := 5.0
const KERB_LANE := 78.0       # from the wall to the middle of a painted kerb, at least
const GOLD_LONG := 700.0        # so far ahead of its ship, moving along with it
const GOLD_LIFE := 0.9          # and so long it stays behind it
const BIRD_AHEAD := 430.0       # the bird flies this far ahead of whoever sent it
const BIRD_LIFE := 1.6
const BIRD_WIDE := 50.0
const DRAFT_LONG := 420.0       # how far behind a ship its slipstream reaches
const TOW_LONG := 330.0
const TOW_WIDE := 52.0

signal said(text, colour)
signal drawing(kind)          # your draw has begun; it will give this
signal picked(kind)
signal used(kind)
signal nobody                  # you pressed, but there is nobody in reach
signal place_changed(now, before)
signal lap_changed(lap)
signal over(result)
signal count(n)

var track: Node2D
var ships: Array = []
var you
var laps := 3
var level := 0                # of arcade_data.LEVELS; a season brings its own
var n := 1
var px := 1.0                 # road length per road point
var rows: Array = []          # rows of boxes: [{idx, lat, row, pos, back}]
var boxes := 0                # of arcade_data.BOXES; a season always has everything
var one := D.BOLT             # just one: which
var same: Array = []          # same for all: what each row gives, in turn
var _eye := Vector2.ZERO         # middle of the screen, and how far it sees
var _sight := 1000.0
var tags: Array = []          # pass it on: [{on, by, left, rest}]
var birds: Array = []         # [{by, steps, lat, gone, wave}]
var bolts: Array = []
var clock := 0.0
var going := false
var done: Array = []          # ships in the order they finished
var ended := false
var cam: Camera2D
var autopilot: Dictionary = {}   # tests: a driver for your ship
var watch := {"leads": 0, "leader": -1, "hits": [], "got": [], "used": [], "dealt": [], "passed": 0, "why": {"wall": 0, "inside out": 0, "wet paint": 0, "magnet": 0, "borrowed": 0}, "lead_hit": 0, "swaps": 0, "bumps": 0, "rescues": 0, "passes": 0}

# One value per road point, so nothing on the road can ever cross itself.
var _paint := PackedFloat32Array()     # where the wet kerb is, across the road
var _paint_t := PackedFloat32Array()   # and how long it stays
var _gold := PackedFloat32Array()
var _bird := PackedFloat32Array()
var _bird_t := PackedFloat32Array()
var _paint_left := 0.0
var _gold_left := 0.0
var _bird_left := 0.0
var _pair: Dictionary = {}
var _place := 0
var _shake := 0.0
var _count := 3.6
var _last := 4
var _clock := 0.0
var _touches: Dictionary = {}
var button_at := Vector2(-999, -999)   # set by the hud: where a touch means "use"
var button_r := 0.0
var _order: Array = []


func _ready() -> void:
	D.data()
	level = clampi(int(Game.season["difficulty"]), 0, D.LEVELS.size() - 1) if Game.arcade_for > 0 else D.level
	var m := Game.current_map()
	track = Node2D.new()
	track.set_script(load("res://track/track.gd"))
	add_child(track)
	n = track.samples
	px = float(m["len"]) / n
	laps = D.laps_for(m)
	if Game.arcade_for == 0:
		boxes = int(D.data()["boxes"])
		one = int(D.data()["one"])
	for a in [_paint, _paint_t, _gold, _bird, _bird_t]:
		a.resize(n)
	for k in ["hits", "got", "used"]:
		watch[k].resize(D.ITEMS.size() + 1)
		watch[k].fill(0)
	track.get_racing_line(48.0)            # worked out now, so nothing stutters at "go"
	_make_rows()
	_make_grid(String(m["name"]))
	cam = Camera2D.new()
	cam.zoom = Vector2(1.0, 1.0)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 9.0
	add_child(cam)
	cam.global_position = you.global_position
	cam.make_current()
	cam.reset_smoothing()
	Sfx.engine_voice(you.char_idx)
	Sfx.arcade_sounds()
	Sfx.music(true, {"Easy": "bright", "Medium": "bright", "Hard": "dark"}.get(m["diff"], "apex"))
	_order = standings()


func _exit_tree() -> void:
	Sfx.engine_stop()
	Sfx.grip_update(false, 0.0)


# --- Setting up ---------------------------------------------------------------

func _make_grid(map: String) -> void:
	var ids := [1, 2, 3, 4, 5, 6, 7]
	ids.shuffle()
	# Who is quick today: skill first, then the luck of the day.
	var today := ids.duplicate()
	var form := {}
	var chars: Array = Game.season["ai_chars"] if Game.arcade_for > 0 else []
	for id in ids:
		form[id] = float(Game.DRIVERS[id - 1]["skill"]) + randfn(0.0, 0.035)
		if Game.arcade_for > 0:                   # and how this season is going for them
			form[id] += float(Game.season["form"][id]) - 1.0
	today.sort_custom(func(a, b): return form[a] > form[b])
	ids.insert(YOUR_SLOT, 0)
	for slot in ids.size():
		var id: int = ids[slot]
		var s: CharacterBody2D = SHIP.new()
		s.id = id
		s.race = self
		var ship: int = Game.character if id == 0 else randi() % Game.CHARACTERS.size()
		if id < chars.size():
			ship = int(chars[id])
		s.setup(track, ship, Game.driver_name(id).to_lower() if id == 0 else Game.driver_name(id),
			R.CREAM if id == 0 else Color(D.CAST_COL[id - 1]))
		var back := int((110.0 + slot * 62.0) / px)
		var at := posmod(-back, n)
		s.place(track.slot(at, -0.42 if slot % 2 == 0 else 0.42), at, -back)
		var tr: Dictionary = D.trail()
		if id == 0:
			var cols: Array = []
			for c in tr["cols"]:
				cols.append(Color(c))
			s.trail.setup(cols, 17.0, tr.get("dash", false), 30)
			you = s
			s.z_index = 2
			if not autopilot.is_empty():
				_drive(s, autopilot["cast"], autopilot["level"], autopilot["cons"], map)
		else:
			s.trail.setup([Color(s.tint, 0.6)], 10.0, false, 16)
			var lvl: Dictionary = D.LEVELS[level].duplicate()
			lvl["pace"] -= float(lvl["tail"]) * today.find(id) / 6.0
			lvl["skill"] = form[id]
			_drive(s, D.CAST[id - 1], lvl, float(Game.DRIVERS[id - 1]["cons"]), map)
		s.hurt.connect(_on_hurt)
		s.crashed_wall.connect(_on_wall)
		add_child(s.trail)
		ships.append(s)
	for s in ships:
		add_child(s)


func _drive(s, cast: Dictionary, level: Dictionary, cons: float, map: String) -> void:
	var b = BRAIN.new()
	b.setup(s, self, cast, level, cons, map)
	s.driver = b


## Rows of boxes on the straightest bits, about one every three or four seconds of
## driving. They all look the same: what is inside is drawn when you take one.
func _make_rows() -> void:
	var f: PackedFloat32Array = track.get_speed_factors()
	var many := maxi(3, roundi(n * px / 2400.0))
	for k in many:
		var mid := int((k + 0.55) * n / many)
		var best := mid
		var score := -INF
		for d in range(-int(n / many / 3.0), int(n / many / 3.0)):
			var at := posmod(mid + d, n)
			var low := 1.0
			for e in range(-9, 10, 3):
				low = minf(low, f[posmod(at + e, n)])
			var sc := low - absf(d) * 0.0004
			if sc > score:
				score = sc
				best = at
		var hw: float = track.track_width * 0.5
		# As many as fit side by side.
		var fit := clampi(int((hw - 32.0) * 2.0 / 58.0) + 1, 2, 4)
		var row: Array = []
		for i in fit:
			var lat: float = (float(i) / (fit - 1) * 2.0 - 1.0) * minf(hw - 32.0, 29.0 * (fit - 1) * 1.5)
			row.append({"idx": best, "lat": lat, "row": k, "back": 0.0,
				"pos": track.get_centerline()[best] + track.get_normals()[best] * lat})
		rows.append(row)
	same = D.ITEMS.duplicate()
	same.shuffle()


# --- Who is where ---------------------------------------------------------------

func standings() -> Array:
	var rest := ships.filter(func(s): return not s in done)
	rest.sort_custom(func(a, b): return _far(a) > _far(b))
	return done + rest


func _far(s) -> float:
	var p: Vector2 = track.get_centerline()[s.idx]
	var nr: Vector2 = track.get_normals()[s.idx]
	return s.steps * px + (s.global_position - p).dot(Vector2(-nr.y, nr.x))


func place(s) -> int:
	return _order.find(s) + 1


func gap(a, b) -> float:
	var d := fposmod(float(b.steps - a.steps), float(n)) * px
	return a.global_position.distance_to(b.global_position) if d < 300.0 else d


func _near(s, sign: float, open := false):
	var best = null
	var bd := INF
	for o in ships:
		if o == s or (o in done and not s in done) or (open and o.rest > 0.0):
			continue
		var d := fposmod(float(o.steps - s.steps) * sign, float(n)) * px
		if d < bd and (d > 0.0 or o.id > s.id):
			bd = d
			best = o
	return best


func ahead(s):
	return _near(s, 1.0)


func behind(s) -> float:
	var o = _near(s, -1.0)
	return INF if o == null else o.global_position.distance_to(s.global_position)


func next_row(s) -> Array:
	var best: Array = []
	var bd := INF
	for row in rows:
		var d := fposmod(float(int(row[0]["idx"]) - s.idx), float(n)) * px
		if d < bd:
			bd = d
			best = row
	if best.is_empty():
		return best
	for p in best:
		p["ahead"] = bd
		p["up"] = p["back"] <= bd / maxf(300.0, s.velocity.length())
	return best


# --- The race -------------------------------------------------------------------

func _physics_process(dt: float) -> void:
	_clock += dt
	if not going and not ended:
		_count -= dt
		var c := ceili(_count)
		if c < _last and c <= 3:
			_last = c
			count.emit(maxi(c, 0))
			if c > 0:
				Sfx.play("count", -8.0)
			else:
				Sfx.play("go", -6.0)
				Prefs.haptic(25)
				going = true
				for s in ships:
					s.frozen = false
	if going:
		clock += dt
		_inputs()
		_bumps(dt)
		_pads(dt)
		_bolts(dt)
		_road(dt)
		_draft()
		_places()
	_camera(dt)
	queue_redraw()


func _inputs() -> void:
	if you.driver != null:
		return
	var l := Input.is_action_pressed("steer_left")
	var r := Input.is_action_pressed("steer_right")
	var half := get_viewport().get_visible_rect().size.x * 0.5
	for p in _touches.values():
		if p.x < half:
			l = true
		else:
			r = true
	you.braking = Input.is_action_pressed("brake") or (l and r)
	you.steer = 0.0 if you.braking else float(r) - float(l)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if not e.pressed:
			_touches.erase(e.index)
		elif e.position.distance_to(button_at) < button_r and (you.item != D.NONE or you.drawing > 0.0):
			use_item(you)              # during the draw a tap does nothing: it never steers
		else:
			_touches[e.index] = e.position
	elif e is InputEventScreenDrag and _touches.has(e.index):
		_touches[e.index] = e.position
	elif e is InputEventKey and e.pressed and not e.echo \
			and e.physical_keycode in [KEY_UP, KEY_W, KEY_SHIFT, KEY_E, KEY_ENTER]:
		use_item(you)


func let_go() -> void:
	_touches.clear()


func _bumps(dt: float) -> void:
	for k in _pair.keys():
		_pair[k] -= dt
		if _pair[k] <= 0.0:
			_pair.erase(k)
	for i in ships.size():
		var a = ships[i]
		for j in range(i + 1, ships.size()):
			var b = ships[j]
			if a.protected() or b.protected() or a.spin > 0.0 or b.spin > 0.0:
				continue
			var d: Vector2 = b.global_position - a.global_position
			var l := d.length()
			var least: float = SHIP.RADIUS * 2.0 + 3.0
			if l >= least:
				continue
			if not tags.is_empty():
				_hand_over(a, b)
			var nrm: Vector2 = d / l if l > 0.5 else Vector2.from_angle(a.heading).orthogonal()
			var ma: float = a.mass * (3.0 if a.shield > 0.0 else 1.0)
			var mb: float = b.mass * (3.0 if b.shield > 0.0 else 1.0)
			var share := mb / (ma + mb)
			# Slide apart rather than jump, and never through a wall.
			a.move_and_collide(-nrm * (least - l) * share)
			b.move_and_collide(nrm * (least - l) * (1.0 - share))
			var va: Vector2 = a.velocity + a.knock
			var vb: Vector2 = b.velocity + b.knock
			var close := (va - vb).dot(nrm)
			if close <= 12.0:
				continue
			var kick := clampf(close * 1.5, 70.0, 520.0)
			a.knock = (a.knock - nrm * kick * share).limit_length(460.0)
			b.knock = (b.knock + nrm * kick * (1.0 - share)).limit_length(460.0)
			var key := i * 16 + j
			var fresh := not _pair.has(key)
			_pair[key] = 0.5              # one touch counts once, however long it lasts
			if fresh:
				watch["bumps"] += 1
				a.stats["bumps"] += 1
				b.stats["bumps"] += 1
				if a == you or b == you:
					var hard := clampf(kick / 400.0, 0.25, 1.0)
					Sfx.play("bump", lerpf(-16.0, -4.0, hard), randf_range(0.9, 1.1))
					Prefs.haptic(int(lerpf(10, 30, hard)))
					shake(5.0 * hard)
				_spark((a.global_position + b.global_position) * 0.5, R.CREAM, 8)


func _pads(dt: float) -> void:
	for row in rows:
		for p in row:
			if p["back"] > 0.0:
				p["back"] -= dt
				continue
			for s in ships:
				if s.item == D.NONE and s.drawing <= 0.0 and s.spin <= 0.0 and not s in done and not _never_takes(s) \
						and s.global_position.distance_squared_to(p["pos"]) < GRAB * GRAB:
					s.coming = _deal(s, int(p["row"]))
					s.last = s.coming
					s.drawing = D.DRAW_TIME
					s.stats["grabbed"] += 1
					watch["got"][s.coming] += 1
					p["back"] = PAD_BACK
					_spark(p["pos"], R.CREAM, 10)
					if s == you:
						Sfx.play("draw", -10.0)
						Prefs.haptic(8)
						drawing.emit(s.coming)
					break
	for s in ships:
		if s.drawing > 0.0:
			s.drawing -= dt
			if s.drawing <= 0.0:
				s.drawing = 0.0
				s.item = s.coming
				s.coming = D.NONE
				if s == you:
					Sfx.play("pick", -8.0)
					Prefs.haptic(12)
					picked.emit(s.item)


func _never_takes(s) -> bool:              # tests: a ship that drives without power-ups
	return s.driver != null and int(s.driver.who.get("only", -1)) == 0


## What is in the box. The odds go by where this ship is right now.
func _deal(s, row: int) -> int:
	if s.driver != null and s.driver.who.has("only"):
		return int(s.driver.who["only"])
	match boxes:
		1:
			var lap := maxi(0, int(floorf(float(s.steps) / n)))
			return same[(row + lap * rows.size()) % same.size()]
		2:
			return one
	var never: Array = [s.last]
	var wide := 0
	for k in D.ALONE:
		if _busy(k):
			never.append(k)
			wide += int(k in D.ROAD_WIDE)
	if wide >= D.ROAD_MOST:
		never.append_array(D.ROAD_WIDE)
	var back := D.how_far_back(place(s), ships.size(), behind_leader(s))
	var got := D.deal(back, never)
	watch["dealt"].append([back, got])
	return got


## How far behind the leader. Ships that have finished no longer count as leading.
func behind_leader(s) -> float:
	for o in _order:
		if not o in done:
			return maxf(0.0, _far(o) - _far(s))
	return 0.0


## Is this one already on the road, or on its way in somebody's hands?
func _busy(k: int) -> bool:
	if left_on_road(k) > 0.0:
		return true
	var held := 0
	for s in ships:
		if not s in done and (s.item == k or (s.drawing > 0.0 and s.coming == k)):
			held += 1
	return held > 1


func left_on_road(k: int) -> float:
	match k:
		D.PAINT: return _paint_left
		D.GOLD: return _gold_left
		D.BIRD: return _bird_left
		D.PASS: return 1.0 if not tags.is_empty() else 0.0
	return 0.0


func use_item(s) -> void:
	if s in done:
		return
	var held: int = s.item
	if held in AIMED and _target(s, held) == null:
		if s == you:
			nobody.emit()
		return                                 # nobody to use it on: keep it
	var k: int = s.use()
	if k == D.NONE:
		return
	watch["used"][k] += 1
	match k:
		D.BOLT:
			var to = _target(s, k)
			var way := 1.0 if gap(s, to) <= REACH[k] else -1.0       # back at the ship behind, just as quick for it
			bolts.append({"by": s, "to": to, "pos": s.global_position + Vector2.from_angle(s.heading) * 40.0 * way, "way": way,
				"steps": float(s.idx) + 40.0 * way / px, "lat": _lat_of(s), "life": BOLT_LIFE, "v": s.velocity.length() + BOLT_SPEED * way})
		D.INSIDE:
			_landed(s, _target(s, k).turn_inside_out(s), k)
		D.BORROW:
			_landed(s, _target(s, k).lend_to(s), k)
		D.PASS:
			var t = _target(s, k)
			tags.append({"on": t, "by": s, "left": PASS_TIME, "rest": 0.5, "from": s})
			if t == you:
				_tagged()
		D.PAINT:
			s.brush = _lat_of(s)
			s.paint_to = s.steps - ceili(34.0 / px)
		D.GOLD:
			_gild(s)
		D.BIRD:
			birds.append({"by": s, "steps": float(s.steps) + 60.0 / px, "lat": _lat_of(s), "gone": 0.0, "wave": randf() * TAU})
	if s == you:
		Sfx.play(D.ITEM_SOUND[k], -7.0)
		feel(k)
		used.emit(k)
	elif s.global_position.distance_to(you.global_position) < 700.0:
		Sfx.play(D.ITEM_SOUND[k], -18.0, 0.9)
		if k == D.GOLD:
			said.emit("gold wall!", D.ITEM_COL[D.GOLD])
		elif k == D.BIRD:
			said.emit("follow the bird!", D.ITEM_COL[D.BIRD])


## Who this would land on: the next ship ahead, or the one behind when nobody is
## ahead in reach, so it is never useless in front. For "pass it on" the nearest one
## that isn't carrying one already.
func _target(s, k: int):
	if k != D.PASS:
		var a = _near(s, 1.0, true)            # not somebody who was just hit
		if a != null and gap(s, a) <= REACH[k]:
			return a
		a = _near(s, -1.0, true)
		return null if a == null or gap(a, s) > REACH[k] else a
	var best = null
	var near := INF
	for o in ships:
		if o == s or o in done or o.rest > 0.0 or tags.any(func(t): return t["on"] == o):
			continue
		var d: float = o.global_position.distance_to(s.global_position)
		if d > PASS_REACH:
			continue
		if _far(o) < _far(s):                      # somebody ahead counts as nearer
			d *= 1.8
		if d < near:
			near = d
			best = o
	return best


func _landed(s, yes: bool, k: int) -> void:
	if yes:
		s.stats["hits"] += 1
		watch["hits"][k] += 1


func feel(k: int) -> void:
	for tap in D.ITEM_FEEL[k]:
		Prefs.haptic(tap[0])
		if tap[1] > 0:
			await get_tree().create_timer((tap[0] + tap[1]) / 1000.0).timeout


# --- What lies on the road ------------------------------------------------------

func _road(dt: float) -> void:
	_paint_left = maxf(0.0, _paint_left - dt)
	_gold_left = maxf(0.0, _gold_left - dt)
	_bird_left = maxf(0.0, _bird_left - dt)
	for i in n:
		_paint_t[i] = maxf(0.0, _paint_t[i] - dt)
		_gold[i] = maxf(0.0, _gold[i] - dt)
		_bird_t[i] = maxf(0.0, _bird_t[i] - dt)
	for s in ships:
		if s.painting > 0.0:
			_brush(s)
		if s.golden > 0.0:
			_gild(s)
	_fly(dt)
	_tick(dt)


## Wet paint follows its ship, but always leaves a lane on both sides, wide
## enough for any ship. There is one kerb per road point, so two never pinch.
func _brush(s) -> void:
	var most: float = maxf(0.0, track.track_width * 0.5 - KERB_LANE)
	var till: int = s.steps - ceili(34.0 / px)
	while s.paint_to < till:
		s.paint_to += 1
		var i := posmod(s.paint_to, n)
		s.brush = move_toward(s.brush, clampf(_lat_of(s), -most, most), px * 0.45)
		s.brush = clampf(s.brush, -most, most)
		var at: Vector2 = track.get_centerline()[i] + track.get_normals()[i] * s.brush
		if ships.any(func(o): return o != s and o.global_position.distance_to(at) < 46.0):
			continue                               # never under somebody
		_paint[i] = s.brush
		_paint_t[i] = PAINT_LIFE
		_paint_left = PAINT_LIFE


## Is this ship touching wet paint? [the way out of it, how deep], or nothing.
func kerb_at(s) -> Array:
	if _paint_left <= 0.0 or _paint_t[s.idx] <= 0.0:
		return []
	var i: int = s.idx
	var j := (i + 1) % n
	var h := (i - 1 + n) % n
	var slope := 0.0
	if _paint_t[j] > 0.0 and absf(_paint[j] - _paint[i]) < px:
		slope = (_paint[j] - _paint[i]) / px
	elif _paint_t[h] > 0.0 and absf(_paint[i] - _paint[h]) < px:
		slope = (_paint[i] - _paint[h]) / px
	var nr: Vector2 = track.get_normals()[i]
	var tan_v := Vector2(-nr.y, nr.x)
	var along: float = (s.global_position - track.get_centerline()[i]).dot(tan_v)
	var off: float = _lat_of(s) - _paint[i] - slope * along
	var c := 1.0 / sqrt(1.0 + slope * slope)
	var deep: float = SHIP.RADIUS + KERB_HALF - absf(off) * c
	if deep < -1.5:
		return []
	var side := signf(off) if absf(off) > 1.0 else (-1.0 if _paint[i] > 0.0 else 1.0)
	return [(nr - tan_v * slope).normalized() * side, deep]


## The walls beside a ship are gold, and a stretch ahead of it. Anyone there gains.
func _gild(s) -> void:
	for q in range(-3, int(GOLD_LONG / px)):
		_gold[posmod(s.idx + q, n)] = GOLD_LIFE
	_gold_left = GOLD_LIFE


func is_gold(i: int) -> bool:
	return _gold[i] > 0.0


## Where to put a rescued ship down: the middle, or beside wet paint.
func clear_spot(i: int) -> float:
	if _paint_t[i] <= 0.0 or absf(_paint[i]) > 50.0:
		return 0.0
	return (_paint[i] + (55.0 if _paint[i] <= 0.0 else -55.0)) / (track.track_width * 0.5)


## The bird flies on ahead and draws one stroke along the quick way round, with
## a little of its own handwriting in it.
func _fly(dt: float) -> void:
	var line: PackedFloat32Array = track.get_racing_line(48.0)
	var room: float = track.track_width * 0.5 - 40.0
	for b in birds.duplicate():
		var before := int(b["steps"])
		var far: float = (b["steps"] - float(b["by"].steps)) * px
		var v: float = clampf(b["by"].velocity.length() + (BIRD_AHEAD - far) * 3.0, 0.0, 2200.0)
		b["steps"] += v * dt / px
		b["gone"] += v * dt
		for q in range(before, int(b["steps"])):
			var i := posmod(q, n)
			var want: float = clampf(line[i] * 0.8 + sin(b["wave"] + b["gone"] / 260.0) * 18.0, -room, room)
			b["lat"] = move_toward(b["lat"], want, px * 0.30)
			_bird[i] = b["lat"]
			_bird_t[i] = BIRD_LIFE
			_bird_left = BIRD_LIFE
		if b["by"].birding <= 0.0 or b["by"] in done:
			birds.erase(b)
	for s in ships:
		var on: bool = _bird_t[s.idx] > 0.0 and absf(_lat_of(s) - _bird[s.idx]) < BIRD_WIDE and s.spin <= 0.0
		if on and s == you and not s.on_bird:
			Prefs.haptic(6)
		s.on_bird = on


func _tick(dt: float) -> void:
	for t in tags.duplicate():
		var o = t["on"]
		if o in done:
			tags.erase(t)
			continue
		var before := ceili(t["left"])
		t["left"] -= dt
		t["rest"] = maxf(0.0, t["rest"] - dt)
		if ceili(t["left"]) < before and before > 1 and o == you:
			Sfx.play("tick", -10.0, 1.0 + 0.05 * (PASS_TIME - t["left"]))
			Prefs.haptic(10)
		if t["left"] <= 0.0:
			tags.erase(t)
			_spark(o.global_position, D.ITEM_COL[D.PASS], 20)
			var hit: bool = o.strike(t["by"], D.PASS)
			if t["by"] != o:
				_landed(t["by"], hit, D.PASS)


## Two ships touch: whoever carries a countdown hands it over.
func _hand_over(a, b) -> void:
	for t in tags:
		if t["rest"] > 0.0:
			continue
		for pair in [[a, b], [b, a]]:
			if pair[1] == t.get("from"):
				continue                           # never back to whoever sent it
			if t["on"] == pair[0] and not pair[1] in done and not tags.any(func(q): return q["on"] == pair[1]):
				t["on"] = pair[1]
				t["by"] = pair[0]
				t["rest"] = 0.8
				pair[0].boost = minf(pair[0].bmax, pair[0].boost + pair[0].bmax * PASS_GIFT)
				watch["passed"] += 1
				if pair[1] == you:
					_tagged()
				elif pair[0] == you:
					said.emit("now %s has it" % pair[1].label, R.SUN)
					Sfx.play("pass", -9.0, 1.15)
					Prefs.haptic(14)
				break


func _tagged() -> void:
	said.emit("bump someone to pass it on!", D.ITEM_COL[D.PASS])
	Sfx.play("warn", -9.0)
	Prefs.haptic(25)


func tag_on(s) -> Dictionary:
	for t in tags:
		if t["on"] == s:
			return t
	return {}


func _lat_of(s) -> float:
	return (s.global_position - track.get_centerline()[s.idx]).dot(track.get_normals()[s.idx])


func _bolts(dt: float) -> void:
	var pts: PackedVector2Array = track.get_centerline()
	var nr: PackedVector2Array = track.get_normals()
	for b in bolts.duplicate():
		b["life"] -= dt
		b["steps"] += b["v"] * dt / px
		var t = b["to"]
		if t != null and is_instance_valid(t):
			var to_go := fposmod((float(t.idx) - b["steps"]) * b["way"], float(n)) * px
			if to_go < 900.0:
				b["lat"] = move_toward(b["lat"], _lat_of(t), BOLT_SWERVE * dt)
				if t.warned <= 0.0 and t == you and t.safe <= 0.0:
					Sfx.play("warn", -9.0)
				t.warned = 0.25
		var i := posmod(int(b["steps"]), n)
		var fr: float = b["steps"] - floorf(b["steps"])
		b["pos"] = pts[i].lerp(pts[(i + 1) % n], fr) + nr[i] * b["lat"]
		var gone: bool = b["life"] <= 0.0
		for s in ships:
			if s != b["by"] and not gone and s.global_position.distance_to(b["pos"]) < 34.0 and s.spin <= 0.0 and s.rest <= 0.0:
				gone = true
				_landed(b["by"], s.strike(b["by"]), D.BOLT)
				_spark(b["pos"], D.ITEM_COL[D.BOLT], 18)
		if gone:
			bolts.erase(b)


func _draft() -> void:
	for s in ships:
		s.caught = false
		s.towing = false
	for o in ships:
		if o.tow <= 0.0 or o.spin > 0.0 or o in done:
			continue
		var f2 := Vector2.from_angle(o.heading)
		for s in ships:
			if s == o or s.safe > 0.0 or s in done:
				continue
			var e: Vector2 = o.global_position - s.global_position
			var back := e.dot(f2)
			if back > 20.0 and back < TOW_LONG and absf(e.dot(f2.orthogonal())) < TOW_WIDE:
				s.caught = true
				o.towing = true
	for s in ships:
		s.drafting = false
		if s.spin > 0.0 or s.caught:
			continue
		var f := Vector2.from_angle(s.heading)
		for o in ships:
			if o == s:
				continue
			var d: Vector2 = o.global_position - s.global_position
			var along := d.dot(f)
			if along > 44.0 and along < DRAFT_LONG and absf(d.dot(f.orthogonal())) < 34.0 and absf(wrapf(o.heading - s.heading, -PI, PI)) < 0.6:
				s.drafting = true
				break


func _places() -> void:
	for s in ships:
		if not s in done and s.steps >= laps * n:
			done.append(s)
			s.set_meta("time", clock)
			if s == you:
				_finish()
	var now := standings()
	if now[0].id != watch["leader"]:
		watch["leads"] += 1
		watch["leader"] = now[0].id
	for i in now.size():
		if _order[i] != now[i]:
			watch["swaps"] += 1
	_order = now
	var p := place(you)
	if p != _place:
		if _place > 0 and clock > 1.0 and not ended:
			if p < _place:
				Sfx.play("overtake", -12.0)
				watch["passes"] += 1
			place_changed.emit(p, _place)
		_place = p
	lap_changed.emit(clampi(int(floorf(float(you.steps) / n)) + 1, 1, laps))


func _finish() -> void:
	ended = true
	var p := done.find(you) + 1
	Sfx.play("finish" if p == 1 else "lap", -4.0)
	Prefs.haptic(40)
	if you.driver == null:                        # let your ship roll on by itself
		_drive(you, D.CAST[2], D.LEVELS[D.GENTLE], 1.0, String(Game.current_map()["name"]))
	over.emit({"place": p, "time": clock})


# --- What people see, hear and feel ----------------------------------------------

const DID := {        # said to whoever it lands on, and by whoever sent it
	D.BOLT: ["%s zapped you", "you zapped %s"],
	D.INSIDE: ["%s turns your ring inside out: off the walls!", "you turned %s inside out"],
	D.BORROW: ["%s borrowed your grip", "you borrowed grip from %s"],
	D.PASS: ["time is up", "time is up for %s"],
}

func _on_hurt(s, by, blocked: bool, what: int) -> void:
	if not blocked and place(s) == 1:
		watch["lead_hit"] += 1
	var spun := what in [D.BOLT, D.PASS]
	if s == you:
		Sfx.play("block" if blocked else ("zap" if spun else "warn"), -5.0)
		Prefs.haptic(20 if blocked else (45 if spun else 25))
		shake(3.0 if blocked else (11.0 if spun else 4.0))
		said.emit("blocked!" if blocked else (DID[what][0] % by.label if "%s" in DID[what][0] else DID[what][0]),
			D.ITEM_COL[D.SHIELD] if blocked else R.CREAM)
	elif by == you:
		if blocked or spun:
			Sfx.play("block" if blocked else "zap", -11.0)
		said.emit("%s blocked it" % s.label if blocked else DID[what][1] % s.label, R.CREAM if blocked else R.SUN)


func _on_wall(s, hard: float) -> void:
	_spark(s.global_position, R.CRASH, int(8 + 14 * hard))
	if s == you:
		Sfx.crash(hard)
		shake(hard * 9.0)


func shake(much: float) -> void:
	if not R.calm():
		_shake = maxf(_shake, much)


func _camera(dt: float) -> void:
	var fr := clampf(you.velocity.length() / you.top(), 0.0, 1.0)
	var look := Vector2.ZERO if R.calm() else Vector2.from_angle(you.heading) * 70.0 * fr
	cam.global_position = you.global_position + look
	var z := lerpf(1.0, 0.82 if not R.calm() else 0.9, fr)
	cam.zoom = cam.zoom.lerp(Vector2(z, z), 3.0 * dt)
	_shake = maxf(0.0, _shake - _shake * 9.0 * dt - dt)
	cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake if _shake > 0.05 else Vector2.ZERO
	if going:
		Sfx.engine_update(fr)
		Sfx.grip_update(you.gripping and not ended, you.grip)


var _sparks: Array = []

func _spark(at: Vector2, col: Color, many: int) -> void:
	for i in many:
		_sparks.append([at, Vector2.from_angle(randf() * TAU) * randf_range(60, 340), col, 0.4])


func _process(dt: float) -> void:
	for s in _sparks:
		s[0] += s[1] * dt
		s[1] *= 1.0 - 4.0 * dt
		s[3] -= dt
	_sparks = _sparks.filter(func(s): return s[3] > 0.0)


func _draw() -> void:
	# Drawn above the road, below the ships (they are later children).
	pass


## The layer that draws boxes, power-ups at work and labels; made by hud.gd so it
## can sit above the road and below the menus.
func paint(ci: CanvasItem) -> void:
	var still := R.calm()
	_eye = cam.get_screen_center_position()
	_sight = get_viewport().get_visible_rect().size.length() * 0.5 / cam.zoom.x + 90.0
	_draw_gold(ci, still)
	_draw_paint(ci)
	_draw_bird_line(ci, still)
	for row in rows:
		for p in row:
			var at: Vector2 = p["pos"]
			if not _seen(at):
				continue
			if p["back"] > 0.0:
				ci.draw_arc(at, 22.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - p["back"] / PAD_BACK), 24, Color(R.CREAM, 0.35), 3.0, true)
				continue
			D.draw_box(ci, at, 27.0, 0.4 if still else _clock * 1.1 + p["lat"])
	for b in bolts:
		var dir := Vector2.from_angle((b["pos"] as Vector2).angle_to_point(b["to"].global_position) if b["to"] != null else 0.0)
		ci.draw_circle(b["pos"], 17.0, Color(D.ITEM_COL[D.BOLT], 0.35))
		ci.draw_line(b["pos"] - dir * 46.0, b["pos"], D.ITEM_COL[D.BOLT], 6.0, true)
		D.draw_item(ci, D.BOLT, b["pos"], 15.0, R.CREAM)
	for s in ships:
		if _seen(s.global_position):
			_draw_around(ci, s, still)
	_draw_aim(ci, still)
	for s in _sparks:
		ci.draw_circle(s[0], 3.2, Color(s[2], clampf(s[3] * 2.5, 0, 1)))


## Who the power-up in your hand would land on now, or null.
func aim():
	return _target(you, you.item) if you.item in AIMED and not you in done else null


## Four corners around that ship, in the colour of the power-up.
func _draw_aim(ci: CanvasItem, still: bool) -> void:
	var to = aim()
	if to == null or not _seen(to.global_position):
		return
	var r := 52.0 if still else 52.0 + 4.0 * sin(_clock * 7.0)
	for k in 4:
		var way := Vector2.from_angle(PI * 0.25 + k * PI * 0.5)
		var at: Vector2 = to.global_position + way * r * 1.25
		var arms := PackedVector2Array([at - Vector2(signf(way.x) * 24.0, 0), at, at - Vector2(0, signf(way.y) * 24.0)])
		ci.draw_polyline(arms, R.NIGHT, 13.0, true)
		ci.draw_polyline(arms, D.ITEM_COL[you.item].lerp(R.CREAM, 0.25), 7.0, true)


## Where power-ups lie on the road now, one place for each row that has any.
func waiting_boxes() -> Array:
	var out: Array = []
	for row in rows:
		if row.any(func(p): return p["back"] <= 0.0):
			out.append(track.get_centerline()[int(row[0]["idx"])])
	return out


## Only what is on the screen, or nearly, gets drawn.
func _seen(at: Vector2) -> bool:
	return at.distance_squared_to(_eye) < _sight * _sight


func _edge(i: int, side: float) -> Vector2:
	return track.get_centerline()[i] + track.get_normals()[i] * side


## Unbroken stretches of something on the road, as lists of road points.
func _runs(left: PackedFloat32Array, lat: PackedFloat32Array, any: float) -> Array:
	var out: Array = []
	if any <= 0.0:
		return out
	var start := 0                         # begin where nothing lies, so no stretch is cut by the line
	while start < n and left[start] > 0.0:
		start += 1
	var run: Array = []
	for k in n:
		var i := (start + k) % n
		if left[i] > 0.0 and _seen(_edge(i, lat[i])) and (run.is_empty() or absf(lat[i] - lat[run[-1]]) <= px):
			run.append(i)
			continue
		if run.size() > 1:
			out.append(run)
		run = [i] if left[i] > 0.0 and _seen(_edge(i, lat[i])) else []
	if run.size() > 1:
		out.append(run)
	return out


## Gold on both walls, with studs so it is more than a colour.
func _draw_gold(ci: CanvasItem, still: bool) -> void:
	if _gold_left <= 0.0:
		return
	var hw: float = track.track_width * 0.5
	var col: Color = D.ITEM_COL[D.GOLD]
	for i in n:
		var j := (i + 1) % n
		if _gold[i] <= 0.0 or _gold[j] <= 0.0 or not _seen(track.get_centerline()[i]):
			continue
		var w := 15.0 * clampf(_gold[i] / GOLD_LIFE * 1.6, 0.25, 1.0)
		for side in [-1.0, 1.0]:
			ci.draw_line(_edge(i, side * (hw + 2.0)), _edge(j, side * (hw + 2.0)), Color("d99a1f"), w + 6.0)
			ci.draw_line(_edge(i, side * hw), _edge(j, side * hw), col, w)
			if i % 3 == 0:
				var c := _edge(i, side * hw)
				var r := 9.0 if still else 9.0 + 3.0 * sin(_clock * 3.0 - i * 0.5)
				var t: Vector2 = track.get_normals()[i]
				var u := t.orthogonal()
				ci.draw_colored_polygon(PackedVector2Array([c + t * r * 1.5, c + u * r * 0.7, c - t * r * 1.5, c - u * r * 0.7]), R.CREAM)


## The wet kerb: orange and cream, striped like every kerb on the road, with a dark edge.
func _draw_paint(ci: CanvasItem) -> void:
	for run in _runs(_paint_t, _paint, _paint_left):
		var pts := PackedVector2Array()
		for i in run:
			pts.append(_edge(i, _paint[i]))
		ci.draw_polyline(pts, R.NIGHT, KERB_HALF * 2.0 + 8.0, true)
		for k in run.size() - 1:
			var i: int = run[k]
			var w := (KERB_HALF * 2.0 + 1.0) * clampf(_paint_t[i] / 0.8, 0.2, 1.0)
			ci.draw_line(pts[k], pts[k + 1], D.ITEM_COL[D.PAINT] if i % 2 == 0 else R.CREAM, w)


## The bird's line: a soft lane as wide as it helps, and the stroke in it.
func _draw_bird_line(ci: CanvasItem, still: bool) -> void:
	for run in _runs(_bird_t, _bird, _bird_left):
		var pts := PackedVector2Array()
		var lane := PackedColorArray()
		var ink := PackedColorArray()
		for i in run:
			var fade := clampf(_bird_t[i], 0.0, 1.0)
			pts.append(_edge(i, _bird[i]))
			lane.append(Color(R.CREAM, 0.16 * fade))
			ink.append(Color(R.CREAM, 0.95 * fade))
		ci.draw_polyline_colors(pts, lane, BIRD_WIDE * 2.0)
		ci.draw_polyline_colors(pts, ink, 6.0, true)
	for b in birds:
		var i := posmod(int(b["steps"]), n)
		var fr: float = b["steps"] - floorf(b["steps"])
		var at := _edge(i, b["lat"]).lerp(_edge((i + 1) % n, b["lat"]), fr)
		var way := 1.0 if (_edge((i + 1) % n, 0.0) - _edge(i, 0.0)).x >= 0.0 else -1.0
		at += Vector2(way * 26.0, -14.0 + (0.0 if still else 5.0 * sin(_clock * 9.0)))
		ci.draw_circle(at, 34.0, Color(R.NIGHT, 0.55))
		D.draw_bird(ci, at, 40.0, R.CREAM, way)


func _draw_around(ci: CanvasItem, s, still: bool) -> void:
	var here: Vector2 = s.global_position
	var f := Vector2.from_angle(s.heading)
	if s.drafting and not still:
		for side in [-1.0, 1.0]:
			for k in 3:
				var a: Vector2 = here + f.orthogonal() * side * (30.0 + 5.0 * k) + f * (22.0 - fmod(_clock * 260.0 + k * 26.0, 78.0))
				ci.draw_line(a, a - f * 24.0, Color(R.CREAM, 0.5), 2.5, true)
	if s.tow > 0.0 and not s in done:             # waves rolling backwards, as wide as they reach
		var col: Color = D.ITEM_COL[D.UNDERTOW]
		for k in 5:
			var along := 40.0 + (k * 58.0 if still else fposmod(k * 58.0 + _clock * 120.0, 290.0))
			var w := PackedVector2Array()
			for e in 9:
				var x := (e / 4.0 - 1.0) * TOW_WIDE
				w.append(here - f * (along - 16.0 * (1.0 - pow(e / 4.0 - 1.0, 2.0))) + f.orthogonal() * x)
			ci.draw_polyline(w, Color(col, 0.9 * clampf((TOW_LONG - along) / 90.0, 0.0, 1.0) * minf(1.0, s.tow)), 6.0, true)
	if s.magnet > 0.0:
		var side2: float = s.wall_side()
		var nr: Vector2 = track.get_normals()[s.idx] * side2
		var deep: float = track.track_width * 0.5 - _lat_of(s) * side2
		var red: Color = D.ITEM_COL[D.MAGNET]
		var held := PackedVector2Array()           # the stretch of wall that holds it
		for k in range(-4, 6):
			held.append(_edge(posmod(s.idx + k, n), side2 * (track.track_width * 0.5 + 4.0)))
		ci.draw_polyline(held, red, 16.0, true)
		ci.draw_polyline(held, R.CREAM, 4.0, true)
		if deep > 48.0:
			for k in [-1.0, 0.0, 1.0]:
				var a2: Vector2 = here + f * k * 15.0 + nr * 28.0
				ci.draw_dashed_line(a2, a2 + nr * (deep - 34.0), red, 5.0, 9.0)
		var turn := (-nr).angle() - PI * 0.5       # a horseshoe on its back, open to the wall
		ci.draw_set_transform(here - nr * 46.0, turn + PI, Vector2.ONE)
		D.draw_item(ci, D.MAGNET, Vector2.ZERO, 19.0, red)
		ci.draw_set_transform(Vector2.ZERO)
	if s.painting > 0.0:                           # the brush, from the ship to its kerb
		var tail: Vector2 = here - f * 24.0
		var bi: int = posmod(s.paint_to, n)
		ci.draw_line(tail, _edge(bi, s.brush), Color(D.ITEM_COL[D.PAINT], 0.9), 7.0, true)
	if s.more > 0.0 and s.lent_by != null and s.lent_by.less > 0.0:
		var from: Vector2 = s.lent_by.global_position
		if from.distance_to(here) < 1100.0:        # pieces of ring on their way over
			var col2: Color = D.ITEM_COL[D.BORROW]
			var bow := (here - from).orthogonal() * 0.14
			var old := from
			for k in range(1, 13):
				var q := k / 12.0
				var at := from.lerp(here, q) + bow * sin(q * PI)
				ci.draw_line(old, at, Color(col2, 0.45), 3.0, true)
				old = at
			for k in 4:
				var q2 := (k + 0.5) / 4.0 if still else fposmod(k / 4.0 + _clock * 0.7, 1.0)
				var at2 := from.lerp(here, q2) + bow * sin(q2 * PI)
				ci.draw_arc(at2, 9.0, (here - from).angle() - 1.2, (here - from).angle() + 1.2, 10, col2, 5.0, true)
	if s.rest > 0.0 and s.spin <= 0.0 and s.inside <= 0.0 and s.inside_in <= 0.0:     # its breather, running out
		ci.draw_arc(here, 30.0, -PI * 0.5, -PI * 0.5 + TAU * s.rest / SHIP.BREATHER, 32, Color(R.CREAM, 0.7), 3.0, true)
	if s.caught:
		ci.draw_arc(here, 32.0, 0, TAU, 32, D.ITEM_COL[D.UNDERTOW], 4.0, true)
	var up := Vector2(0, -46).rotated(cam.global_rotation)
	var tag := tag_on(s)
	if not tag.is_empty():
		_draw_tag(ci, here + up * 1.25, tag["left"], 25.0 if s == you else 20.0)
		up += Vector2(44, 6)
	if s == you:
		if s.warned > 0.0:
			ci.draw_arc(here, 48.0, 0, TAU, 40, D.ITEM_COL[D.BOLT], 5.0, true)
		return
	if s.inside_in > 0.0 or s.inside > 0.0:        # why this ship keeps off the walls
		_badge(ci, here + up, D.INSIDE)
	elif s.item != D.NONE:                         # you can see what a rival is about to do
		_badge(ci, here + up, s.item)
	elif s.drawing > 0.0:
		D.draw_box(ci, here + up, 12.0, 0.4 if still else _clock * 4.0)
	if s.oops > 0.0:
		ci.draw_string(R.serif(true), here + Vector2(24, -24), "oops", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(R.CREAM, minf(1.0, s.oops * 2.0)))


func _badge(ci: CanvasItem, at: Vector2, kind: int) -> void:
	ci.draw_circle(at, 15.0, D.ITEM_COL[kind], true, -1.0, true)
	D.draw_item(ci, kind, at, 9.0, R.on(D.ITEM_COL[kind]))


## The countdown: a number and a ring that empties, big enough to read at speed.
func _draw_tag(ci: CanvasItem, at: Vector2, left: float, r: float) -> void:
	ci.draw_circle(at, r, D.ITEM_COL[D.PASS], true, -1.0, true)
	ci.draw_arc(at, r + 4.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(left / PASS_TIME, 0, 1), 32, R.CREAM, 5.0, true)
	var fs := int(r * 1.5)
	ci.draw_string(R.serif(true), at + Vector2(-r, fs * 0.36), str(maxi(1, ceili(left))), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, R.NIGHT)
