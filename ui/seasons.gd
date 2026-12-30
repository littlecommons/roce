extends Control
## Your seasons: three places, each with a season under way, one that is over,
## or room for a new one.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")

## How each kind looks and speaks. The colours are those of the same modes on
## the front page.
const KIND := {
	"race": {"name": "race", "col": R.TEAL, "one": "race", "what": "qualifying, then a race", "go": "race"},
	"arcade": {"name": "arcade", "col": R.PINK, "one": "race", "what": "bumps and power-ups", "go": "race"},
	"quali": {"name": "qualifying", "col": Color("6a4fc2"), "one": "round", "what": "one fast lap wins the round", "go": "qualifying"},
}


static func kind(s: Dictionary) -> Dictionary:
	return KIND.get(Game.season_kind(s), KIND["race"])


## "level 4", or an arcade level by its name.
static func level(s: Dictionary) -> String:
	if Game.season_kind(s) == "arcade":
		var all: Array = load("res://arcade/arcade_data.gd").LEVELS
		return String(all[clampi(int(s["difficulty"]), 0, all.size() - 1)]["name"])
	return "level %d" % (int(s["difficulty"]) + 1)


func _ready() -> void:
	Sfx.music(true)
	Game.level_back()
	var pg := R.page(self, "seasons", func(): _to("res://main_menu.tscn"))
	if not Game.career_seasons.is_empty():
		R.button(pg["head"], "past seasons", func():
			load("res://ui/season_data.gd").past = true
			_to("res://ui/season_data.tscn"), R.NIGHT_UP, Vector2(230, R.TOUCH))
	var body: VBoxContainer = pg["body"]
	var tall := R.tall(self)
	if tall:
		body = R.col(R.scroll(body), 18)
		R.grow(body, true)
	var box := R.split(body, 18)
	R.grow(box, true)
	for i in Game.SEASONS:
		_card(box, i, tall)


func _to(path: String) -> void:
	get_tree().change_scene_to_file(path)


func _card(parent: Node, slot: int, tall: bool) -> void:
	var s: Dictionary = Game.seasons[slot]
	var empty := not s.has("rounds")
	var k := kind(s)
	var bg: Color = R.NIGHT_UP if empty else k["col"]
	var b := R.button(parent, "", func():
		Game.season_open(slot)
		_to("res://ui/season_setup.tscn" if empty else "res://season.tscn"), bg, Vector2(220, 250 if tall else 300))
	R.style_button(b, bg, 28)
	R.grow(b, true)
	b.tooltip_text = "start a season" if empty else "%s season" % k["name"]
	var v := R.col(b, 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.fill(v, 24, 16, 18, 16)
	if empty:
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var plus := P.Glyph.new(func(ci: Control, c: Vector2):
			ci.draw_line(c - Vector2(24, 0), c + Vector2(24, 0), R.CREAM, 8.0, true)
			ci.draw_line(c - Vector2(0, 24), c + Vector2(0, 24), R.CREAM, 8.0, true))
		plus.custom_minimum_size = Vector2(80, 90)
		plus.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(plus)
		R.label(v, "new season", 30, R.CREAM, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return

	var ink := R.on(bg)
	var rounds: Array = s["rounds"]
	var over := int(s["round"]) >= rounds.size()
	var m: Dictionary = Game.MAPS[int(rounds[mini(int(s["round"]), rounds.size() - 1)])]
	R.label(v, k["name"], 40, ink, true).clip_text = true
	_line(v, "%d %ss, %s" % [rounds.size(), k["one"], level(s)], ink)
	var t := P.Track.new(m, R.CREAM, 10.0)
	t.custom_minimum_size = Vector2(120, 70)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.grow(t, true)
	v.add_child(t)
	var place := R.ordinal(Game.season_place(s))
	if over:
		R.label(v, "finished", 30, ink, true).clip_text = true
		_line(v, "you came %s" % place, ink)
	else:
		R.label(v, "next: %s" % m["name"], 30, ink, true).clip_text = true
		_line(v, "%s %d, %s" % [k["one"], int(s["round"]) + 1, "nobody has points yet" if (s["results"] as Array).is_empty() else "you are %s" % place], ink)


func _line(v: Node, text: String, ink: Color) -> void:
	R.label(v, text, R.T_SMALL, ink, true).clip_text = true
