extends Control
## Stage editor. Open scenes/wave_builder.tscn and press F6 to use it.
## It edits the same Level resources the game plays, and saves them to res://levels.
## New enemies in scenes/enemies/, 64x64 floors in assets/ and music in assets/audio/ show up by themselves.

const GAME := preload("res://game.tscn")
const LEVEL_DIR := "res://levels/"
const ENEMY_DIRS: Array[String] = ["res://scenes/enemies/", "res://scenes/"] ## The boss is in scenes/.
const BASE_ENEMY := "res://scenes/enemies/enemy.tscn" ## Only there to be inherited from.
const LINE_HINT := "Click: place   Right-click: delete   +/-: count\nDrag 1st enemy: move   Drag others: spread out\nWheel: scroll time   Ctrl+wheel: zoom   Shift: no snap"
const PATH_HINT := "Drag diamonds: bend the path   Drag enemy: move\nCtrl+click: add diamond   Right-click it: remove\nWheel: scroll time   Ctrl+wheel: zoom   Shift: no snap"
const ROUTE_HINT := "Drag diamonds: bend the route   Shift: no snap\nCtrl+click: add diamond   Right-click it: remove\nClick empty space: back to the timeline"
const DEFAULT_ROUTE: Array[Vector2] = [Vector2(0.15, 0.0), Vector2(0.3, 0.4), Vector2(0.7, 0.4), Vector2(0.85, 0.0)]
const FLOOR_SIZE := Vector2(64, 64)

var level: Level
var level_path := "" ## File the stage was opened from or last saved to. Empty = never saved.
var wave_index := 0
var group_index := -1 ## Selected SpawnEvent of the wave. -1 = none.
var catalog := {} ## Every enemy: scene path -> {scene, name, icon, mode7, boss}.

var history: Array[Level] = [] ## Copies of the stage after each edit, for undo.
var history_index := 0
var saved_index := 0 ## Which history entry is on disk. -1 = none of them.
var last_key := ""
var last_edit_time := 0

var refreshing := false ## Filling in the controls, so ignore their signals.
var after_confirm := Callable()
var game: Node ## The running playtest, if any.
var testing_wave := false ## The playtest is one wave, not the whole stage.
var window_settings := {}

## Controls that edit a property directly.
@onready var stage_fields := {"background": %Floor, "music": %Music, "intro": %Intro, "loop": %Loop}
@onready var wave_fields := {"mode7": %Mode7, "wait_for_clear": %WaitForClear,
	"pause_after": %PauseAfter, "revenge_chance": %Revenge}
@onready var group_fields := {"enemy": %Enemy, "count": %Count, "delay": %Delay, "interval": %Interval,
	"x": %X, "x_step": %XStep, "height": %Height, "height_step": %HeightStep}
@onready var canvas: WaveCanvas = %Canvas


func _ready() -> void:
	get_tree().auto_accept_quit = false # ask about unsaved changes first
	use_editor_window()
	find_enemies()
	fill_options(%Floor, "(keep previous)", find_assets("res://assets/", ["png"]).filter(
		func(texture): return texture is Texture2D and texture.get_size() == FLOOR_SIZE))
	fill_options(%Music, "(default)", find_assets("res://assets/audio/", ["mp3", "ogg"]))
	canvas.catalog = catalog
	connect_fields(stage_fields, func(): return level)
	connect_fields(wave_fields, current_wave)
	connect_fields(group_fields, current_group)

	%New.pressed.connect(func(): if_saved(new_level))
	%Open.about_to_popup.connect(list_levels)
	%Open.get_popup().index_pressed.connect(func(i):
		var path: String = LEVEL_DIR + %Open.get_popup().get_item_text(i) + ".tres"
		if_saved(open_level.bind(path)))
	%Save.pressed.connect(save)
	%StageName.text_submitted.connect(func(_text): save())
	%Undo.pressed.connect(undo.bind(-1))
	%Redo.pressed.connect(undo.bind(1))
	%TestWave.pressed.connect(start_test.bind(true))
	%TestStage.pressed.connect(start_test.bind(false))
	%Confirm.confirmed.connect(func(): after_confirm.call())

	%WaveList.item_selected.connect(select_wave)
	%AddWave.pressed.connect(func(): insert_wave(Wave.new()))
	%CopyWave.pressed.connect(func(): insert_wave(copy_wave(current_wave())))
	%RemoveWave.pressed.connect(remove_wave)
	%WaveUp.pressed.connect(move_wave.bind(-1))
	%WaveDown.pressed.connect(move_wave.bind(1))

	%Path.toggled.connect(use_path)
	%CopyGroup.pressed.connect(copy_group)
	%MirrorGroup.pressed.connect(mirror_group)
	%RemoveGroup.pressed.connect(func(): remove_group(group_index))
	canvas.selected.connect(func(i):
		group_index = i
		refresh())
	canvas.moved.connect(refresh)
	canvas.edited.connect(edited)
	canvas.remove_requested.connect(remove_group)
	new_level()


