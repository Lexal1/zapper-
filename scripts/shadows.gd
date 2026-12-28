extends Node2D
## Shadows on the floor. Top-down: each sprite's silhouette, off to one side like the sun is behind it.
## Mode 7: blobs on the track, straight below everything, to show where it really is.
## Drawn solid; the CanvasGroup above fades them all as one, so overlaps don't get darker.

@export var color := Color(0.0, 0.05, 0.15, 0.45)
@export var drop := Vector2(20.0, 28.0) ## Top-down: how far from its sprite a shadow falls, in screen pixels.
@export_range(0.0, 1.0) var high_scale := 0.35 ## Shadow size at the top of the screen; full size just over the floor.

const RADIUS := {
	"enemies": 20.0,
	"powerups": 20.0,
	"enemy_bullets": 8.0,
	"player": 20.0,
} ## Which groups cast shadows in mode 7, and how big.
const TOP_DOWN: Array[String] = ["enemies", "bars", "powerups", "wrecks", "player"] ## Which groups cast shadows in top-down. No bullets, so they stay easy to read.

@onready var group_canvas: CanvasGroup = get_parent()
@onready var mode7: Mode7 = group_canvas.get_parent()


func _draw() -> void:
	# One kind fades out before the other fades in, as the view tips over.
	if mode7.blend < 0.3:
		group_canvas.self_modulate.a = color.a * (1.0 - smoothstep(0.0, 0.3, mode7.blend))
		draw_silhouettes(Color(color, 1.0))
	elif mode7.blend > 0.7:
		group_canvas.self_modulate.a = color.a * smoothstep(0.7, 1.0, mode7.blend)
		draw_blobs(Color(color, 1.0))


func draw_silhouettes(tint: Color) -> void:
	for group in TOP_DOWN:
		for node in get_tree().get_nodes_in_group(group):
			var sprite: Sprite2D = node.get_node("Sprite2D")
			if sprite.is_visible_in_tree():
				draw_silhouette(sprite, tint)


func draw_silhouette(sprite: Sprite2D, tint: Color) -> void:
	var area := sprite.region_rect
	if not sprite.region_enabled:
		area.size = sprite.texture.get_size() / Vector2(sprite.hframes, sprite.vframes)
		area.position = Vector2(sprite.frame_coords) * area.size
	var spot := sprite.global_transform
	spot.origin = (spot.origin + drop).round()
	draw_set_transform_matrix(global_transform.affine_inverse() * spot)
	draw_texture_rect_region(sprite.texture, sprite.get_rect(), area, tint)


func draw_blobs(tint: Color) -> void:
	for group in RADIUS:
		for node in get_tree().get_nodes_in_group(group):
			if node.visible:
				draw_shadow(node.global_position, node.alt, RADIUS[group], tint)


## Shrinks as the thing casting it climbs, and grows as it nears the floor.
func draw_shadow(p: Vector2, alt: float, radius: float, tint: Color) -> void:
	var ground := mode7.project(p)
	draw_set_transform(Vector2(ground.x, ground.y), 0.0, Vector2(1.0, 0.3) * ground.z)
	var height := clampf(inverse_lerp(mode7.min_alt, mode7.max_alt(), alt), 0.0, 1.0)
	draw_circle(Vector2.ZERO, radius * lerpf(1.0, high_scale, height), tint)
