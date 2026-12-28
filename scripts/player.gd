extends CharacterBody2D

const SPEED = 200.0
const ROTATION_SPEED = 1.0 # Adjust for smoother/faster rotation

@export var shot_scene: PackedScene = preload("res://scenes/player_bullet.tscn")
@export var bullet_type := Bullet.Type.WHITE ## What a new game starts with. Powerups change it, and it carries over between stages.
@export var shot_speed := 700.0
@export var fire_rate := 0.25 ## Fastest tapping fires, in seconds between shots.
@export var invuln_time := 2.0
@export var rotation_step := PI / 16 ## Sprite rotation snap. PSX GPU can rotate freely (0); PI / 8 = strict SNES-style frames.
@export var bank_angle := deg_to_rad(30) ## Mode 7: how far the ship banks when strafing.

@export_group("Tap fire")
## Yellow and white tap a plain straight pair; red and blue get their own.
@export var tap_homing_speed := 500.0
@export var tap_homing_pull := 3500.0 ## Red: much stronger than the held version. Higher = tighter turns.
@export var tap_homing_lifetime := 2.0 ## Red: seconds before a shot gives up, so it can't circle an enemy forever.
@export var tap_wave_width := 32.0 ## Blue: how far each shot swings out to its side.
@export var tap_wave_time := 0.25 ## Blue: seconds between the pair's bounces off each other.

@export_group("Hold fire")
## Holding fire swaps to a focused attack that depends on bullet_type, like the ships in Star Waspir.
@export var hold_delay := 0.25 ## Seconds fire must be held before the special starts.
@export_range(0.0, 1.0) var hold_slow := 0.5 ## Speed multiplier while the special fires.
@export var yellow_damage := 0.2 ## Per bullet: a crescent is 7 bullets.
@export var blue_damage := 0.5 ## Per bullet: they come in pairs.
@export var homing_damage := 1.6 ## Red: per bullet, they come in pairs.
@export var homing_speed := 450.0
@export var homing_pull := 600.0 ## How hard red bullets are drawn to the nearest enemy. Low = they overshoot.
@export var homing_fan := deg_to_rad(25) ## How far to the sides the widest red bullets start out.

@export_group("Mode 7")
@export var fly_speed := 270.0 ## Steering speed.
@export var fly_accel := 1300.0 ## How quickly the ship gets up to speed and drifts to a stop.
@export var aim_assist := 80.0 ## Shots curve toward enemies this close to the line of fire. 0 = off.
@export_group("")

signal hit_taken

@onready var sprite: Sprite2D = $Sprite2D
@onready var shoot_sfx: AudioStreamPlayer = $ShootSfx
@onready var die_sfx: AudioStreamPlayer = $DieSfx
@onready var type_change_sfx: AudioStreamPlayer = $TypeChangeSfx
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")

var locked := false
var shot_cooldown := 0.0
var invuln := 0.0
var dead := false
var leaving := false ## Stage clear: flies up off screen, no control.
var leave_speed := 0.0
var entering := false ## Stage intro: flying in from the bottom, no control.
var tilt := 0.0 ## Smooth bank angle; the sprite shows it snapped to fixed steps.
var alt := 0.0 ## Mode 7 altitude. Up/down changes this instead of y, so the ship can fly anywhere on screen.
var flying := false ## True while up/down drives altitude (mode 7 and its transitions).
var fly_velocity := Vector2.ZERO ## Mode 7 steering, with a little drift.
var held := 0.0 ## Seconds fire has been held.
var tap_queued := false ## A tap during the cooldown still shoots once it's over.
var burst := 0 ## Volleys fired in the current special burst.
var hold_speed := 1.0 ## Eases down to hold_slow while the special fires.

## Keyed by the "fly_in" animation: 1 = waiting below the screen, 0 = home, below 0 = a little past it.
var intro := 0.0:
	set(value):
		intro = value
		position = Vector2(home.x, lerpf(home.y, get_viewport_rect().size.y + 60.0, value))
## Keyed by the "change_type" animation: paints the ship solid white.
var white := false:
	set(value):
		white = value
		sprite.material = Effect.white_material() if value else null

@onready var home := position ## Where each stage starts.


