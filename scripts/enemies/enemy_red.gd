extends Enemy
## Strafer: sweeps back and forth over the player while shooting at them.

@export_group("Strafe")
@export var hover_y := 90.0 ## Height it stops at.
@export var sweep_width := 80.0 ## How far past the player it goes each pass.

var side := 1.0 ## Which way it's heading.
var flight_speed := 0.0 ## Current sideways velocity.


func _ready() -> void:
	super()
	side = side_to_middle()
	# Vary these a little, so groups don't stack up.
	hover_y += randf_range(-30.0, 30.0)
	sweep_width *= randf_range(0.7, 1.2)


## Sweeps back and forth over the player, always facing them. The normal fire timer does the shooting.
func move(delta: float) -> void:
	position.y = move_toward(position.y, hover_y, speed * delta)
	var player := get_player()
	if player == null:
		return
	var right := get_viewport_rect().size.x - EDGE
	var goal := clampf(player.position.x + side * sweep_width, EDGE, right)
	if (goal - position.x) * side <= 0.0:
		side = -side # pass done, come back
	flight_speed = move_toward(flight_speed, side * speed, speed * 3.0 * delta)
	position.x = clampf(position.x + flight_speed * delta, EDGE * 0.6, right + EDGE * 0.4)
	face(position.angle_to_point(player.position), delta)
