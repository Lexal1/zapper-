class_name BreakoutBar
extends Area2D
## One of the breakout boss's bars. Stops shots, but only the ball can break it (see boss_breakout.gd).

@onready var sprite: Sprite2D = $Sprite2D


## Shots call this on whatever they hit. They fizzle against the bar and do nothing.
func damage(_amount: float, _type: Bullet.Type) -> void:
	pass


## The space it takes up on screen.
func area() -> Rect2:
	return transform * sprite.get_rect()


## swatch: its colour, for the pieces that fly off.
func shatter(swatch: int) -> void:
	Effect.spawn(self, Effect.Kind.SQUARE_RING, Palette.color(swatch))
	queue_free()
