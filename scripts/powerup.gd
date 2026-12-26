class_name Powerup
extends Area2D
## A canister dropped by enemies. Drifts down (or up the track in mode 7) until
## the player touches it; game.gd decides what a set of three does.

const FRAMES := {
	Bullet.Type.YELLOW: 15,
	Bullet.Type.BLUE: 16,
	Bullet.Type.RED: 17,
} ## Sprite sheet frame for each type.

@export var type := Bullet.Type.YELLOW
@export var fall_speed := 90.0
@export var mode7_speed := 170.0 ## Speed down the track in mode 7.

var alt := 0.0 ## Mode 7 altitude (see game.gd).

@onready var sprite: Sprite2D = $Sprite2D
@onready var game := get_tree().get_first_node_in_group("game")


func _ready() -> void:
	sprite.frame = FRAMES[type]


func _physics_process(delta: float) -> void:
	var mode7: bool = game != null and game.mode7_target
	var screen := get_viewport_rect().size
	var min_x := 24.0
	var max_x := screen.x - 24.0
	if mode7:
		position.y += mode7_speed * game.track_speed * delta
		if alt < game.min_alt: # dropped in top-down: lift it to where the ship can fly
			alt = move_toward(alt, game.min_alt, 60.0 * delta)
		min_x = game.CENTER_X - game.track_half_width
		max_x = game.CENTER_X + game.track_half_width
	else:
		if alt != 0.0 and game.mode7_blend == 0.0: # back in top-down: same as the ship
			position.y -= alt
			alt = 0.0
		position.y += fall_speed * delta
	# Ease back to where the ship can reach it.
	position.x = move_toward(position.x, clampf(position.x, min_x, max_x), 120.0 * delta)

	if position.y > screen.y + 40.0 or (mode7 and game.is_past_camera(position.y)):
		queue_free()
		return
	for body in get_overlapping_bodies():
		if body.is_in_group("player") and not body.dead and not body.leaving and Bullet.same_height(self, body):
			get_tree().call_group("game", "collect_powerup", type)
			queue_free()
			return
