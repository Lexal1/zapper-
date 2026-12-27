extends Enemy
## Boss: hovers near the top, sweeping side to side while firing a spiral.
## bullet_count is the number of spiral arms.

@export_group("Hover")
@export var hover_y := 90.0 ## Height it stops at.
@export var sweep_width := 80.0 ## How far it sweeps to each side.

var t := randf() * TAU ## Clock for the sweep and the spiral.


func move(delta: float) -> void:
	t += delta
	position.y = move_toward(position.y, hover_y, speed * delta)
	position.x = start_x + sin(t * 0.7) * sweep_width


func fire_volley() -> void:
	for i in bullet_count:
		spawn_bullet(t * 2.5 + i * TAU / bullet_count)