func _physics_process(delta: float) -> void:
	if leaving:
		fly_up(delta)
		return
	if entering:
		return
	var direction := Vector2.ZERO
	direction.x = Input.get_axis("left", "right")
	direction.y = Input.get_axis("up", "down")

	if locked == false:
		if mode7.current_mode == false:
			tilt = lerp_angle(tilt, 0, ROTATION_SPEED * delta * 4)
			match direction.x:
				1.0:
					sprite.frame = 2
				-1.0:
					sprite.frame = 0
				_:
					sprite.frame = 1
		else:
			# Chase view: bank into the strafe, level out when you let go.
			tilt = lerp_angle(tilt, direction.x * bank_angle, ROTATION_SPEED * delta * 6)
		sprite.rotation = snappedf(tilt, rotation_step)

	var screen := get_viewport_rect().size
	# Entering mode 7: move the ship to the chase distance and turn its screen height
	# into altitude, so it doesn't jump. Back in top-down: turn altitude back into y.
	if mode7.target_mode and not flying:
		flying = true
		alt += mode7.near_y - position.y
		position.y = mode7.near_y
	elif flying and not mode7.target_mode and mode7.blend == 0.0:
		flying = false
		position.y -= alt
		alt = 0.0

	hold_speed = move_toward(hold_speed, hold_slow, 3.0 * delta) if held >= hold_delay else 1.0
	velocity = direction.normalized() * SPEED
	if flying:
		fly_velocity = fly_velocity.move_toward(direction.limit_length() * fly_speed * hold_speed, fly_accel * delta)
		velocity = fly_velocity
		# Limits ease in with the view change, so the ship doesn't jump.
		alt = clampf(alt - velocity.y * delta,
			lerpf(mode7.alt_for_screen_y(screen.y - 24.0), mode7.min_alt, mode7.blend),
			lerpf(mode7.alt_for_screen_y(24.0), mode7.max_alt(), mode7.blend))
		velocity.y = 0.0
	else:
		fly_velocity = Vector2.ZERO
		velocity *= hold_speed
	move_and_slide()
	position.x = clampf(position.x,
		lerpf(24.0, mode7.CENTER_X - mode7.track_half_width, mode7.blend),
		lerpf(screen.x - 24.0, mode7.CENTER_X + mode7.track_half_width, mode7.blend))
	if not flying:
		position.y = clampf(position.y, 24, screen.y - 24)

	shot_cooldown -= delta
	update_fire(delta)

	invuln = max(invuln - delta, 0.0)
	sprite.visible = invuln == 0.0 or int(invuln * 20) % 2 == 0


## Tapping shoots a pair that depends on the bullet type; holding switches to the bullet type's special.
func update_fire(delta: float) -> void:
	if Input.is_action_just_pressed("1"):
		tap_queued = true
	if Input.is_action_pressed("1"):
		held += delta
	else:
		held = 0.0
		burst = 0
	if shot_cooldown > 0.0:
		return
	if held >= hold_delay:
		tap_queued = false
		shoot_special()
	elif tap_queued:
		tap_queued = false
		shot_cooldown = fire_rate
		shoot_tap()


## Star Waspir's focused attacks: yellow = Yellow Ship, blue = Gray Ship, red = Red Ship.
func shoot_special() -> void:
	shoot_sfx.play()
	match bullet_type:
		Bullet.Type.YELLOW: # tight crescent, straight up
			for i in range(-3, 4):
				var shot := spawn_shot(i * 7.0)
				shot.position.y += i * i * 2.0
				shot.damage = yellow_damage
			next_volley(0.08, 6)
		Bullet.Type.BLUE: # rapid pairs in bursts of three
			for side in [-10.0, 10.0]:
				spawn_shot(side).damage = blue_damage
			next_volley(0.064, 3)
		Bullet.Type.RED: # weakly homing pairs that fan out wider with each volley, then start over
			var angle := homing_fan * burst / 4.0
			for side in [-1.0, 1.0]:
				var shot := spawn_shot(side * 10.0)
				shot.velocity = Vector2.UP.rotated(side * angle) * homing_speed
				shot.damage = homing_damage
				shot.homing = homing_pull
				shot.target = null # homing replaces mode 7's aim assist
			burst = (burst + 1) % 5
			shot_cooldown = 0.12
		_: # white is plain: just keeps firing the normal pair
			for side in [-10.0, 10.0]:
				spawn_shot(side)
			shot_cooldown = fire_rate


