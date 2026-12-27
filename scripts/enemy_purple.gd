extends Enemy
## Darter: zips between random spots, then stops to take one aimed shot.
## Times its own shots, so its fire_rate is 0.

const PERSONAL_SPACE := 140.0 ## Never picks a spot this close to the player.

@export_group("Dart")
@export var hover_y := 90.0 ## Height of its first stop.
@export var aim_time := 0.8 ## Seconds spent aiming before each shot.

var move_timer := 0.0 ## Seconds left of the current wait.
var dart_target := Vector2.ZERO
var darts_left := 0


func _ready() -> void:
	super()
	dart_target = Vector2(clampf(start_x, EDGE, get_viewport_rect().size.x - EDGE), hover_y)
	darts_left = randi_range(2, 4)


## Zips between random spots, then stops, turns to the player and fires once.
func move(delta: float) -> void:
	if position != dart_target:
		position = position.move_toward(dart_target, speed * delta)
		face(PI / 2, delta)
		if position == dart_target:
			darts_left -= 1
			move_timer = aim_time if darts_left <= 0 else randf_range(0.05, 0.2)
		return
	move_timer -= delta
	var player := get_player()
	if darts_left <= 0 and player:
		face(position.angle_to_point(player.position), delta)
	if move_timer > 0.0:
		return
	if darts_left <= 0:
		shoot()
		darts_left = randi_range(2, 4)
		move_timer = 0.3 # recoil
		return
	pick_dart_target()


## Somewhere new in the upper part of the screen, not right next to the player.
func pick_dart_target() -> void:
	var screen := get_viewport_rect().size
	var player := get_player()
	for attempt in 10:
		var spot := Vector2(randf_range(EDGE, screen.x - EDGE), randf_range(EDGE, screen.y * 0.5))
		var distance := position.distance_to(spot)
		if distance < 80.0 or distance > 260.0:
			continue
		if player and player.position.distance_to(spot) < PERSONAL_SPACE:
			continue
		dart_target = spot
		return
