extends Area2D
## Base enemy. Pick a movement and fire pattern in the inspector;
## variants are inherited scenes (enemy_blue.tscn, enemy_red.tscn, enemy_purple.tscn, boss.tscn...).

signal died

enum Move { STRAIGHT, SINE, HOVER, DIVE, STRAFE, DART }
enum Dive { ENTER, WAIT, PEEL, SWOOP } ## Stages of the DIVE movement.
enum Fire { NONE, AIMED, RING, SPIRAL, SPREAD }
enum View { TOP_DOWN, MODE7 }

@export var view := View.TOP_DOWN ## Which view this enemy belongs to. Waves only spawn enemies of their own view.
@export var hp := 6.0
@export var points := 100
@export var outline := Bullet.Outline.NONE ## Bullet types effective against this outline do extra damage. Also the colour of powerup it drops.
@export var rams_player := false ## Hurts the player on contact, destroying itself.
@export var is_boss := false ## Killing it ends the stage (music stops, explosion, stage clear).
@export_range(0.0, 1.0) var drop_chance := 0.25 ## Chance to drop a powerup matching its outline when shot down. No outline = no drop.
@export var powerup_scene: PackedScene = preload("res://scenes/powerup.tscn")
const EDGE := 40.0 ## STRAFE/DART: keep this far from the screen edges.
const DIVE_MAX_ANGLE := deg_to_rad(65) ## Steepest sideways angle of a dive, so it always leaves by the bottom.
const DIVE_COMMIT := 90.0 ## Divers stop steering this far above the player, so late dodges work.
const DART_PERSONAL_SPACE := 140.0 ## Darters never pick a spot this close to the player.

@export_group("Movement")
@export var move := Move.SINE
@export var speed := 90.0
@export var sine_width := 80.0 ## SINE/DIVE: sideways sway. HOVER: sweep distance. STRAFE: how far past the player it goes each pass.
@export var hover_y := 90.0 ## HOVER/STRAFE: height it stops at. DIVE: height of its formation spot. DART: first stop.
@export var aim_time := 0.8 ## DIVE: shortest wait in formation. DART: seconds spent aiming before each shot.
@export var dive_speed := 330.0 ## DIVE: top speed of the swoop.
@export var dive_turn := 1.8 ## DIVE: how sharply it curves toward the player, in radians per second.
@export var dives := 3 ## DIVE: attacks before it flies off for good.
@export var stay_time := 16.0 ## STRAFE/DART: seconds before it gives up and leaves. 0 = never.
@export var rotation_step := PI / 16 ## Sprite rotation snap. PSX GPU can rotate freely (0); PI / 8 = strict SNES-style frames.
@export_group("Firing")
@export var fire := Fire.AIMED
@export var bullet_scene: PackedScene = preload("res://scenes/enemy_bullet.tscn")
@export var bullet_type := Bullet.Type.BLUE ## Colour of its shots; decides what the player's shots combine into.
@export var fire_rate := 1.5 ## Seconds between volleys.
@export var can_revenge := true ## Off = never fires a revenge bullet when shot down, whatever the wave's revenge_chance.
@export var bullet_speed := 180.0
@export var bullet_count := 1 ## AIMED/SPREAD: shots per volley. RING/SPIRAL: arms.
@export var spread := 0.2 ## AIMED/SPREAD: radians between shots.

var t := randf() * TAU
var fire_timer := 0.0
var start_x := 0.0
var age := 0.0
var side := 1.0 ## DIVE: which way it loops. STRAFE: which way it's heading.
var dive_stage := Dive.ENTER
var heading := PI / 2 ## DIVE: direction of flight.
var turned := 0.0 ## DIVE: radians flown of the current loop.
var move_timer := 0.0 ## DIVE/DART: seconds left of the current wait.
var flight_speed := 0.0 ## DIVE: current speed. STRAFE: current sideways velocity.
var dart_target := Vector2.ZERO
var darts_left := 0
var alt := 0.0 ## Mode 7 altitude (see mode7.gd); set by the wave runner.
var revenge_chance := 0.0 ## Chance to fire a white bullet at the player when shot down; set by the wave runner.
var aim_angle := 0.0 ## Smooth facing; the sprite shows it snapped by rotation_step.

@onready var sprite: Sprite2D = $Sprite2D
@onready var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")


