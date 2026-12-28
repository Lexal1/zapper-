class_name Hud
extends CanvasLayer
## Master score, stage score, lives and the big centre banner. The powerup slots and the end of level
## tally have their own scripts.

const LETTER_TIME := 0.025 ## Seconds per letter as banners type out.
const HOP_STEP := 0.04
const RETRY_FLASH := 0.5 ## How much of each beat the retry prompt shows for.

## Palette swatches, keyed by the animations (as numbers: see the enum in palette.gd).
var banner_swatch := Palette.WHITE:
	set(value):
		banner_swatch = value
		tint(banner, value)
var lives_swatch := Palette.WHITE:
	set(value):
		lives_swatch = value
		tint(lives_label, value)

@onready var score_label: Label = $Score ## The master score, over all stages.
@onready var stage_score_label: Label = $StageScore
@onready var lives_label: Label = $Lives
@onready var banner: Label = $Banner
@onready var banner_animation: AnimationPlayer = $BannerAnimation
@onready var lives_animation: AnimationPlayer = $LivesAnimation
@onready var retry_label: Label = $Retry


func show_score(score: int) -> void:
	stage_score_label.text = str(score)


func show_stage_score(score: int) -> void:
	score_label.text = "SCORE %d" % score


func show_lives(lives: int) -> void:
	lives_label.text = "LIVES %d" % lives


## Types the text out, then blinks it through a few colours.
func show_banner(text: String, seconds := 0.0) -> void:
	banner.text = text
	banner.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING # so it stays centred
	banner.visible_ratio = 0.0
	banner.show()
	banner_animation.stop()
	banner_animation.play("type_banner", -1, 1.0 / (text.length() * LETTER_TIME)) # it's 1 second long
	banner_animation.queue("cycle_banner")
	if seconds > 0.0:
		await get_tree().create_timer(seconds, false).timeout
		if banner.text == text:
			banner.hide()


## Flashes the retry prompt on with each beat of the music. Call every frame.
func flash_retry(beat: float) -> void:
	retry_label.visible = fposmod(beat, 1.0) < RETRY_FLASH


## The lives counter blinks red when one is lost.
func show_life_lost() -> void:
	hop(lives_label)
	lives_animation.stop()
	lives_animation.play("life_lost")


## Colours a label's letters but not their outline, so both stay on the palette.
static func tint(label: Label, swatch: int) -> void:
	label.add_theme_color_override("font_color", Palette.color(swatch))


## Makes a label hop and land again in whole pixels, since the SNES couldn't scale its text.
## In code instead of an animation, since it starts from wherever the label is and is shared by several.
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
