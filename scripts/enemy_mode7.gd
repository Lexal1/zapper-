extends Enemy
## Mode 7 enemy: flies up the track at the ship, shooting until it gets close.

@onready var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")


func move(delta: float) -> void:
	super(delta)
	if mode7 == null:
		return
	if mode7.is_past_camera(position.y):
		queue_free() # flew past the ship
		return
	# Heights can line up after the first touch, so keep checking.
	for body in get_overlapping_bodies():
		_on_body_entered(body)


func too_close() -> bool:
	return mode7 != null and position.y > mode7.near_y * 0.6
