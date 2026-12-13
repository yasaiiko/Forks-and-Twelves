class_name UiText
extends RefCounted
## Interface words in the chosen language. Taken from the game's own tables where they exist
## (MenuStrings / CodeStrings / EntityStrings indices), the rest from a small built-in table.

const FROM_GAME := {
	"health": ["CodeStrings", 169], "potions": ["MenuStrings", 104], "items": ["MenuStrings", 14],
	"continue": ["MenuStrings", 15], "new_game": ["MenuStrings", 16], "options": ["MenuStrings", 17],
	"exit": ["MenuStrings", 20], "weapons": ["MenuStrings", 102], "armor": ["MenuStrings", 124],
	"quest_log": ["MenuStrings", 34], "gold": ["EntityStrings", 225],
}

const BUILT_IN := {
	"kills": {"English": "Kills", "Spanish": "Bajas", "French": "Victimes", "German": "Siege", "Italian": "Uccisioni", "Dutch": "Doden"},
	"foes": {"English": "Foes", "Spanish": "Enemigos", "French": "Ennemis", "German": "Feinde", "Italian": "Nemici", "Dutch": "Vijanden"},
	"paused": {"English": "PAUSED", "Spanish": "PAUSA", "French": "PAUSE", "German": "PAUSE", "Italian": "PAUSA", "Dutch": "PAUZE"},
	"resume": {"English": "Resume", "Spanish": "Reanudar", "French": "Reprendre", "German": "Fortsetzen", "Italian": "Riprendi", "Dutch": "Hervatten"},
	"you_died": {"English": "YOU DIED", "Spanish": "HAS MUERTO", "French": "VOUS ÊTES MORT", "German": "DU BIST TOT", "Italian": "SEI MORTO", "Dutch": "JE BENT DOOD"},
	"restart_hint": {"English": "Press R / A to return", "Spanish": "Pulsa R / A para volver", "French": "Appuyez sur R / A pour revenir", "German": "R / A drücken zum Zurückkehren", "Italian": "Premi R / A per tornare", "Dutch": "Druk op R / A om terug te gaan"},
}

static var language := "English"
static var _tables := {}


static func load_language(lang: String) -> void:
	language = lang
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/strings.json").simplify_path()
	if FileAccess.file_exists(path):
		var all = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(all) == TYPE_DICTIONARY:
			_tables = all.get("tables", {})


static func t(key: String, fallback: String = "") -> String:
	if BUILT_IN.has(key):
		return BUILT_IN[key].get(language, BUILT_IN[key]["English"])
	if FROM_GAME.has(key) and not _tables.is_empty():
		var src: Array = FROM_GAME[key]
		var table: Dictionary = _tables.get(src[0], {})
		var index: int = src[1]
		var lst: Array = table.get(language, table.get("English", []))
		if index >= 0 and index < lst.size():
			return str(lst[index]).strip_edges()
	return fallback if fallback != "" else key



## Item / monster names: the same entry of EntityStrings in the chosen language.
static func item(english_name: String) -> String:
	if language == "English" or _tables.is_empty():
		return english_name
	var table: Dictionary = _tables.get("EntityStrings", {})
	var i: int = table.get("English", []).find(english_name)
	var lst: Array = table.get(language, [])
	return str(lst[i]) if i >= 0 and i < lst.size() else english_name


static func menu(index: int) -> String:
	return _entry("MenuStrings", index)


static func code(index: int, fallback: String = "") -> String:
	var t := _entry("CodeStrings", index)
	return t if t != "" else fallback


static func _entry(table_name: String, index: int) -> String:
	if _tables.is_empty():
		return ""
	var table: Dictionary = _tables.get(table_name, {})
	var lst: Array = table.get(language, table.get("English", []))
	return str(lst[index]).replace("\n", " ") if index >= 0 and index < lst.size() else ""