#region Window

## Crisp text for editing. The game's own pixel scaling comes back for playtests.
func use_editor_window() -> void:
	var window := get_window()
	window_settings = {"content_scale_mode": window.content_scale_mode,
		"content_scale_stretch": window.content_scale_stretch}
	if not Engine.is_embedded_in_editor() and DisplayServer.get_name() != "headless":
		var screen := DisplayServer.screen_get_usable_rect(window.current_screen)
		if screen.size.x >= 1280 and screen.size.y >= 1000:
			window.size = Vector2i(1280, 960)
			window.position = screen.position + (screen.size - window.size) / 2
	set_editor_scaling()


func set_editor_scaling() -> void:
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_window().content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if game and is_dirty():
			stop_test()
		if_saved(get_tree().quit)

#endregion
#region Finding things to build with

func find_enemies() -> void:
	for folder in ENEMY_DIRS:
		for file in ResourceLoader.list_directory(folder):
			add_enemy(folder + file)


## Adds a scene to the catalog if it's an enemy.
func add_enemy(path: String) -> void:
	if not path.ends_with(".tscn") or path == BASE_ENEMY or path == scene_file_path:
		return
	var scene: PackedScene = load(path)
	var node := scene.instantiate()
	if node is Enemy:
		catalog[path] = {
			"scene": scene,
			"name": path.get_file().get_basename().trim_prefix("enemy_").capitalize(),
			"icon": sprite_icon(node.get_node("Sprite2D")),
			"mode7": node.view == Enemy.View.MODE7,
			"boss": node.is_boss,
			"follows_route": node.follows_route,
		}
	node.free()


## The frame a sprite is showing, as a texture of its own.
func sprite_icon(sprite: Sprite2D) -> Texture2D:
	if sprite.texture == null:
		return null
	var sheet := sprite.region_rect if sprite.region_enabled else Rect2(Vector2.ZERO, sprite.texture.get_size())
	var icon := AtlasTexture.new()
	icon.atlas = sprite.texture
	icon.region.size = sheet.size / Vector2(sprite.hframes, sprite.vframes)
	icon.region.position = sheet.position + icon.region.size * Vector2(sprite.frame_coords)
	return icon


func find_assets(folder: String, extensions: Array) -> Array:
	var found := []
	for file in ResourceLoader.list_directory(folder):
		if file.get_extension() in extensions:
			found.append(load(folder + file))
	return found


## Each item's metadata is the resource it stands for.
func fill_options(button: OptionButton, none: String, resources: Array) -> void:
	button.clear()
	button.add_item(none)
	for resource in resources:
		add_option(button, resource)


func add_option(button: OptionButton, resource: Resource) -> void:
	button.add_item(resource.resource_path.get_file().get_basename())
	button.set_item_metadata(-1, resource)


