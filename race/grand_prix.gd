extends Node2D
## Race director. Runs every on-track session: quick races (with optional
## qualifying), time trial, season qualifying and season races. The AI field is
## made of pilots that genuinely play the grip mechanic, each in a randomly
## drawn ship class.
##
## TIMING TIERS (F1-style, extended). Every lap and every zone time is graded:
##   GREEN   your best of this session
##   PURPLE  best of anyone in this session (you or any AI)
##   SILVER  your all-time best on this track
##   GOLD    all-time best on this track by anyone
## Priority: gold > silver > purple > green. Silver+gold persist per map.

const PILOT := preload("res://ai/pilot.gd")
const PLAYER_SCENE := preload("res://player/player.tscn")
const PILOT_SCENE := preload("res://ai/pilot.tscn")
const GHOST := preload("res://race/ghost.gd")
const SCREEN := preload("res://race/race_screen.gd")
const GAPS := preload("res://race/gaps.gd")
const P := preload("res://ui/pieces.gd")
const TELEMETRY := preload("res://race/telemetry.gd")
const CORNERS := preload("res://ui/corners.gd")
const JUDGE := preload("res://ai/quali_judge.gd")

var _telems: Array = []   # [recorder, node] pairs — player AND AI (race/telemetry.gd)

# Multiplayer launch handshake: the host must NOT spawn cars until every
# peer's scene (and its MultiplayerSpawner) exists — spawns that arrive
# before the spawner are lost forever, which is how players went invisible.
var _mp_hold := false                    # gates the countdown on every peer
var _mp_launched := false
var _mp_ready_peers: Dictionary = {}
var _mp_wait_t := 0.0
var _mp_slots: Array = []

var _mode: int = 0
var _laps: int = 5
var _solo: bool = false
var _awarded: bool = false

@onready var player = get_node("../Player")
@onready var track = get_node("../Track")

var racers: Array = []        # per racer: node,name,ship,color,is_player,driver_id,
							  # lap,prev_s,prog,finished,place,best_lap,last_cross,
							  # total,zone,zone_start
var started := false
var finished := false
var countdown := 4.0
var _last_count := 0
var _flash := 0.0
var _finishers := 0
var race_time := 0.0          # seconds since GO (shared clock for all racers)
var _disp_extra := 0.0        # render-time since last physics tick (smooth live clock)
var _p_last_cross := 0.0      # player's last lap-cross time, for the live display clock
var _live_clock_on := false   # true while the on-screen lap clock should be ticking
var _finish_p := Vector2.ZERO  # finish-line point, for exact sub-frame lap timing
var _finish_t := Vector2.RIGHT # finish-line tangent (direction of travel)

# --- Time-based qualifying (live session, grid by best lap) -------------------
var _time_quali := false       # this session is a live time-based quali
var _quali_secs := 0.0         # session length
var _quali_left := 0.0         # countdown
var _quali_over := false       # clock hit 0 — in-progress laps still finishing
var _quali_over_t := 0.0       # safety timeout once the clock is done
var _fly_idx := 0              # centerline index ~5s before the line (flying restart)
var _rng := RandomNumberGenerator.new()
var _p_board_pos := 0          # player's last leaderboard place (for drop notices)

# Records + session pools
const ZONES := 4
const NCP := 32                # timing checkpoints per lap (for live gaps)
var map_name := ""
var _rec_dirty := false
var _start_pos := 1            # player's grid slot (for positions gained)
var _laps_by_class: Dictionary = {}   # class idx -> laps this session (Prefs flush)

# Time-trial session data
var _tt_laps: Array = []       # this session's lap times, oldest first
var _tt_lap_classes: Array = []
var _pending_class := -1       # ship switch queued for the next lap (-1 = none)
var _rot_count := 0            # laps since last auto-rotation
var _pos_hist: Array = []      # your position at the end of each lap (races)
var _rec: Dictionary = {}              # persisted: silver (yours) + gold (anyone)
var session_best := INF                # your best lap this session      (green)
var p_session_zone: Array = [INF, INF, INF, INF]
var sess_any_lap := INF                # anyone's best lap this session  (purple)
var sess_any_zone: Array = [INF, INF, INF, INF]
var sess_zone_id: Array = [-1, -1, -1, -1]  # who holds each session-fastest zone
var sess_fast_id := -1                 # who holds the session fastest lap
var p_splits: Array = [-1.0, -1.0, -1.0, -1.0]
var p_zone_color: Array = [0, 0, 0, 0] # Game.TIER_* of your latest split
var p_off: Array = [INF, INF, INF, INF] # and how far off your best in that part it was
var p_how: Array = [0, 0, 0, 0]        # 2: the best of all here now, 1: your own best ever, 0: neither
var gaps := GAPS.new()                 # race: who is how far from you
var _lap_flash_tier := 0
var _lap_flash := 0.0
var _lap_cost := {}             # the corner that cost your last lap most: {k, loss}
var _my_corners := {}           # ship -> your quickest corners in the laps kept before you started
var _tip := {}                  # what to try next, and the lap it was worked out for
var _tip_for := INF

# Time-trial ghost (replay of your all-time best lap)
var _ghost: Node2D
var _ghost_i: int = 0                  # how far into the lap every ghost is
const OTHERS := preload("res://ui/others.gd")
const TODAY := Color("c3a6ff")
var _dl_ghost: Node2D
var _sess_ghost: Node2D
var _rec_pos := PackedVector2Array()
var _rec_rot := PackedFloat32Array()
var _sess_ghost_pos := PackedVector2Array()
var _sess_ghost_rot := PackedFloat32Array()
var _wr_time: float = INF
var _wr_who := ""              # "you", or whose it is; "" while nobody told us

# Your best lap as "how long to get this far", one number per step of the road,
# and the lap you are on in the same form. Their difference is the live gap.
var _best_at := PackedFloat32Array()
var _run_at := PackedFloat32Array()
var _run_i := -1
var _gap := 0.0
var _line_i := 0

# The screen on top (numbers, pause, results). Everything visible is in there.
var screen
var _today_mine := INF         # your best lap here since you started, if it counts
var _daily_text := ""          # only on today's circuit, and only once we know
var _daily_known := false
var _daily_rows: Array = []    # everyone's times today
var _daily_best := INF         # the time shown on that line (for live updates)
var _lap_is_today := false     # your last lap beat that time
var _daily_cb: Callable
var _toast_t := 0.0
var _prev_place := 0           # for the overtake chirp


func _ready() -> void:
	Sfx.music(false)
	_mode = Game.mode
	_solo = _mode in [Game.TIME_TRIAL, Game.SEASON_QUALI, Game.QUICK_QUALI]
	# Time-based qualifying is a LIVE session (not solo): the whole field hotlaps
	# for a fixed duration and the grid is set by best lap.
	_time_quali = _mode in [Game.SEASON_QUALI, Game.QUICK_QUALI, Game.MULTIPLAYER_QUALI] and Game.quali_seconds() > 0.0
	if _time_quali:
		_solo = false
		_rng.randomize()
		_quali_secs = Game.quali_seconds()
		_quali_left = _quali_secs
	if Game.race_chars.size() != Game.FIELD:
		Game.roll_race_chars()   # safety net for direct scene launches
	var m := Game.current_map()
	match _mode:
		Game.TIME_TRIAL:
			_laps = 9999
		Game.SEASON_QUALI:
			_laps = maxi(1, int(Game.season["quali_laps"]))
		Game.QUICK_QUALI:
			_laps = maxi(1, Game.cfg_quali_laps)
		Game.SEASON_RACE:
			_laps = Game.season_race_laps()
		_:
			_laps = Game.cfg_laps if Game.cfg_laps > 0 else Game.race_laps(m)
	if _time_quali:
		_laps = 1000000   # never finish by lap count — the clock ends the session
	map_name = String(m["name"])
	_rec = Game.load_rec(map_name)
	Game.load_dl_ghost(map_name)
	# Flying starts and every timing plane must be derived from the real start
	# line before any car is positioned.  Previously _build_field() used the
	# default Vector2.ZERO/_fly_idx=0 and only initialized these afterwards.
	var st: Dictionary = track.get_start()
	_finish_p = st["pos"]
	_finish_t = st["tangent"]
	_fly_idx = _fly_back_index(track.nearest_index(_finish_p))
	_build_field()
	_build_zone_planes()
	screen = SCREEN.new()
	screen.g = self
	add_child(screen)
	screen.build()
	_line_i = track.nearest_index(_finish_p)
	_learn_best()
	if not _player_entry().is_empty():       # on wi-fi you join a moment later
		_corner_cost([], int(_player_entry()["char_idx"]))       # reads your kept laps now, not at the line
	_fetch_daily_best()
	if _mode == Game.TIME_TRIAL:
		_build_ghost()
	# One recorder per racer — the player ("you") and every AI ("ai"), so their
	# real lines can be compared. Best-3 laps per who+class+track are persisted.
	_telems = []
	for r in racers:
		var rec = TELEMETRY.new()
		var who: String = "you" if r["is_player"] else "ai"
		rec.start(track, map_name, Game.CHARACTERS[int(r["char_idx"])]["name"], who)
		_telems.append([rec, r["node"]])
	if not Prefs.tutorial_seen:       # the first race teaches by itself, see ui/hints.gd
		Prefs.tutorial_seen = true
		Prefs.save_prefs()
	if _mode in [Game.MULTIPLAYER, Game.MULTIPLAYER_QUALI]:
		if multiplayer.is_server():
			_mp_mark_ready(1)
		else:
			_mp_scene_ready.rpc_id(1)

	var api = get_node_or_null("/root/Api")
	if api != null:
		var wr = await api.fetch_world_record(map_name)
		_apply_world_record(wr)
		# Long time-trial/quali sessions should not keep the records that happened
		# to be current when the scene opened.
		var cloud_refresh := Timer.new()
		cloud_refresh.wait_time = 30.0
		cloud_refresh.autostart = true
		add_child(cloud_refresh)
		cloud_refresh.timeout.connect(func():
			var latest = await api.fetch_world_record(map_name)
			_apply_world_record(latest)
			_ask_daily())

func _apply_world_record(wr: Dictionary) -> void:
	if wr == null or wr.is_empty():
		return
	_wr_time = float(wr.get("time_seconds", INF))
	if not _is_me(wr):
		_wr_who = OTHERS.shown(wr.get("player_name", ""))
	else:                      # our own lap: only a record once the server was heard
		_wr_who = "you" if get_node("/root/Api").reached else ""


func _is_me(row: Dictionary) -> bool:
	return row.get("local_pending", false) \
		or (Prefs.online_id != "" and String(row.get("uid", "")) == Prefs.online_id)

