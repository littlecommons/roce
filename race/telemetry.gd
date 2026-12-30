extends RefCounted
## Player driving telemetry recorder (v2 — manual export, best-3 laps per map).
##
## Records the player's actual driving — frame by frame — so their real line,
## speed profile and grip usage can be analysed instead of guessed at. It keeps
## the fastest THREE laps for each CLASS + TRACK, PERSISTED to user:// so they
## accumulate across laps and sessions (play as many laps as you like, on your
## phone, and only your best three per class+track are kept — up to
## 5 classes x 8 tracks x 3 = 120 laps). Every class rewards a different line,
## so they're stored separately.
##
## The static export_all() gathers every stored set into ONE CSV at
## user://apex_lap_data.csv — the file you pull from your phone's Files app
## (iOS file sharing is enabled) and hand over. It's wired to the main menu's
## "Export lap data" button (and the pause menu's "Export laps").
##
## Usage (from the race director):
##   _telem = preload("res://race/telemetry.gd").new()
##   _telem.start(track, map_name, class_name)  # once, after the track exists
##   _telem.tick(player, race_time, delta)      # every active physics frame
## Export (anywhere, no instance needed):
##   var res := preload("res://race/telemetry.gd").export_all()

const DATA_DIR := "user://telemetry/"
const EXPORT_PATH := "user://apex_lap_data.csv"   # single combined file for sharing
const SCHEMA := 1               # bump to invalidate laps recorded by older builds
const KEEP := 3                 # best N laps kept per class+track
const DOWNSAMPLE := 3           # store every Nth frame (~20 Hz) to keep files small
const COLS := ["t", "x", "y", "idx", "s", "lat", "fac", "heading", "spd", "kmh",
	"boost", "boost_frac", "grip", "gripping", "grip_lock", "green", "red", "braking"]

var _track
var _pts: PackedVector2Array
var _normals: PackedVector2Array
var _facs: PackedFloat32Array
var _n := 0
var _hw := 100.0
var _clen := 0.0
var _map := ""
var _ship := ""
var _who := "you"                # "you" (player) or "ai" — kept in separate sets

var _idx := 0
var _prev_s := 0.0
var _lap_start := -1.0
var _prev_pos := Vector2.ZERO
var _has_prev := false
var _frame := 0

var _cur: Array = []             # samples (each an Array of floats in COLS order)
var _cur_dist := 0.0
var _lap_start_crashes := 0
var _player_crashes := 0

var _best: Array = []            # up to KEEP lap dicts, sorted fastest-first
var _started := false

# THIS session's fastest lap trace — feeds the in-game speed-trace charts
# (pause TRACE tab + results), independent of the persisted best-3.
var _sess_best := INF
var _sess_trace: Array = []      # [{x: track progress 0..1, y: km/h}]


func start(track, map_name: String, ship_name: String, who: String = "you") -> void:
	_track = track
	_pts = track.get_centerline()
	_normals = track.get_normals()
	_facs = track.get_speed_factors()
	_n = _pts.size()
	_hw = track.track_width * 0.5
	_clen = 0.0
	for i in _n:
		_clen += _pts[i].distance_to(_pts[(i + 1) % _n])
	_map = map_name
	_ship = ship_name
	_who = who
	_load()
	_started = true


func _path(ext: String) -> String:
	var safe := (_map + "_" + _ship + "_" + _who).to_lower().replace(" ", "_")
	return DATA_DIR + safe + "." + ext


## Call once per active physics frame while the player is actually driving.
func tick(player, race_time: float, delta: float) -> void:
	if not _started or _n == 0:
		return
	_frame += 1
	var pos: Vector2 = player.global_position
	# Windowed nearest-point search around the last index — cheap even with one
	# recorder per racer, and it only advances around the loop.
	var best := _idx
	var best_d := INF
	for k in range(-4, 30):
		var j := (_idx + k + _n) % _n
		var d := pos.distance_squared_to(_pts[j])
		if d < best_d:
			best_d = d
			best = j
	_idx = best
	_player_crashes = player.crashes

	if _has_prev:
		_cur_dist += pos.distance_to(_prev_pos)
	_prev_pos = pos
	_has_prev = true

	# Lap segmentation with sub-frame interpolation of the line crossing, so the
	# stored lap times match the game's precise (non-grid-snapped) times.
	var s := float(_idx) / float(_n)
	if _prev_s > 0.7 and s < 0.3:
		var before := 1.0 - _prev_s
		var frac := before / maxf(before + s, 0.00001)
		var cross_time := race_time - (1.0 - frac) * delta
		if _lap_start >= 0.0 and _cur.size() > 2:
			_finalise_lap(cross_time - _lap_start)
		_lap_start = cross_time
		_cur = []
		_cur_dist = 0.0
		_lap_start_crashes = player.crashes
	_prev_s = s

	if _lap_start < 0.0:
		return
	if _frame % DOWNSAMPLE != 0:
		return

	var dev: float = (pos - _pts[_idx]).dot(_normals[_idx])
	var spd: float = player.velocity.length()
	var green := 0
	var red := 0
	for c in player._contacts:
		if c.get("green", false):
			green += 1
		else:
			red += 1
	_cur.append([
		race_time - _lap_start, pos.x, pos.y, float(_idx), s, dev / _hw,
		_facs[_idx], player.heading, spd, float(Game.kmh(spd)),
		player.boost, player.boost / maxf(player.max_boost, 1.0),
		player.grip, 1.0 if player.is_gripping else 0.0, player.grip_lock,
		float(green), float(red), 1.0 if Input.is_action_pressed("brake") else 0.0,
	])