## Buttons for the enemies that work in this wave's view.
func refresh_palette() -> void:
	var usable := catalog.values().filter(func(entry): return entry.mode7 == current_wave().mode7)
	usable.sort_custom(func(a, b): return b.boss and not a.boss) # bosses last
	var scenes := usable.map(func(entry): return entry.scene)
	if canvas.brush not in scenes:
		canvas.brush = scenes[0] if scenes else null
	for button in %Palette.get_children():
		%Palette.remove_child(button)
		button.queue_free()
	for entry in usable:
		var button := Button.new()
		button.icon = entry.icon
		button.expand_icon = true
		button.custom_minimum_size = Vector2(34, 34)
		button.tooltip_text = entry.name
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.button_pressed = entry.scene == canvas.brush
		button.pressed.connect(func():
			canvas.brush = entry.scene
			refresh_palette.call_deferred())
		%Palette.add_child(button)

#endregion
#region Copying

static func copy_wave(wave: Wave) -> Wave:
	var copy: Wave = wave.duplicate()
	var events: Array[SpawnEvent] = []
	for e in wave.events:
		events.append(e.duplicate())
	copy.events = events
	return copy


## Floors, music and enemies stay shared; waves and groups are separate copies.
static func copy_level(from: Level) -> Level:
	var copy: Level = from.duplicate()
	var waves: Array[Wave] = []
	for wave in from.waves:
		waves.append(copy_wave(wave))
	copy.waves = waves
	return copy

#endregion
#region Files

func new_level() -> void:
	var fresh := Level.new()
	fresh.waves.append(Wave.new())
	if %Floor.item_count > 1:
		fresh.background = %Floor.get_item_metadata(1)
	var number := 1
	while ResourceLoader.exists(LEVEL_DIR + "level_%d.tres" % number):
		number += 1
	load_level(fresh, "", "level_%d" % number)
	say("New stage.")


func open_level(path: String) -> void:
	var opened := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Level
	if opened == null:
		say("Couldn't load %s" % path, true)
		return
	load_level(copy_level(opened), path, path.get_file().get_basename())
	say("Loaded %s" % path)


func load_level(new_stage: Level, path: String, stage_name: String) -> void:
	level = new_stage
	if level.waves.is_empty():
		level.waves.append(Wave.new())
	fix_routes()
	level_path = path
	%StageName.text = stage_name
	wave_index = 0
	group_index = -1
	history.assign([copy_level(level)])
	history_index = 0
	saved_index = 0
	last_key = ""
	refresh()


func list_levels() -> void:
	var popup: PopupMenu = %Open.get_popup()
	popup.clear()
	for file in ResourceLoader.list_directory(LEVEL_DIR):
		if file.ends_with(".tres"):
			popup.add_item(file.get_basename())


## Saves under the name in the box. A different name than before makes a new file.
func save() -> void:
	var file_name: String = %StageName.text.strip_edges().validate_filename()
	if file_name.is_empty():
		say("Give the stage a name first.", true)
		return
	%StageName.text = file_name
	var path := LEVEL_DIR + file_name + ".tres"
	if path != level_path and FileAccess.file_exists(path):
		confirm("%s already exists. Replace it?" % path, write_level.bind(path))
	else:
		write_level(path)


func write_level(path: String) -> void:
	# Keep the file's uid, so scenes that use this stage don't lose it.
	var uid := file_uid(path)
	if uid == ResourceUID.INVALID_ID:
		uid = ResourceUID.create_id()
	var out := copy_level(level)
	for i in out.waves.size(): # tidy names, so saving again doesn't shuffle the whole file
		out.waves[i].resource_scene_unique_id = "w%d" % (i + 1)
		for j in out.waves[i].events.size():
			out.waves[i].events[j].resource_scene_unique_id = "w%d_e%d" % [i + 1, j + 1]
	DirAccess.make_dir_recursive_absolute(LEVEL_DIR)
	var error := ResourceSaver.save(out, path)
	if error == OK:
		error = ResourceSaver.set_uid(path, uid)
	if error != OK:
		say("Couldn't save %s: %s" % [path, error_string(error)], true)
		return
	level_path = path
	saved_index = history_index
	last_key = ""
	refresh()
	say("Saved %s" % path)


