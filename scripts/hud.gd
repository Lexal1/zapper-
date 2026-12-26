class_name Hud
extends CanvasLayer
## Score, lives and the big centre banner. The powerup slots and the end of level
## tally have their own scripts.

@onready var score_label: Label = $Score
@onready var lives_label: Label = $Lives
@onready var banner: Label = $Banner


func show_score(score: int) -> void:
	score_label.text = "SCORE %d" % score


func show_lives(lives: int) -> void:
	lives_label.text = "LIVES %d" % lives


func show_banner(text: String, seconds := 0.0) -> void:
	banner.text = text
	banner.show()
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
		if banner.text == text:
			banner.hide()


## Makes a label jump up in size and settle back. Labels at the left edge of the
## screen should grow from there (centered = false), so they stay on screen.
static func pop(label: Label, amount: float, centered := false) -> void:
	label.pivot_offset = Vector2(label.size.x / 2.0 if centered else 0.0, label.size.y / 2.0)
	label.scale = Vector2.ONE * amount
	label.create_tween().tween_property(label, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