## Throw away only the lap currently being recorded (for a flying restart).
## Session/PB traces remain intact; the next start-line crossing arms a new lap.
func discard_current_lap(player) -> void:
	if not _started or _n == 0:
		return
	_idx = _track.nearest_index(player.global_position)
	_prev_s = float(_idx) / float(_n)
	_prev_pos = player.global_position
	_has_prev = true
	_lap_start = -1.0
	_cur.clear()
	_cur_dist = 0.0
	_lap_start_crashes = player.crashes


func _finalise_lap(lap_time: float) -> void:
	if lap_time <= 1.0 or _cur.is_empty():
		return
	var grip_frames := 0
	var spd_sum := 0.0
	var boost_sum := 0.0
	var col_grip := COLS.find("gripping")
	var col_spd := COLS.find("spd")
	var col_bf := COLS.find("boost_frac")
	for smp in _cur:
		grip_frames += int(smp[col_grip])
		spd_sum += float(smp[col_spd])
		boost_sum += float(smp[col_bf])
	var cnt: int = maxi(1, _cur.size())
	var lap := {
		"time": lap_time,
		"dist": _cur_dist,
		"overhead_pct": (_cur_dist / maxf(_clen, 1.0) - 1.0) * 100.0,
		"avg_spd": spd_sum / cnt,
		"avg_boost_frac": boost_sum / cnt,
		"grip_pct": 100.0 * grip_frames / cnt,
		"crashes": maxi(0, _player_crashes - _lap_start_crashes),
		"samples": _cur.duplicate(true),
	}
	_best.append(lap)
	_best.sort_custom(func(a, b): return float(a["time"]) < float(b["time"]))
	if _best.size() > KEEP:
		_best.resize(KEEP)
	if lap_time < _sess_best:
		_sess_best = lap_time
		_sess_trace = []
		var col_s := COLS.find("s")
		var col_kmh := COLS.find("kmh")
		for smp in _cur:
			_sess_trace.append({"x": float(smp[col_s]), "y": float(smp[col_kmh])})
	_save()


func best_lap() -> float:
	return float(_best[0]["time"]) if not _best.is_empty() else INF

func lap_count() -> int:
	return _best.size()

## Speed-by-track-position of this session's fastest lap ([{x: 0..1, y: km/h}]).
func session_trace() -> Array:
	return _sess_trace

func session_trace_time() -> float:
	return _sess_best

## Speed trace of the lap IN PROGRESS — partial, grows every frame. Feeds
## the TRACE tab before anyone has completed a lap (it used to sit empty
## until the race was over, which read as broken).
func live_trace() -> Array:
	var out: Array = []
	var col_s := COLS.find("s")
	var col_kmh := COLS.find("kmh")
	for smp in _cur:
		out.append({"x": float(smp[col_s]), "y": float(smp[col_kmh])})
	return out


## Speed trace of the fastest PERSISTED lap for this class+track (best ever).
func pb_trace() -> Array:
	if _best.is_empty():
		return []
	var out: Array = []
	var col_s := COLS.find("s")
	var col_kmh := COLS.find("kmh")
	for smp in _best[0]["samples"]:
		out.append({"x": float(smp[col_s]), "y": float(smp[col_kmh])})
	return out

func pb_trace_time() -> float:
	return float(_best[0]["time"]) if not _best.is_empty() else INF


# --- Persistence (user://, so it survives restarts and works on device) -------

