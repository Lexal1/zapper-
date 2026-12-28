class_name Boss
extends Enemy
## Base boss: never flies off, sounds the alarm once it's nearly dead, and blinks red when it's in trouble.
## Each boss has its own script that extends this one, like the normal enemies do with Enemy.

const WEAK_HP := 0.25 ## Nearly dead below this share of its health.

var max_hp := 0.0
var alarmed := false ## Already set off the low health alarm.


func _ready() -> void:
	super()
	max_hp = hp


func _process(delta: float) -> void:
	super(delta)
	if is_weak() and not alarmed:
		alarmed = true
		get_tree().call_group("game", "boss_weak")
	if flash <= 0.0 and blink_speed() > 0.0 and int(age * blink_speed()) % 2 == 0: # Enemy clears it again every frame
		sprite.material = Effect.hurt_material()


## It never leaves on its own.
func is_gone() -> bool:
	return false


func is_weak() -> bool:
	return hp <= max_hp * WEAK_HP


## Override: how fast it blinks red right now. 0 = not at all.
func blink_speed() -> float:
	return 6.0 if is_weak() else 0.0