## Read from the file itself: ResourceLoader doesn't know files the editor hasn't scanned yet.
func file_uid(path: String) -> int:
	if not FileAccess.file_exists(path):
		return ResourceUID.INVALID_ID
	var header := FileAccess.open(path, FileAccess.READ).get_line()
	var found := RegEx.create_from_string('uid="(uid://[^"]+)"').search(header)
	return ResourceUID.text_to_id(found.get_string(1)) if found else ResourceUID.INVALID_ID


func is_dirty() -> bool:
	return history_index != saved_index


## Runs an action that would lose the current stage, asking first if it isn't saved.
func if_saved(action: Callable) -> void:
	if is_dirty():
		confirm("This stage has unsaved changes. Discard them?", action)
	else:
		action.call()


func confirm(question: String, action: Callable) -> void:
	after_confirm = action
	%Confirm.dialog_text = question
	%Confirm.popup_centered()


func say(message: String, bad := false) -> void:
	%Status.text = message
	%Status.modulate = Color("ff8080") if bad else Color.WHITE

#endregion
#region Editing

func current_wave() -> Wave:
	return level.waves[wave_index]


func current_group() -> SpawnEvent:
	var events := current_wave().events
	return events[group_index] if group_index >= 0 and group_index < events.size() else null


## Call after every change. Quick edits with the same key (typing, holding an arrow) undo as one.
func edited(key := "") -> void:
	fix_routes()
	var now := Time.get_ticks_msec()
	var merge := key != "" and key == last_key and now - last_edit_time < 800
	last_key = key
	last_edit_time = now
	if saved_index > history_index:
		saved_index = -1 # that version is about to be dropped
	history.resize(history_index + 1)
	if merge:
		history[history_index] = copy_level(level)
	else:
		history.append(copy_level(level))
		history_index += 1
	refresh()


## -1 = undo, 1 = redo.
func undo(step: int) -> void:
	if history_index + step < 0 or history_index + step >= history.size():
		return
	history_index += step
	level = copy_level(history[history_index])
	wave_index = mini(wave_index, level.waves.size() - 1)
	if current_group() == null:
		group_index = -1
	last_key = ""
	refresh()


func select_wave(index: int) -> void:
	wave_index = index
	group_index = -1
	refresh()


func insert_wave(wave: Wave) -> void:
	level.waves.insert(wave_index + 1, wave)
	wave_index += 1
	group_index = -1
	edited()


func remove_wave() -> void:
	level.waves.remove_at(wave_index)
	if level.waves.is_empty():
		level.waves.append(Wave.new())
	wave_index = mini(wave_index, level.waves.size() - 1)
	group_index = -1
	edited()


func move_wave(step: int) -> void:
	var to := wave_index + step
	if to < 0 or to >= level.waves.size():
		return
	var wave := current_wave()
	level.waves.remove_at(wave_index)
	level.waves.insert(to, wave)
	wave_index = to
	edited()


func remove_group(index: int) -> void:
	if index < 0 or index >= current_wave().events.size():
		return
	current_wave().events.remove_at(index)
	group_index = -1
	edited()


func copy_group() -> void:
	if current_group() == null:
		return
	var copy: SpawnEvent = current_group().duplicate()
	copy.delay += 1.0
	current_wave().events.append(copy)
	group_index = current_wave().events.size() - 1
	edited()


func mirror_group() -> void:
	var group := current_group()
	if group == null:
		return
	group.x = snappedf(1.0 - group.x, 0.001)
	group.x_step = -group.x_step
	var path := PackedVector2Array()
	for point in group.path:
		path.append(Vector2(-point.x, point.y))
	group.path = path
	var route := PackedVector2Array()
	for point in group.route:
		route.append(Vector2(snappedf(1.0 - point.x, 0.001), point.y))
	group.route = route
	edited()


func follows_route(group: SpawnEvent) -> bool:
	return group.enemy != null and catalog.has(group.enemy.resource_path) \
		and catalog[group.enemy.resource_path].follows_route