func _save() -> void:
	DirAccess.make_dir_recursive_absolute(DATA_DIR)
	var f := FileAccess.open(_path("dat"), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"schema": SCHEMA, "map": _map, "ship": _ship, "who": _who,
		"clen": _clen, "hw": _hw, "best": _best,
	}))
	f.close()

func _load() -> void:
	_best = []
	var p := _path("dat")
	if not FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	# Only honour laps recorded by the current build (fresh start on schema bump).
	if typeof(data) == TYPE_DICTIONARY and int(data.get("schema", 0)) == SCHEMA \
			and data.has("best"):
		_best = data["best"]
		_best.sort_custom(func(a, b): return float(a["time"]) < float(b["time"]))


## Load the fastest PERSISTED lap's speed trace for map+ship+who straight
## from disk — for the out-of-race data screens. {} when nothing is stored.
static func load_best_trace(map_name: String, ship_name: String,
		who: String = "you") -> Dictionary:
	var safe := (map_name + "_" + ship_name + "_" + who).to_lower().replace(" ", "_")
	var p := DATA_DIR + safe + ".dat"
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY or int(data.get("schema", 0)) != SCHEMA \
			or (data.get("best", []) as Array).is_empty():
		return {}
	var best0: Dictionary = data["best"][0]
	var col_s := COLS.find("s")
	var col_kmh := COLS.find("kmh")
	var pts: Array = []
	for smp in best0["samples"]:
		pts.append({"x": float(smp[col_s]), "y": float(smp[col_kmh])})
	return {"time": float(best0["time"]), "pts": pts}


# --- Manual export (static: gathers every saved class × track) ----------------

## Combine every stored best-lap set (all 5 classes × 8 tracks, up to 3 laps
## each = 120 laps) into ONE CSV at user://apex_lap_data.csv — the file you pull
## from your phone's Files app and hand over here. Returns {path, laps, sets}.
static func export_all() -> Dictionary:
	var sets: Array = []          # one dict per class+track file
	var dir := DirAccess.open(DATA_DIR)
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if not dir.current_is_dir() and fn.ends_with(".dat"):
				var f := FileAccess.open(DATA_DIR + fn, FileAccess.READ)
				if f != null:
					var d = JSON.parse_string(f.get_as_text())
					f.close()
					if typeof(d) == TYPE_DICTIONARY and int(d.get("schema", 0)) == SCHEMA \
							and not (d.get("best", []) as Array).is_empty():
						sets.append(d)
			fn = dir.get_next()
		dir.list_dir_end()

	var lines: Array = ["# APEX driving telemetry — combined export"]
	lines.append("# schema=%d  sampled at ~%d Hz  sets=%d" % [
		SCHEMA, int(60.0 / DOWNSAMPLE), sets.size()])
	lines.append("# --- lap summary ---")
	lines.append("# who,map,class,rank,time,dist_px,overhead_pct,avg_spd_px,avg_boost_frac,grip_pct,crashes")
	var total := 0
	for d in sets:
		var best: Array = d["best"]
		for i in best.size():
			var L: Dictionary = best[i]
			total += 1
			lines.append("# %s,%s,%s,%d,%.3f,%.0f,%.1f,%.0f,%.3f,%.1f,%d" % [
				d.get("who", "you"), d["map"], d["ship"], i + 1, float(L["time"]),
				float(L["dist"]), float(L["overhead_pct"]), float(L["avg_spd"]),
				float(L["avg_boost_frac"]), float(L["grip_pct"]), int(L["crashes"])])
	lines.append("# --- samples (rank 1 = fastest of that who+class+track) ---")
	lines.append("who,map,class,rank,lap_time," + ",".join(COLS))
	for d in sets:
		var best2: Array = d["best"]
		for i in best2.size():
			var L: Dictionary = best2[i]
			var head := "%s,%s,%s,%d,%.3f," % [
				d.get("who", "you"), d["map"], d["ship"], i + 1, float(L["time"])]
			for smp in L["samples"]:
				var parts: Array = []
				for v in smp:
					parts.append(str(snappedf(float(v), 0.0001)))
				lines.append(head + ",".join(parts))
	var text := "\n".join(lines) + "\n"

	var out := FileAccess.open(EXPORT_PATH, FileAccess.WRITE)
	if out != null:
		out.store_string(text)
		out.close()
	var abs_path := ProjectSettings.globalize_path(EXPORT_PATH)
	print("Telemetry exported: %s  (%d laps across %d class/track sets)" % [
		abs_path, total, sets.size()])
	return {"path": EXPORT_PATH, "abs": abs_path, "laps": total, "sets": sets.size()}
