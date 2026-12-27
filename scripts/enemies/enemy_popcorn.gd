extends Enemy
## Popcorn: a tumbling kernel that pops in one hit. A group flies in single file along the route
## drawn in the wave builder, or along this scene's Path node (starting from the spawn position,
## mirrored on the right half of the screen) if it has none. Popping the whole group scores group_bonus.

const POPPED_FRAME := 9
const TUMBLE_SPEED := 7.0 ## Radians per second.
const MARGIN := 30.0 ## How far past the screen edge it starts and ends.

var line := Curve2D.new() ## What it flies along, in screen pixels.
var travelled := 0.0 ## Distance along the line. Negative = still flying in.


func _ready() -> void:
	super()
	if route.size() < 2:
		var side := side_to_middle()
		for point in ($Path as Path2D).curve.get_baked_points():
			line.add_point(position + point * scale * Vector2(side, 1.0))
	else:
		for i in route.size():
			if i == 0 or route[i] != route[i - 1]: # stacked points have no direction
				line.add_point(route[i])
		if line.point_count == 1: # all of them stacked: just drop through that spot
			line.add_point(route[0] + Vector2.DOWN * 10.0)
	while on_screen(point_at(travelled)): # back up along the line, so it flies in from off screen
		travelled -= 5.0
	position = point_at(travelled)


func move(delta: float) -> void:
	travelled += speed * delta
	position = point_at(travelled)
	face(age * TUMBLE_SPEED)


## The line may leave the screen and come back, so only its end counts.
func is_gone() -> bool:
	return travelled > line.get_baked_length() and not on_screen(position)


func on_screen(point: Vector2) -> bool:
	return get_viewport_rect().grow(MARGIN).has_point(point)


## Where it is after some distance. Carries on straight past both ends of the line.
func point_at(distance: float) -> Vector2:
	var length := line.get_baked_length()
	if distance < 0.0:
		return line.sample_baked(0.0) + direction(0.0, 4.0) * distance
	if distance > length:
		return line.sample_baked(length) + direction(length - 4.0, length) * (distance - length)
	return line.sample_baked(distance)


func direction(from: float, to: float) -> Vector2:
	var way := line.sample_baked(from).direction_to(line.sample_baked(to))
	return way if way != Vector2.ZERO else Vector2.DOWN


## Leaves a popped piece behind that hops up, drops and blinks out.
func death_effect() -> void:
	Effect.spawn(self, Effect.Kind.BALL)
	var popped: Sprite2D = sprite.duplicate()
	popped.frame = POPPED_FRAME
	popped.rotation = 0.0
	popped.scale = scale
	popped.position = position
	get_parent().add_child(popped)
	var hop := popped.create_tween()
	hop.tween_property(popped, "position:y", position.y - 24.0, 0.15) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	hop.tween_property(popped, "position:y", position.y + 16.0, 0.25) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for i in 3:
		hop.tween_callback(popped.hide)
		hop.tween_interval(0.05)
		hop.tween_callback(popped.show)
		hop.tween_interval(0.05)
	hop.tween_callback(popped.queue_free)
