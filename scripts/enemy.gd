extends Area2D
## Base enemy. Pick a movement and fire pattern in the inspector;
## variants are inherited scenes (enemy_white.tscn, enemy_purple.tscn, boss.tscn).

signal died

enum Move { STRAIGHT, SINE, HOVER, DIVE }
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
@export_group("Movement")
@export var move := Move.SINE
@export var speed := 90.0
@export var sine_width := 80.0 ## SINE: sideways sway. HOVER: sweep distance.
@export var hover_y := 90.0 ## HOVER/DIVE: height it stops at.
@export var aim_time := 0.8 ## DIVE: seconds spent aiming before launching.
@export var dive_speed := 450.0 ## DIVE: launch speed.
@export var rotation_step := PI / 16 ## Sprite rotation snap. PSX GPU can rotate freely (0); PI / 8 = strict SNES-style frames.
@export_group("Firing")
@export var fire := Fire.AIMED
@export var bullet_scene: PackedScene = preload("res://scenes/enemy_bullet.tscn")
@export var bullet_type := Bullet.Type.BLUE ## Colour of its shots; decides what the player's shots combine into.
@export var fire_rate := 1.5 ## Seconds between volleys.
@export var bullet_speed := 180.0
@export var bullet_count := 1 ## AIMED/SPREAD: shots per volley. RING/SPIRAL: arms.
@export var spread := 0.2 ## AIMED/SPREAD: radians between shots.

var t := randf() * TAU
var fire_timer := 0.0
var start_x := 0.0
var dive_timer := 0.0
var dive_velocity := Vector2.ZERO
var alt := 0.0 ## Mode 7 altitude (see game.gd); set by the wave runner.
var aim_angle := 0.0 ## DIVE: smooth facing; the sprite shows it snapped by rotation_step.

@onready var sprite: Sprite2D = $Sprite2D
@onready var game := get_tree().get_first_node_in_group("game")


func _ready() -> void:
	start_x = position.x
	fire_timer = randf_range(0.5, 1.0) * max(fire_rate, 0.5)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	var mode7: bool = view == View.MODE7 and game != null
	if mode7:
		delta *= game.track_speed # braking
	t += delta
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

	if not get_viewport_rect().grow(60).has_point(position) and position.y > 0.0:
		queue_free() # flew off screen
		return
	if mode7:
		if game.is_past_camera(position.y):
			queue_free() # flew past the ship
			return
		# Heights can line up after the first touch, so keep checking.
		for body in get_overlapping_bodies():
			_on_body_entered(body)
		if position.y > game.near_y * 0.6:
			return # too close for a fair shot

	fire_timer -= delta
	if fire != Fire.NONE and fire_timer <= 0.0 and position.y > 0.0:
		fire_timer = fire_rate
		shoot()


## Fly in, stop, turn to face the player, then launch at them.
func dive(delta: float) -> void:
	if dive_velocity != Vector2.ZERO:
		position += dive_velocity * delta
		return
	if position.y < hover_y:
		position.y = move_toward(position.y, hover_y, speed * delta)
		return
	var player := get_player()
	if player:
		var aim := global_position.angle_to_point(player.global_position)
		aim_angle = lerp_angle(aim_angle, aim - PI / 2, 10 * delta) # sprite faces down
		sprite.rotation = snappedf(aim_angle, rotation_step)
	dive_timer += delta
	if dive_timer >= aim_time:
		dive_velocity = Vector2.DOWN.rotated(sprite.rotation) * dive_speed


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


## target: also climb/dive to reach its altitude by the time the shot gets there (mode 7).
func spawn_bullet(angle: float, target: Node2D = null) -> void:
	var b: Bullet = bullet_scene.instantiate()
	b.type = bullet_type
	b.global_position = global_position
	b.velocity = Vector2.from_angle(angle) * bullet_speed
	b.alt = alt
	if target and target.get("alt") != null:
		var travel_time := global_position.distance_to(target.global_position) / bullet_speed
		b.alt_velocity = (target.alt - alt) / maxf(travel_time, 0.1)
	get_tree().current_scene.add_child(b)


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
		if is_boss:
			get_tree().call_group("game", "boss_defeated")
		else:
			get_tree().call_group("game", "enemy_killed")
		queue_free()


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