## Auto-pause when the app loses focus — a notification banner, the volume HUD,
## a call, or backgrounding. This both avoids a big catch-up time-step spike when
## focus returns (the stutter you saw) and quiets the audio loops.
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, \
		NOTIFICATION_APPLICATION_PAUSED:
			if started and not finished and not OS.has_environment("ROCE_SHOT"):
				screen.pause(true)


func _physics_process(delta: float) -> void:
	# Clean up any nodes that were freed by the MultiplayerSpawner (e.g. during restart or disconnect)
	for i in range(racers.size() - 1, -1, -1):
		if not is_instance_valid(racers[i]["node"]):
			racers.remove_at(i)
			
	if get_tree().paused:
		return

	if _mp_hold and multiplayer.is_server() and not _mp_launched:
		_mp_wait_t += delta
		if _mp_wait_t > 6.0:
			_mp_launch()   # don't let one stuck peer hold the grid hostage

	if not started:
		if _mp_hold:
			return
		countdown -= delta
		if countdown > 1.0:
			var n := int(ceil(countdown - 1.0))
			if n != _last_count:
				_last_count = n
				screen.countdown(n)
				# Rising pitch into the start: 3... 2... 1... GO.
				Sfx.play("count", -4.0, 1.18 - 0.09 * n)
				Prefs.haptic(10)
		else:
			_go()
		return

	race_time += delta
	_disp_extra = 0.0          # re-anchor the smooth display clock to physics each tick

	# Qualifying session clock. When it reaches 0 no NEW laps count, but any lap
	# already underway is allowed to finish (a racer finalises on its next line
	# crossing). A safety timeout ends the session if someone can't complete.
	if _time_quali and not finished:
		if not _quali_over:
			_quali_left -= delta
			if _quali_left <= 0.0:
				_quali_left = 0.0
				_quali_over = true
				_announce("time is up. the lap you are on still counts", Game.tier_color(Game.TIER_GOLD), 3.0)
		else:
			_quali_over_t += delta
			if _quali_over_t > 45.0:
				for r in racers:
					if not r["finished"]:
						_finish_quali_racer(r, race_time)
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			screen.countdown(-1)
	if _lap_flash > 0.0:
		_lap_flash -= delta
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			screen.news("")

	_update_progress(delta)
	if started and not finished:
		for pair in _telems:
			pair[0].tick(pair[1], race_time, delta)
	if not finished:
		_update_ghost()
	_update_hud()


## Smooths the on-screen lap clock between physics ticks so the millis digit
## sweeps continuously instead of stuttering through only 0/3/7. Physics remains
## the authority on the actual recorded lap times.
func _process(delta: float) -> void:
	if not _live_clock_on or get_tree().paused:
		return
	_disp_extra += delta
	screen.clock(maxf(0.0, race_time + _disp_extra - _p_last_cross))


# --- Setup -------------------------------------------------------------------

func _build_field() -> void:
	if Game.race_forms.is_empty():
		Game.roll_event_forms()   # coherent with each driver's season-long baseline
	var slots := _grid_slots(Game.FIELD)

	if _mode == Game.MULTIPLAYER or _mode == Game.MULTIPLAYER_QUALI:
		_build_multiplayer_field(slots)
	elif _time_quali:
		# A live quali grid: player pole, AI behind by id — order is cosmetic,
		# the result comes from lap times. Hidden AI are still spawned + simulated.
		_place_player(slots[0])
		for i in range(1, Game.FIELD):
			_spawn_ai(i, slots[i])
			if Prefs.quali_hide_ai:
				racers.back()["node"].hide()
		# Convert everyone to a flying restart spaced out behind the fly index.
		for i in racers.size():
			var r = racers[i]
			var lat = -0.42 if (i % 2) == 0 else 0.42
			var f_idx = (_fly_idx - i * 6 + track.samples) % track.samples
			var sl: Dictionary = track.slot(f_idx, lat)
			var node = r["node"]
			node.global_position = sl["pos"]
			if "heading" in node:
				node.heading = sl["heading"]
			if "_idx" in node:
				node._idx = f_idx
			node.rotation = sl["heading"]
			node.velocity = Vector2.RIGHT.rotated(float(sl["heading"])) * 680.0
			node.boost = 0.0
			var s: float = track.progress_at(sl["pos"])
			r["skip_lap"] = true
			r["prev_s"] = s
			r["prev_pos"] = sl["pos"]
			r["zone"] = int(s * ZONES) % ZONES
			r["zone_start"] = race_time
			r["cp"] = int(s * NCP) % NCP
			r["cp_g"] = r["cp"]
	elif _solo:
		_place_player(slots[0])
		if _mode == Game.TIME_TRIAL:
			var sl: Dictionary = track.slot(_fly_idx, 0.0)
			player.global_position = sl["pos"]
			player.heading = sl["heading"]
			player.rotation = sl["heading"]
			player.velocity = Vector2.RIGHT.rotated(float(sl["heading"])) * 680.0
			var entry: Dictionary = racers[0]
			entry["lap"] = 0
			entry["skip_lap"] = true

	elif _mode == Game.SEASON_RACE and (Game.season.get("grid", []) as Array).size() == Game.FIELD:
		for k in Game.FIELD:
			var did: int = Game.season["grid"][k]
			if did == 0:
				_place_player(slots[k])
				_start_pos = k + 1
			else:
				_spawn_ai(did, slots[k])
	elif _mode == Game.QUICK and Game.quick_grid.size() == Game.FIELD:
		# Grid set by a quick-race qualifying session.
		for k in Game.FIELD:
			var did: int = Game.quick_grid[k]
			if did == 0:
				_place_player(slots[k])
				_start_pos = k + 1
			else:
				_spawn_ai(did, slots[k])
	else:
		# No qualifying session: run a HEADLESS one-lap quali for the AI (the
		# real driver model in ai/quali_sim.gd) so the order isn't arbitrary
		# and the race reflects it. The player is seeded by their track PB;
		# with no PB yet they take pole (benefit of the doubt).
		var anchor: float = float(_rec["best_lap"]) if float(_rec["best_lap"]) < INF else 999.0
		var grid: Array = Game.build_grid(anchor, Game.race_chars, 1)
		if float(_rec["best_lap"]) >= INF:
			grid.erase(0)          # no PB -> put the player on pole, AI by pace behind
			grid.insert(0, 0)
		for k in Game.FIELD:
			var did: int = grid[k]
			if did == 0:
				_place_player(slots[k])
				_start_pos = k + 1
			else:
				_spawn_ai(did, slots[k])

	for r in racers:
		var idx: int = track.nearest_index(r["node"].global_position)
		var s: float = float(idx) / float(track.samples)
		r["prev_s"] = s
		r["prev_pos"] = r["node"].global_position
		r["prev_time"] = race_time
		r["track_idx"] = idx
		r["track_unwrapped"] = idx
		r["gate_track_unwrapped"] = idx
		r["zone"] = int(s * ZONES) % ZONES
		r["zone_start"] = 0.0
		r["cp"] = int(s * NCP) % NCP
		r["cp_g"] = r["cp"]   # aligned across the field: same physical checkpoint
		r["cp_since_gate"] = 0
		r["zones_passed"] = 0

func _build_multiplayer_field(slots: Array) -> void:
	# The static scene player is unused in MP — every car is spawned dynamically
	# so the same nodes exist (and replicate) on every peer.
	player.visible = false
	player.frozen = true
	player.set_physics_process(false)
	# THE invisible-players bug: this camera stayed enabled (and current) on a
	# hidden node parked at the grid, so every peer watched an empty patch of
	# track while the real cars drove elsewhere. Kill it in MP.
	var pcam: Node = player.get_node_or_null("Camera2D")
	if pcam != null:
		pcam.enabled = false

	# CRITICAL: the spawner must exist on EVERY peer at the same path, or nothing
	# the host spawns will ever reach the clients. Build it before the is_server
	# check and register both spawnable scenes.
	var spawner := MultiplayerSpawner.new()
	spawner.name = "MPSpawner"
	spawner.spawn_path = NodePath("../..")
	spawner.spawn_function = _mp_custom_spawn
	add_child(spawner)
	spawner.spawned.connect(_on_mp_spawned)
	spawner.despawned.connect(_on_mp_despawned)

	# Nobody spawns yet, nobody counts down yet: the host waits until every
	# peer reports its scene ready (or a 6s safety timeout) before spawning.
	_mp_hold = true
	_mp_slots = slots


## Host only, after the handshake: create every car. Also register each one
## into racers[] locally — spawner.spawned only fires on REMOTE peers, which
## is why the host used to end up with an empty field.
func _mp_spawn_field() -> void:
	var order: Array = Network.mp_grid if Network.mp_grid.size() > 0 else Network.lobby_data.keys()
	var i := 0
	var spawner := get_node("MPSpawner") as MultiplayerSpawner
	for id in order:
		if not Network.lobby_data.has(id): continue
		var data: Dictionary = Network.lobby_data[id]
		var sl: Dictionary = _mp_slots[i % _mp_slots.size()]
		i += 1
		
		var spawn_data := {
			"id": int(id),
			"is_ai": bool(data.get("is_ai", false)),
			"ship_idx": clampi(int(data.get("ship_idx", 0)), 0, Game.CHARACTERS.size() - 1),
			"speed_mult": float(data.get("speed_mult", 1.0)),
			"pos": sl["pos"],
			"heading": sl["heading"]
		}
		
		var node = spawner.spawn(spawn_data)
		_on_mp_spawned.call_deferred(node)


# --- MP launch handshake ---

@rpc("any_peer", "call_remote", "reliable")
func _mp_scene_ready() -> void:
	if multiplayer.is_server():
		_mp_mark_ready(multiplayer.get_remote_sender_id())

func _mp_mark_ready(id: int) -> void:
	_mp_ready_peers[id] = true
	if _mp_launched or not multiplayer.is_server():
		return
	for pid in Network.lobby_data.keys():
		if int(pid) > 0 and not bool(Network.lobby_data[pid].get("is_ai", false)) \
				and not _mp_ready_peers.has(int(pid)):
			return   # somebody's scene isn't up yet
	_mp_launch()

func _mp_launch() -> void:
	if _mp_launched:
		return
	_mp_launched = true
	_mp_spawn_field()
	_mp_begin.rpc()

@rpc("authority", "call_local", "reliable")
func _mp_begin() -> void:
	_mp_hold = false
	countdown = 4.0   # everyone counts from the same moment


