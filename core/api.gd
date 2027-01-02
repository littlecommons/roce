extends Node

signal leaderboard_loaded(map_name, data)

var reached := false          # did the last question about times get an answer?
signal ghost_downloaded(filename, data, for_offline)
signal daily_loaded(map_name, day, data)
signal world_record_loaded(map_name, data)
signal record_submitted(map_name, data)
signal daily_submitted(map_name, day, data)

# Which Firebase project the best times live in. It is not in this repository:
# copy online_config.example.gd to online_config.gd and fill in your own. Without
# that file the game never goes online, and everything else works.
const CONFIG := "res://core/online_config.gd"
var firebase_config: Dictionary = load(CONFIG).FIREBASE if ResourceLoader.exists(CONFIG) else {}

const OTHERS := preload("res://ui/others.gd")

var _auth: FirebaseAuth
var _firestore: FirebaseFirestore
var _storage: FirebaseStorage
var _global_uploads: Dictionary = {}  # map -> fastest request currently running
var _global_confirmed: Dictionary = {} # map -> fastest accepted this session
var _daily_candidates: Dictionary = {} # day|map -> fastest local lap this session
var _best_rows: Dictionary = {} # map -> {uid: their row in the all-time list}, as last seen
const DAY_LAPS := "daily_laps/"  # where a lap of today lives, not among the replay files
const LONGEST_LAP := 150000      # packed; a lap of about two minutes

func _ready() -> void:
	# Times keep coming and going while a race is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	Firebase.process_mode = Node.PROCESS_MODE_ALWAYS
	_auth = Firebase.Auth
	if firebase_config.is_empty():
		return
	# GodotFirebase v2.6+ mutates its URL templates in _setup_modules. Since _setup_modules
	# is called on boot by the plugin with an empty config, we must reset the templates
	# before calling it again with our real config.
	if Firebase.Auth != null:
		Firebase.Auth._signup_request_url = "accounts:signUp?key=%s"
		Firebase.Auth._signin_request_url = "accounts:signInWithPassword?key=%s"
		Firebase.Auth._signin_custom_token_url = "accounts:signInWithCustomToken?key=%s"
		Firebase.Auth._signin_with_oauth_request_url = "accounts:signInWithIdp?key=%s"
		Firebase.Auth._userdata_request_url = "accounts:lookup?key=%s"
		Firebase.Auth._refresh_request_url = "/v1/token?key=%s"
		Firebase.Auth._oobcode_request_url = "accounts:sendOobCode?key=%s"
		Firebase.Auth._delete_account_request_url = "accounts:delete?key=%s"
		Firebase.Auth._update_account_request_url = "accounts:update?key=%s"

	# Retain default GodotFirebase keys (like cacheLocation) to prevent dictionary key crashes
	Firebase._config.merge(firebase_config, true)
	
	# Disconnect the request_completed signal to prevent a double-connect crash 
	# when _setup_modules() is called for the second time
	if Firebase.Auth.request_completed.is_connected(Firebase.Auth._on_FirebaseAuth_request_completed):
		Firebase.Auth.request_completed.disconnect(Firebase.Auth._on_FirebaseAuth_request_completed)
		
	Firebase._setup_modules()
	
	_auth = Firebase.Auth
	_firestore = Firebase.Firestore
	_storage = Firebase.Storage
	
	# When auth lands: persist the session (the addon does NOT auto-save), then
	# push runs queued while offline. Anonymous login emits signup_succeeded,
	# not login_succeeded, so both signals are essential to keeping one uid.
	_auth.login_succeeded.connect(_on_auth_ready)
	_auth.signup_succeeded.connect(_on_auth_ready)
	_auth.token_refresh_succeeded.connect(_on_auth_ready)
	var retry_timer := Timer.new()
	retry_timer.wait_time = 30.0
	retry_timer.autostart = true
	add_child(retry_timer)
	retry_timer.timeout.connect(func():
		Game.retry_pending_daily()
		if OfflineSync:
			OfflineSync.flush_if_online())
	_sign_in.call_deferred()       # after Prefs has read whether you share at all

