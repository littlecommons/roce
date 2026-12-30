class_name QualiSim
extends RefCounted
## Headless qualifying simulator + shared racing-line solver.
##
## WHY THIS EXISTS. The old grid was seeded by a formula (char_pace * comp *
## form * 0.74) that had nothing to do with how the pilots actually drive, so
## qualifying never predicted the race. This runs each AI's quali laps FOR
## REAL: the same decision model as ai/pilot.gd (same driver skill/aggression/
## consistency, same event form, same ship envelope, same difficulty scale,
## same lines and hands on levels 11-15) stepped at 60 Hz through a corridor
## approximation of the actual track. Grid order and gaps therefore carry exactly the signal
## the race will express — a driver on a good day qualifies AND races well.
##
## The corridor model (walls as a hard lat clamp around the centerline) is the
## same approximation the rivals were first tuned with, and stays within a few
## percent of the real game. QUALI_CAL trims any residual
## systematic offset in one place.
##
## It runs a fixed number of laps with no clock, for grids without a live session,
## so nobody goes back to start a lap over here: that only ever buys time on a
## clock. In live sessions ai/quali_judge.gd decides it.
##
## Also home to racing_line(): the curvature-limited shortest path through the
## corridor ("taut string", min radius R_MIN so it is drivable flat-out).
## track.gd caches it for the live pilots and the ideal-line overlay.

const TURN := 3.8
const ACCEL := 1400.0
const BRAKE_FACTOR := 0.25
const WALL_RESTITUTION := 0.45
const WALL_FRICTION := 0.06
const LOCK_T := 3.0
const DT := 1.0 / 60.0
const RADIUS := 18.0       # as the player's
const ZONES := 4

const R_MIN := 520.0        # min flat-out line radius (~ v_top^2 / ACCEL)
const QUALI_CAL := 1.0      # corridor-sim -> real-track calibration factor

# --- Racing line -----------------------------------------------------------

## Session-lifetime cache: the line is pure geometry, so one solve per
## map+margin serves every race, pilot and quali sim (relaxation is ~2M float
## ops — not something to repeat on every scene load on a phone).
static var _line_cache: Dictionary = {}

static func racing_line_cached(cache_key: String, pts: PackedVector2Array,
		normals: PackedVector2Array, hw: float, margin: float) -> PackedFloat32Array:
	if not _line_cache.has(cache_key):
		_line_cache[cache_key] = racing_line(pts, normals, hw, margin)
	return _line_cache[cache_key]

## Curvature-limited shortest path through the corridor, returned as lat
## offsets (px, along +normal) per centerline point. A taut rubber band pass
## (shortest path) alternates with a sagitta clamp so arc radius stays >=
## R_MIN wherever the corridor allows — radii below ~v^2/ACCEL cannot be
## driven flat-out (velocity can only rotate at ACCEL), so the line only
## pins to a wall where the wall itself will do the turning.
static func racing_line(pts: PackedVector2Array, normals: PackedVector2Array,
		hw: float, margin: float, iters: int = 220) -> PackedFloat32Array:
	var n := pts.size()
	var lim := hw - margin
	var xs := PackedFloat32Array()
	var ys := PackedFloat32Array()
	xs.resize(n)
	ys.resize(n)
	for i in n:
		xs[i] = pts[i].x
		ys[i] = pts[i].y
	for it in iters:
		for i in n:
			var a := (i - 1 + n) % n
			var b := (i + 1) % n
			var mx := (xs[a] + xs[b]) * 0.5
			var my := (ys[a] + ys[b]) * 0.5
			var lat := (mx - pts[i].x) * normals[i].x + (my - pts[i].y) * normals[i].y
			lat = clampf(lat, -lim, lim)
			xs[i] = pts[i].x + normals[i].x * lat
			ys[i] = pts[i].y + normals[i].y * lat
		if it % 2 == 1:
			var k := 8
			for i in n:
				var a2 := (i - k + n) % n
				var b2 := (i + k) % n
				var mx2 := (xs[a2] + xs[b2]) * 0.5
				var my2 := (ys[a2] + ys[b2]) * 0.5
				var sx := xs[i] - mx2
				var sy := ys[i] - my2
				var sl := sqrt(sx * sx + sy * sy)
				var cx := xs[b2] - xs[a2]
				var cy := ys[b2] - ys[a2]
				var chord := sqrt(cx * cx + cy * cy)
				var s_max := chord * chord / (8.0 * R_MIN)
				if sl > s_max and sl > 0.000001:
					var f := s_max / sl
					var px := mx2 + sx * f
					var py := my2 + sy * f
					var lat2 := (px - pts[i].x) * normals[i].x + (py - pts[i].y) * normals[i].y
					lat2 = clampf(lat2, -lim, lim)
					xs[i] = pts[i].x + normals[i].x * lat2
					ys[i] = pts[i].y + normals[i].y * lat2
	var lats := PackedFloat32Array()
	lats.resize(n)
	for i in n:
		lats[i] = (xs[i] - pts[i].x) * normals[i].x + (ys[i] - pts[i].y) * normals[i].y
	return lats


