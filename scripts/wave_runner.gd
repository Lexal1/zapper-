extends Node
## Plays a Level: spawns each Wave's events, then moves on to the next wave.

signal wave_started(number: int, final: bool)
signal level_finished

@export var spawn_parent: Node ## Where enemies go. Defaults to this node's parent.


func _ready() -> void:
	if spawn_parent == null:
		spawn_parent = get_parent()


## False once the scene is being torn down (e.g. restart) — coroutines bail out.
func _alive() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()


func run(level: Level) -> void:
	while _alive():
		for i in level.waves.size():
			if not _alive():
				return
			await set_mode(level.waves[i].mode7)
			if not _alive():
				return
			wave_started.emit(i + 1, i == level.waves.size() - 1 and not level.loop)
			await play_wave(level.waves[i])
		if not level.loop:
			break
	if _alive():
		level_finished.emit()


## Switches the game in/out of mode 7 between waves and waits for the transition.
func set_mode(in_mode7: bool) -> void:
	var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")
	if mode7 == null:
		return
	while _alive() and mode7.transitioning:
		await get_tree().process_frame
	if _alive() and mode7.current_mode != in_mode7:
		await mode7.gamemode(in_mode7)


func play_wave(wave: Wave) -> void:
	var length := 0.0
	for e in wave.events:
		play_event(e, wave)
		length = max(length, e.delay + (e.count - 1) * e.interval)
	await wait(length + 0.05)
	if wave.wait_for_clear:
		while _alive() and not get_tree().get_nodes_in_group("enemies").is_empty():
			await get_tree().process_frame
	await wait(wave.pause_after)


func play_event(e: SpawnEvent, wave: Wave) -> void:
	var in_mode7 := wave.mode7
	await wait(e.delay)
	for k in e.count:
		if not _alive():
			return
		var width := get_viewport().get_visible_rect().size.x
		var enemy: Node2D = e.enemy.instantiate()
		var enemy_mode7: bool = enemy.get("view") == 1 # Enemy.View.MODE7
		if enemy_mode7 != in_mode7:
			push_warning("%s is a %s enemy; skipped in a %s wave." % [enemy.name,
				"mode 7" if enemy_mode7 else "top-down", "mode 7" if in_mode7 else "top-down"])
			enemy.free()
			return
		enemy.position = Vector2(clampf(e.x + e.x_step * k, 0.0, 1.0) * width, -30)
		var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")
		if in_mode7 and mode7:
			enemy.set("alt", mode7.height_to_alt(clampf(e.height + e.height_step * k, 0.0, 1.0)))
		enemy.set("revenge_chance", wave.revenge_chance)
		spawn_parent.add_child(enemy)
		await wait(e.interval)


func wait(seconds: float) -> void:
	if seconds > 0.0 and _alive():
		await get_tree().create_timer(seconds, false).timeout