# Authenticate so we have permission to write. Reuse the SAVED anonymous
# session first — a fresh login_anonymous() every boot mints a new uid,
# which forks your leaderboard identity (new doc id + new "#tag") and
# orphans your previous records. Only mint a new one when nothing is saved.
# ("Encrypted Firebase Auth file does not exist" on first boot is normal —
# it just means there's no saved session yet.)
func _sign_in() -> void:
	if firebase_config.is_empty() or not Prefs.share_times or _auth.is_logged_in():
		return
	if not _auth.check_auth_file():
		# check_auth_file may have STARTED a token refresh; calling
		# login while Auth is busy is what spams "Auth is currently
		# busy". Only mint a fresh account when Auth is truly idle.
		if not _auth.is_busy:
			_auth.login_anonymous()

## The switch in settings. Off: signed out here, nothing asked and nothing sent,
## and laps that were waiting to go are forgotten. The saved session stays, so
## turning it on again is still you.
func share(on: bool) -> void:
	Prefs.share_times = on
	Prefs.save_prefs()
	if on:
		_sign_in()
		return
	_auth.auth = {}
	_daily_candidates.clear()
	Game.forget_pending_daily()
	if OfflineSync:
		OfflineSync.clear_pending()

## Settings, erase everything: a new identity. What was shared stays with the old one.
func forget_me() -> void:
	_auth.auth = {}
	_auth.remove_auth()
	Prefs.online_id = ""
	Prefs.save_prefs()
	_global_confirmed.clear()
	_daily_candidates.clear()
	Game.forget_pending_daily()
	_sign_in()

func _on_auth_ready(a: Dictionary) -> void:
	if not Prefs.share_times:      # switched off while signing in
		_auth.auth = {}
		return
	_auth.save_auth(a)
	if my_uid() != "" and my_uid() != Prefs.online_id:
		Prefs.online_id = my_uid()
		Prefs.save_prefs()
	if OfflineSync:
		OfflineSync.flush_if_online()
	Game.retry_pending_daily()

## The signed-in uid ("" while logged out) — lets UI mark YOUR leaderboard row.
func my_uid() -> String:
	if _auth != null and _auth.is_logged_in():
		return str(_auth.auth.get("localid", ""))
	return ""

func _cloud_services_ready() -> bool:
	# Auth loads its saved idtoken synchronously, but the service modules do not
	# receive the refreshed token until login/token_refresh succeeds. Checking
	# only Auth.is_logged_in() lets simultaneous menu queries race into the
	# add-on's fallback anonymous login path.
	return _auth != null and _auth.is_logged_in() \
		and _firestore != null and _firestore.auth != null \
		and _firestore.auth.has("idtoken") \
		and Firebase.Functions != null and Firebase.Functions.auth != null \
		and Firebase.Functions.auth.has("idtoken") \
		and Firebase.Storage != null and Firebase.Storage._auth != null \
		and Firebase.Storage._auth.has("idtoken")

## Wait briefly for the boot-time login to land (anonymous auth takes a
## network round-trip). Returns true when logged in.
func _await_login(timeout: float = 6.0) -> bool:
	if firebase_config.is_empty() or not Prefs.share_times:
		return false
	if _cloud_services_ready():
		return true
	var t := 0.0
	while t < timeout:
		await get_tree().create_timer(0.25).timeout
		if not Prefs.share_times:
			return false
		if _cloud_services_ready():
			return true
		t += 0.25
	return false

