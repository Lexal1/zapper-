class_name Bullet
extends Area2D
## Any bullet, friendly or hostile. Its collision mask decides who it can hit:
## player_bullet.tscn hits enemies, enemy_bullet.tscn hits the player.

## Order matches the bullet part of the sprite sheet: basic colours down the left, then mixed, then white.
## White is plain: it never combines, isn't swallowed by green, and has no strengths.
enum Type { RED, BLUE, YELLOW, GREEN, PURPLE, ORANGE, WHITE }
enum Outline { NONE, RED, BLUE, YELLOW } ## An enemy's outline colour, used for weaknesses.

## Which outlines each bullet type is effective against. Mixed colours get both of their parents'.
const EFFECTIVE := {
	Type.YELLOW: [Outline.BLUE],
	Type.BLUE: [Outline.RED],
	Type.RED: [Outline.YELLOW],
	Type.GREEN: [Outline.RED, Outline.BLUE],
	Type.PURPLE: [Outline.RED, Outline.YELLOW],
	Type.ORANGE: [Outline.BLUE, Outline.YELLOW],
}
const EFFECTIVE_MULTIPLIER := 3

## What a player bullet (first key) turns into when it touches an enemy bullet (second key).
const MIXES := {
	Type.RED: { Type.BLUE: Type.PURPLE, Type.YELLOW: Type.ORANGE },
	Type.BLUE: { Type.RED: Type.PURPLE, Type.YELLOW: Type.GREEN },
	Type.YELLOW: { Type.RED: Type.ORANGE, Type.BLUE: Type.GREEN },
}
const MIX_RADIUS := 14.0 ## Bullets this close combine. Generous, so shots don't slip past each other.
const MIX_DAMAGE := 1.0
const FLASH_TIME := 1.0 ## Seconds a bullet blinks white after combining.
const FLASH_RATE := 20.0 ## Switches between white and its colour per second.

const PURPLE_SPEED := 420.0
const PURPLE_BOUNCES := 3 ## Ricochets before it can leave the screen.

const GREEN_SPEED := 150.0
const GREEN_TURN_TIME := 0.7 ## Seconds between picking new random directions.
const GREEN_TURN_RATE := 5.0 ## Radians per second it can turn, so it swerves instead of snapping.
const GREEN_LIFETIME := 7.0 ## Seconds, in case it never wanders off screen.
const GREEN_MAX_EATEN := 8 ## Enemy bullets it can swallow.
const GREEN_BITES_PER_SIZE := 2 ## Bullets swallowed per growth step.

const ORANGE_SHARDS := 8
const ORANGE_SPEED := 200.0
const ORANGE_LIFETIME := 2.0 ## Seconds. Keeps the blast local, so it's only risky up close.

@export var type := Type.BLUE:
	set(value):
		type = value
		if is_node_ready():
			update_frame()
@export var damage := 1.0
@export var spin_speed := 12.0 ## Radians per second.
@export var anim_fps := 12.0

@export var steer_speed := 220.0 ## How fast it curves toward its target.
@export var homing := 0.0 ## Pull toward the nearest enemy, in pixels per second squared. 0 = flies straight.
@export var pierce := false ## Keeps going after a hit.

var velocity := Vector2.ZERO
var alt := 0.0 ## Mode 7 altitude (see mode7.gd). Only things at about the same height can hit.
var alt_velocity := 0.0
var target: Node2D = null ## Mode 7 aim assist: enemy this shot curves toward.
var target_offset := 0.0 ## Aims this far to the side of the target, so volleys keep their shape.
var wave_width := 0.0 ## Swings this far sideways and back in a sine wave. Negative = to the left, 0 = flies straight.
var wave_time := 0.25 ## Seconds per swing out and back.
var already_hit: Array[Node] = []
var t := 0.0
var flash := 0.0 ## Seconds of white blinking left.
var bounces := 0 ## Ricochets left.
var wander_angle := 0.0 ## Green: direction it's turning toward.
var wander_timer := 0.0
var eaten := 0 ## Green: enemy bullets swallowed so far.
var lifetime := INF ## Seconds until it fizzles out.
var spin := 0.0 ## Unsnapped spin angle; the sprite shows it rounded to 90°.

@onready var sprite: Sprite2D = $Sprite2D
@onready var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")


## True when a and b are close enough in mode 7 altitude to touch
## (their collision radii, as the circles already overlap on the ground).
static func same_height(a: Node2D, b: Node2D) -> bool:
	return absf(_alt(a) - _alt(b)) <= _reach(a) + _reach(b)


