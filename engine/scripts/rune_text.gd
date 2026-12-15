class_name RuneText
extends RefCounted
## Text with its rune characters drawn as the rune locks show them, in colour.

const RUNES := ["ᚠ", "ᚢ", "ᚦ", "ᚨ"]


## Returns the 0-based rune indices found in the text, in order.
static func code(text: String) -> Array[int]:
	var indices: Array[int] = []
	for i in range(text.length()):
		if RUNES.has(text[i]):
			indices.append(RUNES.find(text[i]))
	return indices


## Returns the text without rune characters, strip_edges() applied.
static func plain(text: String) -> String:
	for rune in RUNES:
		text = text.replace(rune, "")
	return text.strip_edges()


## Word-wrapped drawing of text with rune characters replaced by images.
static func draw(canvas: CanvasItem, font: Font, pos: Vector2, text: String, width: float, size: int, color: Color, max_height: float) -> float:
	var textures: Array = RuneLock.rune_textures()
	var line: float = size * 1.35
	var icon: float = size * 1.5
	var space: float = font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := 0.0 ; var y := 0.0

	var paragraphs = text.split("\n")
	for p in paragraphs.size():
		var paragraph: String = paragraphs[p]
		if y + line > max_height:
			return y
		if p > 0:
			x = 0
			y += line
		var words = paragraph.split(" ")
		for word in words:
			if word == "":
				continue
			var rune: int = RUNES.find(word)
			var w: float
			if rune >= 0 and textures.size() == 4:
				w = icon
			else:
				w = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if x > 0 and x + w > width:
				x = 0
				y += icon * 1.1 if rune >= 0 and textures.size() == 4 else line
			if y + line > max_height:
				return y
			if rune >= 0 and textures.size() == 4:
				canvas.draw_texture_rect(textures[rune], Rect2(pos + Vector2(x, y + (line - icon) / 2.0), Vector2(icon, icon)), false)
				x += w + size * 0.2
			else:
				canvas.draw_string(font, pos + Vector2(x, y + size), word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
				x += w + space

	return y + line
