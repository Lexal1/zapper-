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
	if mode:
		show_banner("TAP Z: SHOOT\nHOLD Z: SPECIAL", 2.4)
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
# track (small, near the horizon) and rush up at you in true perspective. The track
# is dead straight; the view pans to follow the ship sideways between its two rails.
#
# Height: in mode 7, logical y only means distance down the track, so everything
# also has an `alt` (altitude, in pixels at the ship's distance). The ship stays at
# near_y and flies up/down by changing alt, from just over the floor to the top of the screen.
# Hits also need matching altitude (see Bullet.same_height).

const CENTER_X := 320.0 ## Floor's horizontal centre (vanishing point).
const FLOOR_HEIGHT := 512.0 ## SubViewport height; must match game.tscn.
const FLOOR_DEPTH := 2.0 ## DEPTH.y the "tomode" animation ends on.
const SPAWN_Y := -30.0 ## Logical row enemies spawn on (the far end of the track).

@export_group("Mode 7")
@export var near_y := 430.0 ## Logical row drawn at normal size (the ship's home row).
@export var far_depth := 8.0 ## How far down the track enemies spawn: 8 = drawn at 1/8 size.
@export_range(0.0, 1.0) var camera_follow := 0.5 ## How much the view pans to follow the ship sideways.
@export var track_half_width := 250.0 ## Distance from the middle of the track to each rail. The ship can't leave the track.
@export var min_alt := 24.0 ## Lowest the ship and enemies fly above the floor.
@export var shadow_color := Color(0.0, 0.05, 0.15, 0.45)
@export_group("")

var mode7_blend := 0.0 ## 0 = top-down, 1 = full mode 7. Tweened during the transition.
var mode7_target := false ## Mode we're in or heading to (current_mode only flips once the transition ends).
var camera_x := CENTER_X
var ground_speed := 0.0 ## Floor scroll in pixels per second, taken from the Parallax2D's autoscroll.

const NEAREST_DEPTH := 0.5 ## Things that fly past the ship are gone by this depth (drawn at 2x size).
const SCROLL_WRAP := 128.0 ## The floor pattern (and rail stripes) repeat every this many pixels.

@onready var floor_material: ShaderMaterial = $SubViewportContainer.material
@onready var shadows: Node2D = $Shadows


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
	return mode7_target and depth_at(y) <= NEAREST_DEPTH


## Logical position + altitude -> (screen x, screen y, draw scale), blended by mode7_blend.
func project(p: Vector2, alt := 0.0) -> Vector3:
	if mode7_blend <= 0.0:
		return Vector3(p.x, p.y - alt, 1.0)
	var s := 1.0 / depth_at(p.y)
	var sy := horizon_y() + (near_y - horizon_y() - alt) * s
	var sx := CENTER_X + (p.x - camera_x) * s
	return Vector3(lerpf(p.x, sx, mode7_blend), lerpf(p.y - alt, sy, mode7_blend), lerpf(1.0, s, mode7_blend))


## Altitude that puts something at this screen row when it's at the ship's distance.
func alt_for_screen_y(screen_y: float) -> float:
	return near_y - screen_y


## Highest the ship and enemies fly.
func max_alt() -> float:
	return alt_for_screen_y(48.0)


## Spawn height (0 = just over the floor, 1 = top of the screen) -> altitude.
func height_to_alt(height: float) -> float:
	return lerpf(min_alt, max_alt(), height)


func update_mode7(delta: float) -> void:
	background.scroll_offset.y = fmod(background.scroll_offset.y + ground_speed * delta, SCROLL_WRAP)
	camera_x = CENTER_X + (player.position.x - CENTER_X) * camera_follow * mode7_blend
	# Pan the floor with the camera: at near_y the floor moves 1:1 with the ship's row.
	floor_material.set_shader_parameter("TRANSFORM_ORIGIN",
		Vector2((camera_x - CENTER_X) / (floor_w(near_y) * CENTER_X), 0.0))
	floor_material.set_shader_parameter("TRACK_EDGE", track_half_width / (floor_w(near_y) * CENTER_X))
	floor_material.set_shader_parameter("TRACK_ALPHA", smoothstep(0.7, 1.0, mode7_blend))
	floor_material.set_shader_parameter("SCROLL", background.scroll_offset.y / FLOOR_HEIGHT)
	for group in ["enemies", "powerups", "enemy_bullets", "player_bullets"]:
		for node in get_tree().get_nodes_in_group(group):
			place_visuals(node)
			if group in ["enemies", "powerups"] and mode7_blend > 0.0:
				node.z_index = clampi(int(node.position.y / near_y * 8.0), 0, 7) # nearer ones in front
	place_visuals(player)
	shadows.queue_redraw()