static func _alt(n: Node2D) -> float:
	var alt = n.get("alt")
	return alt if alt != null else 0.0


static func _reach(n: Node2D) -> float:
	for child in n.get_children():
		if child is CollisionShape2D and child.shape is CircleShape2D:
			return child.shape.radius * absf(child.global_scale.y)
	return 8.0


static func damage_against(bullet_type: Type, base: float, outline: Outline) -> float:
	if outline in EFFECTIVE.get(bullet_type, []):
		return base * EFFECTIVE_MULTIPLIER
	return base


func _ready() -> void:
	area_entered.connect(try_hit)
	body_entered.connect(try_hit)
	update_frame()


func _physics_process(delta: float) -> void:
	var in_mode7: bool = mode7 != null and mode7.target_mode
	if homing > 0.0:
		home_in(delta)
	if type == Type.GREEN:
		wander(delta)
	position += velocity * delta
	if wave_width != 0.0:
		var sway := wave_offset(t + delta) - wave_offset(t)
		position.x += sway
		target_offset += sway # so aim assist doesn't flatten the wave
	if is_instance_valid(target) and target.position.y < position.y:
		position.x = move_toward(position.x, target.position.x + target_offset, steer_speed * delta)
		alt = move_toward(alt, target.alt, steer_speed * delta)
	alt += alt_velocity * delta
	if bounces > 0:
		ricochet(in_mode7)
	t += delta
	flash = maxf(flash - delta, 0.0)
	spin += spin_speed * delta
	sprite.rotation = floorf(spin / (PI / 2)) * (PI / 2) # snap to 90° steps
	update_frame()
	if t >= lifetime or not get_viewport_rect().grow(20).has_point(position) or (in_mode7 and mode7.is_past_camera(position.y)):
		queue_free()
		return
	if is_in_group("player_bullets"):
		touch_enemy_bullets()
		if is_queued_for_deletion():
			return
	if in_mode7:
		# Heights can line up after the first touch, so keep checking.
		for area in get_overlapping_areas():
			try_hit(area)
		for body in get_overlapping_bodies():
			try_hit(body)


## Sideways distance from the starting line, `time` seconds after being fired.
func wave_offset(time: float) -> float:
	return wave_width * (1.0 - cos(time * TAU / wave_time)) / 2.0


## Bends the path toward the nearest enemy without changing speed. A weak pull
## overshoots, so the bullet swings past and can hit something else.
func home_in(delta: float) -> void:
	var here := Vector3(position.x, position.y, alt)
	var nearest := Vector3.INF
	for enemy in get_tree().get_nodes_in_group("enemies"):
		var there := Vector3(enemy.position.x, enemy.position.y, enemy.alt)
		if here.distance_squared_to(there) < here.distance_squared_to(nearest):
			nearest = there
	if nearest == Vector3.INF:
		return
	var v := Vector3(velocity.x, velocity.y, alt_velocity)
	var speed := v.length()
	v = (v + here.direction_to(nearest) * homing * delta).normalized() * speed
	velocity = Vector2(v.x, v.y)
	alt_velocity = v.z


## Combines with, or (green) swallows, any enemy bullet it's touching.
func touch_enemy_bullets() -> void:
	if type != Type.GREEN and type not in MIXES:
		return
	var reach := MIX_RADIUS * scale.x
	for other: Bullet in get_tree().get_nodes_in_group("enemy_bullets"):
		if other.type == Type.WHITE or other.is_queued_for_deletion() or position.distance_squared_to(other.position) > reach * reach \
				or not Bullet.same_height(self, other):
			continue
		if type == Type.GREEN:
			if eaten >= GREEN_MAX_EATEN:
				return
			eat(other)
		elif other.type in MIXES[type]:
			mix(other)
			return


## Uses up an enemy bullet of another basic colour. This bullet becomes the mixed colour.
func mix(other: Bullet) -> void:
	position = (position + other.position) / 2.0
	alt = (alt + other.alt) / 2.0
	type = MIXES[type][other.type]
	other.queue_free()
	Effect.spawn(self, Effect.Kind.RING, Effect.COLORS[type])
	flash = FLASH_TIME
	damage = MIX_DAMAGE
	homing = 0.0
	wave_width = 0.0
	lifetime = INF
	target = null
	alt_velocity = 0.0
	match type:
		Type.PURPLE: # shoots off diagonally, so it zigzags around the screen and hurts everyone
			bounces = PURPLE_BOUNCES
			velocity = Vector2.UP.rotated(randf_range(0.5, 1.0) * [-1.0, 1.0].pick_random()) * PURPLE_SPEED
			collision_mask |= 1 # the player too
			z_index = 10 # in front, like other bullets that can hurt you
		Type.GREEN: # a hungry blob that wanders around and hurts everyone
			pierce = true
			lifetime = t + GREEN_LIFETIME
			velocity = Vector2.from_angle(randf() * TAU) * GREEN_SPEED
			collision_mask |= 1 # the player too
			z_index = 10 # in front, like other bullets that can hurt you
		Type.ORANGE:
			explode()