## Register a car the spawner just created into racers[] — fires on EVERY peer.
## Gives AI its visuals on clients (it won't drive there; the host has authority)
## and re-points this peer's camera/HUD at whichever car it controls.
func _on_mp_spawned(node: Node) -> void:
	for r in racers:
		if r["node"] == node:
			return   # host registers manually; never double-book a car
	var nm := String(node.name)
	var is_ai := nm.begins_with("Bot_")
	var id: int = (-abs(nm.trim_prefix("Bot_").to_int())) if is_ai else nm.to_int()
	var data: Dictionary = Network.lobby_data.get(id, {})
	var ship_idx: int = clampi(int(data.get("ship_idx", 0)), 0, Game.CHARACTERS.size() - 1)
	var disp: String = String(data.get("name", nm))
	var is_local := (not is_ai) and id == multiplayer.get_unique_id()
	# Every car gets its own stable color (sorted lobby order), you stay green.
	var ids: Array = Network.lobby_data.keys()
	ids.sort()
	var pal_i := maxi(0, ids.find(id))
	var col: Color = Game.driver_color(0) if is_local \
		else Game.DRIVERS[pal_i % Game.DRIVERS.size()]["color"]
	node.set("color", col)
	if "is_local" in node:
		node.is_local = is_local
	var entry := _make_entry(node, disp, col, is_local, 0)
	entry["char_idx"] = ship_idx
	entry["ship"] = String(Game.char_stats(ship_idx)["name"])

	if not started:
		node.frozen = true

	racers.append(entry)
	if is_local:
		player = node
		var cam := node.get_node_or_null("Camera2D")
		if cam != null:
			cam.enabled = true
			cam.make_current()

func _on_mp_despawned(node: Node) -> void:
	for i in range(racers.size() - 1, -1, -1):
		if racers[i]["node"] == node or not is_instance_valid(racers[i]["node"]):
			racers.remove_at(i)

func _place_player(sl: Dictionary) -> void:
	player.global_position = sl["pos"]
	player.heading = sl["heading"]
	player.rotation = sl["heading"]
	player.velocity = Vector2.ZERO
	player.frozen = true
	racers.append(_make_entry(player, "YOU", Game.driver_color(0), true, 0))

func _spawn_ai(did: int, sl: Dictionary) -> void:
	var drv: Dictionary = Game.DRIVERS[did - 1]
	var ai = PILOT.new()
	ai.racer_name = drv["name"]
	ai.color = drv["color"]
	add_child(ai)   # child of the race director (parent is still busy in _ready)
	ai.setup(track, Game.driver_char(did), drv, Game.diff_scale())
	ai.event_form = float(Game.race_forms.get(did, 1.0))
	ai.global_position = sl["pos"]
	ai.heading = sl["heading"]
	ai.rotation = sl["heading"]
	ai.frozen = true
	racers.append(_make_entry(ai, drv["name"], drv["color"], false, did))
	if _time_quali:
		var judge := JUDGE.new()
		judge.setup(Game.difficulty, drv, float(Game.current_map()["len"]), _rng)
		racers.back()["judge"] = judge

func _make_entry(node, nm: String, col: Color, is_player: bool, did: int) -> Dictionary:
	return {
		"node": node, "name": nm, "color": col, "is_player": is_player, "driver_id": did,
		"ship": String(Game.driver_char(did)["name"]),
		"char_idx": Game.driver_char_index(did),
		"lap": 0, "prev_s": 0.0, "prog": 0.0, "finished": false, "place": 0,
		"best_lap": INF, "last_cross": 0.0, "total": INF,
		"zone": 0, "zone_start": 0.0,
		"cp": 0, "cp_g": 0, "cp_times": {},   # live-gap checkpoints
		"cp_since_gate": 0, "zones_passed": 0,
		"track_idx": 0, "track_unwrapped": 0,
		"gate_track_unwrapped": 0,
		"prev_pos": node.global_position, "prev_time": 0.0,
		"lap_times": [],                       # every lap, in order
		"pos_zone": [], "pos_lap": [],         # standing at each zone / lap
		"best_zones": [INF, INF, INF, INF],   # quali: per-racer best splits
		"skip_lap": false,                     # quali: next crossing is an out-lap
		"judge": null,                         # quali: when a rival starts a lap over
	}

func _grid_slots(n: int) -> Array:
	var rows := int(ceil(n / 2.0))
	var gap := 3
	var base := 3
	var out: Array = []
	for k in n:
		var row := k / 2
		var col := k % 2
		var idx := base + (rows - 1 - row) * gap
		var lat := -0.42 if col == 0 else 0.42
		out.append(track.slot(idx, lat))
	return out

func _go() -> void:
	started = true
	_flash = 1.0
	screen.countdown(0)
	Sfx.play("go", -2.0)
	# Race music matches the circuit tier: bright / dark / apex.
	var tier := String(Game.current_map().get("diff", "Easy"))
	Sfx.music(true, "apex" if tier == "Expert" else ("dark" if tier == "Hard" else "bright"))
	Prefs.haptic(22)
	player.frozen = false
	for r in racers:
		if not r["is_player"]:
			r["node"].frozen = false


# --- Progress, lap + zone timing for EVERY racer -------------------------------

func _update_progress(delta: float) -> void:
	for r in racers:
		if r["finished"]:
			continue
		# Resolve progress only near this racer's previous track index.  A global
		# nearest-point lookup can jump to a spatially close but much later piece
		# of track; that was the source of sub-second AI zones.
		var s: float = _advance_track_progress(r, r["node"].global_position)
		if screen.kind == "race":
			gaps.note(r, track.samples, race_time)

		# A zone counts only when the car physically crosses the NEXT gate in the
		# forward direction, inside the road, after making meaningful net progress
		# along the intervening route. This is the timing authority; progress only
		# establishes that the racer followed the circuit between physical gates.
		var next_gate: int = (int(r["zone"]) + 1) % ZONES
		if next_gate < _zone_planes.size():
			var zp: Dictionary = _zone_planes[next_gate]
			var crossing: Dictionary = _forward_gate_crossing(r, zp["p"], zp["t"])
			if not crossing.is_empty():
				_handle_gate_crossing(r, next_gate, float(crossing["time"]))
		r["prev_s"] = s
		# Short motion history (position + timestamp) for exact line crossings.
		var ph: Array = r.get("pos_hist", [])
		ph.append({"p": r["node"].global_position, "t": race_time})
		while ph.size() > 6:
			ph.pop_front()
		r["pos_hist"] = ph
		# On the line the road and the lap count don't turn over in the same moment.
		var turn := 1.0 if s < 0.25 and int(r["zone"]) == ZONES - 1 else (-1.0 if s > 0.75 and int(r["zone"]) == 0 else 0.0)
		r["prog"] = float(r["lap"]) + s + turn
		r["prev_pos"] = r["node"].global_position
		r["prev_time"] = race_time
		# Quali: a rival gives up a lap that cannot help it any more (ai/quali_judge.gd).
		if r["judge"] != null and not _quali_over and not r["finished"] and not r["skip_lap"] \
				and r["judge"].give_up(s, race_time - float(r["last_cross"]), _quali_left,
					r["node"].velocity.length(), delta):
			_fly_restart(r)


## Windowed, unwrapped track progress.  It follows the route continuously even
## where two distant parts of the circuit pass close together.
func _advance_track_progress(r: Dictionary, pos: Vector2) -> float:
	var n: int = track.samples
	var old_idx: int = int(r.get("track_idx", track.nearest_index(pos)))
	var best_idx := old_idx
	var best_d := INF
	for k in range(-6, 33):
		var idx := (old_idx + k + n) % n
		var d: float = pos.distance_squared_to(track.get_centerline()[idx])
		if d < best_d:
			best_d = d
			best_idx = idx
	var step := best_idx - old_idx
	if step > n / 2:
		step -= n
	elif step < -n / 2:
		step += n
	r["track_idx"] = best_idx
	r["track_unwrapped"] = int(r.get("track_unwrapped", old_idx)) + step

	# Checkpoints advance monotonically. Reversing and re-crossing the same
	# marker cannot satisfy a later zone gate.
	if step > 0:
		var cp_abs: int = int(floor(float(r["track_unwrapped"]) * NCP / float(n)))
		while int(r["cp_g"]) < cp_abs:
			r["cp_g"] = int(r["cp_g"]) + 1
			r["cp"] = int(r["cp_g"]) % NCP
			r["cp_since_gate"] = int(r["cp_since_gate"]) + 1
			r["cp_times"][r["cp_g"]] = race_time
			(r["cp_times"] as Dictionary).erase(int(r["cp_g"]) - 2 * NCP)
	return fposmod(float(r["track_unwrapped"]), float(n)) / float(n)


## Return the sub-frame crossing time only for a forward crossing through the
## finite gate segment.  Crossing the infinite plane elsewhere does not count.
func _forward_gate_crossing(r: Dictionary, bp: Vector2, bt: Vector2) -> Dictionary:
	var a: Vector2 = r.get("prev_pos", r["node"].global_position)
	var b: Vector2 = r["node"].global_position
	var motion := b - a
	if motion.dot(bt) <= 0.0:
		return {}
	var da := (a - bp).dot(bt)
	var db := (b - bp).dot(bt)
	if da >= 0.0 or db < 0.0:
		return {}
	var f := clampf(-da / maxf(db - da, 0.00001), 0.0, 1.0)
	var at := a.lerp(b, f)
	if absf((at - bp).dot(bt.orthogonal())) > track.track_width * 0.5 + 24.0:
		return {}
	var ta: float = float(r.get("prev_time", race_time))
	return {"time": lerpf(ta, race_time, f)}


func _handle_gate_crossing(r: Dictionary, gate: int, cross_time: float) -> void:
	var run_up: bool = bool(r.get("skip_lap", false))
	# Require meaningful NET route progress between ordered geometric gates.
	# An exact checkpoint count can be one marker short on a legitimate outside-
	# wall line because its nearest centerline sample naturally lags the plane.
	var route_steps: int = int(r["track_unwrapped"]) \
		- int(r.get("gate_track_unwrapped", r["track_unwrapped"]))
	var min_route_steps: int = int(ceil(track.samples * 0.15))
	if not run_up and route_steps < min_route_steps:
		return
	if gate == 0 and not run_up and int(r["zones_passed"]) != ZONES - 1:
		return

	# Untimed run-ups still have to meet the gates in order, but create no split.
	if not run_up:
		_on_zone_done(r, int(r["zone"]), cross_time - float(r["zone_start"]))
	r["zone"] = gate
	r["zone_start"] = cross_time
	r["cp_since_gate"] = 0
	r["gate_track_unwrapped"] = r["track_unwrapped"]

	if gate != 0:
		if not run_up:
			r["zones_passed"] = int(r["zones_passed"]) + 1
		return

	# Start/finish is accepted only after all three intermediate gates.  A run-up
	# crossing merely arms timing at zero.
	r["zones_passed"] = 0
	if _time_quali:
		_quali_cross(r, cross_time)
	elif run_up:
		r["last_cross"] = cross_time
		r["skip_lap"] = false
		if r["is_player"]:
			_p_last_cross = cross_time
			_live_clock_on = true
			_reset_player_lap_capture()
	else:
		_complete_race_lap(r, cross_time)


