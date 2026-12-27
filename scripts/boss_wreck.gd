extends Node2D
## What's left of the boss: sinks and shudders under a string of explosions, then blows up.
## The "fall_apart" animation moves it and calls the blasts.

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	sprite.material = Effect.hurt_material()


func small_blast() -> void:
	var spot := Vector2(randf_range(-60.0, 60.0), randf_range(-40.0, 40.0))
	Effect.spawn(self, Effect.Kind.EXPLOSION, Color.WHITE, shudder() + spot)
	get_tree().call_group("game", "small_blast")


func big_blast() -> void:
	for spot: Vector2 in [Vector2.ZERO, Vector2(-44.0, 8.0), Vector2(44.0, -8.0)]:
		Effect.die(self, Effect.Kind.BIG_EXPLOSION, shudder() + spot)
	get_tree().call_group("game", "big_blast")
	queue_free()


## How far the animation has moved the sprite, in screen pixels.
func shudder() -> Vector2:
	return sprite.position * scale
