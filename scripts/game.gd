extends Node2D

@onready var animation_player: AnimationPlayer = $AnimationPlayer

var current_mode := false
var transitioning := false

signal mode_changed(mode)
signal mode_changing

func gamemode(mode := false):
	if mode == current_mode or transitioning:
		return
	transitioning = true
	mode7_target = mode
	animation_player.play("tomode" if mode else "tobase")
	create_tween().tween_property(self, "mode7_blend", 1.0 if mode else 0.0,
		animation_player.current_animation_length) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await animation_player.animation_finished
	current_mode = mode
	transitioning = false
	emit_signal("mode_changed", current_mode)

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("ui_accept"):
		gamemode(!current_mode)
	update_mode7(delta)

func mid_transition() -> void:
	emit_signal("mode_changing")


# --- mode 7 (HyperZone-style chase view) ---------------------------------------
# Gameplay always runs in flat top-down coordinates ("logical" space), so enemy
# patterns, bullets and collisions work the same in both modes. In mode 7 only the
# visuals are projected: things near the top of the playfield are far down the
# track (small, near the horizon) and grow as they come at you; the view pans to
# follow the ship sideways and the course bends left and right.
#
# Height: in mode 7, logical y only means distance down the track, so everything
# also has an `alt` (altitude, in pixels at the ship's distance). The ship stays at
# near_y and flies up/down by changing alt, so it can reach any part of the screen.
# Hits also need matching altitude (see Bullet.same_height).

const CENTER_X := 320.0 ## Floor's horizontal centre (vanishing point).
const FLOOR_HEIGHT := 512.0 ## SubViewport height; must match game.tscn.
const FLOOR_DEPTH := 2.0 ## DEPTH.y the "tomode" animation ends on.
const SPAWN_Y := -30.0 ## Logical row enemies spawn on (the far end of the track).

@export_group("Mode 7")
@export var near_y := 400.0 ## Logical row drawn at normal size (the ship's home row).
@export var far_depth := 6.0 ## How far down the track enemies spawn: 6 = drawn at 1/6 size.
@export_range(0.0, 1.0) var camera_follow := 0.5 ## How much the view pans to follow the ship sideways.
@export var curve_strength := 0.5 ## How hard the course bends.
@export var curve_period := 12.0 ## Seconds for one full left-right-left bend cycle.
@export_group("")

var mode7_blend := 0.0 ## 0 = top-down, 1 = full mode 7. Tweened during the transition.
var mode7_target := false ## Mode we're in or heading to (current_mode only flips once the transition ends).
var camera_x := CENTER_X
var curve := 0.0
var curve_t := 0.0

@onready var floor_material: ShaderMaterial = $SubViewportContainer.material


## The floor shader's perspective divisor (w) at a screen row, in full mode 7.
func floor_w(screen_y: float) -> float:
	return 1.0 + FLOOR_DEPTH * (screen_y / (FLOOR_HEIGHT * 0.5) - 1.0)


## Screen row of the horizon (where floor_w is 0).
func horizon_y() -> float:
	return FLOOR_HEIGHT * 0.5 * (1.0 - 1.0 / FLOOR_DEPTH)


## Plane row the floor shader bends around (CURVE_PIVOT), at near_y.
func curve_pivot() -> float:
	return (near_y / (FLOOR_HEIGHT * 0.5) - 1.0) / floor_w(near_y)


## How far a sideways course bend moves things drawn at this screen row
## (the same shift the shader applies to the floor there).
func curve_shift(screen_y: float) -> float:
	var w := maxf(floor_w(screen_y), 0.05)
	var bend := curve_pivot() - (screen_y / (FLOOR_HEIGHT * 0.5) - 1.0) / w
	return -curve * bend * bend * w * CENTER_X


## Logical position + altitude -> (screen x, screen y, draw scale), blended by mode7_blend.
func project(p: Vector2, alt := 0.0) -> Vector3:
	if mode7_blend <= 0.0:
		return Vector3(p.x, p.y - alt, 1.0)
	var depth := pow(far_depth, (near_y - p.y) / (near_y - SPAWN_Y)) # 1 at near_y, far_depth at spawn
	var s := 1.0 / depth
	var ground_y := horizon_y() + (near_y - horizon_y()) * s # the course bends along the ground
	var sy := horizon_y() + (near_y - horizon_y() - alt) * s
	var sx := CENTER_X + (p.x - camera_x) * s + curve_shift(ground_y)
	return Vector3(lerpf(p.x, sx, mode7_blend), lerpf(p.y - alt, sy, mode7_blend), lerpf(1.0, s, mode7_blend))


