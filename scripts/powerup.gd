class_name Powerup
extends Area2D
## A canister dropped by enemies. Drifts down (or up the track in mode 7) until
## the player touches it; game.gd decides what a set of three does.

const FRAMES := {
	Bullet.Type.YELLOW: 17,
	Bullet.Type.BLUE: 18,
	Bullet.Type.RED: 19,
} ## Sprite sheet frame for each type.

@export var type := Bullet.Type.YELLOW
@export var fall_speed := 90.0
@export var mode7_speed := 170.0 ## Speed down the track in mode 7.

var alt := 0.0 ## Mode 7 altitude (see mode7.gd).

@onready var sprite: Sprite2D = $Sprite2D
@onready var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")


func _ready() -> void:
	sprite.frame = FRAMES[type]


func _physics_process(delta: float) -> void:
	var in_mode7: bool = mode7 != null and mode7.target_mode
	var screen := get_viewport_rect().size
	var min_x := 24.0
	var max_x := screen.x - 24.0
	if in_mode7:
		position.y += mode7_speed * delta
		if alt < mode7.min_alt: # dropped in top-down: lift it to where the ship can fly
			alt = move_toward(alt, mode7.min_alt, 60.0 * delta)
		min_x = mode7.CENTER_X - mode7.track_half_width
		max_x = mode7.CENTER_X + mode7.track_half_width
	else:
		if alt != 0.0 and mode7.blend == 0.0: # back in top-down: same as the ship
			position.y -= alt
			alt = 0.0
		position.y += fall_speed * delta
	# Ease back to where the ship can reach it.
	position.x = move_toward(position.x, clampf(position.x, min_x, max_x), 120.0 * delta)

	if position.y > screen.y + 40.0 or (in_mode7 and mode7.is_past_camera(position.y)):
		queue_free()
		return
	for body in get_overlapping_bodies():
		if body.is_in_group("player") and not body.dead and not body.leaving and Bullet.same_height(self, body):
			Effect.spawn(self, Effect.Kind.RING, Effect.COLORS[type])
			get_tree().call_group("powerup_slots", "collect_powerup", type)
			queue_free()
			return