## Three matching powerups: swap to that ship type.
func change_type(type: Bullet.Type) -> void:
	bullet_type = type
	type_change_sfx.play()
	burst = 0
	Effect.spawn(self, Effect.Kind.SQUARE_RING, Effect.COLORS[type])
	animation_player.stop(true) # true: a plain stop() rewinds the last animation, which moves the ship back to the start of "fly_in"
	animation_player.play("change_type") # palette swap blink


## Waits for the next volley, skipping a beat at the end of each burst.
func next_volley(interval: float, burst_size: int) -> void:
	burst = (burst + 1) % burst_size
	shot_cooldown = interval * (2.0 if burst == 0 else 1.0)


func shoot_tap() -> void:
	shoot_sfx.play()
	for side in [-1.0, 1.0]:
		var shot := spawn_shot(side * 10.0)
		match bullet_type:
			Bullet.Type.RED: # strongly homing
				shot.velocity = Vector2.UP * tap_homing_speed
				shot.homing = tap_homing_pull
				shot.lifetime = tap_homing_lifetime
				shot.target = null # homing replaces mode 7's aim assist
			Bullet.Type.BLUE: # mirrored sine waves that meet in the middle, as if bouncing off each other
				shot.wave_width = side * tap_wave_width
				shot.wave_time = tap_wave_time


func spawn_shot(side: float) -> Bullet:
	var shot: Bullet = shot_scene.instantiate()
	shot.type = bullet_type
	shot.add_to_group("player_bullets")
	shot.alt = alt
	shot.velocity = Vector2.UP * shot_speed
	shot.global_position = global_position + Vector2(side, -20)
	if flying:
		shot.target = find_target()
		shot.target_offset = side
	get_parent().add_child(shot)
	return shot


## The enemy closest to the line of fire, if any is within aim_assist of it.
func find_target() -> Node2D:
	var best: Node2D = null
	var best_distance := aim_assist
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.global_position.y > global_position.y - 30.0:
			continue
		var distance := Vector2(enemy.global_position.x - global_position.x, enemy.alt - alt).length()
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best


func hit() -> void:
	if invuln > 0.0 or dead or leaving:
		return
	invuln = invuln_time
	get_tree().call_group("enemy_bullets", "fizzle")
	hit_taken.emit()
	if not dead: # dying has its own, bigger one
		Effect.spawn(self, Effect.Kind.EXPLOSION)


## Stage clear: take control away and fly up off the top of the screen.
func fly_away() -> void:
	leaving = true
	invuln = 0.0
	sprite.visible = true
	sprite.rotation = 0.0
	if mode7.current_mode == false:
		sprite.frame = 1


func fly_up(delta: float) -> void:
	leave_speed = min(leave_speed + 600.0 * delta, 700.0) # ease in, then zoom
	position.y -= leave_speed * delta
	if position.y < -60.0:
		hide()
		set_physics_process(false)


## New stage: back to the starting spot in top-down, keeping the ship type.
func reset() -> void:
	leaving = false
	leave_speed = 0.0
	flying = false
	fly_velocity = Vector2.ZERO
	alt = 0.0
	tilt = 0.0
	invuln = 0.0
	held = 0.0
	burst = 0
	tap_queued = false
	locked = false
	sprite.frame = 1
	sprite.rotation = 0.0
	position = home
	show()
	set_physics_process(true)


## Stage intro: swoop in from below the screen, a little past home, then settle. Can be awaited.
func fly_in() -> void:
	entering = true
	animation_player.play("fly_in")
	animation_player.advance(0.0)
	await animation_player.animation_finished
	entering = false


func die() -> void:
	dead = true
	Effect.die(self, Effect.Kind.BIG_EXPLOSION)
	hide()
	set_physics_process(false)


func _on_game_mode_changed(mode: Variant) -> void:
	if mode == true:
		sprite.frame = 11
	else: sprite.frame = 1
	locked = false


func _on_game_mode_changing() -> void:
	locked = true
	sprite.frame = 10
