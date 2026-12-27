extends Enemy
## Diver: loops once as a warning, then swoops at the player.

enum Stage { ENTER, SWOOP }

const MAX_ANGLE := deg_to_rad(65) ## Steepest sideways angle of a dive, so it always leaves by the bottom.
const COMMIT := 90.0 ## Stops steering this far above the player, so late dodges work.

@export_group("Dive")
@export var hover_y := 90.0 ## Height where it loops before swooping.
@export var dive_speed := 330.0 ## Top speed of the swoop.
@export var dive_turn := 1.8 ## How sharply it curves toward the player, in radians per second.
@export var dives := 3 ## Attacks before it flies off for good.

var stage := Stage.ENTER
var side := 1.0 ## Which way it loops.
var heading := PI / 2 ## Direction of flight.
var turned := 0.0 ## Radians flown of the current loop.
var flight_speed := 0.0


func _ready() -> void:
	super()
	side = side_to_middle()


## Flies in, does one loop as the player's warning, then swoops at them without ever stopping.
## Leaves by the bottom and comes back in from the top until it's out of dives.
func move(delta: float) -> void:
	match stage:
		Stage.ENTER: # straight down to hover_y, then one full loop
			if position.y < hover_y and turned == 0.0:
				position.y += speed * delta
				face(PI / 2)
				return
			if loop(speed, delta) >= TAU:
				stage = Stage.SWOOP
				flight_speed = speed
		Stage.SWOOP:
			flight_speed = move_toward(flight_speed, dive_speed, 300.0 * delta)
			var player := get_player()
			if player and position.y < player.position.y - COMMIT:
				heading = rotate_toward(heading, dive_aim(), dive_turn * delta)
			position += Vector2.from_angle(heading) * flight_speed * delta
			face(heading)
			if not get_viewport_rect().grow(EDGE).has_point(position):
				dives -= 1
				if dives <= 0:
					queue_free()
					return
				position = Vector2(start_x, -30.0)
				stage = Stage.ENTER
				heading = PI / 2
				turned = 0.0


## Flies along a circle toward `side`. Returns how far around it has gone.
func loop(loop_speed: float, delta: float) -> float:
	const TURN_RATE := 5.5 # radians per second
	turned += TURN_RATE * delta
	heading += side * TURN_RATE * delta
	position += Vector2.from_angle(heading) * loop_speed * delta
	face(heading)
	return turned


## Direction to the player, limited to mostly downward.
func dive_aim() -> float:
	var player := get_player()
	if player == null:
		return PI / 2
	var off := angle_difference(PI / 2, position.angle_to_point(player.position))
	return PI / 2 + clampf(off, -MAX_ANGLE, MAX_ANGLE)
