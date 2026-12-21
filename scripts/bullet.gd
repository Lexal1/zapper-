class_name Bullet
extends Area2D
## Any bullet, friendly or hostile. Its collision mask decides who it can hit:
## player_bullet.tscn hits enemies, enemy_bullet.tscn hits the player.

enum Type { RED, BLUE, YELLOW } ## Row in the bullet part of the sprite sheet (top to bottom).
enum Outline { NONE, RED, BLUE, YELLOW } ## An enemy's outline colour, used for weaknesses.

## Which outlines each bullet type is effective against.
const EFFECTIVE := {
	Type.YELLOW: [Outline.BLUE],
}
const EFFECTIVE_MULTIPLIER := 3

@export var type := Type.BLUE:
	set(value):
		type = value
		if is_node_ready():
			update_frame()
@export var damage := 1
@export var spin_speed := 12.0 ## Radians per second.
@export var anim_fps := 12.0

var velocity := Vector2.ZERO
var alt := 0.0 ## Mode 7 altitude (see game.gd). Only things at about the same height can hit.
var alt_velocity := 0.0
var t := 0.0
var spin := 0.0 ## Unsnapped spin angle; the sprite shows it rounded to 90°.

@onready var sprite: Sprite2D = $Sprite2D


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


static func damage_against(bullet_type: Type, base: int, outline: Outline) -> int:
	if outline in EFFECTIVE.get(bullet_type, []):
		return base * EFFECTIVE_MULTIPLIER
	return base


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	body_entered.connect(_on_body_entered)
	update_frame()


func _physics_process(delta: float) -> void:
	position += velocity * delta
	alt += alt_velocity * delta
	t += delta
	spin += spin_speed * delta
	sprite.rotation = floorf(spin / (PI / 2)) * (PI / 2) # snap to 90° steps
	update_frame()
	if not get_viewport_rect().grow(20).has_point(position):
		queue_free()


func update_frame() -> void:
	sprite.frame = type * 3 + int(t * anim_fps) % 3


func _on_area_entered(area: Area2D) -> void: # hit an enemy
	if area.has_method("damage") and Bullet.same_height(self, area):
		area.damage(damage, type)
		queue_free()


func _on_body_entered(body: Node) -> void: # hit the player
	if body.has_method("hit") and Bullet.same_height(self, body):
		body.hit()
		queue_free()
