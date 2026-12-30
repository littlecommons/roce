extends Node
## Autoload "Prefs": player settings and lifetime stats, persisted to disk.
## Also restores a saved season on boot so "Continue Season" works across
## app launches.

const PATH := "user://prefs.dat"

# Settings
var player_name: String = ""
var sound_on: bool = true
var music_on: bool = true
var haptics_on: bool = true
var reduce_motion: bool = false
var last_map: String = ""      # the circuit you chose last
var more_numbers: bool = true    # speed, parts and records while driving
var use_left: bool = false       # arcade: power-up button on the left side
var ghost_best := true          # time trial: which laps drive along with you
var ghost_sess := true
var ghost_pick := true
var master_volume: float = 1.0   # 0..1, applied to the Master audio bus

# Qualifying display toggles (the session is always simulated the same; these
# only hide parts of the on-screen presentation).
var quali_hide_ai: bool = false
var quali_hide_announce: bool = false
var quali_hide_board: bool = false

# Maps excluded from RANDOM draws (season random/in-order fill, featured
# circuit). Stored by name so it survives roster changes. Manual track select
# still shows every map — this only affects random selection.
var maps_disabled: Array = []

# Whether the how-to-play overlay has been shown before the first race.
var tutorial_seen: bool = false

# Lifetime stats
var stat_races: int = 0      # full races finished (quick + season)
var stat_wins: int = 0
var stat_podiums: int = 0
var stat_laps: int = 0       # total laps completed anywhere
var stat_champs: int = 0     # season championships won
var stat_dist: float = 0.0   # total distance driven, in px (shown as km)

# Per-class career: one dict per ship class {laps, races, wins, podiums}.
var class_stats: Array = []

# Cup ladder: best medal per cup (0 none · 1 bronze · 2 silver · 3 gold).
var cup_medals: Array = []

# Last-used season setup (calendar length, distance, quali, map mode, repeats…)
# so a new season starts from your previous choices.
var season_prefs: Dictionary = {}
# Best times online. Off = the game never contacts the server at all.
var share_times := true
var hidden := {}             # players you hid in best times: their id -> name
var online_id := ""          # who you are on the server, kept to ask for your times back


func _fresh_class_stats() -> Array:
	var out: Array = []
	for i in Game.CHARACTERS.size():
		out.append({"laps": 0, "races": 0, "wins": 0, "podiums": 0})
	return out


func _ready() -> void:
	class_stats = _fresh_class_stats()
	for i in Game.CUPS.size():
		cup_medals.append(0)
	load_prefs()
	Game.season_load()
	# Career-locked ship selected in an older save: fall back to VECTOR.
	if not Game.ship_unlocked(Game.character):
		Game.character = 0


