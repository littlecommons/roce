extends RefCounted
## Settings, on one page: sound, driving, you, and the family.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const NAMES := preload("res://ui/username_screen.gd")
const TELEMETRY := preload("res://race/telemetry.gd")
const SITE := "https://littlecommons.org"
const MAIL := "hello@littlecommons.org"        # shared by all the apps: "roce" goes first in the subject
const PRIVACY := "privacy@littlecommons.org"
const FAMILY := [
	["demora", "demora"], ["ladera", "ladera"], ["dian", "dian"], ["abcdash", "abcdash"], ["dot remote", "dot-remote"],
	["so la", "so-la"], ["pinza", "pinza"]]


## `back` is for a race on hold: it runs when you return there. Nothing here then
## takes the race away.
static func open(host: Node, back := Callable()) -> void:
	var racing := back.is_valid()
	var pg := R.over(host, "settings", func():
		Prefs.save_prefs()
		if racing:
			back.call())
	var sc := R.scroll(pg["body"])
	var all := R.col(sc, 26)
	R.grow(all)
	var two := R.split(all, 22)
	two.size_flags_vertical = Control.SIZE_FILL
	var a := R.col(two, 14)
	R.grow(a)
	var b := R.col(two, 14)
	R.grow(b)

	var vol := R.area(a)
	(vol.get_parent() as Control).custom_minimum_size.y = R.ROW       # both columns keep the same rhythm
	vol.alignment = BoxContainer.ALIGNMENT_CENTER
	var top := R.row(vol, 16)
	R.label(top, "volume")
	R.slider(top, 0.0, 1.0, 0.05, Prefs.master_volume, func(v):
		Prefs.master_volume = v
		Sfx.apply_master_volume())
	R.toggle(a, "sounds", Prefs.sound_on, func(on):
		Prefs.sound_on = on
		Sfx.refresh())
	R.toggle(a, "music", Prefs.music_on, func(on):
		Prefs.music_on = on
		Sfx.music(on, Sfx.mood))
	R.toggle(a, "buzz", Prefs.haptics_on, func(on):
		Prefs.haptics_on = on
		if on:
			Prefs.haptic(15), "feel walls and bumps, on phones")
	R.toggle(a, "less motion", Prefs.reduce_motion, func(on): Prefs.reduce_motion = on, "no shaking and no zooming")

	var who := {}
	var r := R.line(b, func():
		NAMES.open(host, func():
			who["l"].text = Prefs.player_name), R.ROW)
	R.grow(R.label(r, "your name")).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who["l"] = R.label(r, Prefs.player_name, R.T_BODY, R.SUN)
	who["l"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.toggle(b, "more numbers", Prefs.more_numbers, func(on): Prefs.more_numbers = on, "speed and lap parts in the race")
	R.toggle(b, "power-up button on the left", Prefs.use_left, func(on): Prefs.use_left = on)
	R.link(b, "show the driving tips again", func():
		var D = load("res://arcade/arcade_data.gd")
		D.data()["hints"] = {}
		D.save()
		_say(host, "done", "the tips come back in your next race."))
	R.link(b, "save my laps to files", func():
		var res: Dictionary = TELEMETRY.export_all()
		_say(host, "your laps", "nothing to save yet. drive a lap first." if int(res["laps"]) == 0
			else "%d laps saved. on a phone they are in the files app, under this game." % int(res["laps"])))

	var net := R.split(all, 22)
	net.size_flags_vertical = Control.SIZE_FILL
	var c := R.col(net, 8)
	R.grow(c)
	R.toggle(c, "share my best times", Prefs.share_times, func(on): host.get_node("/root/Api").share(on))
	R.words(c, "your name, time and replay go online for others to race.", R.T_SMALL)
	var e := R.col(net, 14)
	R.grow(e)
	_my_id(e)
	R.link(e, "hidden players", func(): load("res://ui/others.gd").hidden(host))
	if not racing:
		R.link(e, "erase everything", func(): _erase(host))

	var more := R.row(all, 14)
	for w in [["help", "/roce/support.html"], ["privacy", "/roce/privacy.html"]]:
		R.grow(R.button(more, w[0], func(): OS.shell_open(SITE + w[1]), R.NIGHT_UP, Vector2(150, R.TOUCH)))
	R.grow(R.button(more, "write to us", func(): OS.shell_open("mailto:%s?subject=roce" % MAIL), R.NIGHT_UP, Vector2(150, R.TOUCH)))

	_family(all)


static func _family(v: Node) -> void:
	var f := R.area(v, R.CREAM, 26)
	var head := R.row(f, 16)
	var bird := TextureRect.new()
	bird.texture = load("res://art/family/bird.svg")
	bird.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bird.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	bird.custom_minimum_size = Vector2(58, 46)
	head.add_child(bird)
	R.grow(R.label(head, "also by little commons", R.T_BIG, R.NIGHT)).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.button(head, "littlecommons.org", func(): OS.shell_open("https://littlecommons.org"), R.NIGHT, Vector2(260, R.TOUCH))
	var apps := HFlowContainer.new()
	apps.add_theme_constant_override("h_separation", 14)
	apps.add_theme_constant_override("v_separation", 14)
	f.add_child(apps)
	for a in FAMILY:
		var b := R.button(apps, "", func(): OS.shell_open("https://littlecommons.org/%s/" % a[1]), R.CREAM, Vector2(128, 168))   # all seven in one row
		b.tooltip_text = a[0]
		R.grow(b)
		var c := R.col(b, 6)
		R.fill(c)
		c.alignment = BoxContainer.ALIGNMENT_CENTER
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var i := TextureRect.new()
		i.texture = load("res://art/family/%s.png" % a[1])
		i.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		i.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		i.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		i.custom_minimum_size = Vector2(100, 100)
		i.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(i)
		R.label(c, a[0], R.T_SMALL, R.NIGHT).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ver := R.label(v, "roce %s" % ProjectSettings.get_setting("application/config/version", "1.0.0"), R.T_SMALL, R.SOFT)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


static func _say(host: Node, title: String, text: String) -> void:
	var pg := R.over(host, title)
	R.words(pg["body"], text, R.T_BIG, R.CREAM)


## The random id your shared times carry. We need it to find them, so a tap copies it.
static func _my_id(v: Node) -> void:
	var w := {}
	var r := R.line(v, func():
		if Prefs.online_id != "":
			DisplayServer.clipboard_set(Prefs.online_id)
			w["copy"].text = "copied", R.ROW)
	var t := R.col(r, -2)
	t.alignment = BoxContainer.ALIGNMENT_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.grow(t)
	R.label(t, "my id")
	var id := R.label(t, "", R.T_SMALL, R.SOFT)
	id.clip_text = true
	w["copy"] = R.label(r, "", R.T_BODY, R.SUN)
	w["copy"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var look := func():                  # it can arrive while this page is open
		id.text = Prefs.online_id if Prefs.online_id != "" else "none yet. you get one when the game goes online"
		if Prefs.online_id != "" and w["copy"].text == "":
			w["copy"].text = "copy"
	look.call()
	var tick := Timer.new()
	tick.wait_time = 0.5
	tick.autostart = true
	tick.timeout.connect(look)
	r.add_child(tick)


static func _erase(host: Node) -> void:
	var pg := R.over(host, "erase everything?")
	R.words(pg["body"], "your laps, records, ships, medals, stars and seasons on this device go away, and you get a new name. this cannot be undone.", R.T_BIG, R.CREAM)
	if Prefs.online_id != "":
		R.words(pg["body"], "best times you shared stay online. to have them removed, copy your id first and send it to %s with the subject \"roce, remove my times\". erasing forgets it." % PRIVACY, R.T_BODY, R.CREAM)
		_my_id(pg["body"])
	var r := R.row(pg["body"], 18)
	R.button(r, "keep everything", pg["close"], R.SUN, Vector2(280, 88))
	R.button(r, "erase", func(): _really(host), R.PINK, Vector2(200, 88))


static func _really(host: Node) -> void:
	for m in Game.MAPS:
		var p: String = "user://rec_%s.dat" % String(m["name"]).to_lower().replace(" ", "_")
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	Game.season_erase()
	Game.cup_active = -1
	for k in ["stat_races", "stat_wins", "stat_podiums", "stat_laps", "stat_champs"]:
		Prefs.set(k, 0)
	Prefs.stat_dist = 0.0
	Prefs.class_stats = Prefs._fresh_class_stats()
	for i in Prefs.cup_medals.size():
		Prefs.cup_medals[i] = 0
	if not Game.ship_unlocked(Game.character):
		Game.character = 0
	Prefs.player_name = ""
	Prefs.hidden = {}
	Prefs.save_prefs()
	load("res://arcade/arcade_data.gd").erase()
	for f in (DirAccess.get_files_at(TELEMETRY.DATA_DIR) if DirAccess.dir_exists_absolute(TELEMETRY.DATA_DIR) else PackedStringArray()):
		DirAccess.remove_absolute(TELEMETRY.DATA_DIR + f)
	# A new identity too: drop the saved session and queued uploads, and take a
	# fresh anonymous account. Old online times stay with who you were.
	var api = host.get_node_or_null("/root/Api")
	if api != null:
		api.forget_me()
	var osync = host.get_node_or_null("/root/OfflineSync")
	if osync != null:
		osync.clear_pending()
	host.get_tree().change_scene_to_file("res://main_menu.tscn")
