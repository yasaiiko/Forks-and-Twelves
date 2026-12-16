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
	"fx_poison": {"English": "Poison", "Spanish": "Veneno", "French": "Poison", "German": "Gift", "Italian": "Veleno", "Dutch": "Gif"},
	"fx_stun": {"English": "Stun", "Spanish": "Aturdido", "French": "Étourdi", "German": "Betäubt", "Italian": "Stordito", "Dutch": "Verdoofd"},
	"fx_petrify": {"English": "Petrified", "Spanish": "Petrificado", "French": "Pétrifié", "German": "Versteinert", "Italian": "Pietrificato", "Dutch": "Versteend"},
	"fx_drain_life": {"English": "Drain", "Spanish": "Drenado", "French": "Drain", "German": "Entzug", "Italian": "Drenato", "Dutch": "Leeggezogen"},
	"you_died": {"English": "YOU DIED", "Spanish": "HAS MUERTO", "French": "VOUS ÊTES MORT", "German": "DU BIST TOT", "Italian": "SEI MORTO", "Dutch": "JE BENT DOOD"},
	"restart_hint": {"English": "Press R / A to return", "Spanish": "Pulsa R / A para volver", "French": "Appuyez sur R / A pour revenir", "German": "R / A drücken zum Zurückkehren", "Italian": "Premi R / A per tornare", "Dutch": "Druk op R / A om terug te gaan"},
}

