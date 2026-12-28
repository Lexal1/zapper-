extends Node
## Plays a Level: spawns each Wave's events, then moves on to the next wave.

signal wave_started(number: int, final: bool)
signal level_finished

@export var spawn_parent: Node ## Where enemies go. Defaults to this node's parent.

var stopped := false ## No more waves. The one already playing carries on.


func _ready() -> void:
	if spawn_parent == null:
		spawn_parent = get_parent()


## False once the scene is being torn down (e.g. restart) — coroutines bail out.
func _alive() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()


func run(level: Level) -> void:
	while _alive():
		for i in level.waves.size():
			if stopped or not _alive():
				return
			await set_mode(level.waves[i].mode7)
			if stopped or not _alive():
				return
			wave_started.emit(i + 1, i == level.waves.size() - 1 and not level.loop)
			await play_wave(level.waves[i])
		if not level.loop:
			break
	if _alive() and not stopped:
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
		for spawn in e.spawns():
			length = max(length, spawn.y)
	await wait(length + 0.05)
	if wave.wait_for_clear:
		while _alive() and not get_tree().get_nodes_in_group("enemies").is_empty():
			await get_tree().process_frame
	await wait(wave.pause_after)


func play_event(e: SpawnEvent, wave: Wave) -> void:
	var in_mode7 := wave.mode7
	var kills: Array[int] = [0] # shared with the died signals below
	var spawns := e.spawns()
	spawns.sort_custom(func(a, b): return a.y < b.y) # a path can double back in time
	var now := 0.0
	for spawn in spawns:
		await wait(spawn.y - now)
		now = spawn.y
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
		enemy.position = Vector2(spawn.x * width, -30)
		var mode7: Mode7 = get_tree().get_first_node_in_group("mode7")
		if in_mode7 and mode7:
			enemy.set("alt", mode7.height_to_alt(spawn.z))
		enemy.set("revenge_chance", wave.revenge_chance)
		if e.bonus and enemy is Enemy:
			enemy.died.connect(_on_group_enemy_died.bind(enemy, kills, e.count))
		if enemy is Enemy and enemy.follows_route:
			for point in SpawnEvent.smooth(e.route):
				enemy.route.append(point * get_viewport().get_visible_rect().size)
		spawn_parent.add_child(enemy)


## Pays out once every enemy of the event was shot down. Any that get away spoil it.
func _on_group_enemy_died(enemy: Enemy, kills: Array[int], count: int) -> void:
	kills[0] += 1
	enemy.group_kill = kills[0]
	if kills[0] == count:
		get_tree().call_group("game", "group_cleared", enemy.group_bonus)


func wait(seconds: float) -> void:
	if seconds > 0.0 and _alive():
		await get_tree().create_timer(seconds, false).timeout