## Enemies that fly routes never use a spawn path, and the others never use a route.
func fix_routes() -> void:
	for wave in level.waves:
		for group in wave.events:
			if not follows_route(group):
				group.route = PackedVector2Array()
				continue
			if not group.path.is_empty(): # keep the drawn shape: 10 seconds is about a canvas height
				var route := PackedVector2Array([Vector2(group.x, 0.4)])
				for point in group.path:
					route.append(Vector2(group.x + point.x, 0.4 - point.y / 10.0).clamp(Vector2.ZERO, Vector2.ONE))
				group.route = route
				group.path = PackedVector2Array()
			if not group.route.is_empty():
				group.x = clampf(group.route[0].x, 0.0, 1.0)
				group.x_step = 0.0


## Switches the group between a straight line and a path. A new path starts out along the old line.
func use_path(on: bool) -> void:
	var group := current_group()
	if refreshing or group == null:
		return
	if follows_route(group):
		group.route = PackedVector2Array(DEFAULT_ROUTE if on else [])
		group.count = maxi(group.count, 5) if on else group.count
		edited()
		return
	var end := Vector2(group.x_step, group.interval) * (group.count - 1)
	if not on:
		group.path = PackedVector2Array()
	elif group.count > 1 and end.length() > 0.5:
		group.path = PackedVector2Array([end / 2.0, end])
	else: # too short to bend, so start with an arc
		group.count = maxi(group.count, 5)
		var side := 0.3 if group.x < 0.5 else -0.3
		group.path = PackedVector2Array([Vector2(side, 1.0), Vector2(0.0, 2.0)])
	edited()


func change_count(by: int) -> void:
	var group := current_group()
	if group and group.count + by >= 1:
		group.count += by
		edited("count")


func _unhandled_key_input(event: InputEvent) -> void:
	if game or not event.pressed:
		return
	var handled := true
	if event.ctrl_pressed:
		match event.keycode:
			KEY_S when not event.echo: save()
			KEY_O when not event.echo: %Open.show_popup()
			KEY_Z: undo(1 if event.shift_pressed else -1)
			KEY_Y: undo(1)
			KEY_D when not event.echo: copy_group()
			_: handled = false
	else:
		match event.keycode:
			KEY_DELETE when not event.echo: remove_group(group_index)
			KEY_EQUAL, KEY_KP_ADD: change_count(1)
			KEY_MINUS, KEY_KP_SUBTRACT: change_count(-1)
			KEY_F5 when not event.echo: start_test(true)
			KEY_F6 when not event.echo: start_test(false)
			_: handled = false
	if handled:
		get_viewport().set_input_as_handled()

#endregion
#region Controls

## Makes each control write its property on whatever get_target returns.
func connect_fields(fields: Dictionary, get_target: Callable) -> void:
	for property in fields:
		var control: Control = fields[property]
		var write := func(value):
			var target: Resource = get_target.call()
			if refreshing or target == null:
				return
			target.set(property, value)
			edited("%s %d %d" % [property, wave_index, group_index])
		if control is OptionButton:
			control.item_selected.connect(func(i): write.call(control.get_item_metadata(i)))
		elif control is SpinBox:
			control.value_changed.connect(write)
		else:
			control.toggled.connect(write)


func show_fields(fields: Dictionary, target: Resource) -> void:
	for property in fields:
		var control: Control = fields[property]
		if control is SpinBox:
			control.editable = target != null
		else:
			control.disabled = target == null
		if target == null:
			continue
		var value = target.get(property)
		if control is OptionButton:
			select_option(control, value)
		elif control is SpinBox:
			control.value = value
		else:
			control.button_pressed = value


func select_option(button: OptionButton, resource: Resource) -> void:
	for i in button.item_count:
		var item: Resource = button.get_item_metadata(i)
		if item == resource or (item and resource and item.resource_path == resource.resource_path):
			button.select(i)
			return
	add_option(button, resource) # something hand-picked in the inspector
	button.select(button.item_count - 1)


