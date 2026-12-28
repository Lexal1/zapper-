class_name Enemy
extends Area2D
## Base enemy: health, drops, ramming, firing and flying off screen.
## Each enemy has its own script that extends this one and overrides move() for how it flies
## and fire_volley() for how it shoots, plus a scene inherited from enemy.tscn.

signal died

enum View { TOP_DOWN, MODE7 }

const FLASH_TIME := 0.05 ## Seconds a hit turns the sprite white, and the least it stays normal in between.
const EDGE := 40.0 ## Enemies that chase the player keep this far from the screen edges.

@export var view := View.TOP_DOWN ## Which view this enemy belongs to. Waves only spawn enemies of their own view.
@export var hp := 6.0
@export var points := 100
@export var group_bonus := 2500 ## Extra points for shooting down its whole group, if the group has its bonus switched on in the wave builder.
@export var outline := Bullet.Outline.NONE ## Bullet types effective against this outline do extra damage. Also the colour of powerup it drops, unless the player needs another to finish three of a kind.
@export var rams_player := false ## Hurts the player on contact, destroying itself.
@export var follows_route := false ## Flies the route drawn for its group in the wave builder.
@export var is_boss := false ## Killing it ends the stage (music stops, explosion, stage clear).
@export_range(0.0, 1.0) var drop_chance := 0.25 ## Chance to drop a powerup when shot down. Its outline decides which (see drop_powerup).
@export var powerup_scene: PackedScene = preload("res://scenes/powerup.tscn")

@export_group("Movement")
@export var speed := 90.0
@export var stay_time := 0.0 ## Seconds before it gives up and leaves. 0 = never.
@export var rotation_step := PI / 16 ## Sprite rotation snap. PSX GPU can rotate freely (0); PI / 8 = strict SNES-style frames.
@export_group("Firing")
@export var bullet_scene: PackedScene = preload("res://scenes/enemy_bullet.tscn")
@export var bullet_type := Bullet.Type.BLUE ## Colour of its shots; decides what the player's shots combine into.
@export var fire_rate := 1.5 ## Seconds between volleys. 0 = never fires on its own.
@export var can_revenge := true ## Off = never fires a revenge bullet when shot down, whatever the wave's revenge_chance.
@export var bullet_speed := 180.0
@export var bullet_count := 1 ## Shots per volley.
@export var spread := 0.2 ## Radians between shots.

var fire_timer := 0.0
var route := PackedVector2Array() ## Line to fly along, in screen pixels; set by the wave runner. Only for follows_route.
var start_x := 0.0
var age := 0.0
var alt := 0.0 ## Mode 7 altitude (see mode7.gd); set by the wave runner.
var revenge_chance := 0.0 ## Chance to fire a white bullet at the player when shot down; set by the wave runner.
var group_kill := 0 ## Which kill of its bonus group this was, counting from 1; set by the wave runner. 0 = no bonus group.
var flash := 0.0 ## Seconds of white left. Runs on below 0 to space flashes out.
var aim_angle := 0.0 ## Smooth facing; the sprite shows it snapped by rotation_step.

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	start_x = position.x
	fire_timer = randf_range(0.5, 1.0) * max(fire_rate, 0.5)
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	flash -= delta
	if flash <= 0.0 and sprite.material != null:
		sprite.material = null


func _physics_process(delta: float) -> void:
	age += delta
	if stay_time > 0.0 and age > stay_time:
		leave(delta)
		return
	move(delta)
	if is_queued_for_deletion():
		return
	if is_gone():
		queue_free()
		return

	fire_timer -= delta
	if fire_rate > 0.0 and fire_timer <= 0.0 and position.y > 0.0 and not too_close():
		fire_timer = fire_rate
		shoot()


## Override: one physics frame of movement. Drifts straight down by default.
func move(delta: float) -> void:
	position.y += speed * delta


## Override: true once it has flown off screen for good.
func is_gone() -> bool:
	return not get_viewport_rect().grow(60).has_point(position) and position.y > 0.0


## Override: the bullets of one volley. Aims at the player by default.
func fire_volley() -> void:
	var player := get_player()
	if player:
		fan(global_position.angle_to_point(player.global_position), player)


## Override: true when it's too near the player for a fair shot.
func too_close() -> bool:
	return false


func shoot() -> void:
	get_tree().call_group("game", "enemy_shot")
	fire_volley()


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


## Which way the middle of the screen is: 1 = right, -1 = left.
func side_to_middle() -> float:
	return 1.0 if position.x < get_viewport_rect().size.x / 2.0 else -1.0


func get_player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D


func damage(amount: float, type: Bullet.Type) -> void:
	if hp <= 0:
		return # already dying this frame
	hp -= Bullet.damage_against(type, amount, outline)
	if hp > 0 and flash <= -FLASH_TIME: # rapid fire makes it flicker instead of staying white
		flash = FLASH_TIME
		sprite.material = Effect.white_material()
	if hp <= 0:
		sprite.material = null
		death_effect()
		get_tree().call_group("game", "add_score", points)
		died.emit()
		if randf() < drop_chance:
			drop_powerup()
		if can_revenge and randf() < revenge_chance:
			revenge()
		if is_boss:
			get_tree().call_group("game", "boss_defeated")
		else:
			get_tree().call_group("game", "enemy_killed", group_kill)
		queue_free()


## Override: what it looks like when shot down (or when it rams the player).
func death_effect() -> void:
	Effect.die(self)


## One last white bullet, aimed at the player.
func revenge() -> void:
	var player := get_player()
	if player == null or too_close():
		return
	var b := make_bullet(global_position.angle_to_point(player.global_position), player)
	b.type = Bullet.Type.WHITE
	get_tree().current_scene.add_child.call_deferred(b) # deferred: we're inside a physics callback


## Override: which powerup it drops, if any. No outline = no drop. Otherwise it's the third of a kind
## if the player holds a matching pair, or else the colour of its outline.
func drop_powerup() -> void:
	if outline == Bullet.Outline.NONE:
		return
	var held := held_powerups()
	if held.size() == 2 and held[0] == held[1]:
		spawn_powerup(held[0])
	else:
		spawn_powerup(Bullet.Type[Bullet.Outline.find_key(outline)]) # same colour names in both enums


## What the player has collected towards the current set.
func held_powerups() -> Array[Bullet.Type]:
	return get_tree().get_first_node_in_group("powerup_slots").powerups


func spawn_powerup(type: Bullet.Type) -> void:
	var powerup: Powerup = powerup_scene.instantiate()
	powerup.type = type
	powerup.position = position
	powerup.alt = alt
	get_parent().add_child.call_deferred(powerup) # deferred: we're inside a physics callback


func _on_body_entered(body: Node) -> void: # rammed the player
	if is_queued_for_deletion():
		return
	if rams_player and body.has_method("hit") and Bullet.same_height(self, body):
		body.hit()
		death_effect()
		queue_free()