## Blob shadows on the track, straight below everything, to show where it really is.
func _on_shadows_draw() -> void:
	if mode7_blend <= 0.0:
		return
	var color := Color(shadow_color, shadow_color.a * smoothstep(0.7, 1.0, mode7_blend))
	for enemy in get_tree().get_nodes_in_group("enemies"):
		draw_shadow(enemy.global_position, 20.0, color)
	for powerup in get_tree().get_nodes_in_group("powerups"):
		draw_shadow(powerup.global_position, 20.0, color)
	for bullet in get_tree().get_nodes_in_group("enemy_bullets"):
		draw_shadow(bullet.global_position, 8.0, color)
	if player.visible:
		draw_shadow(player.global_position, 20.0, color)


func draw_shadow(p: Vector2, radius: float, color: Color) -> void:
	var ground := project(p)
	shadows.draw_set_transform(Vector2(ground.x, ground.y), 0.0, Vector2(1.0, 0.3) * ground.z)
	shadows.draw_circle(Vector2.ZERO, radius, color)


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
@export var extra_life_score := 65536 ## An extra life every time the score passes a multiple of this.

@onready var player: CharacterBody2D = $Player
@onready var score_label: Label = $HUD/Score
@onready var lives_label: Label = $HUD/Lives
@onready var banner: Label = $HUD/Banner
@onready var tally: Label = $HUD/Tally
@onready var powerup_slots: Array[Node] = $HUD/Powerups.get_children()
@onready var background: Parallax2D = $SubViewportContainer/SubViewport/Parallax2D

@export var background_stop_time := 2.5 ## Seconds for the ground to slow to a stop on game over.

const STAGE_CLEAR := preload("uid://dyd7y2c4ro4cr")

@onready var music: AudioStreamPlayer = $Music
@onready var explode_sfx: AudioStreamPlayer = $ExplodeSfx
@onready var kill_sfx: AudioStreamPlayer = $KillSfx
@onready var type_change_fail_sfx: AudioStreamPlayer = $TypeChangeFailSfx
@onready var excellent_sfx: AudioStreamPlayer = $ExcellentSfx
@onready var enemy_shoot_sfx: AudioStreamPlayer = $EnemyShootSfx
@onready var tally_sfx: AudioStreamPlayer = $TallySfx
@onready var extra_life_sfx: AudioStreamPlayer = $ExtraLifeSfx

var score := 0
var shown_score := 0 ## What the HUD displays; lags behind score while the tally counts up.
var extra_lives := 0 ## Extra lives earned from score so far.
var powerups: Array[Bullet.Type] = [] ## Collected so far; used up at three.
var game_over := false
var stage_cleared := false


func _ready() -> void:
	# Scroll the floor ourselves, so it can ease to a stop.
	ground_speed = background.autoscroll.y
	background.autoscroll = Vector2.ZERO
	shadows.draw.connect(_on_shadows_draw)
	update_hud()
	update_powerup_slots()


func _unhandled_input(event: InputEvent) -> void:
	if game_over and event.is_action_pressed("2"):
		get_tree().reload_current_scene()


## An enemy (not the boss) was shot down.
func enemy_killed() -> void:
	kill_sfx.play()


## An enemy fired a volley. Shared by all enemies, so it isn't cut off when the shooter dies.
func enemy_shot() -> void:
	enemy_shoot_sfx.play()


func add_score(points: int) -> void:
	score += points
	shown_score += points
	update_hud()
	award_extra_lives(shown_score)


## Hands out any extra lives earned by reaching this score.
func award_extra_lives(reached: int) -> void:
	var earned := reached / extra_life_score - extra_lives
	if earned <= 0 or game_over:
		return
	extra_lives += earned
	lives += earned
	update_hud()
	extra_life_sfx.play()
	pop(lives_label, 1.6)
	if not stage_cleared: # don't cover up the stage clear banner
		show_banner("EXTRA LIFE!", 1.2)


func update_hud() -> void:
	score_label.text = "SCORE %d" % shown_score
	lives_label.text = "LIVES %d" % lives


# --- powerups ----------------------------------------------------------------

const POWERUP_SET := 3 ## Canisters in a set.
const EMPTY_SLOT := Color(0, 0, 0, 0.35)
const SHEET_COLUMNS := 10
const SHEET_CELL := 24 ## Pixels per sprite sheet frame.

@export var mixed_set_score := 10000 ## Bonus for one of each powerup.


## Every third canister uses up the set: three of a kind changes the ship,
## one of each scores a bonus, anything else does nothing.
func collect_powerup(type: Bullet.Type) -> void:
	powerups.append(type)
	update_powerup_slots()
	if powerups.size() < POWERUP_SET:
		return
	var collected := powerups.duplicate()
	powerups.clear()
	match_powerups(collected)
	# Leave the full set up for a moment, unless a new one has already started.
	await get_tree().create_timer(0.8).timeout
	if powerups.is_empty():
		update_powerup_slots()


