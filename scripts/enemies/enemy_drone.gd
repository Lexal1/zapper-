extends Enemy
## Drone: drifts straight down, then speeds up near the bottom so it doesn't linger there.

const HURRY_LINE := 4.0 / 6.0 ## How far down the screen it starts to speed up.

@export_group("Movement")
@export var hurry_acceleration := 300.0 ## Speed gained per second once past the line.


func move(delta: float) -> void:
	if position.y > get_viewport_rect().size.y * HURRY_LINE:
		speed += hurry_acceleration * delta
	super(delta)