func upload_time(map_name: String, time_seconds: float, ship_idx: int, difficulty: int, ghost_path: String) -> bool:
	if not Prefs.share_times:
		return false
	# save_rec() can run more than once while a result screen is being built.
	# Do not upload the same unchanged PB in parallel.
	if _global_confirmed.has(map_name) and float(_global_confirmed[map_name]) <= time_seconds:
		return true
	if _global_uploads.has(map_name) and float(_global_uploads[map_name]) <= time_seconds:
		return true
	_global_uploads[map_name] = time_seconds
	if not await _await_login():
		_clear_global_upload(map_name, time_seconds)
		if OfflineSync:
			OfflineSync.add_pending(map_name, time_seconds, ship_idx, difficulty, ghost_path)
		return false

	var ghost_filename = ""
	var uid = _auth.auth.localid
	var player_name = (Prefs.player_name if Prefs.player_name != "" else "Racer") + "#" + str(uid).substr(0, 4)
	
	# 1. Upload the replay of that lap, and only that, to Firebase Storage
	if FileAccess.file_exists(ghost_path):
		var bytes := Game.replay_bytes(map_name)
		
		var safe_map = map_name.to_lower().replace(" ", "_")
		ghost_filename = "ghosts/" + uid + "_" + safe_map + ".dat"
		
		# Compress to save Firebase Storage bandwidth
		var compressed_bytes = bytes.compress(FileAccess.COMPRESSION_GZIP)
		
		# Firebase Storage task
		await _storage.ref(ghost_filename).put_data(compressed_bytes)
		# We won't strictly fail the record if ghost fails, but ideally it works
		if not Prefs.share_times:      # switched off meanwhile: the time stays here
			_clear_global_upload(map_name, time_seconds)
			return false
	
	# 2. Call the Cloud Function to validate and save the time
	var dict = {
		"uid": uid,
		"map_name": map_name,
		"player_name": player_name,
		"time_seconds": time_seconds,
		"ship_idx": ship_idx,
		"difficulty": difficulty,
		"ghost_file": ghost_filename
	}
	
	var function_task = Firebase.Functions.execute(
		"submitTime", HTTPClient.METHOD_POST, {}, {"data": dict})
	var result = await function_task.task_finished
	# onCall protocol: success = {"result": {...}}, failure = {"error": {...}}.
	if typeof(result) == TYPE_DICTIONARY and result.get("error") != null:
		push_warning("submitTime failed: %s" % str(result))
		_clear_global_upload(map_name, time_seconds)
		if OfflineSync:   # keep the run; retry when the network behaves
			OfflineSync.add_pending(map_name, time_seconds, ship_idx, difficulty, ghost_path)
		return false
	_clear_global_upload(map_name, time_seconds)
	_global_confirmed[map_name] = minf(float(_global_confirmed.get(map_name, INF)), time_seconds)
	print("Record submitted: ", result)
	var submitted := _local_global_row(map_name)
	record_submitted.emit(map_name, submitted)
	# Firestore queries are strongly consistent. Refresh both consumers now,
	# rather than making every screen wait until it is reopened.
	fetch_world_record(map_name)
	fetch_leaderboard(map_name)
	return true

func _clear_global_upload(map_name: String, time_seconds: float) -> void:
	# A faster request may have replaced this one while its upload was awaiting.
	if _global_uploads.has(map_name) \
			and is_equal_approx(float(_global_uploads[map_name]), time_seconds):
		_global_uploads.erase(map_name)

## Push a lap to TODAY's board (server re-checks the day + only-if-faster).
## `lap` goes with it, so the two can't be of different drives.
func upload_daily(map_name: String, time_seconds: float, day: int, ship_idx: int = 0, lap := PackedByteArray()) -> bool:
	note_daily_lap(map_name, time_seconds, day, ship_idx)
	if not await _await_login():
		return false
	# The candidate may have been created while login was still pending. Attach
	# the now-known uid so the optimistic row replaces (rather than duplicates)
	# this player's server row during reconciliation.
	note_daily_lap(map_name, time_seconds, day, ship_idx)
	var uid = _auth.auth.localid
	var player_name = (Prefs.player_name if Prefs.player_name != "" else "Racer") + "#" + str(uid).substr(0, 4)
	var body := {
		"uid": uid, "map_name": map_name, "player_name": player_name,
		"time_seconds": time_seconds, "day": day, "ship_idx": ship_idx}
	if not lap.is_empty():
		var packed := lap.compress(FileAccess.COMPRESSION_GZIP)
		if packed.size() < LONGEST_LAP:
			body["lap"] = Marshalls.raw_to_base64(packed)
	var task = Firebase.Functions.execute("submitDaily", HTTPClient.METHOD_POST, {}, {"data": body})
	var result = await task.task_finished
	if typeof(result) == TYPE_DICTIONARY and result.get("error") != null:
		push_warning("submitDaily failed: %s" % str(result))
		return false
	daily_submitted.emit(map_name, day, _daily_candidates.get(_daily_key(map_name, day), {}))
	fetch_daily_leaderboard(map_name, day)
	return true

func _daily_key(map_name: String, day: int) -> String:
	return "%d|%s" % [day, map_name]