# --- Qualifying ------------------------------------------------------------

## Simulate a full AI qualifying session on `map` (a Game.MAPS entry).
## Returns one row per AI driver id 1..7:
##   {id, time (best lap, INF if none), zones: [4 best splits], laps: Array}
## `quick` tries hands this quick instead of the level's.
## Deterministic for a given (event forms, seed) so re-entering the screen
## can't reroll the session.
static func run(map: Dictionary, chars: Array, laps_n: int, seed_base: int, quick := 0.0) -> Array:
	var pts: PackedVector2Array = Game.gen_centerline(map["wp"])
	var n := pts.size()
	var hw := float(map["hw"])
	var normals := PackedVector2Array()
	normals.resize(n)
	var facs := PackedFloat32Array()
	facs.resize(n)
	for i in n:
		var a := pts[(i - 1 + n) % n]
		var b := pts[(i + 1) % n]
		normals[i] = (b - a).normalized().orthogonal()
	for i in n:
		var a2 := pts[(i - 4 + n) % n]
		var b2 := pts[i]
		var c2 := pts[(i + 4) % n]
		facs[i] = clampf(sqrt(_menger(a2, b2, c2) / 650.0), 0.42, 1.0)
	var rline := racing_line_cached("%s|%.0f" % [String(map["name"]), RADIUS + 2.0],
		pts, normals, hw, RADIUS + 2.0)
	var ds := Game.diff_scale()
	var out: Array = []
	for di in Game.DRIVERS.size():
		var did := di + 1
		var drv: Dictionary = Game.DRIVERS[di]
		var ch: Dictionary = Game.char_stats(int(chars[did]))
		var form: float = float(Game.race_forms.get(did, 1.0))
		var plan := PackedFloat32Array()
		if bool(ds.get("plan", false)):
			plan = RacePlans.lat_for(String(map["name"]), String(ch["name"]), n)
		var line_lat := PackedFloat32Array()
		var line_nose := PackedFloat32Array()
		if bool(ds.get("plan", false)):
			line_lat = RaceLines.lat_for(String(map["name"]), String(ch["name"]), n)
			line_nose = RaceLines.nose_for(String(map["name"]), String(ch["name"]), n)
		var on_line := line_lat.size() == n and line_nose.size() == n
		var res := {}
		if on_line:
			res = _run_line(pts, normals, hw, ch, form,
				Hands.seconds_for(String(map["name"]), String(ch["name"]), int(ds["plan_k"]), float(drv["skill"])) \
					if quick <= 0.0 else quick * Hands.fit(String(ch["name"]), float(drv["skill"])),
				laps_n, seed_base + did * 7919, line_lat, line_nose)
		else:
			res = _run_driver(pts, normals, facs, rline, hw, ch,
				drv, ds, form, int(chars[did]), laps_n,
				seed_base + did * 7919, plan, String(map["name"]))
		out.append(res)
	return out