func _ready() -> void:
	start_x = position.x
	fire_timer = randf_range(0.5, 1.0) * max(fire_rate, 0.5)
	body_entered.connect(_on_body_entered)
	side = 1.0 if start_x < get_viewport_rect().size.x / 2.0 else -1.0 # toward the middle
	match move:
		Move.STRAFE: # vary these a little, so groups don't stack up
			hover_y += randf_range(-30.0, 30.0)
			sine_width *= randf_range(0.7, 1.2)
		Move.DART:
			dart_target = Vector2(clampf(start_x, EDGE, get_viewport_rect().size.x - EDGE), hover_y)
			darts_left = randi_range(2, 4)


func _physics_process(delta: float) -> void:
	var in_mode7: bool = view == View.MODE7 and mode7 != null
	t += delta
	age += delta
	if move in [Move.STRAFE, Move.DART] and stay_time > 0.0 and age > stay_time:
		leave(delta)
		return
	match move:
		Move.STRAIGHT:
			position.y += speed * delta
		Move.SINE:
			position.y += speed * delta
			position.x = start_x + sin(t * 2.0) * sine_width
		Move.HOVER:
			position.y = move_toward(position.y, hover_y, speed * delta)
			position.x = start_x + sin(t * 0.7) * sine_width
		Move.DIVE:
			dive(delta)
		Move.STRAFE:
			strafe(delta)
		Move.DART:
			dart(delta)

	if not get_viewport_rect().grow(60).has_point(position) and position.y > 0.0:
		queue_free() # flew off screen
		return
	if in_mode7:
		if mode7.is_past_camera(position.y):
			queue_free() # flew past the ship
			return
		# Heights can line up after the first touch, so keep checking.
		for body in get_overlapping_bodies():
			_on_body_entered(body)
		if too_close():
			return

	fire_timer -= delta
	if move != Move.DART and fire != Fire.NONE and fire_timer <= 0.0 and position.y > 0.0:
		fire_timer = fire_rate
		shoot()


## Gaplus-style: loop into formation, sway there, then peel off and swoop at the player.
## Leaves by the bottom and comes back in from the top until it's out of dives.
func dive(delta: float) -> void:
	# Everyone sways to the same clock, so the formation moves as one.
	var clock := float(Engine.get_physics_frames()) / Engine.physics_ticks_per_second
	var slot := Vector2(start_x + sin(clock * 1.5) * sine_width, hover_y)
	match dive_stage:
		Dive.ENTER: # straight down to the slot's height, then one full loop
			if position.y < hover_y and turned == 0.0:
				position.y += speed * delta
				face(PI / 2)
				return
			if loop(speed, delta) >= TAU:
				dive_stage = Dive.WAIT
				move_timer = aim_time + randf() * 1.5
		Dive.WAIT:
			position = position.move_toward(slot, speed * delta)
			face(PI / 2, delta)
			move_timer -= delta
			if move_timer <= 0.0 and get_player():
				dive_stage = Dive.PEEL
				heading = -PI / 2
				turned = 0.0
				flight_speed = speed
				# Swing out away from the player, so the dive comes in on a wide curve.
				side = -1.0 if get_player().position.x > position.x else 1.0
		Dive.PEEL: # up and over; this is the player's warning
			loop(flight_speed, delta)
			if turned >= PI / 2 and absf(angle_difference(heading, dive_aim())) < 0.15 or turned >= TAU:
				dive_stage = Dive.SWOOP
				heading = dive_aim()
		Dive.SWOOP:
			flight_speed = move_toward(flight_speed, dive_speed, 300.0 * delta)
			var player := get_player()
			if player and position.y < player.position.y - DIVE_COMMIT:
				heading = rotate_toward(heading, dive_aim(), dive_turn * delta)
			position += Vector2.from_angle(heading) * flight_speed * delta
			face(heading)
			if not get_viewport_rect().grow(EDGE).has_point(position):
				dives -= 1
				if dives <= 0:
					queue_free()
					return
				position = Vector2(slot.x, -30.0)
				dive_stage = Dive.WAIT
				move_timer = aim_time + randf() * 1.5 + (hover_y + 30.0) / speed # plus the flight back


## Flies along a circle toward `side`. Returns how far around it has gone.
func loop(loop_speed: float, delta: float) -> float:
	const TURN_RATE := 5.5 # radians per second
	turned += TURN_RATE * delta
	heading += side * TURN_RATE * delta
	position += Vector2.from_angle(heading) * loop_speed * delta
	face(heading)
	return turned


## Direction to the player, limited to mostly downward.
func dive_aim() -> float:
	var player := get_player()
	if player == null:
		return PI / 2
	var off := angle_difference(PI / 2, position.angle_to_point(player.position))
	return PI / 2 + clampf(off, -DIVE_MAX_ANGLE, DIVE_MAX_ANGLE)


