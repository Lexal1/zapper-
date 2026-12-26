extends Node2D
## Mode 7's blob shadows on the track, straight below everything, to show where it really is.

@export var color := Color(0.0, 0.05, 0.15, 0.45)
@export_range(0.0, 1.0) var high_scale := 0.35 ## Shadow size at the top of the screen; full size just over the floor.

const RADIUS := {
	"enemies": 20.0,
	"powerups": 20.0,
	"enemy_bullets": 8.0,
	"player": 20.0,
} ## Which groups cast shadows, and how big.

@onready var mode7: Mode7 = get_parent()


func _draw() -> void:
	if mode7.blend <= 0.0:
		return
	var faded := Color(color, color.a * smoothstep(0.7, 1.0, mode7.blend))
	for group in RADIUS:
		for node in get_tree().get_nodes_in_group(group):
			if node.visible:
				draw_shadow(node.global_position, node.alt, RADIUS[group], faded)


## Shrinks as the thing casting it climbs, and grows as it nears the floor.
func draw_shadow(p: Vector2, alt: float, radius: float, tint: Color) -> void:
	var ground := mode7.project(p)
	draw_set_transform(Vector2(ground.x, ground.y), 0.0, Vector2(1.0, 0.3) * ground.z)
	var height := clampf(inverse_lerp(mode7.min_alt, mode7.max_alt(), alt), 0.0, 1.0)
	draw_circle(Vector2.ZERO, radius * lerpf(1.0, high_scale, height), tint)