## Shows the current stage in every control.
func refresh() -> void:
	refreshing = true
	var wave := current_wave()
	refresh_wave_list()
	refresh_palette()

	%Enemy.clear()
	for entry in catalog.values():
		if entry.mode7 == wave.mode7:
			%Enemy.add_item(entry.name)
			%Enemy.set_item_metadata(-1, entry.scene)

	show_fields(stage_fields, level)
	show_fields(wave_fields, wave)
	show_fields(group_fields, current_group())
	%Height.editable = wave.mode7 and current_group() != null
	%HeightStep.editable = %Height.editable
	var has_path := current_group() != null and not current_group().path.is_empty()
	%Path.disabled = current_group() == null
	var has_route := current_group() != null and not current_group().route.is_empty()
	%Path.button_pressed = has_path or has_route
	%Path.tooltip_text = "Draw where the group flies on the screen" if current_group() and follows_route(current_group()) \
		else "Spawn along a curve you can bend, instead of a straight line"
	%X.editable = current_group() != null and not has_route
	%Interval.editable = current_group() != null and not has_path # the path decides these
	%XStep.editable = %Interval.editable and not has_route
	%Hint.text = ROUTE_HINT if has_route else PATH_HINT if has_path else LINE_HINT
	for button in [%CopyGroup, %MirrorGroup, %RemoveGroup]:
		button.disabled = current_group() == null
	%WaveTitle.text = "WAVE %d" % (wave_index + 1)
	%GroupTitle.text = "GROUP %d" % (group_index + 1) if current_group() else "GROUP (none selected)"
	%Undo.disabled = history_index == 0
	%Redo.disabled = history_index >= history.size() - 1
	%Save.text = "Save*" if is_dirty() else "Save"

	canvas.floor_texture = level.background
	canvas.show_wave(wave, group_index)
	if wave.events.any(canvas.wrong_view):
		say("Red enemies don't work in this view and will be skipped.", true)
	elif %Status.text.begins_with("Red enemies"):
		say("")
	refreshing = false


func refresh_wave_list() -> void:
	%WaveList.clear()
	for i in level.waves.size():
		var wave := level.waves[i]
		var total := 0
		var icon: Texture2D
		for e in wave.events:
			total += e.count
			if icon == null and e.enemy and catalog.has(e.enemy.resource_path):
				icon = catalog[e.enemy.resource_path].icon
		%WaveList.add_item("%d: %s%s" % [i + 1, "x%d" % total if total else "empty",
			" M7" if wave.mode7 else ""], icon)
	%WaveList.select(wave_index)
	%WaveList.ensure_current_is_visible()

#endregion
#region Playtest

## Plays the stage (or just the selected wave) in the real game, without saving.
func start_test(only_wave: bool) -> void:
	var stage := copy_level(level)
	if only_wave:
		stage.waves.assign([stage.waves[wave_index]])
		stage.intro = false
		stage.loop = false
	for wave in stage.waves:
		wave.events.assign(wave.events.filter(func(e): return e.enemy != null))
	if stage.waves.all(func(wave): return wave.events.is_empty()):
		say("Nothing to test yet. Place some enemies first.", true)
		return
	close_game()
	testing_wave = only_wave
	hide()
	%TestLayer.show()
	for setting in window_settings:
		get_window().set(setting, window_settings[setting])
	game = GAME.instantiate()
	game.levels.assign([stage])
	get_tree().root.add_child(game)
	get_tree().current_scene = game # enemies add their bullets to the current scene
	if only_wave:
		game.wave_runner.level_finished.connect(stop_test, CONNECT_DEFERRED)


func stop_test() -> void:
	close_game()
	%TestLayer.hide()
	set_editor_scaling()
	show()


func close_game() -> void:
	if game == null:
		return
	get_tree().current_scene = self
	get_tree().root.remove_child(game) # out right away, so a new game can't find this one's nodes
	game.queue_free()
	game = null


func _input(event: InputEvent) -> void:
	if game == null:
		return
	if event.is_action_pressed("ui_cancel"):
		stop_test()
	elif game.game_over and event.is_action_pressed("2"):
		start_test(testing_wave) # the game's own retry would load its normal stages
	else:
		return
	get_viewport().set_input_as_handled()

#endregion