func _complete_race_lap(r: Dictionary, cross_time: float) -> void:
	var lap_t: float = cross_time - float(r["last_cross"])
	r["last_cross"] = cross_time
	_on_lap_done(r, lap_t)
	r["lap"] = int(r["lap"]) + 1
	if int(r["lap"]) < _laps:
		return
	r["finished"] = true
	r["total"] = cross_time
	_finishers += 1
	r["place"] = _finishers
	if r["is_player"]:
		player.frozen = true
		_live_clock_on = false
		# Show the player's real result immediately. Rivals may keep racing behind
		# the opaque results screen; Continue can safely project the remainder.
		_on_player_done()
	elif finished:
		# The results screen is already open and this rival finished naturally.
		_maybe_finalize_awards()

# Zone boundary planes (point + travel tangent), for sub-frame zone stamps.
var _zone_planes: Array = []

func _build_zone_planes() -> void:
	_zone_planes = []
	var pts: PackedVector2Array = track.get_centerline()
	var n := pts.size()
	if n < 8:
		return
	for z in ZONES:
		@warning_ignore("integer_division")
		var i := (z * n) / ZONES
		var tangent: Vector2 = (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		_zone_planes.append({"p": pts[i], "t": tangent})
	# Zone 0's boundary IS the finish line. Use the exact same plane the lap
	# stamp uses, so the zone-3 end stamp and the lap-cross stamp are computed
	# from IDENTICAL inputs → identical values → the four zone times telescope
	# to the lap time EXACTLY (z0+z1+z2+z3 == lap, to the last bit).
	_zone_planes[0] = {"p": _finish_p, "t": _finish_t}

func _on_zone_done(r: Dictionary, z: int, t: float) -> void:
	if int(r.get("lap", 0)) < 0:
		return
	if t <= 0.05:
		return
	if _time_quali and t < float((r["best_zones"] as Array)[z]):
		(r["best_zones"] as Array)[z] = t
	if not _solo:
		(r["pos_zone"] as Array).append(_place_at_gate(r))
	var ci: int = r["char_idx"]
	var cl: Dictionary = _rec["cls"][ci]
	if r["is_player"]:
		# Grade against records BEFORE updating the pools.
		var tier := Game.TIER_NONE
		if t < float(_rec["any_zone_best"][z]):
			tier = Game.TIER_GOLD
		elif t < float(_rec["zone_best"][z]):
			tier = Game.TIER_SILVER
		elif t < float(sess_any_zone[z]):
			tier = Game.TIER_PURPLE
		elif t < float(p_session_zone[z]):
			tier = Game.TIER_GREEN
		p_zone_color[z] = tier
		p_off[z] = t - float(_rec["zone_best"][z])       # −INF: the first time you drive it
		p_how[z] = 2 if (_time_quali or not _solo) and t < float(sess_any_zone[z]) else (1 if is_finite(p_off[z]) and p_off[z] < 0.0 else 0)
		p_splits[z] = t
		p_session_zone[z] = minf(float(p_session_zone[z]), t)
		if t < float(_rec["zone_best"][z]):
			_rec["zone_best"][z] = t
			_rec_dirty = true
		if t < float(cl["p_zones"][z]):
			cl["p_zones"][z] = t
			_rec_dirty = true
		if t < float(_rec["any_zone_best"][z]):
			_rec["any_zone_best"][z] = t
			_rec["any_zone_name"][z] = "YOU"
			_rec["any_zone_diff"][z] = Game.difficulty
			_rec_dirty = true
	else:
		if t < float(_rec["any_zone_best"][z]):
			_rec["any_zone_best"][z] = t      # an AI just set the gold zone record
			_rec["any_zone_name"][z] = String(r["name"])
			_rec["any_zone_diff"][z] = Game.difficulty
			_rec_dirty = true
	if t < float(cl["any_zones"][z]):
		cl["any_zones"][z] = t
		_rec_dirty = true
	if t < float(sess_any_zone[z]):
		sess_any_zone[z] = t
		sess_zone_id[z] = int(r["driver_id"])

func _on_lap_done(r: Dictionary, t: float) -> void:
	if r.get("is_player", false) and int(r.get("lap", 0)) < 0:
		_reset_player_lap_capture()
	if int(r.get("lap", 0)) < 0:
		return
	if t <= 0.5:
		return
	if t < float(r["best_lap"]):
		r["best_lap"] = t
	(r["lap_times"] as Array).append(t)
	if not _solo:
		(r["pos_lap"] as Array).append(int(r["pos_zone"][-1]) if not r["pos_zone"].is_empty() else _place_at_gate(r))
	var ci: int = r["char_idx"]
	var cl: Dictionary = _rec["cls"][ci]
	# A LAN speed handicap (host slider != 100%) makes a lap incomparable:
	# it may not touch ANY persistent record — track board, PBs, class
	# records, history, daily, global upload. Session-only stuff (session
	# best, session ghost) stays, it's still that sitting's reference.
	var legal := true
	var nd = r["node"]
	if Game.is_mp_session() and nd != null and "speed_multiplier" in nd:
		legal = absf(float(nd.speed_multiplier) - 1.0) <= 0.001
	if legal:
		_board_insert(String(r["name"]) if not r["is_player"] else "YOU", t, ci)
	if r["is_player"]:
		_lap_is_today = false
		var tier := Game.TIER_NONE
		if legal:
			if t < float(_rec["any_best_lap"]):
				tier = Game.TIER_GOLD
			elif t < float(_rec["best_lap"]):
				tier = Game.TIER_SILVER
			elif t < sess_any_lap:
				tier = Game.TIER_PURPLE
			elif t < session_best:
				tier = Game.TIER_GREEN
		
		# Session ghost is a TIME-TRIAL feature (it's only ever drawn there);
		# don't even record its snapshots in other modes.
		if _mode == Game.TIME_TRIAL and t < session_best:
			_sess_ghost_pos = _rec_pos.duplicate()
			_sess_ghost_rot = _rec_rot.duplicate()
			if _sess_ghost != null:
				_sess_ghost.char_idx = int(player.char_idx)
		session_best = minf(session_best, t)
		# Daily board: laps count from EVERY mode — quick, quali, season,
		# cups, TT, even LAN — same legality rule as everything else.
		if legal:
			var whole := absf(_rec_pos.size() / 60.0 - t) < 0.2
			Game.maybe_submit_daily(map_name, t, ci,
				Game.pack_lap(t, ci, _rec_pos, _rec_rot) if whole and _is_daily() else PackedByteArray())
			_today_mine = minf(_today_mine, t)
			_lap_is_today = _daily_known and _is_daily() and t < _daily_best
			# Live line update, same as the WR label — no need to leave the
			# race to see your own daily best on the board.
			if _daily_known and t < _daily_best:
				_daily_best = t
				_daily_text = "today's best %s, you" % Game.fmt_time(t)
			else:
				_daily_line()
		
		if legal and t < _wr_time:
			_wr_time = t
			_wr_who = "you" if _wr_who != "" else ""
				
		# Per-class + activity bookkeeping (legal-pace laps only).
		if legal:
			_rec["p_laps"] = int(_rec["p_laps"]) + 1
			cl["p_laps"] = int(cl["p_laps"]) + 1
			_laps_by_class[ci] = int(_laps_by_class.get(ci, 0)) + 1
			if t < float(cl["p_best"]):
				cl["p_best"] = t
			if t < float(cl["any_best"]):
				cl["any_best"] = t
				cl["any_name"] = "YOU"
			# Overall records. Race laps count for times, but the ghost is
			# only ever recorded from time-trial laps.
			if t < float(_rec["best_lap"]):
				_rec["best_lap"] = t
				_rec["best_class"] = ci
				if _rec_pos.size() > 2:
					_rec["ghost_pos"] = _rec_pos.duplicate()
					_rec["ghost_rot"] = _rec_rot.duplicate()
					_best_at = _run_at.duplicate()
				if _ghost != null:
					_ghost.char_idx = ci
				Game.save_rec(map_name, _rec)
			if t < float(_rec["any_best_lap"]):
				_rec["any_best_lap"] = t
				_rec["any_name"] = "YOU"
				_rec["any_class"] = ci
				_rec["any_diff"] = Game.difficulty if _mode != Game.TIME_TRIAL else -1
		_lap_cost = {}
		# Lap history ring (newest last, capped at 200 for real trend data).
		var hist: Array = _rec["history"]
		if legal:
			# The day and each corner's time stay in this file, on this device.
			# Laps from before version 1.4 have neither, and none is made up.
			var lap := {"t": t, "c": ci, "m": _mode, "d": int(Time.get_unix_time_from_system())}
			if absf(_rec_pos.size() / 60.0 - t) < 0.2:
				var each: PackedFloat32Array = CORNERS.times({"time": t, "pos": _rec_pos}, Game.current_map())
				if not each.is_empty():
					lap["k"] = each
					_lap_cost = _corner_cost(each, ci)
			hist.append(lap)
		while hist.size() > 200:
			hist.remove_at(0)
		_rec_dirty = true
		Game.save_rec(map_name, _rec)
		_rec_dirty = false
		if tier >= Game.TIER_SILVER:
			Sfx.play("record", -4.0)
			Prefs.haptic(18)
		elif tier != Game.TIER_NONE:
			Sfx.play("lap", -8.0)
		_lap_flash_tier = tier
		_lap_flash = 2.2
		# Session lap log (drives the TT stats panel + pause data).
		_tt_laps.append(t)
		_tt_lap_classes.append(ci)
		if not _solo:
			_pos_hist.append(int(r["pos_lap"][-1]) if not r["pos_lap"].is_empty() else _player_place())
		# Restart ghost playback + recording for the next lap.
		_reset_player_lap_capture()
		if _mode == Game.TIME_TRIAL:
			_handle_class_switch()
	else:
		if t < float(_rec["any_best_lap"]):
			_rec["any_best_lap"] = t          # an AI just took the gold lap record
			_rec["any_name"] = String(r["name"])
			_rec["any_class"] = ci
			_rec["any_diff"] = Game.difficulty
			_rec_dirty = true
		if t < float(cl["any_best"]):
			cl["any_best"] = t
			cl["any_name"] = String(r["name"])
			_rec_dirty = true
	if t < sess_any_lap:
		sess_any_lap = t
		sess_fast_id = int(r["driver_id"])
		# Purple moment: announce the session's fastest lap as it happens.
		if not _solo and started and not finished \
				and not (_time_quali and Prefs.quali_hide_announce):
			if sess_fast_id != 0:
				screen.news("%s has the fastest lap, %s" % [Game.driver_name(sess_fast_id), Game.fmt_time(t)])
				_toast_t = 2.6
			Sfx.play("fastest", -8.0)


## All-time top-8 leaderboard on this map: best lap per driver name.
func _board_insert(nm: String, t: float, ci: int) -> void:
	var board: Array = _rec["board"]
	for e in board:
		if String(e["name"]) == nm:
			if t >= float(e["t"]):
				return
			board.erase(e)
			break
	board.append({"t": t, "name": nm, "c": ci, "d": Game.difficulty})
	board.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	while board.size() > 8:
		board.pop_back()
	_rec_dirty = true

## The perfect lap from your best session zones (F1 "optimal lap").
func _optimal_lap() -> float:
	var t := 0.0
	for z in ZONES:
		if float(p_session_zone[z]) >= INF:
			return INF
		t += float(p_session_zone[z])
	return t

## Time trial only: apply a queued manual ship switch, or the auto-rotation,
## always at the lap boundary so every lap is driven by exactly one class.
func _handle_class_switch() -> void:
	var next := _pending_class
	if next < 0 and Game.cfg_alt_laps > 0:
		_rot_count += 1
		if _rot_count >= Game.cfg_alt_laps:
			_rot_count = 0
			next = Game.next_unlocked_ship(player.char_idx)
	if next >= 0 and next != player.char_idx:
		_apply_class_switch(next)
		# ADJUSTMENT LAP (v2.0): the first lap on a new ship doesn't count
		# toward the rotation — "every 1 lap" means 1 adjustment + 1 flying.
		_rot_count = -1
	_pending_class = -1


func _apply_class_switch(next: int) -> void:
	Game.character = next
	Game.race_chars[0] = next
	Prefs.save_prefs()
	player.char_idx = next
	player._apply_character(Game.char_stats(next))
	player.boost = 0.0
	# Keep the racer entry's class in sync for record attribution.
	for r in racers:
		if r["is_player"]:
			r["char_idx"] = next
			r["ship"] = String(Game.char_stats(next)["name"])
	_corner_cost([], next)
	# Restart telemetry under the new class so the discarded old-class attempt
	# cannot leak into the first lap of the newly selected ship.
	for pair in _telems:
		if pair[1] == player:
			pair[0] = TELEMETRY.new()
			pair[0].start(track, map_name, Game.char_stats(next)["name"], "you")

func _on_player_done() -> void:
	_flush_laps()
	var anchor: float = session_best if session_best < INF else 999.0
	if _mode == Game.SEASON_QUALI:
		Game.season["grid"] = Game.build_grid(anchor, Game.season["ai_chars"],
			maxi(1, int(Game.season["quali_laps"])), p_session_zone)
		Game.season["grid_times"] = _quali_times()
		Game.season["stage"] = 1
		Game.season_save()
		_show_quali_results()
	elif _mode == Game.QUICK_QUALI:
		Game.quick_grid = Game.build_grid(anchor, Game.race_chars,
			maxi(1, Game.cfg_quali_laps), p_session_zone)
		_show_quali_results()
	else:
		_show_results()

func _is_daily() -> bool:
	return String(Game.MAPS[Game.daily_map()]["name"]) == map_name


## Today's circuit: everyone's best today is on screen while you drive. Only
## what the server really said, so without a connection there is no line at all.
func _fetch_daily_best() -> void:
	var api = get_node_or_null("/root/Api")
	if api == null or not _is_daily():
		return
	_daily_cb = func(nm: String, _d: int, data: Array) -> void:
		if nm != map_name or not api.reached or not _is_daily():
			return
		_daily_known = true
		_daily_rows = data
		if data.is_empty():
			_daily_best = INF
			_daily_text = "no time today yet"
		else:
			_daily_best = float(data[0].get("time_seconds", INF))
			_daily_line()
	api.daily_loaded.connect(_daily_cb)
	_ask_daily()


## The time to beat: the one just ahead of you, or today's best while you have none.
func _daily_line() -> void:
	if _daily_rows.is_empty() or not _is_daily():
		return
	var mine := _today_time()
	var next := {}
	for d in _daily_rows:
		if not _is_me(d) and float(d["time_seconds"]) < mine and (next.is_empty() or mine < INF):
			next = d
	if next.is_empty():
		_daily_text = "today's best %s, you" % Game.fmt_time(mine)
		return
	var first: bool = is_same(next, _daily_rows[0])
	_daily_text = "%s %s, %s" % ["today's best" if first else "next today", Game.fmt_time(next["time_seconds"]), OTHERS.short(next.get("player_name", ""))]


## Your own best on today's circuit, INF without one.
func _today_time() -> float:
	var mine := _today_mine
	for d in _daily_rows:
		if _is_me(d):
			mine = minf(mine, float(d["time_seconds"]))
	return mine


func _ask_daily() -> void:
	if not _daily_cb.is_valid():
		return
	if _is_daily():
		get_node("/root/Api").fetch_daily_leaderboard(map_name, Game.daily_day())
	else:                      # midnight passed while you were driving
		_daily_known = false
		_daily_text = ""

func _exit_tree() -> void:
	_hurry(1)
	# The Api autoload outlives this scene — detach or callbacks stack up.
	var api = get_node_or_null("/root/Api")
	if api != null and _daily_cb.is_valid() and api.daily_loaded.is_connected(_daily_cb):
		api.daily_loaded.disconnect(_daily_cb)

func _quali_times() -> Array:
	var times: Array = []
	for e in Game.last_quali:
		times.append(float(e["time"]))
	return times

func _standings() -> Array:
	var order := racers.duplicate()
	if _time_quali:
		# Qualifying board: ranked purely by best lap (no time yet = last).
		order.sort_custom(func(a, b): return float(a["best_lap"]) < float(b["best_lap"]))
		return order
	order.sort_custom(func(a, b):
		if a["finished"] != b["finished"]:
			return a["finished"]
		if a["finished"]:
			return a["place"] < b["place"]
		return a["prog"] > b["prog"]
	)
	return order


# --- Time-based qualifying runtime -------------------------------------------

## Centerline index ~5 s of travel before the start line — the flying-restart
## drop point, so a reset lands you near the end of the lap with room to build
## speed before the timed line.
func _fly_back_index(start_idx: int) -> int:
	var pts: PackedVector2Array = track.get_centerline()
	var n: int = pts.size()
	var target := 3800.0        # ~5 s at qualifying pace
	var acc := 0.0
	var i: int = start_idx
	while acc < target:
		var prev_i: int = (i - 1 + n) % n
		acc += pts[i].distance_to(pts[prev_i])
		i = prev_i
		if i == start_idx:
			break
	return i

## Reposition a racer for a fresh flying lap: drop them at the fly point at speed
## facing forward. Their next line crossing does NOT record a lap — the run-up is
## untimed; it just re-arms the timer at the line.
func _fly_restart(r: Dictionary) -> void:
	if _quali_over:
		return
	var sl: Dictionary = track.slot(_fly_idx, 0.0)
	var node = r["node"]
	node.global_position = sl["pos"]
	if "heading" in node:
		node.heading = sl["heading"]
	if "_idx" in node:
		node._idx = _fly_idx
	node.rotation = sl["heading"]
	node.velocity = Vector2.RIGHT.rotated(float(sl["heading"])) * 680.0
	node.boost = 0.0
	r["skip_lap"] = true
	_reseed_racer_progress(r)
	if r["judge"] != null:
		r["judge"].went_back(race_time)
	if r["is_player"]:
		_live_clock_on = false        # clock frozen until you cross the line
		Sfx.ui()


func _reseed_racer_progress(r: Dictionary) -> void:
	var pos: Vector2 = r["node"].global_position
	var idx: int = track.nearest_index(pos)
	var s := float(idx) / float(track.samples)
	var lap_base: int = maxi(0, int(r.get("lap", 0)))
	r["track_idx"] = idx
	r["track_unwrapped"] = lap_base * track.samples + idx
	r["gate_track_unwrapped"] = r["track_unwrapped"]
	r["prev_s"] = s
	r["prev_pos"] = pos
	r["prev_time"] = race_time
	r["pos_hist"] = []
	r["zone"] = int(s * ZONES) % ZONES
	r["zone_start"] = race_time
	r["cp"] = int(s * NCP) % NCP
	r["cp_g"] = lap_base * NCP + int(r["cp"])
	r["cp_since_gate"] = 0
	r["zones_passed"] = 0
	r["prog"] = float(lap_base) + s


## Time trial: discard this attempt and return to the flying-start point.  The
## timer stays at zero until the actual start line is crossed.
func _restart_time_trial_lap() -> void:
	if _mode != Game.TIME_TRIAL or finished:
		return
	var r := _player_entry()
	if r.is_empty():
		return
	if _pending_class >= 0 and _pending_class != player.char_idx:
		_apply_class_switch(_pending_class)
		_pending_class = -1
		_rot_count = -1
	var sl: Dictionary = track.slot(_fly_idx, 0.0)
	player.global_position = sl["pos"]
	player.heading = sl["heading"]
	player.rotation = sl["heading"]
	player.velocity = Vector2.RIGHT.rotated(float(sl["heading"])) * 680.0
	player.boost = 0.0
	r["skip_lap"] = true
	r["last_cross"] = race_time
	_reseed_racer_progress(r)
	p_splits = [-1.0, -1.0, -1.0, -1.0]
	p_zone_color = [0, 0, 0, 0]
	p_off = [INF, INF, INF, INF]
	p_how = [0, 0, 0, 0]
	_reset_player_lap_capture()
	for pair in _telems:
		if pair[1] == player:
			pair[0].discard_current_lap(player)
	_live_clock_on = false
	_p_last_cross = race_time
	screen.clock(0.0)

func _quali_cross(r: Dictionary, cross_time: float) -> void:
	if r["skip_lap"]:
		# Out-lap after a restart: begin a fresh timed lap, record nothing.
		r["last_cross"] = cross_time
		r["skip_lap"] = false
		if r["judge"] != null:
			r["judge"].line(true, cross_time)
		if r["is_player"]:
			_p_last_cross = cross_time
			_live_clock_on = true
			_reset_player_lap_capture()
	else:
		var lap_t := cross_time - float(r["last_cross"])
		r["last_cross"] = cross_time
		_on_lap_done(r, lap_t)
		r["lap"] += 1
		if r["is_player"]:
			_p_last_cross = cross_time
			_live_clock_on = true
		elif r["judge"] != null:
			r["judge"].lap_done(lap_t)
			r["judge"].line(false, cross_time)
			if not _quali_over and r["judge"].ring_empty(r["node"].grip_lock, _quali_left):
				_fly_restart(r)
				return
	if _quali_over and not r["finished"]:
		_finish_quali_racer(r, cross_time)


func _reset_player_lap_capture() -> void:
	# The flying run-up is deliberately untimed and must not become part of a
	# saved PB/session ghost. Playback also re-anchors at the timing line.
	_ghost_i = 0
	_run_i = -1
	_run_at.fill(-1.0)
	_rec_pos = PackedVector2Array()
	_rec_rot = PackedFloat32Array()

func _finish_quali_racer(r: Dictionary, cross_time: float) -> void:
	r["finished"] = true
	r["total"] = cross_time
	_finishers += 1
	r["place"] = _finishers
	if r["is_player"]:
		player.frozen = true
		_live_clock_on = false
		if _mode != Game.MULTIPLAYER_QUALI and not _all_finished():
			# Your place is only known when the last laps are in, so they play
			# at four times the speed. At most a few seconds.
			_hurry(4)
			screen.wait_for_rest()
			return
	_check_quali_end()

## Play faster without changing how anyone drives: more steps a second, each as
## long as always (time_scale alone would make every step longer).
func _hurry(times: int) -> void:
	Engine.time_scale = times
	Engine.physics_ticks_per_second = 60 * times
	Engine.max_physics_steps_per_frame = 8 * times


func _check_quali_end() -> void:
	for r in racers:
		if not r["finished"]:
			return
	_on_quali_time_done()

func _on_quali_time_done() -> void:
	_hurry(1)
	_quali_store()
	if screen.results_on:
		screen.fill_rows()
	else:
		_show_quali_results()


## Leaving before everyone is home: the rest keep the best lap they have.
func _quali_settle() -> void:
	if _time_quali and finished and not _all_finished():
		for r in racers:
			r["finished"] = true
		_quali_store()


func _quali_store() -> void:
	# Grid = the field sorted by best lap (no lap set = back of the grid).
	var ordered := racers.duplicate()
	ordered.sort_custom(func(a, b): return float(a["best_lap"]) < float(b["best_lap"]))
	var grid: Array = []
	var rows: Array = []
	for r in ordered:
		grid.append(int(r["driver_id"]))
		rows.append({
			"id": int(r["driver_id"]),
			"time": float(r["best_lap"]),
			"zones": (r["best_zones"] as Array).duplicate(),
			"laps": (r["lap_times"] as Array).duplicate(),
		})
	Game.last_quali = rows
	if _mode == Game.SEASON_QUALI and Game.season_kind() == "quali":
		if not _awarded:
			_awarded = true
			Game.season_award(grid, grid[0], float(rows[0]["time"]), {"times": _quali_times()})
	elif _mode == Game.SEASON_QUALI:
		Game.season["grid"] = grid
		Game.season["grid_times"] = _quali_times()
		Game.season["stage"] = 1
		Game.season_save()
	else:
		Game.quick_grid = grid
	_flush_laps()

## Announcement toast (respects the hide-announcements setting).
func _announce(text: String, _col: Color, dur: float = 2.4) -> void:
	if Prefs.quali_hide_announce:
		return
	screen.news(text)
	_toast_t = dur


# --- Time-trial ghost ---------------------------------------------------------

func _build_ghost() -> void:
	_ghost = GHOST.new()
	_ghost.color = P.R.SUN          # your best ever
	_ghost.char_idx = int(_rec.get("best_class", -1))
	_ghost.visible = false
	add_child(_ghost)
	_dl_ghost = GHOST.new()
	_dl_ghost.color = P.R.CREAM     # the ghost you picked
	_dl_ghost.char_idx = int(Game.dl_ghost.get("best_class", -1))
	_dl_ghost.visible = false
	add_child(_dl_ghost)
	_sess_ghost = GHOST.new()
	_sess_ghost.color = TODAY       # your best today
	_sess_ghost.visible = false
	add_child(_sess_ghost)

func _update_ghost() -> void:
	if not is_instance_valid(player):
		return
	# Record position across all game modes for potential PB saving!
	_rec_pos.append(player.global_position)
	_rec_rot.append(player.rotation)
	_note_progress(_player_entry())
	if _mode != Game.TIME_TRIAL:
		return
	# All three run even while hidden, so one switched on in the pause menu is
	# where it should be, in the middle of the lap.
	_play_ghost(_ghost, Prefs.ghost_best, _rec)
	_play_ghost(_dl_ghost, Prefs.ghost_pick, Game.dl_ghost)
	_play_ghost(_sess_ghost, Prefs.ghost_sess, {"ghost_pos": _sess_ghost_pos, "ghost_rot": _sess_ghost_rot})
	_ghost_i += 1


func _play_ghost(gh: Node2D, on: bool, lap: Dictionary) -> void:
	var at: PackedVector2Array = lap.get("ghost_pos", PackedVector2Array())
	gh.visible = on and at.size() > 1
	if gh.visible:
		var i := mini(_ghost_i, at.size() - 1)
		gh.global_position = at[i]
		gh.rotation = lap["ghost_rot"][i]


## Another lap to race, picked in the pause menu: it joins the lap you are on.
func _new_pick() -> void:
	Game.load_dl_ghost(map_name)
	_dl_ghost.char_idx = int(Game.dl_ghost.get("best_class", -1))


# --- How far ahead of your best lap you are ------------------------------------

func _note_progress(me: Dictionary) -> void:
	if me.is_empty() or bool(me.get("skip_lap", false)) or int(me["lap"]) < 0 or not started:
		return
	var t := race_time - float(me["last_cross"])
	var i := _mark(_run_at, _run_i, int(me["track_unwrapped"]), t)
	# Compared when a new step is reached, or the clock alone would make it flicker.
	if (i != _run_i or t - _run_at[i] > 0.3) and i >= 0 and not _best_at.is_empty():
		var k := i
		while k > 0 and _best_at[k] < 0.0:       # the very end of a lap can be unmarked
			k -= 1
		_gap = t - maxf(0.0, _best_at[k])
	_run_i = i


## Notes the time for every step of the road reached since the last one. Steps
## only go forward, so the line itself and driving backwards change nothing.
func _mark(at: PackedFloat32Array, last: int, road: int, t: float) -> int:
	var i := posmod(road - _line_i, at.size())
	if i <= last or i > last + 40:
		return last
	for k in range(last + 1, i + 1):
		at[k] = t
	return i


## The same for the lap saved from another day, once, before the start.
func _learn_best() -> void:
	_run_at.resize(track.samples)
	_run_at.fill(-1.0)
	var path: PackedVector2Array = _rec["ghost_pos"]
	if path.size() < 2:
		return
	var at := _run_at.duplicate()
	var last := -1
	var r := {"track_idx": _line_i, "track_unwrapped": _line_i, "cp_g": 1 << 30}
	for k in path.size():
		_advance_track_progress(r, path[k])
		last = _mark(at, last, int(r["track_unwrapped"]), k / 60.0)
	_best_at = at


## Seconds behind your best lap here right now, negative when ahead. INF: no lap
## to compare with.
func gap_to_best() -> float:
	return INF if _best_at.is_empty() or _run_i < 0 else _gap


# --- HUD ---------------------------------------------------------------------


func _player_entry() -> Dictionary:
	for r in racers:
		if r["is_player"]:
			return r
	return {}

func _update_hud() -> void:
	# In multiplayer, clients may still be receiving spawned cars.
	if racers.is_empty():
		return
	var order := _standings()
	var i := 0
	var me: Dictionary = {}
	for k in order.size():
		if order[k]["is_player"]:
			i = k
			me = order[k]
			break
	if me.is_empty():
		return
	if _time_quali:
		if started and not _quali_over and _p_board_pos > 0 and i + 1 > _p_board_pos \
				and float(me["best_lap"]) < INF:
			_announce("%s goes faster. you are %s" % [order[i - 1]["name"], P.R.ordinal(i + 1)], Color.WHITE, 1.8)
		_p_board_pos = i + 1
	elif not _solo and started and not finished:
		if _prev_place > 0 and i + 1 < _prev_place:
			Sfx.play("overtake", -10.0)
		_prev_place = i + 1
	_p_last_cross = float(me["last_cross"])
	_live_clock_on = started and not finished and not bool(me["finished"]) and not bool(me.get("skip_lap", false))
	screen.draw_hud(order, i, me)


## Seconds between two ships beside each other in the race, "" while not known.
func _gap_between(a: Dictionary, b: Dictionary) -> String:
	var v := GAPS.apart(a, b, race_time)
	return "+%.2f" % v if v < INF else ""


## Live gap of `r` to the leader: time difference at the last checkpoint `r`
## crossed. Falls back to laps-down when the leader is too far ahead.
func _gap_text(leader: Dictionary, r: Dictionary) -> String:
	if r["finished"] and leader["finished"]:
		return "+%.3f" % (float(r["total"]) - float(leader["total"]))
	var g: int = r["cp_g"]
	var laps_down := int(floor(float(int(leader["cp_g"]) - g) / float(NCP)))
	if laps_down >= 1:
		return "+%dL" % laps_down
	var lt: Dictionary = leader["cp_times"]
	var rt: Dictionary = r["cp_times"]
	if lt.has(g) and rt.has(g):
		return "+%.3f" % maxf(0.0, float(rt[g]) - float(lt[g]))
	return ""

# --- Qualifying classification ---------------------------------------------

func _show_quali_results() -> void:
	finished = true
	Sfx.play("finish", -3.0)
	screen.results()


func _quali_continue() -> void:
	_quali_settle()
	if _mode == Game.SEASON_QUALI:
		get_tree().change_scene_to_file("res://season.tscn")
	elif _mode == Game.MULTIPLAYER_QUALI:
		if multiplayer.is_server():
			var sorted = []
			for r in racers:
				sorted.append({"id": r["driver_id"], "time": r["total"] if r["finished"] else INF})
			sorted.sort_custom(func(a, b): return a["time"] < b["time"])
			Network.mp_grid = sorted.map(func(a): return a["id"])
			rpc("_rpc_restart_mp_race", Network.mp_grid)
	else:
		Game.mode = Game.QUICK
		get_tree().change_scene_to_file("res://main.tscn")

@rpc("authority", "call_local", "reliable")
func _rpc_restart_mp_race(grid_order: Array) -> void:
	Game.mode = Game.MULTIPLAYER
	Network.mp_grid = grid_order
	get_tree().reload_current_scene()

# --- Results -------------------------------------------------------------------

func _show_results() -> void:
	finished = true
	Sfx.play("finish", -3.0)
	Prefs.haptic(30)
	var order := _standings()
	var p_place := 1
	for i in order.size():
		if order[i]["is_player"]:
			p_place = i + 1
			break
	if _mode == Game.QUICK or _mode == Game.SEASON_RACE:
		Prefs.record_race_result(p_place, player.char_idx)
		_rec["p_races"] = int(_rec["p_races"]) + 1
		if p_place == 1:
			_rec["p_wins"] = int(_rec["p_wins"]) + 1
		Game.save_rec(map_name, _rec)
		_rec_dirty = false
	# Points/medals bank from the FINAL crossing order — if cars are still
	# out there, the award waits for them (or for the instant fast-forward
	# when you leave). A prog-order snapshot could mis-score AI battles that
	# resolve after you crossed.
	_maybe_finalize_awards()
	screen.results()


func _tier_hex(tier: int) -> String:
	return "#" + Game.tier_color(tier).to_html(false)

func _player_place() -> int:
	var order := _standings()
	for i in order.size():
		if order[i]["is_player"]:
			return i + 1
	return 1

func _cell(text: String, color: String) -> String:
	return "[cell][color=%s]  %s  [/color][/cell]" % [color, "you" if text == "YOU" else text]

func _hcell(text: String) -> String:
	return "[cell][color=#bdb2c4]  %s  [/color][/cell]" % text.to_lower()


# --- Pause + navigation ------------------------------------------------------

## Your place as you cross a gate: the leader is the one who was there first.
## The live order can't say it, because a lap ends a moment before it is counted.
func _place_at_gate(rr: Dictionary) -> int:
	if _time_quali:
		return 1 + _standings().find_custom(func(r): return is_same(r, rr))
	var n := 1
	for r in racers:
		n += int(not is_same(r, rr) and r["pos_zone"].size() > rr["pos_zone"].size())
	return n


## Everyone's place through the race, a step for each quarter lap.
func _pos_series() -> Array:
	var out: Array = []
	var now := _standings()
	for r in racers:
		var pts: Array = []
		for k in r["pos_zone"].size():
			pts.append({"x": (k + 1) / 4.0, "y": float(r["pos_zone"][k])})
		if r["is_player"]:
			pts.push_front({"x": 0.0, "y": float(_start_pos)})
		if not r["finished"] and not pts.is_empty():      # still out there: up to this moment
			pts.append({"x": clampf(float(r["prog"]), pts[-1]["x"], pts[-1]["x"] + 0.25), "y": 1.0 + now.find_custom(func(o): return is_same(o, r))})
		if pts.size() > 1:
			out.append({"id": int(r["driver_id"]), "name": "you" if r["is_player"] else String(r["name"]), "pts": pts, "me": r["is_player"], "color": r["color"]})
	return out


## Where this lap lost most against your own quickest corners with that ship.
func _corner_cost(each: PackedFloat32Array, ship: int) -> Dictionary:
	if not _my_corners.has(ship):
		_my_corners[ship] = CORNERS.bests(load("res://ui/laps.gd").yours(map_name, ship), [], ship, Game.current_map())
	var best: PackedFloat32Array = CORNERS.bests([], _rec["history"], ship, Game.current_map())
	for k in best.size():
		best[k] = minf(best[k], _my_corners[ship][k])
	var out := {}
	for k in mini(each.size(), best.size()):
		var loss := each[k] - best[k]
		if loss < INF and loss >= CORNERS.WORTH and loss > float(out.get("loss", 0.0)):
			out = {"k": k, "loss": loss}
	return out


## One thing to try next, from the fastest lap you just drove: {k, loss, by, one},
## or {} when there is nothing clear to say.
func tip() -> Dictionary:
	var now := _session_laps()
	var mine := now.filter(func(l): return l["mine"])
	if mine.is_empty():
		return {}
	var one: Dictionary = mine[0]
	if one["time"] != _tip_for:
		_tip_for = one["time"]
		var laps: Array = load("res://ui/laps.gd").yours(map_name) + load("res://ui/laps.gd").others(map_name) + now.filter(func(l): return not l["mine"])
		_tip = CORNERS.most(one, laps, Game.current_map())
		if not _tip.is_empty():
			_tip["one"] = one
	return _tip


## Every racer's fastest lap of this session, in full.
func _session_laps() -> Array:
	var out: Array = []
	for i in mini(racers.size(), _telems.size()):
		var r: Dictionary = racers[i]
		var rec = _telems[i][0]
		if rec.session_samples().is_empty():
			continue
		var t: float = rec.session_trace_time()
		if absf(t - float(r["best_lap"])) < 0.03:       # the time you saw on screen
			t = float(r["best_lap"])
		var you: bool = r["is_player"]
		out.append({"ship": int(r["char_idx"]), "time": t, "samples": rec.session_samples(), "mine": you,
			"who": "you" if you else String(r["name"]), "name": "your best now" if you else "%s's best now" % r["name"]})
	return out


## How you stand on today's circuit, or "" when nobody knows.
func _today_word() -> String:
	if not _is_daily() or not _daily_known or _daily_rows.is_empty():
		return ""
	var mine := _today_time()
	if mine == INF:
		return ""
	return "%s today" % P.R.ordinal(1 + _daily_rows.filter(func(d): return not _is_me(d) and float(d["time_seconds"]) < mine).size())


func _your_race() -> String:
	return "\n[color=#bdb2c4]you[/color]  top speed %d km/h, %.0f s on the walls, %d crash%s, ring empty %d time%s" % [
		Game.kmh(player.top_speed), player.grip_time, player.crashes, "" if player.crashes == 1 else "es",
		player.lockouts, "" if player.lockouts == 1 else "s"]


## CHAMPIONSHIP tab (season race): current standings + a live projection of the
## table if the race ended at the current on-track order.
func _pause_champ_bbcode() -> String:
	if _awarded:                                       # counted already: just the table
		var t := "[color=#bdb2c4]the table after this round[/color]\n[table=3]" + _hcell("#") + _hcell("DRIVER") + _hcell("points")
		var st := Game.season_standings()
		for i in st.size():
			var c := "#ffb81c" if int(st[i]["id"]) == 0 else "#f7ead2"
			t += _cell(str(i + 1), c) + _cell(Game.driver_name(int(st[i]["id"])), c) + _cell(str(int(st[i]["pts"])), c)
		return t + "[/table]"
	var cur: Array = Game.season_standings()          # [{id, pts}], current order
	var order := _standings()                          # live race order
	var race_pos: Dictionary = {}
	for i in order.size():
		race_pos[int(order[i]["driver_id"])] = i
	var cur_pos: Dictionary = {}
	for i in cur.size():
		cur_pos[int(cur[i]["id"])] = i
	# Projected points = banked points + points for the current race position.
	var proj: Array = []
	for e in cur:
		var id: int = int(e["id"])
		var gain: int = 0
		if race_pos.has(id) and int(race_pos[id]) < Game.POINTS.size():
			gain = Game.POINTS[int(race_pos[id])]
		proj.append({"id": id, "was": int(e["pts"]), "gain": gain,
			"pts": int(e["pts"]) + gain})
	proj.sort_custom(func(a, b): return int(a["pts"]) > int(b["pts"]))

	var round_n: int = int(Game.season["round"]) + 1
	var rounds_total: int = (Game.season["rounds"] as Array).size()
	var s := "[color=#bdb2c4]round %d of %d, and how it would stand if it ended now[/color]\n" % [
		round_n, rounds_total]
	s += "[table=5]"
	s += _hcell("#") + _hcell("DRIVER") + _hcell("NOW") + _hcell("this round") + _hcell("would be")
	for i in proj.size():
		var e2: Dictionary = proj[i]
		var id2: int = int(e2["id"])
		var is_p := id2 == 0
		var col := "#ffb81c" if is_p else "#f7ead2"
		var was_pos: int = int(cur_pos[id2])
		var dtxt := ""
		if was_pos > i:
			dtxt = "  [color=#4fd0c1]▲%d[/color]" % (was_pos - i)
		elif was_pos < i:
			dtxt = "  [color=#ff8fa6]▼%d[/color]" % (i - was_pos)
		var nm := Game.driver_name(id2) + ("" if is_p else "")
		var gtxt: String = "+%d" % int(e2["gain"]) if int(e2["gain"]) > 0 else "—"
		s += _cell("%d%s" % [i + 1, dtxt], "#ffb81c" if i == 0 else col)
		s += _cell(nm, col)
		s += _cell(str(int(e2["was"])), "#bdb2c4")
		s += _cell(gtxt, "#4fd0c1" if int(e2["gain"]) > 0 else "#bdb2c4")
		s += _cell(str(int(e2["pts"])), col)
	s += "[/table]"
	return s


## FIELD / SHIPS tab: live standings (races) or per-ship session summary (TT).
func _pause_field_bbcode() -> String:
	var s := ""
	if _mode == Game.TIME_TRIAL or _solo:
		s += "[color=#bdb2c4]by ship[/color]\n[table=4]"
		s += _hcell("SHIP") + _hcell("LAPS") + _hcell("BEST") + _hcell("AVG")
		for c in Game.CHARACTERS.size():
			var n := 0
			var best := INF
			var sum := 0.0
			for k in _tt_laps.size():
				if int(_tt_lap_classes[k]) == c:
					n += 1
					sum += float(_tt_laps[k])
					best = minf(best, float(_tt_laps[k]))
			if n == 0:
				continue
			var hexc := "#" + (Game.CHARACTERS[c]["color"] as Color).to_html(false)
			s += _cell(P.ship_name(c), hexc) + _cell(str(n), "#f7ead2")
			s += _cell(Game.fmt_time(best), "#f7ead2") + _cell(Game.fmt_time(sum / n), "#bdb2c4")
		s += "[/table]\n"
		s += "[color=#bdb2c4]your best parts put together[/color]  [color=%s]%s[/color]      " % [
			_tier_hex(Game.TIER_PURPLE), Game.fmt_time(_optimal_lap())]
		s += "[color=#bdb2c4]best today[/color]  %s" % Game.fmt_time(session_best)
	else:
		var order := _standings()
		var leader: Dictionary = order[0] if order.size() > 0 else {}
		s += "[table=8]"
		s += _hcell("#") + _hcell("RACER") + _hcell("SHIP") + _hcell("LAP") \
			+ _hcell("GAP") + _hcell("BEST LAP") + _hcell("top speed") + _hcell("mistakes")
		for i in order.size():
			var r: Dictionary = order[i]
			var col := "#ffb81c" if r["is_player"] else "#f7ead2"
			var lap_txt: String = "done" if r["finished"] else "lap %d" % mini(int(r["lap"]) + 1, _laps)
			var gap := "—" if i == 0 else _gap_text(leader, r)
			var fast: String = Game.fmt_time(r["best_lap"]) if float(r["best_lap"]) < INF else "—"
			var inc: int = r["node"].crashes + r["node"].lockouts
			s += _cell(str(i + 1), col) + _cell(r["name"], col) + _cell(String(r["ship"]).capitalize(), "#bdb2c4")
			s += _cell(lap_txt, col) + _cell(gap, col)
			s += "[cell][color=%s]  %s  [/color][/cell]" % [("#4fd0c1" if absf(float(r["best_lap"]) - sess_any_lap) < 0.0005 else "#f7ead2"), fast]
			s += _cell("%d" % Game.kmh(r["node"].top_speed), "#bdb2c4")
			s += _cell(str(inc) if inc > 0 else "none", "#bdb2c4")
		s += "[/table]"
	return s


## LAPS tab: the race's fastest lap, your lap-by-lap, and every racer's best.
func _pause_laps_bbcode() -> String:
	var s := ""
	if sess_any_lap < INF:
		s += "[color=#bdb2c4]fastest lap[/color]  [color=%s]%s[/color]  ·  %s\n\n" % [
			_tier_hex(Game.TIER_PURPLE), Game.fmt_time(sess_any_lap), Game.driver_name(sess_fast_id)]
	if _mode == Game.TIME_TRIAL or _solo:
		s += "[color=#bdb2c4]your last laps[/color]\n"
		var shown := mini(14, _tt_laps.size())
		for k in shown:
			var idx := _tt_laps.size() - 1 - k
			var hx := "#" + (Game.char_stats(int(_tt_lap_classes[idx]))["color"] as Color).to_html(false)
			s += "[color=%s]lap %d  %s  %s[/color]\n" % [hx, idx + 1,
				Game.fmt_time(float(_tt_laps[idx])), P.ship_name(int(_tt_lap_classes[idx]))]
	else:
		var me: Dictionary = {}
		for r in racers:
			if r["is_player"]:
				me = r
				break
		s += "[color=#bdb2c4]your laps[/color]\n"
		var lts: Array = me.get("lap_times", [])
		var pbest := INF
		for t in lts:
			pbest = minf(pbest, float(t))
		for k in lts.size():
			var lt := float(lts[k])
			var pos_s := ""
			if k < _pos_hist.size():
				pos_s = "  %s" % P.R.ordinal(int(_pos_hist[k]))
			var dcol := _tier_hex(Game.TIER_GREEN) if lt <= pbest else "#f7ead2"
			s += "[color=%s]lap %d  %s[/color][color=#bdb2c4]%s[/color]\n" % [dcol, k + 1, Game.fmt_time(lt), pos_s]
		s += "\n[color=#bdb2c4]best laps[/color]\n[table=3]"
		s += _hcell("RACER") + _hcell("SHIP") + _hcell("BEST")
		var fo := racers.duplicate()
		fo.sort_custom(func(a, b): return float(a["best_lap"]) < float(b["best_lap"]))
		for r in fo:
			var bl: String = Game.fmt_time(r["best_lap"]) if float(r["best_lap"]) < INF else "—"
			var col2 := "#ffb81c" if r["is_player"] else "#f7ead2"
			s += _cell(r["name"], col2) + _cell(String(r["ship"]).capitalize(), "#bdb2c4") + _cell(bl, col2)
		s += "[/table]\n"
		s += "[color=#bdb2c4]your best parts put together[/color] [color=%s]%s[/color]   [color=#bdb2c4]top speed[/color] %d km/h" % [
			_tier_hex(Game.TIER_PURPLE), Game.fmt_time(_optimal_lap()), Game.kmh(player.top_speed)]
	return s


## Flush session data into the persistent stores: per-class lap counts,
## distance driven, and any unsaved record changes.
func _flush_laps() -> void:
	for ci in _laps_by_class:
		Prefs.record_laps(int(_laps_by_class[ci]), int(ci))
	_laps_by_class = {}
	Prefs.record_distance(player.dist_px)
	player.dist_px = 0.0
	if _rec_dirty:
		Game.save_rec(map_name, _rec)
		_rec_dirty = false

@rpc("authority", "call_local")
func _rpc_restart() -> void:
	get_tree().paused = false
	_flush_laps()
	get_tree().reload_current_scene()

func _restart() -> void:
	if not Game.is_mp_session():
		_rpc_restart()
	elif multiplayer.has_multiplayer_peer() and Network.is_hosting:
		rpc("_rpc_restart")

@rpc("authority", "call_local")
func _rpc_next_track(map_idx: int) -> void:
	get_tree().paused = false
	_flush_laps()
	Game.selected_map = map_idx
	Game.quick_grid = []
	get_tree().change_scene_to_file("res://main.tscn")

func _next_track() -> void:
	var to := (Game.selected_map + 1) % Game.MAPS.size()
	if not Game.is_mp_session():
		_rpc_next_track(to)
	elif Network.is_hosting:
		rpc("_rpc_next_track", to)

func _all_finished() -> bool:
	for r in racers:
		if not r["finished"]:
			return false
	return true

## Bank cup/season points once everyone has a real or deliberately projected
## finish total.
func _maybe_finalize_awards() -> void:
	if _awarded or not finished or not _all_finished():
		return
	_awarded = true
	var order := _standings()
	if Game.in_cup and Game.cup_active >= 0 and _mode == Game.QUICK:
		var cup_ids: Array = []
		for e in order:
			cup_ids.append(e["driver_id"])
		Game.cup_award(cup_ids)
	if _mode == Game.SEASON_RACE:
		var ids: Array = []
		for e in order:
			ids.append(e["driver_id"])
		Game.season_award(ids, sess_fast_id, sess_any_lap)

## Project cars still on track from their own observed pace. Real finishers keep
## their exact totals, so a projected rival can never jump ahead of a car that
## has already crossed the line.
func _force_finish_stragglers() -> void:
	for r in racers:
		if r["finished"]:
			continue
		var pace := 60.0
		var lts: Array = r["lap_times"]
		if not lts.is_empty():
			var lsum := 0.0
			for t in lts:
				lsum += float(t)
			pace = lsum / lts.size()
		elif float(r["best_lap"]) < INF:
			pace = float(r["best_lap"]) * 1.02
		var left: float = maxf(0.05, float(_laps) - float(r["prog"]))
		# race_time is necessarily at/after every real finisher's crossing.
		r["total"] = race_time + left * pace

	# Sort explicitly by finish time BEFORE marking projected entries finished.
	# The old implementation marked them first; _standings() then compared their
	# default place=0 and moved every projected car ahead of the real winner.
	var final_order := racers.duplicate()
	final_order.sort_custom(func(a, b): return float(a["total"]) < float(b["total"]))
	_finishers = final_order.size()
	for i in final_order.size():
		final_order[i]["finished"] = true
		final_order[i]["place"] = i + 1


## Shared exit hygiene: bank a stable real+projected classification when the
## player chooses Continue before the rest of the field finishes naturally.
func _settle_before_exit() -> void:
	if finished and not _awarded and _mode in [Game.QUICK, Game.SEASON_RACE]:
		if not _all_finished():
			_force_finish_stragglers()
		_maybe_finalize_awards()

func _to_menu() -> void:
	get_tree().paused = false
	_quali_settle()
	_settle_before_exit()
	_flush_laps()
	var to := "res://main_menu.tscn"
	if _mode in [Game.SEASON_QUALI, Game.SEASON_RACE] or (_mode == Game.TIME_TRIAL and Game.tt_return_season):
		to = "res://season.tscn"
	elif Game.in_cup and Game.cup_active >= 0 and _mode == Game.QUICK:
		to = "res://ui/cup_hub.tscn"
	elif _mode in [Game.QUICK, Game.QUICK_QUALI, Game.TIME_TRIAL]:
		load("res://ui/setup.gd").kind = "trial" if _mode == Game.TIME_TRIAL else ("session" if _session() else "race")
		to = "res://ui/setup.tscn"
	get_tree().change_scene_to_file(to)


## A qualifying session on its own, with no race after it.
func _session() -> bool:
	return _mode == Game.QUICK_QUALI and Game.session_only


func _may_restart() -> bool:
	return not Game.is_mp_session() or Network.is_hosting


func _leave_word() -> String:
	if _mode in [Game.SEASON_QUALI, Game.SEASON_RACE] or Game.tt_return_season and _mode == Game.TIME_TRIAL:
		return "back to the season"
	if Game.in_cup and Game.cup_active >= 0 and _mode == Game.QUICK:
		return "back to the cups"
	return "leave the race" if screen.kind == "race" else "i'm done"


func _where() -> String:
	if Game.is_mp_session() or _mode == Game.TIME_TRIAL:      # nobody there has a level
		return map_name
	return "%s, level %d" % [map_name, Game.difficulty + 1]


## What you can do from the results, the most likely thing first.
func _after() -> Array:
	match _mode:
		Game.SEASON_QUALI: return [["continue" if Game.season_kind() == "quali" else "see the grid", _quali_continue]]
		Game.SEASON_RACE: return [["continue", _to_season]]
		Game.QUICK_QUALI:
			if _session():
				return [["again", _restart], ["next circuit", _next_track], ["done", _to_menu]]
			return [["go to the race", _quali_continue], ["done", _to_menu]]
		Game.MULTIPLAYER_QUALI:
			return [["go to the race", _quali_continue]] if _may_restart() else [["waiting for the host", func(): pass]]
	if Game.in_cup and Game.cup_active >= 0 and _mode == Game.QUICK:
		return [["continue", _to_cup]]
	if Game.is_mp_session():
		if not _may_restart():
			return [["waiting for the host", func(): pass], ["leave", _to_menu]]
		return [["back to the room", func(): _rpc_to_room.rpc()], ["race again", _restart], ["leave", _to_menu]]
	return [["race again", _restart], ["next circuit", _next_track], ["done", _to_menu]]

## Everyone goes back to the room together, to pick the next circuit.
@rpc("authority", "call_local", "reliable")
func _rpc_to_room() -> void:
	get_tree().paused = false
	_flush_laps()
	Network.mp_grid = []
	get_tree().change_scene_to_file("res://ui/multiplayer_lobby.tscn")


func _to_season() -> void:
	get_tree().paused = false
	_settle_before_exit()
	_flush_laps()
	get_tree().change_scene_to_file("res://season.tscn")

func _to_cup() -> void:
	get_tree().paused = false
	_settle_before_exit()
	_flush_laps()
	get_tree().change_scene_to_file("res://ui/cup_hub.tscn")

func _mp_custom_spawn(data: Variant) -> Node:
	var id: int = data["id"]
	var is_ai: bool = data["is_ai"]
	var ship_idx: int = data["ship_idx"]
	var speed_mult: float = data["speed_mult"]
	var start_pos: Vector2 = data["pos"]
	var start_heading: float = data["heading"]
	
	var node
	if is_ai:
		node = PILOT_SCENE.instantiate()
		node.name = "Bot_%d" % abs(id)
		node.setup(track, Game.char_stats(ship_idx), Game.DRIVERS[abs(id) % Game.DRIVERS.size()], Game.diff_scale())
	else:
		node = PLAYER_SCENE.instantiate()
		node.name = str(id)
		node.set_multiplayer_authority(id, true)
		var sync = node.get_node_or_null("Sync")
		if sync:
			sync.set_multiplayer_authority(id)
		node.char_idx = ship_idx
		node._apply_character(Game.char_stats(ship_idx))
		
	node.speed_multiplier = speed_mult
	node.position = start_pos
	node.heading = start_heading
	node.rotation = start_heading
	node.frozen = true
	return node
