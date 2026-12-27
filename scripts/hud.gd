class_name Hud
extends CanvasLayer
## Master score, stage score, lives and the big centre banner. The powerup slots and the end of level
## tally have their own scripts.

const LETTER_TIME := 0.025 ## Seconds per letter as banners type out.
const COLOR_TIME := 0.08
const HOP_STEP := 0.04
const BANNER_COLORS: Array[int] = [Palette.YELLOW, Palette.WHITE, Palette.ORANGE, Palette.WHITE, Palette.CYAN]
const HURT_COLORS: Array[int] = [Palette.SCARLET, Palette.WHITE, Palette.SCARLET, Palette.WHITE, Palette.SCARLET]

var banner_tween: Tween

@onready var score_label: Label = $Score ## The master score, over all stages.
@onready var stage_score_label: Label = $StageScore
@onready var lives_label: Label = $Lives
@onready var banner: Label = $Banner


func show_score(score: int) -> void:
	score_label.text = "SCORE %d" % score


func show_stage_score(score: int) -> void:
	stage_score_label.text = str(score)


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


## Colours a label's letters but not their outline, so both stay on the palette.
static func tint(label: Label, swatch: int) -> void:
	label.add_theme_color_override("font_color", Palette.color(swatch))


## Steps a label through some palette swatches, ending back on white.
static func cycle(tween: Tween, label: Label, swatches: Array[int]) -> void:
	for swatch in swatches:
		tween.tween_callback(tint.bind(label, swatch))
		tween.tween_interval(COLOR_TIME)
	tween.tween_callback(tint.bind(label, Palette.WHITE))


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
