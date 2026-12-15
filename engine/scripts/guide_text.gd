class_name GuideText
extends RefCounted
## The two pages shown once the first ghost has gone through its door (guide.gd): how fights work, then the controls.


## [key caps, heading, text] rows for each page, in English or Spanish; the heavy rules bring their own rows.
static func pages(hero: String, spanish: bool, heavy: bool) -> Array:
	var rows: Array = []
	rows.append([[], _t(spanish, "Every step is a turn", "Cada paso es un turno"), _t(spanish, "Foes move when you move, strike or wait. Take your time.",
			"Los enemigos actúan cuando te mueves, atacas o esperas. Tómate tu tiempo.")])
	if heavy:
		rows.append([[], _t(spanish, "Red tiles", "Casillas rojas"), _t(spanish, "A foe shows where its blow will land one turn ahead. Step off the red, or raise your guard.",
			"El enemigo enseña dónde caerá su golpe un turno antes. Sal de lo rojo o alza la guardia.")])
		rows.append([[], _t(spanish, "Posture", "Postura"), _t(spanish, "The amber bar under a foe. Blows and parries fill it; when it breaks, your next blow is a finishing blow.",
			"La barra ámbar bajo el enemigo. Los golpes y las paradas la llenan; cuando se rompe, tu siguiente golpe es el de gracia.")])
		rows.append([[], _t(spanish, "Focus", "Concentración"), _t(spanish, "The golden bar, lower right. Parry, dodge and finish foes to fill it. Each half pays for one class technique.",
			"La barra dorada, abajo a la derecha. Para, esquiva y remata para llenarla. Cada mitad paga una técnica de clase.")])
		rows.append([[], _t(spanish, "Foes strike each other", "Los enemigos se golpean entre sí"), _t(spanish, "Step aside, and whoever stands on the red tile takes the blow.",
			"Apártate, y quien esté en la casilla roja se lleva el golpe.")])
	rows.append([[], _t(spanish, "Read everything", "Léelo todo"), _t(spanish, "Scrolls and rune codes are kept in your tool belt, under Scrolls.",
			"Los pergaminos y los códigos de runas se guardan en tu cinturón, en Pergaminos.")])
	var first := {"title": _t(spanish, "How to survive", "Cómo sobrevivir"), "rows": rows}
	rows = []
	rows.append([["W", "A", "S", "D"], _t(spanish, "Move", "Moverse"), _t(spanish, "Q and E, or the mouse, to turn.",
			"Q y E, o el ratón, para girar.")])
	rows.append([[_t(spanish, "Left click", "Clic izq."), _t(spanish, "Space", "Espacio")], _t(spanish, "Strike, open, use", "Atacar, abrir, usar"), ""])
	rows.append([[_t(spanish, "Right click", "Clic der."), "C"], _t(spanish, "Guard", "Guardia"), _t(spanish, "On the very turn of the blow it is a perfect parry.",
			"Si la alzas en el turno del golpe, es una parada perfecta.")])
	rows.append([["G"], _t(spanish, "Cast with Ellon", "Lanzar con Ellon"), _t(spanish, "T or the wheel: next spell.", "T o la rueda: siguiente hechizo.")])
	if heavy:
		match hero:
			"warrior":
				rows.append([["V"], _t(spanish, "Charge", "Embestida"), _t(spanish, "Throw back a foe up to 3 tiles ahead, or crush it against a wall.",
			"Lanza hacia atrás a un enemigo a 3 casillas o menos, o aplástalo contra un muro.")])
			"rogue":
				rows.append([["V"], _t(spanish, "Shadow step", "Paso sombrío"), _t(spanish, "Get behind a foe up to 3 tiles ahead; your next blow never misses and deals triple damage.",
			"Pasa a la espalda de un enemigo a 3 casillas o menos; tu siguiente golpe no falla y hace daño triple.")])
			"mage":
				rows.append([["V"], _t(spanish, "Rune", "Runa"), _t(spanish, "Lay a rune on the tile ahead. It bursts when a foe steps on it.",
			"Deja una runa en la casilla de delante. Estalla cuando un enemigo la pisa.")])
	rows.append([["I"], _t(spanish, "Tool belt", "Cinturón"), _t(spanish, "Weapons, potions, rings and scrolls. J goes straight to the scrolls.",
			"Armas, pociones, anillos y pergaminos. J abre directamente los pergaminos.")])
	rows.append([["H"], _t(spanish, "Drink a health potion", "Beber una poción de vida"), _t(spanish, "Z: wait a turn and catch your breath.",
			"Z: espera un turno y recupera el aliento.")])
	rows.append([["M"], _t(spanish, "Map", "Mapa"), _t(spanish, "F5 save, F9 load, P pause. F1 shows this again.",
			"F5 guarda, F9 carga, P pausa. F1 vuelve a mostrar esto.")])
	return [first, {"title": _t(spanish, "Controls", "Controles"), "rows": rows}]


static func _t(spanish: bool, en: String, es: String) -> String:
	return es if spanish else en