## Green: keeps swerving toward new random directions.
func wander(delta: float) -> void:
	wander_timer -= delta
	if wander_timer <= 0.0:
		wander_timer = GREEN_TURN_TIME
		wander_angle = randf() * TAU
	velocity = Vector2.from_angle(rotate_toward(velocity.angle(), wander_angle, GREEN_TURN_RATE * delta)) * GREEN_SPEED


## Green: grows and hits harder after every few bullets swallowed.
func eat(other: Bullet) -> void:
	other.fizzle()
	eaten += 1
	if eaten % GREEN_BITES_PER_SIZE == 0:
		damage += MIX_DAMAGE
		scale += Vector2.ONE * 0.5 # one more screen pixel per sprite pixel


## Orange: bursts into a ring of short-lived bullets that hurt everyone.
func explode() -> void:
	var in_mode7: bool = mode7 != null and mode7.target_mode
	for i in ORANGE_SHARDS:
		var shard: Bullet = load(scene_file_path).instantiate()
		var direction := Vector2.from_angle((i + 0.5) * TAU / ORANGE_SHARDS)
		shard.type = Type.ORANGE
		shard.damage = MIX_DAMAGE
		shard.flash = FLASH_TIME
		shard.collision_mask = collision_mask | 1 # enemies and the player
		shard.z_index = 10 # in front, like other bullets that can hurt you
		shard.lifetime = ORANGE_LIFETIME
		shard.position = position
		shard.alt = alt
		shard.velocity = direction * ORANGE_SPEED
		if in_mode7: # ring faces the camera, with shards flying both up and down the track
			shard.velocity.y = ORANGE_SPEED * (1.0 if i % 2 == 0 else -1.0)
			shard.alt_velocity = -direction.y * ORANGE_SPEED
		shard.add_to_group("enemy_bullets") # cleared along with them when the player is hit
		get_parent().add_child(shard)
	queue_free()


## Goes out with a little spark, when the player's hit or the boss's death clears the screen.
func fizzle() -> void:
	if is_queued_for_deletion():
		return
	Effect.spawn(self, Effect.Kind.FIZZLE, Effect.COLORS[type])
	queue_free()


## Purple: bounces off the screen edges (in mode 7, the rails and both ends of the track).
func ricochet(in_mode7: bool) -> void:
	var low := Vector2.ZERO
	var high := get_viewport_rect().size
	if in_mode7:
		low.x = mode7.CENTER_X - mode7.track_half_width
		high = Vector2(mode7.CENTER_X + mode7.track_half_width, mode7.near_y)
	var bounced := false
	for axis in 2:
		if (position[axis] < low[axis] and velocity[axis] < 0.0) \
				or (position[axis] > high[axis] and velocity[axis] > 0.0):
			position[axis] = clampf(position[axis], low[axis], high[axis])
			velocity[axis] *= -1.0
			bounced = true
	if bounced:
		bounces -= 1


func update_frame() -> void:
	var look := Type.WHITE if flash > 0.0 and int(flash * FLASH_RATE) % 2 == 0 else type
	@warning_ignore("integer_division")
	var column := look / 3 * 3 # three colours per column, three frames each
	sprite.frame = look % 3 * sprite.hframes + column + int(t * anim_fps) % 3


## The collision mask already limits this to enemies or the player.
func try_hit(node: Node) -> void:
	if is_queued_for_deletion() or node in already_hit or not Bullet.same_height(self, node):
		return
	if node.has_method("damage"): # an enemy
		# Weak spots get a bigger spark in the bullet's colour, so matching colours visibly pays off.
		if node is Enemy and node.outline in EFFECTIVE.get(type, []):
			Effect.spawn(self, Effect.Kind.WEAK_SPARK, Effect.COLORS[type])
		else:
			Effect.spawn(self, Effect.Kind.SPARK)
		node.damage(damage, type)
	elif node.has_method("hit"): # the player
		node.hit()
	else:
		return
	already_hit.append(node)
	if not pierce:
		queue_free()
