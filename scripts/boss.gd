extends Enemy
## Boss: hovers near the top, sweeping side to side while firing a spiral.
## bullet_count is the number of spiral arms.

@export_group("Hover")
@export var hover_y := 90.0 ## Height it stops at.
@export var sweep_width := 80.0 ## How far it sweeps to each side.

const WRECK_TIME := 1.0 ## Seconds it falls apart for before the big blast.
const WRECK_BLASTS := 8
const WEAK_HP := 0.25 ## Blinks red below this share of its health.

var t := randf() * TAU ## Clock for the sweep and the spiral.
var max_hp := 0.0
var alarmed := false ## Already set off the low health alarm.


func move(delta: float) -> void:
	t += delta
	position.y = move_toward(position.y, hover_y, speed * delta)
	position.x = start_x + sin(t * 0.7) * sweep_width


func fire_volley() -> void:
	for i in bullet_count:
		spawn_bullet(t * 2.5 + i * TAU / bullet_count)


func _ready() -> void:
	super()
	max_hp = hp


func _process(delta: float) -> void:
	super(delta)
	var weak := hp <= max_hp * WEAK_HP
	if weak and not alarmed:
		alarmed = true
		get_tree().call_group("game", "boss_weak")
	if weak and flash <= 0.0 and int(age * 6.0) % 2 == 0: # Enemy clears it again every frame
		sprite.material = Effect.hurt_material()


## Leaves a wreck behind that sinks and shudders under a string of explosions, then blows up.
func death_effect() -> void:
	var wreck: Sprite2D = sprite.duplicate()
	wreck.material = Effect.hurt_material()
	wreck.scale = scale
	wreck.position = position
	get_parent().add_child(wreck)
	var end := wreck.create_tween()
	for i in WRECK_BLASTS:
		end.tween_callback(func():
			wreck.position += Vector2(4.0 if i % 2 == 0 else -4.0, 2.0)
			var spot := Vector2(randf_range(-60.0, 60.0), randf_range(-40.0, 40.0))
			Effect.spawn(wreck, Effect.Kind.EXPLOSION, Color.WHITE, spot))
		end.tween_interval(WRECK_TIME / WRECK_BLASTS)
	end.tween_callback(func():
		Effect.die(wreck, Effect.Kind.BIG_EXPLOSION)
		Effect.die(wreck, Effect.Kind.BIG_EXPLOSION, Vector2(-44.0, 8.0))
		Effect.die(wreck, Effect.Kind.BIG_EXPLOSION, Vector2(44.0, -8.0))
		wreck.get_tree().call_group("game", "big_blast"))
	end.tween_callback(wreck.queue_free)
