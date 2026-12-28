extends Enemy
## Diver: comes in from the nearest side, loops once as a warning, then swoops at the player.

enum Stage { ENTER, SWOOP }

const MAX_ANGLE := deg_to_rad(65) ## Steepest sideways angle of a dive, so it always leaves by the bottom.
const SIDE_START := 30.0 ## How far past the side of the screen it starts.
const COMMIT := 90.0 ## Stops steering this far above the player, so late dodges work.

@export_group("Dive")
@export var hover_y := 90.0 ## Height it flies in at and loops from before swooping.
@export var dive_speed := 330.0 ## Top speed of the swoop.
@export var dive_turn := 1.8 ## How sharply it curves toward the player, in radians per second.
@export var dives := 3 ## Most attacks before it flies off for good. It only comes back while other kinds of enemies are around.

var stage := Stage.ENTER
var side := 1.0 ## Which way it flies in and loops: 1 = from the left, -1 = from the right.
var heading := 0.0 ## Direction of flight.
var turned := 0.0 ## Radians flown of the current loop.
var flight_speed := 0.0


func _ready() -> void:
	super()
	side = side_to_middle()
	enter()


## Lines up just off the side of the screen nearest its spawn position.
func enter() -> void:
	stage = Stage.ENTER
	turned = 0.0
	heading = 0.0 if side > 0.0 else PI
	position = Vector2(-SIDE_START if side > 0.0 else get_viewport_rect().size.x + SIDE_START, hover_y)
	face(heading)


## Flies in, does one loop as the player's warning, then swoops at them without ever stopping.
## Leaves by the bottom and comes back in from the same side until it's out of dives,
## or only divers are left: a straggler coming back then looks like a random extra spawn.
func move(delta: float) -> void:
	match stage:
		Stage.ENTER: # straight across to its spawn position, then a loop that ends facing down
			if (start_x - position.x) * side > 0.0 and turned == 0.0:
				position.x += side * speed * delta
				return
			if loop(speed, delta) >= TAU + PI / 2:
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
				if dives <= 0 or only_divers_left():
					queue_free()
					return
				enter()


## True once every other kind of enemy is gone.
func only_divers_left() -> bool:
	return get_tree().get_nodes_in_group("enemies").all(func(enemy): return enemy.get_script() == get_script())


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