## Make a completed local lap visible immediately while its cloud function is
## in flight. The server remains authoritative; the next fetch reconciles it.
func note_daily_lap(map_name: String, time_seconds: float, day: int, ship_idx: int = 0) -> void:
	var key := _daily_key(map_name, day)
	if _daily_candidates.has(key) \
			and float((_daily_candidates[key] as Dictionary).get("time_seconds", INF)) <= time_seconds:
		if my_uid() != "":
			(_daily_candidates[key] as Dictionary)["uid"] = my_uid()
			(_daily_candidates[key] as Dictionary)["player_name"] = _player_board_name()
		return
	_daily_candidates[key] = {
		"key": key,
		"uid": my_uid(),
		"map_name": map_name,
		"player_name": _player_board_name(),
		"time_seconds": time_seconds,
		"day": day,
		"ship_idx": ship_idx,
		"local_pending": true,
	}

## Today's board for a map. Single-field equality query (no composite index
## needed); sorted client-side. `laps`: also look which of them can be raced, for
## whoever shows the list. Those rows get a "ghost_file", as in the all-time list.
func fetch_daily_leaderboard(map_name: String, day: int, laps := false) -> void:
	if not await _await_login():
		reached = false
		daily_loaded.emit(map_name, day, _merge_daily_candidate(map_name, day, []))
		return
	var query = FirestoreQuery.new()
	query.from("daily")
	query.where("key", FirestoreQuery.OPERATOR.EQUAL, "%d|%s" % [day, map_name])
	query.limit(200)
	var result = await _firestore.query(query)
	reached = result is Array
	var records = []
	if result != null and result is Array:
		for doc in result:
			if doc != null:
				records.append(doc.get_unsafe_document())
	if laps and records.any(func(d): return not d.get("lap", false)):
		await _all_time(map_name)
	for d in records:
		d["ghost_file"] = _lap_file(d, map_name, day)
	records = _merge_daily_candidate(map_name, day, OTHERS.visible(records))
	records.sort_custom(func(a, b):
		return float(a.get("time_seconds", 1e12)) < float(b.get("time_seconds", 1e12)))
	daily_loaded.emit(map_name, day, records)

## Where the lap behind a time of today is, or "". It was sent along with that
## time, or it is also their best ever: the replay of that one is the same lap.
## The name holds the day and the time, so a kept lap is never taken for another.
func _lap_file(d: Dictionary, map_name: String, day: int) -> String:
	var uid := str(d.get("uid", ""))
	var t := float(d.get("time_seconds", INF))
	if uid == "" or t == INF:
		return ""
	if d.get("lap", false):
		return "%s%s_%d-%d_%s.dat" % [DAY_LAPS, uid, day, roundi(t * 1000.0), map_name.to_lower().replace(" ", "_")]
	var best: Dictionary = (_best_rows.get(map_name, {}) as Dictionary).get(uid, {})
	var file := str(best.get("ghost_file", ""))
	return file if file.ends_with(".dat") and absf(float(best.get("time_seconds", INF)) - t) < 0.0005 else ""

## The all-time list as the server has it, for _lap_file().
func _all_time(map_name: String) -> Array:
	var query = FirestoreQuery.new()
	query.from("leaderboards")
	query.where("map_name", FirestoreQuery.OPERATOR.EQUAL, map_name)
	query.order_by("time_seconds", FirestoreQuery.DIRECTION.ASCENDING)
	query.limit(100 + Prefs.hidden.size())
	var result = await _firestore.query(query)
	var rows: Array = []
	if result is Array:
		for doc in result:
			if doc != null:
				# doc_fields is Firestore's TYPED format ({"stringValue": ...});
				# get_unsafe_document() decodes it to a plain {field: value} dict.
				rows.append(doc.get_unsafe_document())
		var by := {}
		for d in rows:
			by[str(d.get("uid", ""))] = d
		_best_rows[map_name] = by
	return [result is Array, rows]

