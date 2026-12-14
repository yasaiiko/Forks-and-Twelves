extends RichTextEffect
## Dialog text appears with the voice: a reveal point runs through the text and every character fades (and settles
## slightly) in as it passes, a few characters wide, so words surface like ink rather than typewriter clicks.
## hud.gd tweens `reveal` (characters) over the length of the spoken line.

var bbcode := "fadein"
var reveal := 1.0e9   # characters revealed so far (fractional); huge = everything shown
var soft := 2.5       # width of the fade, in characters: letters appear one after another, as on the DS


func _process_custom_fx(char_fx: CharFXTransform) -> bool:
	var a := clampf((reveal - float(char_fx.range.x)) / soft, 0.0, 1.0)
	char_fx.color.a *= a
	char_fx.offset.y += (1.0 - a) * 4.0
	return true
