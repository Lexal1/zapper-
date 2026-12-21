extends CharacterBody2D

const SPEED = 200.0
const ROTATION_SPEED = 1.0 # Adjust for smoother/faster rotation

@export var double_tap_delay := 250
@export var shot_scene: PackedScene = preload("res://scenes/player_bullet.tscn")
@export var bullet_type := Bullet.Type.YELLOW
@export var shot_speed := 700.0
@export var fire_rate := 0.25
@export var invuln_time := 2.0
@export var rotation_step := PI / 16 ## Sprite rotation snap. PSX GPU can rotate freely (0); PI / 8 = strict SNES-style frames.
@export var roll_time := 0.3 ## How long the dash barrel roll lasts.
@export var roll_distance := 60.0 ## Extra sideways pixels a dash roll carries you, on top of normal movement.
@export var bank_angle := deg_to_rad(30) ## Mode 7: how far the ship banks when strafing.

signal hit_taken

@onready var dash_timer: Timer = $DashTimer
@onready var dash_cooldown: Timer = $DashTimer/DashCooldown
@onready var sprite: Sprite2D = $Sprite2D

var last_tap_time := 0
var current_rotation_velocity: float = 0.0
var last_dash_key := false ## false = left, true = right
var locked := false
var shot_cooldown := 0.0
var invuln := 0.0
var dead := false
var leaving := false ## Stage clear: flies up off screen, no control.
var leave_speed := 0.0
var tilt := 0.0 ## Smooth bank angle; the sprite shows it snapped to fixed steps.
var roll := 0.0 ## Time left in the current dash roll.
var roll_dir := 1.0 ## 1 = rolling right, -1 = rolling left.
var alt := 0.0 ## Mode 7 altitude. Up/down changes this instead of y, so the ship can fly anywhere on screen.
var flying := false ## True while up/down drives altitude (mode 7 and its transitions).

## Frames of a roll to the right: bank right, underside, bank left. Reversed for left.
const ROLL_FRAMES := [2, 3, 0]

func _physics_process(delta: float) -> void:
	if leaving:
		fly_up(delta)
		return
	var direction := Vector2.ZERO
	direction.x = Input.get_axis("left", "right")
	direction.y = Input.get_axis("up", "down")

	if locked == false:
		if Input.is_action_just_pressed("left"):
			try_dash(false)
			last_dash_key = false

		if Input.is_action_just_pressed("right"):
			try_dash(true)
			last_dash_key = true

		roll = max(roll - delta, 0.0)
		var roll_progress := 1.0 - roll / roll_time
		var roll_eased := (1.0 - cos(roll_progress * PI)) * 0.5 ## Sine ease-in-out of the roll.
		if get_parent().current_mode == false:
			tilt = lerp_angle(tilt, 0, ROTATION_SPEED * delta * 4)
			if roll > 0.0:
				var i := mini(int(roll_eased * ROLL_FRAMES.size()), ROLL_FRAMES.size() - 1)
				if roll_dir < 0.0:
					i = ROLL_FRAMES.size() - 1 - i
				sprite.frame = ROLL_FRAMES[i]
			else:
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
		var spin := 0.0
		if roll > 0.0 and get_parent().current_mode == true:
			spin = roll_eased * TAU * roll_dir
		sprite.rotation = snappedf(tilt + spin, rotation_step)

	var game := get_parent()
	var screen := get_viewport_rect().size
	# Entering mode 7: move the ship to the chase distance and turn its screen height
	# into altitude, so it doesn't jump. Back in top-down: turn altitude back into y.
	if game.mode7_target and not flying:
		flying = true
		alt += game.near_y - position.y
		position.y = game.near_y
	elif flying and not game.mode7_target and game.mode7_blend == 0.0:
		flying = false
		position.y -= alt
		alt = 0.0

	velocity = direction.normalized() * SPEED
	if flying:
		alt = clampf(alt - velocity.y * delta, game.alt_for_screen_y(screen.y - 24.0), game.alt_for_screen_y(24.0))
		velocity.y = 0.0
	if roll > 0.0:
		# Sine ease-in-out: speeds up, peaks mid-roll, glides back to normal speed.
		# This is the derivative of roll_distance * roll_eased, so the roll covers exactly roll_distance.
		var t := 1.0 - roll / roll_time
		velocity.x += roll_dir * roll_distance * PI * 0.5 * sin(t * PI) / roll_time
	move_and_slide()
	position.x = clampf(position.x, 24, screen.x - 24)
	if not flying:
		position.y = clampf(position.y, 24, screen.y - 24)

	shot_cooldown -= delta
	if Input.is_action_pressed("1") and shot_cooldown <= 0.0:
		shot_cooldown = fire_rate
		for side in [-10, 10]:
			var shot: Bullet = shot_scene.instantiate()
			shot.type = bullet_type
			shot.add_to_group("player_bullets")
			shot.alt = alt
			shot.velocity = Vector2.UP * shot_speed
			shot.global_position = global_position + Vector2(side, -20)
			get_parent().add_child(shot)

	invuln = max(invuln - delta, 0.0)
	sprite.visible = invuln == 0.0 or int(invuln * 20) % 2 == 0


func hit() -> void:
	if invuln > 0.0 or roll > 0.0 or dead or leaving:
		return
	invuln = invuln_time
	get_tree().call_group("enemy_bullets", "queue_free")
	hit_taken.emit()


## Stage clear: take control away and fly up off the top of the screen.
func fly_away() -> void:
	leaving = true
	roll = 0.0
	invuln = 0.0
	sprite.visible = true
	sprite.rotation = 0.0
	if get_parent().current_mode == false:
		sprite.frame = 1


func fly_up(delta: float) -> void:
	leave_speed = min(leave_speed + 600.0 * delta, 700.0) # ease in, then zoom
	position.y -= leave_speed * delta
	if position.y < -60.0:
		hide()
		set_physics_process(false)


func die() -> void:
	dead = true
	hide()
	set_physics_process(false)


func try_dash(right := false) -> void:
	var current_time := Time.get_ticks_msec()
	var last_key = right
	if current_time - last_tap_time < double_tap_delay and last_dash_key == last_key:
		roll = roll_time
		roll_dir = 1.0 if right else -1.0
		last_tap_time = 0
	else:
		last_tap_time = current_time


func _on_dash_timer_timeout() -> void:
	pass


func _on_game_mode_changed(mode: Variant) -> void:
	if mode == true:
		sprite.frame = 11
	else: sprite.frame = 1
	locked = false


func _on_game_mode_changing() -> void:
	locked = true
	roll = 0.0
	sprite.frame = 10