## Sweeps back and forth over the player, always facing them. The normal fire timer does the shooting.
func strafe(delta: float) -> void:
	position.y = move_toward(position.y, hover_y, speed * delta)
	var player := get_player()
	if player == null:
		return
	var right := get_viewport_rect().size.x - EDGE
	var goal := clampf(player.position.x + side * sine_width, EDGE, right)
	if (goal - position.x) * side <= 0.0:
		side = -side # pass done, come back
	flight_speed = move_toward(flight_speed, side * speed, speed * 3.0 * delta)
	position.x = clampf(position.x + flight_speed * delta, EDGE * 0.6, right + EDGE * 0.4)
	face(position.angle_to_point(player.position), delta)


## Zips between random spots, then stops, turns to the player and fires once.
func dart(delta: float) -> void:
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
		if fire != Fire.NONE:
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
		if player and player.position.distance_to(spot) < DART_PERSONAL_SPACE:
			continue
		dart_target = spot
		return


## Gives up and flies off the top.
func leave(delta: float) -> void:
	position.y -= speed * delta
	face(PI / 2, delta)
	if position.y < -EDGE:
		queue_free()


## Points the sprite (drawn facing down) along an angle. With a delta it turns smoothly.
func face(angle: float, delta := INF) -> void:
	aim_angle = lerp_angle(aim_angle, angle - PI / 2, minf(10.0 * delta, 1.0))
	sprite.rotation = snappedf(aim_angle, rotation_step)


## Mode 7: too near the ship for a fair shot.
func too_close() -> bool:
	return view == View.MODE7 and mode7 != null and position.y > mode7.near_y * 0.6


func shoot() -> void:
	get_tree().call_group("game", "enemy_shot")
	match fire:
		Fire.AIMED:
			var player := get_player()
			if player:
				fan(global_position.angle_to_point(player.global_position), player)
		Fire.SPREAD:
			fan(PI / 2) # straight down
		Fire.RING:
			for i in bullet_count:
				spawn_bullet(t + i * TAU / bullet_count)
		Fire.SPIRAL:
			for i in bullet_count:
				spawn_bullet(t * 2.5 + i * TAU / bullet_count)


func fan(center: float, target: Node2D = null) -> void:
	for i in bullet_count:
		spawn_bullet(center + (i - (bullet_count - 1) / 2.0) * spread, target)


func spawn_bullet(angle: float, target: Node2D = null) -> void:
	get_tree().current_scene.add_child(make_bullet(angle, target))


## target: also climb/dive to reach its altitude by the time the shot gets there (mode 7).
func make_bullet(angle: float, target: Node2D = null) -> Bullet:
	var b: Bullet = bullet_scene.instantiate()
	b.type = bullet_type
	b.global_position = global_position
	b.velocity = Vector2.from_angle(angle) * bullet_speed
	b.alt = alt
	if target and target.get("alt") != null:
		var travel_time := global_position.distance_to(target.global_position) / bullet_speed
		b.alt_velocity = (target.alt - alt) / maxf(travel_time, 0.1)
	return b


func get_player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D


func damage(amount: float, type: Bullet.Type) -> void:
	if hp <= 0:
		return # already dying this frame
	hp -= Bullet.damage_against(type, amount, outline)
	modulate = Color(3, 3, 3)
	create_tween().tween_property(self, "modulate", Color.WHITE, 0.1)
	if hp <= 0:
		get_tree().call_group("game", "add_score", points)
		died.emit()
		if outline != Bullet.Outline.NONE and randf() < drop_chance:
			drop_powerup()
		if can_revenge and randf() < revenge_chance:
			revenge()
		if is_boss:
			get_tree().call_group("game", "boss_defeated")
		else:
			get_tree().call_group("game", "enemy_killed")
		queue_free()


## One last white bullet, aimed at the player.
func revenge() -> void:
	var player := get_player()
	if player == null or too_close():
		return
	var b := make_bullet(global_position.angle_to_point(player.global_position), player)
	b.type = Bullet.Type.WHITE
	get_tree().current_scene.add_child.call_deferred(b) # deferred: we're inside a physics callback


func drop_powerup() -> void:
	var powerup: Powerup = powerup_scene.instantiate()
	powerup.type = Bullet.Type[Bullet.Outline.find_key(outline)] # same colour names in both enums
	powerup.position = position
	powerup.alt = alt
	get_parent().add_child.call_deferred(powerup) # deferred: we're inside a physics callback


func _on_body_entered(body: Node) -> void: # rammed the player
	if is_queued_for_deletion():
		return
	if rams_player and body.has_method("hit") and Bullet.same_height(self, body):
		body.hit()
		queue_free()
