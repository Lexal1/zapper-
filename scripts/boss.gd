extends Enemy
## Boss: hovers near the top, sweeping side to side while firing a spiral.
## bullet_count is the number of spiral arms.

@export_group("Hover")
@export var hover_y := 90.0 ## Height it stops at.
@export var sweep_width := 80.0 ## How far it sweeps to each side.

const WRECK := preload("res://scenes/boss_wreck.tscn")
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


## Leaves a wreck behind that falls apart, then blows up (see boss_wreck.gd).
func death_effect() -> void:
	var wreck: Node2D = WRECK.instantiate()
	wreck.position = position
	get_parent().add_child(wreck)