static func _run_driver(pts: PackedVector2Array, normals: PackedVector2Array,
		facs: PackedFloat32Array, rline: PackedFloat32Array, hw: float,
		ch: Dictionary, drv: Dictionary, ds: Dictionary, event_form: float,
		char_idx: int, laps_n: int, rng_seed: int,
		plan: PackedFloat32Array = PackedFloat32Array(), map_name: String = "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var n := pts.size()
	var lim := hw - RADIUS

	# Driver model — mirrors pilot.gd setup() exactly.
	var skill: float = clampf(float(drv["skill"]) * float(ds["quality"])
		* Game.ai_comp(char_idx), 0.0, 1.50)
	var aggr := float(drv["aggr"])
	var mistake_rate: float = float(ds["mistake"]) * (1.6 - float(drv["cons"]))
	var pace: float = minf(1.0, float(ds["pace"]))
	# Levels 11-15: the optimized plan (see pilot.gd _plan_steer).
	var plan_on := plan.size() == n
	if plan_on:
		pace = 1.0
	var hands := Hands.new(Hands.seconds_for(map_name, String(ch["name"]), int(ds["plan_k"]), float(drv["skill"])), rng)
	var armed := true
	var plan_press := false
	var grip_use := clampf(0.35 + 0.65 * skill, 0.0, 1.0)
	var elite := clampf((skill - 0.90) * 4.0, 0.0, 1.0)

	var base := float(ch["base"])
	var bmax := float(ch["bmax"])
	var gain := float(ch["gain"])
	var decay := float(ch["decay"])
	var gmax := float(ch["gmax"])
	var drain := float(ch["drain"])
	var refill := float(ch["refill"])

	# State
	var idx := 3
	var x := pts[3].x
	var y := pts[3].y
	var t0 := (pts[4] - pts[2]).normalized()
	var heading := t0.angle()
	var vx := 0.0
	var vy := 0.0
	var boost := 0.0
	var grip := gmax
	var lock := 0.0
	var seek := 0.0
	var press := false
	var hold_t := 0.0
	var cool := 0.0
	var rel := 0.25
	var form := event_form * (1.0 + rng.randfn(0.0, 0.012))
	var form_t := 0.0
	var mk_t := 0.0
	var mk_steer := 0.0
	var reckless := false
	var wob := rng.randf_range(0.0, TAU)
	var prev_s := float(idx) / float(n)
	var lap_start := -1.0
	var zone := int(prev_s * ZONES) % ZONES
	var zone_start := 0.0
	var laps: Array = []
	var zones: Array = [INF, INF, INF, INF]

	var t := 0.0
	var t_max := (laps_n + 1) * 60.0   # generous safety cap
	var rf_base := lerpf(0.38, 0.10, aggr) * (1.0 - 0.15 * elite)

	while t < t_max and laps.size() < laps_n:
		# nearest windowed
		var best := idx
		var bd := INF
		for k in range(-4, 30):
			var i := (idx + k + n) % n
			var dx := x - pts[i].x
			var dy := y - pts[i].y
			var d := dx * dx + dy * dy
			if d < bd:
				bd = d
				best = i
		idx = best
		var spd := sqrt(vx * vx + vy * vy)

		# form drift + mistakes
		form_t -= DT
		if form_t <= 0.0:
			form_t = rng.randf_range(7.0, 14.0)
			form = clampf(form + rng.randfn(0.0, 0.012),
				event_form - 0.05, event_form + 0.04)
		if mk_t > 0.0:
			mk_t -= DT
			if mk_t <= 0.0:
				mk_steer = 0.0
				reckless = false
		elif rng.randf() < mistake_rate * DT:
			match rng.randi_range(0, 2):
				0:
					mk_t = rng.randf_range(0.3, 0.7)
					mk_steer = rng.randf_range(-0.28, 0.28)
				1:
					mk_t = 1.0
					rel = 0.02
				_:
					mk_t = rng.randf_range(0.5, 1.0)
					reckless = true

		# road ahead
		var fmin := 1.0
		var fat := 0
		for k in 30:
			var f: float = facs[(idx + k) % n]
			if f < fmin:
				fmin = f
				fat = k
		var corner_dist := fat * 26.0
		var f12 := 1.0
		for k in 12:
			f12 = minf(f12, facs[(idx + k) % n])
		var grippable := f12 > 0.55 - 0.13 * elite
		var sharp_close := fmin < 0.60 and corner_dist < 60.0 + spd * 0.35 and elite < 0.99

		var rel_wall := false
		if seek != 0.0:
			var sev := 0.0
			for k in range(4, 18):
				var i2 := (idx + k) % n
				sev += _turn_sign(pts, normals, i2) * (1.0 - facs[i2])
			rel_wall = sev * seek > 0.4 + 0.9 * skill

		if plan_on:
			# plan follower — mirrors pilot.gd _plan_steer()
			var can0 := lock <= 0.0 and grip > 0.08
			var look_s := clampi(int(4.0 + spd * 0.007), 4, 11)
			var look_l := clampi(int(6.0 + spd * 0.016), 6, 14)
			var zc := 0
			var zs := 0.0
			for k in look_l + 1:
				var v: float = plan[(idx + k) % n]
				if absf(v) > lim:
					zc += 1
					zs += signf(v)
			var pside := 1.0 if zs >= 0.0 else -1.0
			plan_press = zc > 0 and can0 and armed
			var pti: int
			var tlat: float
			if plan_press:
				pti = (idx + look_s) % n
				tlat = pside * (lim + 18.0)
			else:
				pti = (idx + look_l) % n
				var cap := lim if (can0 and armed) else lim - 6.0
				tlat = clampf(plan[pti], -cap, cap)
			seek = pside if plan_press else 0.0
			press = plan_press
			var pdes := atan2(pts[pti].y + normals[pti].y * tlat - y,
				pts[pti].x + normals[pti].x * tlat - x)
			hands.day = form
			heading += hands.steer(wrapf(pdes - heading, -PI, PI), DT)
		else:
			var cool_scale := clampf(60.0 / decay, 0.5, 1.0)
			cool = maxf(cool - DT, 0.0)
			if seek != 0.0:
				hold_t += DT
			if seek == 0.0:
				if grippable and not sharp_close and lock <= 0.0 \
						and grip > rf_base + 0.12 and cool <= 0.0:
					seek = _pick_side(pts, normals, facs, idx, x, y, hw, rng)
					press = true
					hold_t = 0.0
					rel = rf_base + rng.randf_range(-0.03, 0.06)
			elif sharp_close or lock > 0.0 or (rel_wall and hold_t >= 0.55):
				seek = 0.0
				press = false
				var glide := 0.30 if rel_wall and lock <= 0.0 else 0.0
				cool = glide + (rng.randf_range(0.15, 0.4) * (1.0 - 0.7 * elite)
					+ (1.0 - grip_use) * rng.randf_range(0.6, 1.8)) * cool_scale
			elif press and grip <= rel:
				press = false
			elif not press and grip >= rel + 0.10 - 0.05 * elite + (1.0 - grip_use) * 0.15:
				press = true
				rel = rf_base + rng.randf_range(-0.03, 0.06)

			# steering target
			var look := clampi(int(6.0 + spd * 0.016), 6, 14)
			if seek != 0.0 and press:
				look = clampi(int(4.0 + spd * 0.007), 4, 11)
			var ti := (idx + look) % n
			var lat := 0.0
			if seek != 0.0:
				if press:
					lat = seek * (hw - RADIUS + 18.0) / hw
				else:
					lat = seek * 0.80
			else:
				wob += DT * 1.3
				lat = rline[ti] / maxf(lim, 0.001) \
					+ sin(wob) * 0.05 * (1.0 - elite)
				lat = clampf(lat, -0.98, 0.98)
			var tx := pts[ti].x + normals[ti].x * (lat * hw)
			var ty := pts[ti].y + normals[ti].y * (lat * hw)
			var desired := atan2(ty - y, tx - x)
			if mk_t > 0.0:
				desired += mk_steer
			var dh := wrapf(desired - heading, -PI, PI)
			heading += clampf(dh, -TURN * DT, TURN * DT)

		# wall-safety reflex
		var dev := (x - pts[idx].x) * normals[idx].x + (y - pts[idx].y) * normals[idx].y
		if absf(dev) > hw - RADIUS - 14.0:
			var tv := (pts[(idx + 1) % n] - pts[(idx - 1 + n) % n]).normalized()
			var ta := tv.angle()
			var ws := signf(dev)
			# Godot normals: +heading offset turns toward -normal (see pilot.gd).
			var toward := -wrapf(heading - ta, -PI, PI) * ws
			var max_in := lerpf(0.10, 0.14, clampf(grip / gmax, 0.0, 1.0))
			if plan_on:
				var can1 := lock <= 0.0 and grip > 0.08
				if not plan_press:
					max_in = 0.0 if (can1 and armed) else -0.10
				if not can1:
					max_in = -0.10
			else:
				if seek != 0.0 and not press:
					max_in = 0.0
				if lock > 0.0 or grip < 0.08 or (seek == 0.0 and grip < 0.25):
					max_in = -0.10
			if reckless:
				max_in = 0.65
			if toward > max_in:
				heading = ta - ws * max_in

		# throttle — elite never lifts (wall catches are green); novices brake.
		# Pace x form capped at 1.0, exactly as in pilot.gd.
		var tgt := (base + boost) * (1.0 if plan_on else minf(1.0, pace * form))
		if not plan_on and elite < 0.99 and fmin < 0.98:
			var margin2 := lerpf(0.90, 1.06, skill)
			var vmax := 650.0 * fmin * fmin * TURN * margin2
			var wall_held := seek != 0.0 and press
			if wall_held and skill > 0.95:
				pass
			elif wall_held:
				vmax *= 1.35
				var brake_dist := (spd * spd - vmax * vmax) / (2.0 * ACCEL)
				if spd > vmax and brake_dist > corner_dist - 40.0 - 30.0 * elite:
					tgt = base * BRAKE_FACTOR
				elif corner_dist < 140.0:
					tgt = minf(tgt, vmax)
			else:
				var brake_dist2 := (spd * spd - vmax * vmax) / (2.0 * ACCEL)
				if spd > vmax and brake_dist2 > corner_dist - 40.0 - 30.0 * elite:
					tgt = base * BRAKE_FACTOR
				elif corner_dist < 140.0:
					tgt = minf(tgt, vmax)
		var fwx := cos(heading)
		var fwy := sin(heading)
		var dvx := fwx * tgt - vx
		var dvy := fwy * tgt - vy
		var dl := sqrt(dvx * dvx + dvy * dvy)
		if dl > 0.0:
			var mv := minf(dl, ACCEL * DT)
			vx += dvx / dl * mv
			vy += dvy / dl * mv
		x += vx * DT
		y += vy * DT

		# corridor collision
		dev = (x - pts[idx].x) * normals[idx].x + (y - pts[idx].y) * normals[idx].y
		var gripping := false
		if absf(dev) >= lim - 0.8:
			var ws2 := signf(dev)
			x -= normals[idx].x * (absf(dev) - lim) * ws2
			y -= normals[idx].y * (absf(dev) - lim) * ws2
			var green := Game.contact_is_green(
				Game.contact_angle(-normals[idx] * ws2, heading), grip)
			var wnx := -ws2 * normals[idx].x
			var wny := -ws2 * normals[idx].y
			var vn := vx * wnx + vy * wny
			if green:
				gripping = true
				if vn < 0.0:
					vx -= wnx * vn
					vy -= wny * vn
			else:
				var vtx := vx - wnx * vn
				var vty := vy - wny * vn
				vx = vtx * (1.0 - WALL_FRICTION) - wnx * vn * WALL_RESTITUTION
				vy = vty * (1.0 - WALL_FRICTION) - wny * vn * WALL_RESTITUTION
				var severity := clampf(absf(vn) / maxf(spd, 1.0), 0.0, 1.0)
				boost *= (1.0 - severity)
				seek = 0.0
				press = false
				armed = false
				cool = rng.randf_range(0.5, 1.2)
		if gripping:
			boost = minf(boost + gain * grip * DT, bmax)
			grip = maxf(grip - drain * DT, 0.0)
			if grip <= 0.0 and lock <= 0.0:
				lock = LOCK_T
		else:
			boost = maxf(boost - decay * DT, 0.0)
			if lock > 0.0:
				lock = maxf(lock - DT, 0.0)
			else:
				grip = minf(grip + refill * (1.3 - 0.6 * grip) * DT, gmax)
		if plan_on:
			if plan_press and grip <= 0.12:
				armed = false
			if not armed and grip >= 0.22:
				armed = true

		# zone + lap timing (sequence-gated, like the race director)
		var s := float(idx) / float(n)
		var zn := int(s * ZONES) % ZONES
		if zn == (zone + 1) % ZONES:
			if lap_start >= 0.0:
				var zt := t - zone_start
				if zt > 0.05 and zt < zones[zone]:
					zones[zone] = zt
			zone = zn
			zone_start = t
		if prev_s > 0.7 and s < 0.3 and (lap_start < 0.0 or t - lap_start > 3.0):   # not a bounce over the line
			if lap_start >= 0.0:
				laps.append((t - lap_start) * QUALI_CAL)
			lap_start = t
		prev_s = s
		t += DT

	var bestlap := INF
	for lt in laps:
		bestlap = minf(bestlap, float(lt))
	return {"time": bestlap, "zones": zones, "laps": laps}


## Qualifying laps for a rival on a recorded line. Same driving as ai/pilot.gd
## (LineSteer), and walls as the game has them: sliding costs no speed.
static func _run_line(pts: PackedVector2Array, normals: PackedVector2Array, hw: float,
		ch: Dictionary, event_form: float, quick: float, laps_n: int, rng_seed: int,
		lat: PackedFloat32Array, nose: PackedFloat32Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var hands := Hands.new(quick, rng)
	var n := pts.size()
	var lim := hw - RADIUS
	var base := float(ch["base"])
	var idx := 3
	var pos := pts[3]
	var heading := Vector2(-normals[3].y, normals[3].x).angle()
	var vel := Vector2.ZERO
	var boost := 0.0
	var grip := float(ch["gmax"])
	var lock := 0.0
	var form := event_form * (1.0 + rng.randfn(0.0, 0.012))
	var form_t := 0.0
	var prev_s := float(idx) / float(n)
	var lap_start := -1.0
	var zone := int(prev_s * ZONES) % ZONES
	var zone_start := 0.0
	var laps: Array = []
	var zones: Array = [INF, INF, INF, INF]
	var t := 0.0
	while t < (laps_n + 1) * 60.0 and laps.size() < laps_n:
		idx = _near(pts, idx, pos)
		form_t -= DT
		if form_t <= 0.0:
			form_t = rng.randf_range(7.0, 14.0)
			form = clampf(form + rng.randfn(0.0, 0.012), event_form - 0.05, event_form + 0.04)
		hands.day = form
		var want := LineSteer.aim(pos, idx, pts, normals, lim, lat, nose, grip, lock, 0.0, hands.care())
		heading += hands.steer(wrapf(want - heading, -PI, PI), DT)
		vel = vel.move_toward(Vector2.from_angle(heading) * (base + boost), ACCEL * DT)
		var step := vel.length() * DT
		var from := pos
		pos += vel * DT
		var k := _near(pts, idx, pos)
		var dev := (pos - pts[k]).dot(normals[k])
		var touch := absf(dev) >= lim - 0.1
		var red := false
		if touch:
			var out_n := normals[k] * signf(dev)
			pos -= out_n * (absf(dev) - lim)
			var way := Vector2(-out_n.y, out_n.x)
			way *= 1.0 if way.dot(vel) >= 0.0 else -1.0
			pos += way * maxf(step - pos.distance_to(from), 0.0)
			red = not Game.contact_is_green(Game.contact_angle(-out_n, heading), grip)
			if red:
				var vn := vel.dot(-out_n)
				boost *= 1.0 - clampf(absf(vn) / maxf(vel.length(), 1.0), 0.0, 1.0)
				vel = (vel + out_n * vn) * (1.0 - WALL_FRICTION) + out_n * vn * WALL_RESTITUTION
			else:
				boost = minf(boost + float(ch["gain"]) * grip * DT, float(ch["bmax"]))
		else:
			boost = maxf(boost - float(ch["decay"]) * DT, 0.0)
		if touch and not red:
			grip = maxf(grip - float(ch["drain"]) * DT, 0.0)
			if grip <= 0.0 and lock <= 0.0:
				lock = LOCK_T
		elif lock > 0.0:
			lock = maxf(lock - DT, 0.0)
		else:
			grip = minf(grip + float(ch["refill"]) * (1.3 - 0.6 * grip) * DT, float(ch["gmax"]))
		t += DT
		var s := float(idx) / float(n)
		var zn := int(s * ZONES) % ZONES
		if zn == (zone + 1) % ZONES:
			if lap_start >= 0.0 and t - zone_start > 0.05:
				zones[zone] = minf(float(zones[zone]), t - zone_start)
			zone = zn
			zone_start = t
		if prev_s > 0.7 and s < 0.3 and (lap_start < 0.0 or t - lap_start > 3.0):   # not a bounce over the line
			if lap_start >= 0.0:
				laps.append((t - lap_start) * QUALI_CAL)
			lap_start = t
		prev_s = s
	var best := INF
	for lt in laps:
		best = minf(best, float(lt))
	return {"time": best, "zones": zones, "laps": laps}


static func _near(pts: PackedVector2Array, idx: int, pos: Vector2) -> int:
	var n := pts.size()
	var best := idx
	var bd := INF
	# A step is half a road point at most. Looking further ahead would let a car that
	# runs wide jump to another part of the road close by (Talon).
	for k in range(-4, 7):
		var i := (idx + k + n) % n
		var d := pos.distance_squared_to(pts[i])
		if d < bd:
			bd = d
			best = i
	return best


static func _menger(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab := a.distance_to(b)
	var bc := b.distance_to(c)
	var ca := c.distance_to(a)
	var area := absf((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) * 0.5
	if area < 0.001:
		return 100000.0
	return ab * bc * ca / (4.0 * area)


static func _turn_sign(pts: PackedVector2Array, normals: PackedVector2Array,
		i: int) -> float:
	var n := pts.size()
	var tv := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
	var ahead := pts[(i + 8) % n]
	var straight := pts[i] + tv * pts[i].distance_to(ahead)
	return signf((ahead - straight).dot(normals[i]))


static func _pick_side(pts: PackedVector2Array, normals: PackedVector2Array,
		facs: PackedFloat32Array, idx: int, x: float, y: float, hw: float,
		rng: RandomNumberGenerator) -> float:
	var n := pts.size()
	var acc := 0.0
	for k in 20:
		var i := (idx + k) % n
		acc += _turn_sign(pts, normals, i) * (1.0 - facs[i])
	var dev := (x - pts[idx].x) * normals[idx].x + (y - pts[idx].y) * normals[idx].y
	if absf(acc) < 1.5 and absf(dev) > hw * 0.15:
		return 1.0 if dev > 0.0 else -1.0
	if absf(acc) > 0.05:
		return -1.0 if acc > 0.0 else 1.0
	return 1.0 if rng.randf() < 0.5 else -1.0