## Game messages: English and Spanish (other languages fall back to English for now).
const MESSAGES := {
	"opt_quality": ["Graphics: %s (from the next level)", "Gráficos: %s (desde el siguiente nivel)"],
	"q_low": ["Low", "Bajos"], "q_medium": ["Medium", "Medios"], "q_high": ["High", "Altos"], "q_ultra": ["Ultra", "Ultra"],
	"opt_look": ["Look: %s", "Aspecto: %s"],
	"look_classic": ["Classic DS", "DS clásico"], "look_remaster": ["Remaster", "Remasterizado"],
	"opt_music": ["Music volume: %d%%", "Volumen de la música: %d%%"],
	"opt_combat": ["Combat: %s (from the next level)", "Combate: %s (desde el siguiente nivel)"],
	"combat_heavy": ["heavy", "pesado"],
	"combat_classic": ["classic", "clásico"],
	"broken": ["%s loses its footing. Finish it!", "%s pierde la postura. ¡Remátalo!"],
	"too_tired_dodge": ["Too tired to get clear!", "¡Demasiado cansado para apartarte!"],
	"weapon_sheet": ["Damage %d-%d  ·  Range %d", "Daño %d-%d  ·  Alcance %d"],
	"weapon_posture": ["  ·  Stagger %d", "  ·  Postura %d"],
	"hero_power": ["Strength %+d   Defense %+d", "Fuerza %+d   Defensa %+d"],
	"hero_accuracy": ["Accuracy %d%%", "Puntería %d%%"],
	"choose_class": ["Who are you?", "¿Quién eres?"],
	"class_warrior": ["Warrior", "Guerrero"],
	"class_rogue": ["Rogue", "Pícaro"],
	"class_mage": ["Mage", "Hechicero"],
	"about_warrior": ["Charge into a foe and throw it back, or crush it against the wall. More health.",
			"Embiste y lanza al enemigo, o lo aplasta contra el muro. Más vida."],
	"about_rogue": ["Step behind a foe: your next blow strikes it unawares. Dodging costs no stamina.",
			"Pasa a la espalda del enemigo: tu siguiente golpe es por sorpresa. Esquivar no gasta aguante."],
	"about_mage": ["Lay a rune on the floor and lure foes onto it. Spells cost less.",
			"Deja una runa en el suelo y atrae a los enemigos. Los hechizos gastan menos."],
	"hint_warrior": ["V: charge a foe up to 3 tiles ahead. Fight well to earn more.", "V: embiste a un enemigo a 3 casillas o menos. Pelea bien para recargar."],
	"hint_rogue": ["V: step behind a foe up to 3 tiles ahead. Fight well to earn more.", "V: pasa a la espalda de un enemigo a 3 casillas o menos. Pelea bien para recargar."],
	"hint_mage": ["V: lay a rune on the tile ahead. Fight well to earn more.", "V: deja una runa en la casilla de delante. Pelea bien para recargar."],
	"no_focus": ["Not enough focus: parry, dodge, finish.", "Te falta concentración: para, esquiva, remata."],
	"technique_no_room": ["No room for a rune there.", "Ahí no cabe una runa."],
	"technique_no_foe": ["No foe you can reach in front of you.", "No hay enemigo a tu alcance delante."],
	"slammed": ["%s is crushed!", "¡%s queda aplastado!"],
	"ambush": ["You slip behind %s.", "Te deslizas tras %s."],
	"rune_set": ["The rune is set.", "La runa está lista."],
	"rune_burst": ["The rune bursts!", "¡La runa estalla!"],
	"friendly": ["%s strikes %s!", "¡%s golpea a %s!"],
	"hero_sheet": ["%s  ·  Health %d  ·  Strength %+d  ·  Defense %+d  ·  Accuracy %+d",
			"%s  ·  Vida %d  ·  Fuerza %+d  ·  Defensa %+d  ·  Puntería %+d"],
	"guide_next": ["Click or Enter: next", "Clic o Intro: siguiente"],
	"guide_close": ["Click or Enter: to the dungeon", "Clic o Intro: a la mazmorra"],
	"tab_scrolls": ["Scrolls", "Pergaminos"],
	"foe_guards": ["%s raises its guard: magic, a hammer, or wait.", "%s alza la guardia: magia, martillo o espera."],
	"foe_blocks": ["%s blocks your blow.", "%s para tu golpe."],
	"guard_beaten": ["You beat down the guard of %s!", "¡Le bajas la guardia a %s!"],
	"holds_blow": ["%s holds its blow...", "%s retiene el golpe..."],
	"on_guard": ["  ·  on guard", "  ·  en guardia"],
	"save_failed": ["The game could not be saved!", "¡No se ha podido guardar la partida!"],
	"finisher": ["FINISHING BLOW!", "¡GOLPE DE GRACIA!"],
	"whiff": ["%s strikes the empty floor.", "%s golpea el suelo vacío."],
	"opt_mouse": ["Mouse: %d%%", "Ratón: %d%%"],
	"opt_language": ["Language: %s (from the next level)", "Idioma: %s (desde el siguiente nivel)"],
	"menu_subtitle": ["An Orcs & Elves remaster", "Una remasterización de Orcs & Elves"],
	"menu_hint": ["Arrows / D-pad: choose  ·  Enter / A: accept  ·  Esc / B: back",
			"Flechas / cruceta: elegir  ·  Intro / A: aceptar  ·  Esc / B: volver"],
	"menu_help": ["[b]Moving[/b]\nW S / arrows: step forward and back  ·  Q E / arrows: turn  ·  A D: sidestep  ·  mouse: look\n\n[b]Fighting[/b]\nClick, Space or F: attack  ·  right click, C or Shift: raise your guard (it holds until you act)\nV: class technique  ·  G: cast with Ellon  ·  T: next spell  ·  R or 1-4: weapons  ·  Z: wait a turn\nHeavy foes wind up before they strike: block then to parry.\n\n[b]Items[/b]\nI or Tab: tool belt  ·  H: health potion  ·  J: scrolls and rune codes  ·  M: map  ·  F1: tutorial  ·  P or Esc: pause  ·  F5 / F9: quick save / load\n\n[b]Gamepad[/b]\nA / RT attack  ·  X block  ·  B wait  ·  Y spell  ·  LT potion  ·  LB RB sidestep  ·  Start pause",
			"[b]Moverse[/b]\nW S / flechas: avanzar y retroceder  ·  Q E / flechas: girar  ·  A D: paso lateral  ·  ratón: mirar\n\n[b]Combate[/b]\nClic, Espacio o F: atacar  ·  clic derecho, C o Mayús: guardia (se mantiene hasta que actúes)\nV: técnica de clase  ·  G: hechizo con Ellon  ·  T: siguiente hechizo  ·  R o 1-4: armas  ·  Z: esperar un turno\nLos enemigos pesados cargan el golpe: bloquea entonces para desviarlo.\n\n[b]Objetos[/b]\nI o Tab: cinturón  ·  H: poción de vida  ·  J: pergaminos y códigos de runas  ·  M: mapa  ·  F1: tutorial  ·  P o Esc: pausa  ·  F5 / F9: guardado / carga rápida\n\n[b]Mando[/b]\nA / RT atacar  ·  X bloquear  ·  B esperar  ·  Y hechizo  ·  LT poción  ·  LB RB paso lateral  ·  Start pausa"],
	"menu_about": ["Forks and Twelves is a free, fan-made engine that plays [i]Orcs & Elves[/i] (Nintendo DS, 2007) on PC, remastered: higher resolution, new lighting, cleaned-up sound.\n\nIt reads your own copy of the game: no original art, sound or text is included.\n\n[b]Orcs & Elves[/b]\nby id Software and Fountainhead Entertainment, published by EA Mobile. All rights to the original game belong to their owners.\n\n[b]This remaster[/b]\nGPL-3.0, github.com/yasaiiko/Forks-and-Twelves",
			"Forks and Twelves es un motor libre, hecho por aficionados, que ejecuta [i]Orcs & Elves[/i] (Nintendo DS, 2007) en PC, remasterizado: más resolución, nueva iluminación, sonido limpio.\n\nLee tu propia copia del juego: no incluye arte, sonido ni texto originales.\n\n[b]Orcs & Elves[/b]\nde id Software y Fountainhead Entertainment, publicado por EA Mobile. Todos los derechos del juego original pertenecen a sus dueños.\n\n[b]Esta remasterización[/b]\nGPL-3.0, github.com/yasaiiko/Forks-and-Twelves"],
	"no_target": ["Ellon has no target.", "Ellon no tiene objetivo."],
	"spell_hit": ["%s: %s -%d", "%s: %s -%d"],
	"weapon": ["Weapon: %s", "Arma: %s"],
	"no_ammo": ["No %s left.", "No te quedan %s."],
	"no_stone": ["%s is not flesh and bone.", "%s no es de carne y hueso."],
	"bolt_dark": ["Your bolt flies into the dark.", "Tu virote se pierde en la oscuridad."],
	"swing_air": ["You swing at the air.", "Golpeas al aire."],
	"exhausted": ["You are exhausted: a weak blow.", "Estás agotado: golpe débil."],
	"sneak": ["Sneak attack!", "¡Ataque furtivo!"],
	"miss": ["You miss the %s.", "Fallas el golpe contra %s."],
	"hit": ["You hit the %s for %d.", "Golpeas a %s: %d de daño."],
	"crit": ["Critical! You hit the %s for %d.", "¡Crítico! Golpeas a %s: %d de daño."],
	"too_tired": ["Too tired to raise your guard.", "Demasiado cansado para cubrirte."],
	"guard": ["You raise your guard.", "Alzas la guardia."],
	"received": ["Received: %s%s.", "Recibido: %s%s."],
	"taken": ["%s taken.", "Te quitan: %s."],
	"locked": ["The door is locked.", "La puerta está cerrada con llave."],
	"crystal": ["The crystal restores your health.", "El cristal te devuelve toda la salud."],
	"rune_title": ["Rune Lock", "Cerradura de runas"],
	"rune_hint": ["Arrows, 1-4 or click: rune · Backspace: undo · Esc: leave", "Flechas, 1-4 o clic: runa · Retroceso: borrar · Esc: salir"],
	"rune_ok": ["Correct code!", "¡Código correcto!"],
	"rune_bad": ["Wrong code! The lock burns you for %d damage.", "¡Código incorrecto! La cerradura te quema: %d de daño."],
	"effect_over": ["%s wears off.", "Se pasa el efecto: %s."],
	"wield": ["You wield the %s.", "Empuñas: %s."],
	"ring_on": ["You put on the %s.", "Te pones: %s."],
	"ring_off": ["You take off the %s.", "Te quitas: %s."],
	"drank": ["You drink: %s.", "Bebes: %s."],
	"cannot_use": ["%s cannot be used now.", "No puedes usar ahora: %s."],
	"tab_ale": ["Ale", "Cerveza"],
	"belt_hint": ["Mouse: click to choose, double-click to use  ·  ←/→ or 1-5 pocket  ·  ↑/↓ item  ·  Enter use  ·  I / Esc close",
			"Ratón: clic para elegir, doble clic para usar  ·  ←/→ o 1-5 bolsillo  ·  ↑/↓ objeto  ·  Intro usar  ·  I / Esc cerrar"],
	"use_item": ["Use", "Usar"],
	"belt_empty": ["Nothing here yet.", "Aquí no hay nada todavía."],
	"worn": ["worn", "puesto"],
	"in_hand": ["in hand", "en mano"],
	"effects": ["Active effects", "Efectos activos"],
	"turns_left": ["%d turns", "%d turnos"],
	"boulder_stuck": ["The boulder will not budge.", "La roca no se mueve."],
	"store_hint": ["Choose an item and make Gaya an offer.", "Elige un objeto y hazle una oferta a Gaya."],
	"store_keys": ["Click or ↑/↓: item  ·  ◄ ► or wheel: offer (Shift ×10)  ·  Enter: make offer  ·  Esc / right click: leave",
			"Clic o ↑/↓: objeto  ·  ◄ ► o rueda: oferta (Mayús ×10)  ·  Intro: ofrecer  ·  Esc / clic derecho: salir"],
	"store_title": ["Gaya's Hoard", "El tesoro de Gaya"],
	"save_game": ["Save game", "Guardar partida"],
	"load_game": ["Load game", "Cargar partida"],
	"slot_quick": ["Quick save (F5 / F9)", "Guardado rápido (F5 / F9)"],
	"slot_auto": ["Level start", "Inicio del nivel"],
	"slot_n": ["Slot %s", "Ranura %s"],
	"slot_empty": ["empty", "vacía"],
	"saved": ["Game saved in slot %s.", "Partida guardada en la ranura %s."],
	"saved_quick": ["Quick saved (F9 to load).", "Guardado rápido (F9 para cargar)."],
	"save_busy": ["Finish the conversation first.", "Termina la conversación primero."],
	"no_save": ["Nothing saved there yet.", "Ahí no hay nada guardado."],
	"lvl": ["Lv %d", "Nv %d"],
	"store_wares": ["Wares", "Mercancías"],
	"store_offer": ["Make offer", "Ofrecer"],
	"mood_0": ["furious", "furiosa"],
	"mood_1": ["cross", "molesta"],
	"mood_2": ["content", "tranquila"],
	"mood_3": ["pleased", "contenta"],
	"secret": ["You found a secret!", "¡Has encontrado un secreto!"],
	"stolen": ["A thief stole %d gold!", "¡Un ladrón te ha robado %d de oro!"],
	"gold_found": ["You found %d gold.", "Has encontrado %d de oro."],
	"no_potions": ["No potions left.", "No te quedan pociones."],
	"winds_up": ["The %s winds up a heavy blow!", "¡%s prepara un golpe pesado!"],
	"parry": ["PARRY! The %s is stunned.", "¡PARADA! %s queda aturdido."],
	"monster_miss": ["The %s misses.", "%s falla."],
	"blocked": ["You block part of the blow.", "Bloqueas parte del golpe."],
	"monster_hit": ["The %s hits you for %d.", "%s te golpea: %d de daño."],
	"killed": ["You killed the %s!", "¡Has matado a %s!"],
	"gold": ["+%d gold", "+%d de oro"],
	"picked": ["Picked up: %s.", "Has cogido: %s."],
	"healed": ["%s: +%d health.", "%s: +%d de salud."],
	"level_cleared": ["LEVEL CLEARED", "NIVEL DESPEJADO"],
	"find_way": ["Find the way onward", "Encuentra el camino"],
	"all_defeated": ["All %d monsters defeated", "Los %d monstruos derrotados"],
	"victory": ["VICTORY", "VICTORIA"],
	"victory_text": ["The dwarven kingdom is free. Thank you for playing.", "El reino enano es libre. Gracias por jugar."],
	"hint_pad": ["Pad: A attack · X block · B wait · Y spell · LT potion", "Mando: A atacar · X bloquear · B esperar · Y hechizo · LT poción"],
	"hint_keys": ["Click in the window to use the mouse · Click attack · Right click block · Z wait · G spell · H potion · M map",
			"Haz clic en la ventana para usar el ratón · Clic atacar · Clic dcho. bloquear · Z esperar · G hechizo · H poción · M mapa"],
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
## Things the original does not have: name -> [Spanish name, description, its Spanish].
const OWN_ITEMS := {
	"Worn Hammer": ["Martillo gastado", "Heavy and blunt. Few guards last long against it.", "Pesado y romo. Pocas guardias le aguantan mucho."],
	"Short Blade": ["Hoja corta", "Light and quick: finds the gap in the armor more often.", "Ligera y rápida: encuentra más a menudo el hueco de la armadura."],
	"Ellon's Spark": ["Chispa de Ellon", "A spark from the wand, up to 4 tiles away. It never runs out.", "Una chispa de la varita, hasta 4 casillas. No se agota nunca."],
}


static func item(english_name: String) -> String:
	if OWN_ITEMS.has(english_name):
		return OWN_ITEMS[english_name][0] if language == "Spanish" else english_name
	if language == "English" or _tables.is_empty():
		return english_name
	var table: Dictionary = _tables.get("EntityStrings", {})
	var i: int = table.get("English", []).find(english_name)
	var lst: Array = table.get(language, [])
	return str(lst[i]) if i >= 0 and i < lst.size() else english_name


## Item description: in EntityStrings the description follows the item's name (e.g. "Health Potion", "Restores...").
static func item_desc(english_name: String) -> String:
	if OWN_ITEMS.has(english_name):
		return OWN_ITEMS[english_name][2 if language == "Spanish" else 1]
	if _tables.is_empty():
		return ""
	var table: Dictionary = _tables.get("EntityStrings", {})
	var en: Array = table.get("English", [])
	var i: int = en.find(english_name)
	if i < 0 or i + 1 >= en.size() or str(en[i + 1]).length() < 25:
		return ""
	var lst: Array = table.get(language, en)
	return ScriptVM.clean(str(lst[i + 1])).replace("\\n", " ").replace("\\%", "%") if i + 1 < lst.size() else ""


## Effect names: potions and ale by their item names, negative effects from this table.
static func effect(name: String) -> String:
	if BUILT_IN.has("fx_" + name):
		return t("fx_" + name)
	return item(name)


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


## Translated game message with format arguments.
static func msg(key: String, args: Array = []) -> String:
	var pair: Array = MESSAGES.get(key, [key, key])
	var fmt: String = pair[1] if language == "Spanish" else pair[0]
	return fmt % args if not args.is_empty() else fmt


## Monster / item name in the chosen language, with the first letter capitalized for sentence starts.
static func name_of(english_name: String) -> String:
	return item(english_name)