func fetch_world_record(map_name: String) -> Dictionary:
	if not await _await_login():
		reached = false
		var local_only := _local_global_row(map_name)
		world_record_loaded.emit(map_name, local_only)
		return local_only
	var query = FirestoreQuery.new()
	query.from("leaderboards")
	query.where("map_name", FirestoreQuery.OPERATOR.EQUAL, map_name)
	query.order_by("time_seconds", FirestoreQuery.DIRECTION.ASCENDING)
	query.limit(1 + Prefs.hidden.size())     # enough to find the first one you did not hide
	
	var result = await _firestore.query(query)
	reached = result is Array
	var record: Dictionary = {}
	if result != null and result is Array:
		var rows := OTHERS.visible(result.filter(func(doc): return doc != null).map(func(doc): return doc.get_unsafe_document()))
		if not rows.is_empty():
			record = rows[0]
	var local := _local_global_row(map_name)
	if not local.is_empty() and (record.is_empty() \
			or float(local.get("time_seconds", INF)) < float(record.get("time_seconds", INF))):
		record = local
	world_record_loaded.emit(map_name, record)
	return record

func fetch_leaderboard(map_name: String) -> void:
	if not await _await_login():
		reached = false
		leaderboard_loaded.emit(map_name, _merge_local_global(map_name, []))
		return
	
	var answer := await _all_time(map_name)
	reached = answer[0]
	var records: Array = answer[1]
	records = _merge_local_global(map_name, OTHERS.visible(records))
	records.sort_custom(func(a, b):
		return float(a.get("time_seconds", INF)) < float(b.get("time_seconds", INF)))
	leaderboard_loaded.emit(map_name, records)

func _player_board_name() -> String:
	var base := Prefs.player_name if Prefs.player_name != "" else "Racer"
	var uid := my_uid()
	return base + ("#" + uid.substr(0, 4) if uid != "" else "")

func _local_global_row(map_name: String) -> Dictionary:
	var rec := Game.load_rec(map_name)
	var t := float(rec.get("best_lap", INF))
	if t >= INF:
		return {}
	return {
		"uid": my_uid(),
		"map_name": map_name,
		"player_name": _player_board_name(),
		"time_seconds": t,
		"ship_idx": int(rec.get("best_class", 0)),
		"difficulty": Game.difficulty,
		"ghost_file": "",
		"local_pending": true,
	}

func _merge_local_global(map_name: String, records: Array) -> Array:
	var out := records.duplicate(true)
	var local := _local_global_row(map_name)
	if local.is_empty():
		return out
	var uid := String(local.get("uid", ""))
	var matched := false
	if uid != "":
		for i in out.size():
			if String((out[i] as Dictionary).get("uid", "")) == uid:
				matched = true
				if float(local["time_seconds"]) < float((out[i] as Dictionary).get("time_seconds", INF)):
					out[i] = local
				break
	if not matched:
		out.append(local)
	return out

func _merge_daily_candidate(map_name: String, day: int, records: Array) -> Array:
	var out := records.duplicate(true)
	var key := _daily_key(map_name, day)
	if not _daily_candidates.has(key):
		return out
	var local: Dictionary = _daily_candidates[key]
	var uid := String(local.get("uid", ""))
	var matched := false
	if uid != "":
		for i in out.size():
			if String((out[i] as Dictionary).get("uid", "")) == uid:
				matched = true
				if float(local["time_seconds"]) < float((out[i] as Dictionary).get("time_seconds", INF)):
					out[i] = local
				break
	if not matched:
		out.append(local)
	return out

func download_ghost(filename: String, for_offline: bool = false) -> void:
	# filename is like "ghosts/12345.dat"
	if not await _await_login():
		return
	var result
	if filename.begins_with(DAY_LAPS):
		result = await _day_lap(filename)
	else:
		result = await _storage.ref(filename).get_data()
	if result != null and result is PackedByteArray:
		# Check if it's GZIP compressed (Magic bytes: 0x1F, 0x8B)
		if result.size() > 2 and result[0] == 0x1F and result[1] == 0x8B:
			result = result.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
		ghost_downloaded.emit(filename, result, for_offline)

## The lap behind a time of today, or nothing if it is gone.
func _day_lap(filename: String) -> PackedByteArray:
	var part := filename.trim_prefix(DAY_LAPS).split("_", true, 2)      # id, day-time, circuit
	var doc = await _firestore.collection(DAY_LAPS.trim_suffix("/")).get_doc("%s_%s_%s" % [
		part[1].get_slice("-", 0), part[0], part[2].trim_suffix(".dat")])
	return Marshalls.base64_to_raw(str(doc.get_unsafe_document().get("lap", ""))) if doc != null else PackedByteArray()
