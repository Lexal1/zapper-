class_name Mode7
extends SubViewportContainer
## The scrolling floor and its HyperZone-style mode 7 chase view.
##
## Gameplay always runs in flat top-down coordinates ("logical" space), so enemy
## patterns, bullets and collisions work the same in both modes. In mode 7 only the
## visuals are projected: things near the top of the playfield are far down the
## track (small, near the horizon) and rush up at you in true perspective. The track
## is dead straight; the view pans to follow the ship sideways between its two rails.
##
## Height: in mode 7, logical y only means distance down the track, so everything
## also has an `alt` (altitude, in pixels at the ship's distance). The ship stays at
## near_y and flies up/down by changing alt, from just over the floor to the top of the screen.
## Hits also need matching altitude (see Bullet.same_height).

signal mode_changing ## Partway through the transition, when the ship swaps sprites.
signal mode_changed(mode: bool)

const CENTER_X := 320.0 ## Floor's horizontal centre (vanishing point).
const FLOOR_HEIGHT := 512.0 ## SubViewport height; must match game.tscn.
const FLOOR_DEPTH := 2.0 ## DEPTH.y the "tomode" animation ends on.
const SPAWN_Y := -30.0 ## Logical row enemies spawn on (the far end of the track).
const NEAREST_DEPTH := 0.5 ## Things that fly past the ship are gone by this depth (drawn at 2x size).
const SCROLL_WRAP := 128.0 ## The floor pattern (and rail stripes) repeat every this many pixels.

@export var near_y := 430.0 ## Logical row drawn at normal size (the ship's home row).
@export var far_depth := 8.0 ## How far down the track enemies spawn: 8 = drawn at 1/8 size.
@export_range(0.0, 1.0) var camera_follow := 0.5 ## How much the view pans to follow the ship sideways.
@export var track_half_width := 250.0 ## Distance from the middle of the track to each rail. The ship can't leave the track.
@export var min_alt := 24.0 ## Lowest the ship and enemies fly above the floor.
@export var stop_time := 2.5 ## Seconds for the ground to slow to a stop.

var current_mode := false ## True in mode 7. Only flips once the transition ends.
var target_mode := false ## Mode we're in or heading to.
var transitioning := false
var blend := 0.0 ## 0 = top-down, 1 = full mode 7. Tweened during the transition.
var camera_x := CENTER_X
var ground_speed := 0.0 ## Floor scroll in pixels per second.
var full_ground_speed := 0.0 ## Normal scroll speed, taken from the Parallax2D's autoscroll.
var stop_tween: Tween

@onready var background: Parallax2D = $SubViewport/Parallax2D
@onready var floor_sprite: Sprite2D = $SubViewport/Parallax2D/Sprite2D
@onready var shadows: Node2D = $Shadows
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var player: Node2D = get_tree().get_first_node_in_group("player")


func _ready() -> void:
	# Scroll the floor ourselves, so it can ease to a stop.
	full_ground_speed = background.autoscroll.y
	ground_speed = full_ground_speed
	background.autoscroll = Vector2.ZERO


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("ui_accept"):
		gamemode(!current_mode)
	scroll_floor(delta)
	place_everything()
	shadows.queue_redraw()


## Switches in/out of mode 7. Can be awaited until the transition is over.
func gamemode(mode := false) -> void:
	if mode == current_mode or transitioning:
		return
	transitioning = true
	target_mode = mode
	animation_player.play("tomode" if mode else "tobase")
	create_tween().tween_property(self, "blend", 1.0 if mode else 0.0,
		animation_player.current_animation_length) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await animation_player.animation_finished
	current_mode = mode
	transitioning = false
	mode_changed.emit(current_mode)


## Called by the transition animations.
func mid_transition() -> void:
	mode_changing.emit()


