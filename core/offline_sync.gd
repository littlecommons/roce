extends Node

const SYNC_FILE := "user://offline_sync.json"

var _pending: Array = []

func _ready() -> void:
	_load()

func _load() -> void:
	if not FileAccess.file_exists(SYNC_FILE):
		return
	var f := FileAccess.open(SYNC_FILE, FileAccess.READ)
	if f:
		var txt := f.get_as_text()
		f.close()
		if txt.length() > 0:
			var test_json_conv = JSON.new()
			if test_json_conv.parse(txt) == OK:
				_pending = test_json_conv.get_data()

func _save() -> void:
	var f := FileAccess.open(SYNC_FILE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_pending))
		f.close()

func add_pending(map_name: String, time_seconds: float, character_idx: int, diff: int, ghost_path: String) -> void:
	if not Prefs.share_times:
		return
	# Replace if there's already a pending time for this map, but only if the new time is faster
	for i in range(_pending.size() - 1, -1, -1):
		var p = _pending[i]
		if p.get("map_name") == map_name:
			if time_seconds < float(p.get("time_seconds")):
				_pending.remove_at(i)
			else:
				return # The queued one is faster, don't replace
	
	_pending.append({
		"map_name": map_name,
		"time_seconds": time_seconds,
		"character_idx": character_idx,
		"diff": diff,
		"ghost_path": ghost_path
	})
	_save()

## Drop everything queued under the previous identity (save-data reset).
func clear_pending() -> void:
	_pending.clear()
	_save()

func flush_if_online() -> void:
	if _pending.is_empty() or not Prefs.share_times:
		return
	
	var api = get_node_or_null("/root/Api")
	if api == null:
		return
		
	if not api.has_method("upload_time"):
		return
		
	var to_flush = _pending.duplicate()
	_pending.clear()
	_save()
	
	for req in to_flush:
		print("OfflineSync: Flushing ", req["map_name"])
		api.upload_time(req["map_name"], req["time_seconds"], req["character_idx"], req["diff"], req["ghost_path"])