## Altitude that puts something at this screen row when it's at the ship's distance.
func alt_for_screen_y(screen_y: float) -> float:
	return near_y - screen_y


## Spawn height (0 = bottom of the screen, 1 = top) -> altitude.
func height_to_alt(height: float) -> float:
	var screen_h := get_viewport_rect().size.y
	return alt_for_screen_y(lerpf(screen_h - 24.0, 24.0, height))


func update_mode7(delta: float) -> void:
	# The course keeps bending while the ground moves (freezes when it stops).
	if mode7_blend > 0.0:
		curve_t += delta * background.autoscroll.y / 600.0
	var c := sin(curve_t * TAU / curve_period)
	curve = curve_strength * c * c * c * mode7_blend # cubed: longer straights between bends
	camera_x = CENTER_X + (player.position.x - CENTER_X) * camera_follow * mode7_blend
	# Pan the floor with the camera: at near_y the floor moves 1:1 with the ship's row.
	floor_material.set_shader_parameter("TRANSFORM_ORIGIN",
		Vector2((camera_x - CENTER_X) / (floor_w(near_y) * CENTER_X), 0.0))
	floor_material.set_shader_parameter("CURVE", curve)
	floor_material.set_shader_parameter("CURVE_PIVOT", curve_pivot())
	for group in ["enemies", "enemy_bullets", "player_bullets"]:
		for node in get_tree().get_nodes_in_group(group):
			place_visuals(node)
	place_visuals(player)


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


# --- bullet hell -------------------------------------------------------------

@export var lives := 3

@onready var player: CharacterBody2D = $Player
@onready var score_label: Label = $HUD/Score
@onready var lives_label: Label = $HUD/Lives
@onready var banner: Label = $HUD/Banner
@onready var background: Parallax2D = $SubViewportContainer/SubViewport/Parallax2D

@export var background_stop_time := 2.5 ## Seconds for the ground to slow to a stop on game over.

const BOSS_EXPLODE := preload("uid://cx2fnao6f4vlx")
const STAGE_CLEAR := preload("uid://dyd7y2c4ro4cr")

@onready var music: AudioStreamPlayer = $Music
var explode_sfx: AudioStreamPlayer

var score := 0
var game_over := false
var stage_cleared := false


func _ready() -> void:
	update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if game_over and event.is_action_pressed("2"):
		get_tree().reload_current_scene()


func add_score(points: int) -> void:
	score += points
	update_hud()


func update_hud() -> void:
	score_label.text = "SCORE %d" % score
	lives_label.text = "LIVES %d" % lives


func show_banner(text: String, seconds := 0.0) -> void:
	banner.text = text
	banner.show()
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout
		if banner.text == text:
			banner.hide()


func _on_player_hit_taken() -> void:
	if stage_cleared:
		return
	lives -= 1
	update_hud()
	if lives <= 0:
		game_over = true
		player.die()
		stop_background()
		show_banner("GAME OVER\npress X to retry")


## Eases the ground scroll down to a halt (used on game over).
func stop_background() -> void:
	create_tween().tween_property(background, "autoscroll", Vector2.ZERO, background_stop_time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Boss down: cut the music and boom. The stage clear plays once the wave
## runner finishes (after the final wave's pause_after).
func boss_defeated() -> void:
	if game_over or stage_cleared:
		return
	stage_cleared = true
	get_tree().call_group("enemy_bullets", "queue_free")
	music.stop()
	explode_sfx = AudioStreamPlayer.new()
	explode_sfx.stream = BOSS_EXPLODE
	add_child(explode_sfx)
	explode_sfx.finished.connect(explode_sfx.queue_free)
	explode_sfx.play()


## Stage clear theme while the ship flies off and the ground stops.
func stage_clear() -> void:
	stage_cleared = true
	if is_instance_valid(explode_sfx) and explode_sfx.playing:
		await explode_sfx.finished # let the boom finish first
	music.stream = STAGE_CLEAR
	music.play()
	player.fly_away()
	stop_background()
	show_banner("STAGE CLEAR!")


func _on_wave_runner_wave_started(number: int, final: bool) -> void:
	if not game_over:
		show_banner("FINAL WAVE" if final else "WAVE %d" % number, 1.5)


func _on_wave_runner_level_finished() -> void:
	if not game_over:
		stage_clear()