## Eases the ground scroll down to a halt.
func stop_ground() -> void:
	stop_tween = create_tween()
	stop_tween.tween_property(self, "ground_speed", 0.0, stop_time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## New stage: straight back to top-down at full scroll speed. Do this while the screen is black.
func reset() -> void:
	if transitioning:
		await mode_changed
	animation_player.play("RESET")
	animation_player.advance(0.0)
	blend = 0.0
	current_mode = false
	target_mode = false
	if stop_tween:
		stop_tween.kill()
	ground_speed = full_ground_speed


func set_background(texture: Texture2D) -> void:
	if texture:
		floor_sprite.texture = texture


func scroll_floor(delta: float) -> void:
	background.scroll_offset.y = fmod(background.scroll_offset.y + ground_speed * delta, SCROLL_WRAP)
	camera_x = CENTER_X + (player.position.x - CENTER_X) * camera_follow * blend
	# Pan the floor with the camera: at near_y the floor moves 1:1 with the ship's row.
	var floor_material: ShaderMaterial = material
	floor_material.set_shader_parameter("TRANSFORM_ORIGIN",
		Vector2((camera_x - CENTER_X) / (floor_w(near_y) * CENTER_X), 0.0))
	floor_material.set_shader_parameter("TRACK_EDGE", track_half_width / (floor_w(near_y) * CENTER_X))
	floor_material.set_shader_parameter("TRACK_ALPHA", smoothstep(0.7, 1.0, blend))
	floor_material.set_shader_parameter("SCROLL", background.scroll_offset.y / FLOOR_HEIGHT)


func place_everything() -> void:
	for group in ["enemies", "powerups", "enemy_bullets", "player_bullets"]:
		for node in get_tree().get_nodes_in_group(group):
			place_visuals(node)
			if group in ["enemies", "powerups"] and blend > 0.0:
				node.z_index = clampi(int(node.position.y / near_y * 8.0), 0, 7) # nearer ones in front
	place_visuals(player)


## The floor shader's perspective divisor (w) at a screen row, in full mode 7.
func floor_w(screen_y: float) -> float:
	return 1.0 + FLOOR_DEPTH * (screen_y / (FLOOR_HEIGHT * 0.5) - 1.0)


## Screen row of the horizon (where floor_w is 0).
func horizon_y() -> float:
	return FLOOR_HEIGHT * 0.5 * (1.0 - 1.0 / FLOOR_DEPTH)


## Logical row -> distance from the camera: 1 at near_y, far_depth where enemies spawn.
## Linear, like real distance, so things rush up faster and faster on screen.
func depth_at(y: float) -> float:
	return maxf(1.0 + (near_y - y) / (near_y - SPAWN_Y) * (far_depth - 1.0), NEAREST_DEPTH)


## True once something in mode 7 has flown past the ship and out of view.
func is_past_camera(y: float) -> bool:
	return target_mode and depth_at(y) <= NEAREST_DEPTH


## Logical position + altitude -> (screen x, screen y, draw scale), blended by blend.
func project(p: Vector2, alt := 0.0) -> Vector3:
	if blend <= 0.0:
		return Vector3(p.x, p.y - alt, 1.0)
	var s := 1.0 / depth_at(p.y)
	var sy := horizon_y() + (near_y - horizon_y() - alt) * s
	var sx := CENTER_X + (p.x - camera_x) * s
	return Vector3(lerpf(p.x, sx, blend), lerpf(p.y - alt, sy, blend), lerpf(1.0, s, blend))


## Altitude that puts something at this screen row when it's at the ship's distance.
func alt_for_screen_y(screen_y: float) -> float:
	return near_y - screen_y


## Highest the ship and enemies fly.
func max_alt() -> float:
	return alt_for_screen_y(48.0)


## Spawn height (0 = just over the floor, 1 = top of the screen) -> altitude.
func height_to_alt(height: float) -> float:
	return lerpf(min_alt, max_alt(), height)


## Moves and scales a node's visuals to its projected spot; the node itself (and
## its collision shape) stays at its logical position.
func place_visuals(node: Node2D) -> void:
	var alt = node.get("alt")
	var p := project(node.global_position, alt if alt != null else 0.0)
	var offset := (Vector2(p.x, p.y) - node.global_position) / node.global_scale
	for visual_name in ["Sprite2D", "Hitbox"]:
		var visual = node.get_node_or_null(visual_name)
		if visual == null:
			continue
		if not visual.has_meta("base_scale"):
			visual.set_meta("base_scale", visual.scale)
			visual.set_meta("base_position", visual.position)
		visual.scale = visual.get_meta("base_scale") * p.z
		visual.position = visual.get_meta("base_position") * p.z + offset