func match_powerups(collected: Array[Bullet.Type]) -> void:
	var kinds := {}
	for type in collected:
		kinds[type] = true
	if kinds.size() == 1:
		player.change_type(collected[0])
		show_banner("%s SHIP!" % Bullet.Type.find_key(collected[0]), 1.2)
	elif kinds.size() == POWERUP_SET:
		add_score(mixed_set_score)
		excellent_sfx.play()
		show_banner("BONUS +%d" % mixed_set_score, 1.2)
	else:
		type_change_fail_sfx.play()


func update_powerup_slots() -> void:
	for i in powerup_slots.size():
		var filled := i < powerups.size()
		var frame: int = Powerup.FRAMES[powerups[i] if filled else Bullet.Type.YELLOW]
		# The canisters share a sheet row, so only the region's x changes.
		var icon: AtlasTexture = powerup_slots[i].texture
		icon.region.position.x = frame % SHEET_COLUMNS * SHEET_CELL
		powerup_slots[i].modulate = Color.WHITE if filled else EMPTY_SLOT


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
	player.die_sfx.play()
	update_hud()
	if lives <= 0:
		game_over = true
		player.die()
		stop_background()
		show_banner("GAME OVER\npress X to retry")


## Eases the ground scroll down to a halt (used on game over).
func stop_background() -> void:
	create_tween().tween_property(self, "ground_speed", 0.0, background_stop_time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Boss down: cut the music and boom. The stage clear plays once the wave
## runner finishes (after the final wave's pause_after).
func boss_defeated() -> void:
	if game_over or stage_cleared:
		return
	stage_cleared = true
	get_tree().call_group("enemy_bullets", "queue_free")
	music.stop()
	explode_sfx.play()


## Stage clear theme while the ship flies off and the ground stops.
func stage_clear() -> void:
	stage_cleared = true
	if explode_sfx.playing:
		await explode_sfx.finished # let the boom finish first
	music.stream = STAGE_CLEAR
	music.play()
	player.fly_away()
	stop_background()
	show_banner("STAGE CLEAR!")
	tally_lives()


# --- end of level tally ------------------------------------------------------

@export var tally_count_time := 2.0 ## Seconds the score takes to count up to its multiplied total.

const TALLY_TICK := 0.06 ## Seconds between blips (and colour flashes) while counting.
const TALLY_COLORS: Array[Color] = [Color.WHITE, Color("ffe040"), Color("ff9030"), Color("60e0ff")]


## Multiplies the score by the lives left: the multiplier ticks up one life at a
## time, then the score races up to the new total. Skipped with a single life left.
func tally_lives() -> void:
	if lives <= 1:
		return
	await get_tree().create_timer(2.5).timeout
	var base := score
	var multiplier := lives # extra lives earned during the tally don't count
	tally.text = "%d" % base
	tally.show()
	await get_tree().create_timer(0.5).timeout
	for i in multiplier:
		tally.text = "%d x %d" % [base, i + 1]
		play_tally_blip(1.0 + i * 0.2)
		pop(tally, 1.4)
		pop(lives_label, 1.3)
		await get_tree().create_timer(0.4).timeout
	await get_tree().create_timer(0.4).timeout

	var total := base * multiplier
	score += total - base
	if total > base:
		var count := create_tween()
		count.tween_method(show_tally_count.bind(base, total), 0.0, 1.0, tally_count_time)
		await count.finished
	# Land on the real score, including anything scored during the count.
	shown_score = score
	update_hud()
	award_extra_lives(score)
	tally.text = "TOTAL %d" % score
	tally.modulate = TALLY_COLORS[1]
	score_label.modulate = Color.WHITE
	excellent_sfx.play()
	pop(tally, 1.6)
	pop(score_label, 1.3)


## One frame of the count up; progress goes from 0 to 1.
func show_tally_count(progress: float, from: int, to: int) -> void:
	shown_score = from + roundi((to - from) * ease(progress, -1.6)) # ease in and out
	update_hud()
	award_extra_lives(shown_score)
	tally.text = "%d" % shown_score
	var tick := int(progress * tally_count_time / TALLY_TICK)
	if tick != tally.get_meta("tick", -1):
		tally.set_meta("tick", tick)
		tally.modulate = TALLY_COLORS[tick % TALLY_COLORS.size()]
		score_label.modulate = tally.modulate
		play_tally_blip(1.0 + progress)


func play_tally_blip(pitch: float) -> void:
	tally_sfx.pitch_scale = pitch
	tally_sfx.play()


## Makes a label jump up in size and settle back.
func pop(label: Label, amount: float) -> void:
	# The HUD labels grow from the left edge, so they stay on screen.
	label.pivot_offset = Vector2(label.size.x / 2.0 if label == tally else 0.0, label.size.y / 2.0)
	label.scale = Vector2.ONE * amount
	create_tween().tween_property(label, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_wave_runner_wave_started(number: int, final: bool) -> void:
	if not game_over:
		show_banner("FINAL WAVE" if final else "WAVE %d" % number, 1.5)


func _on_wave_runner_level_finished() -> void:
	if not game_over:
		stage_clear()
