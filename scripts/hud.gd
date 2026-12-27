class_name Hud
extends CanvasLayer
## Score, lives and the big centre banner. The powerup slots and the end of level
## tally have their own scripts.

const LETTER_TIME := 0.025 ## Seconds per letter as banners type out.
const COLOR_TIME := 0.08
const HOP_STEP := 0.04
const BANNER_COLORS: Array[Color] = [Color("ffe040"), Color.WHITE, Color("ff9030"), Color.WHITE, Color("60e0ff")]
const HURT_COLORS: Array[Color] = [Color("ff4050"), Color.WHITE, Color("ff4050"), Color.WHITE, Color("ff4050")]

var banner_tween: Tween

@onready var score_label: Label = $Score
@onready var lives_label: Label = $Lives
@onready var banner: Label = $Banner


func show_score(score: int) -> void:
	score_label.text = "SCORE %d" % score


func show_lives(lives: int) -> void:
	lives_label.text = "LIVES %d" % lives


## Types the text out, then blinks it through a few colours.
func show_banner(text: String, seconds := 0.0) -> void:
	banner.text = text
	banner.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING # so it stays centred
	banner.visible_characters = 0
	banner.show()
	if banner_tween:
		banner_tween.kill()
	banner_tween = banner.create_tween()
	banner_tween.tween_property(banner, "visible_characters", text.length(), text.length() * LETTER_TIME)
	cycle(banner_tween, banner, BANNER_COLORS)
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
		if banner.text == text:
			banner.hide()


## The lives counter blinks red when one is lost.
func show_life_lost() -> void:
	hop(lives_label)
	cycle(lives_label.create_tween(), lives_label, HURT_COLORS)


## Steps a label through some colours, ending back on white.
static func cycle(tween: Tween, label: Label, colors: Array[Color]) -> void:
	for color in colors:
		tween.tween_callback(label.set_modulate.bind(color))
		tween.tween_interval(COLOR_TIME)
	tween.tween_callback(label.set_modulate.bind(Color.WHITE))


## Makes a label hop and land again in whole pixels, since the SNES couldn't scale its text.
static func hop(label: Label, height := 8.0) -> void:
	if label.has_meta("hop"): # still in the air: start over from the ground
		var old: Tween = label.get_meta("hop")
		if old.is_valid():
			old.kill()
			label.position.y = label.get_meta("ground")
	label.set_meta("ground", label.position.y)
	var tween := label.create_tween()
	label.set_meta("hop", tween)
	for step: float in [0.5, 1.0, 0.75, 0.0, 0.25, 0.0]:
		tween.tween_callback(label.set_position.bind(label.position + Vector2.UP * roundf(height * step)))
		tween.tween_interval(HOP_STEP)