func load_prefs() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if not f:
		return
	var d = f.get_var()
	f.close()
	if d is Dictionary:
		player_name = String(d.get("player_name", ""))
		sound_on = bool(d.get("sound", true))
		music_on = bool(d.get("music", true))
		haptics_on = bool(d.get("haptics", true))
		reduce_motion = bool(d.get("reduce_motion", false))
		last_map = String(d.get("last_map", ""))
		# Until build 26 it was off unless you chose it, under "more_numbers". The
		# new name turns it on once for everyone; switching it off then stays.
		more_numbers = bool(d.get("numbers", true))
		use_left = bool(d.get("use_left", false))
		ghost_best = bool(d.get("ghost_best", true))
		ghost_sess = bool(d.get("ghost_sess", true))
		ghost_pick = bool(d.get("ghost_pick", true))
		share_times = bool(d.get("share_times", true))
		online_id = String(d.get("online_id", ""))
		hidden = d.get("hidden", {}) if d.get("hidden") is Dictionary else {}
		master_volume = clampf(float(d.get("master_vol", 1.0)), 0.0, 1.0)
		quali_hide_ai = bool(d.get("q_hide_ai", false))
		quali_hide_announce = bool(d.get("q_hide_announce", false))
		quali_hide_board = bool(d.get("q_hide_board", false))
		var md = d.get("maps_off", [])
		if md is Array:
			maps_disabled = md
		tutorial_seen = bool(d.get("tutorial", false))
		stat_races = int(d.get("races", 0))
		stat_wins = int(d.get("wins", 0))
		stat_podiums = int(d.get("podiums", 0))
		stat_laps = int(d.get("laps", 0))
		stat_champs = int(d.get("champs", 0))
		stat_dist = float(d.get("dist", 0.0))
		Game.character = clampi(int(d.get("character", 0)), 0, Game.CHARACTERS.size() - 1)
		Game.difficulty = clampi(int(d.get("difficulty", Game.difficulty)), 0, Game.DIFF_NAMES.size() - 1)
		var cs = d.get("class_stats", [])
		if cs is Array and cs.size() > 0 and cs.size() <= Game.CHARACTERS.size():
			# Roster can grow between versions (v1.8 added TITAN + WISP):
			# keep every existing class career and pad the new slots.
			class_stats = cs
			while class_stats.size() < Game.CHARACTERS.size():
				class_stats.append({"laps": 0, "races": 0, "wins": 0, "podiums": 0})
		var sp = d.get("season_prefs", {})
		if sp is Dictionary:
			season_prefs = sp
		var cm = d.get("cup_medals", [])
		if cm is Array:
			for i in mini(cm.size(), cup_medals.size()):
				cup_medals[i] = int(cm[i])


func save_prefs() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_var({
			"player_name": player_name,
			"sound": sound_on,
			"music": music_on,
			"haptics": haptics_on,
			"reduce_motion": reduce_motion,
			"last_map": last_map,
			"numbers": more_numbers,
			"use_left": use_left,
			"ghost_best": ghost_best,
			"ghost_sess": ghost_sess,
			"ghost_pick": ghost_pick,
			"share_times": share_times,
			"online_id": online_id,
			"hidden": hidden,
			"master_vol": master_volume,
			"q_hide_ai": quali_hide_ai,
			"q_hide_announce": quali_hide_announce,
			"q_hide_board": quali_hide_board,
			"maps_off": maps_disabled,
			"tutorial": tutorial_seen,
			"races": stat_races,
			"wins": stat_wins,
			"podiums": stat_podiums,
			"laps": stat_laps,
			"champs": stat_champs,
			"dist": stat_dist,
			"character": Game.character,
			"difficulty": Game.difficulty if Game.level_before < 0 else Game.level_before,
			"class_stats": class_stats,
			"season_prefs": season_prefs,
			"cup_medals": cup_medals,
		})
		f.close()


## Short haptic tap (no-op when disabled or unsupported).
func haptic(ms: int = 12) -> void:
	if haptics_on:
		Input.vibrate_handheld(ms)


func record_race_result(place: int, class_idx: int = -1) -> void:
	stat_races += 1
	if place == 1:
		stat_wins += 1
	if place <= 3:
		stat_podiums += 1
	if class_idx >= 0 and class_idx < class_stats.size():
		class_stats[class_idx]["races"] += 1
		if place == 1:
			class_stats[class_idx]["wins"] += 1
		if place <= 3:
			class_stats[class_idx]["podiums"] += 1
	save_prefs()


func record_laps(n: int, class_idx: int = -1) -> void:
	if n > 0:
		stat_laps += n
		if class_idx >= 0 and class_idx < class_stats.size():
			class_stats[class_idx]["laps"] += n
		save_prefs()


func record_distance(px: float) -> void:
	if px > 0.0:
		stat_dist += px
		save_prefs()


func record_championship() -> void:
	stat_champs += 1
	save_prefs()


func cup_medal(ci: int) -> int:
	return int(cup_medals[ci]) if ci >= 0 and ci < cup_medals.size() else 0

## Store a cup result if it beats the previous best medal.
func record_cup_medal(ci: int, medal: int) -> void:
	if ci >= 0 and ci < cup_medals.size() and medal > int(cup_medals[ci]):
		cup_medals[ci] = medal
		save_prefs()
