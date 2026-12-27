class_name WaveCanvas
extends Control
## The wave builder's drawing area. Across is where an enemy spawns on screen, up is when:
## the bottom line is the start of the wave, and enemies higher up arrive later.
## Each group of enemies is one SpawnEvent. A group with a path has diamonds that bend it.
## Selecting a group with a route (popcorn) shows the game screen instead, to draw where it flies.

signal selected(index: int)
signal moved ## Mid-drag. Nothing to undo yet.
signal edited ## An edit is finished.
signal remove_requested(index: int)

const BOTTOM := 22.0 ## Space under the "start" line.
const GRAB := 13.0 ## How close a click has to be to an enemy.
const SNAP_X := 0.05
const SNAP_TIME := 0.25
const COLORS: Array[int] = [Palette.CYAN, Palette.YELLOW, Palette.ORANGE, Palette.LIME, Palette.MAGENTA]

var catalog := {} ## Scene path -> {scene, name, icon, mode7}. Set by the builder.
var brush: PackedScene ## Enemy placed by clicking an empty spot.
var floor_texture: Texture2D
var wave: Wave
var selected_index := -1

var pixels_per_second := 40.0
var scroll := 0.0 ## Seconds at the bottom line.
var held_point := -1 ## Which path point of the selected group is held. -1 = none.
var held := -1 ## Which enemy of the selected group is held. -1 = not dragging.
var press_position := Vector2.ZERO
var grab_offset := Vector2.ZERO
var dragging := false
var placed := false ## The held group was just created by this click.
var floor_mesh := mesh(Palette.NAVY) ## Darkens the floor so enemies stand out.


func show_wave(new_wave: Wave, index: int) -> void:
	if new_wave != wave:
		held = -1
		held_point = -1
		scroll = 0.0
	wave = new_wave
	selected_index = index
	queue_redraw()


## Where the wave runner spawns enemy k of a group: x across the screen, y = seconds into the wave.
static func spawn_point(e: SpawnEvent, k: int) -> Vector2:
	var spawn := e.spawns()[k]
	return Vector2(spawn.x, spawn.y)


## Where a path point is on the map: x across the screen, y = seconds into the wave.
static func path_point(e: SpawnEvent, i: int) -> Vector2:
	return Vector2(e.x, e.delay) + e.path[i]


## True while showing the game screen. A held group stays on the timeline until it's let go.
func route_view() -> bool:
	var e := selected_group()
	return e != null and not e.route.is_empty() and held == -1


## The game screen as drawn on the canvas.
func screen_rect() -> Rect2:
	var area := Vector2(size.x - 32.0, size.y - 64.0)
	var fitted := Vector2(4, 3) * minf(area.x / 4.0, area.y / 3.0)
	return Rect2((size - fitted) / 2.0, fitted)


func route_to_canvas(point: Vector2) -> Vector2:
	return screen_rect().position + point * screen_rect().size


func canvas_to_route(at: Vector2, free: bool) -> Vector2:
	var point := (at - screen_rect().position) / screen_rect().size
	return point.clamp(Vector2.ZERO, Vector2.ONE).snappedf(0.01 if free else 0.05)


func selected_group() -> SpawnEvent:
	return wave.events[selected_index] if selected_index >= 0 and selected_index < wave.events.size() else null


## The selected group's path point under the mouse, or -1.
func path_point_at(at: Vector2) -> int:
	var e := selected_group()
	if e and route_view():
		for i in e.route.size():
			if at.distance_to(route_to_canvas(e.route[i])) < 9.0:
				return i
	elif e:
		for i in e.path.size():
			if at.distance_to(to_canvas(path_point(e, i))) < 9.0:
				return i
	return -1


func to_canvas(point: Vector2) -> Vector2:
	return Vector2(point.x * size.x, size.y - BOTTOM - (point.y - scroll) * pixels_per_second)


func from_canvas(at: Vector2) -> Vector2:
	return Vector2(at.x / size.x, (size.y - BOTTOM - at.y) / pixels_per_second + scroll)


## True if the wave runner would skip this enemy because it's made for the other view.
func wrong_view(e: SpawnEvent) -> bool:
	return e.enemy == null or (catalog.has(e.enemy.resource_path) \
		and catalog[e.enemy.resource_path].mode7 != wave.mode7)


## The enemy under the mouse as (group, enemy in group), or (-1, -1). The selected group wins overlaps.
func enemy_at(at: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := GRAB
	for i in wave.events.size():
		var spawns := wave.events[i].spawns()
		for k in spawns.size():
			var distance := at.distance_to(to_canvas(Vector2(spawns[k].x, spawns[k].y)))
			if i == selected_index:
				distance -= 3.0
			if distance < best_distance:
				best_distance = distance
				best = Vector2i(i, k)
	return best


func _gui_input(event: InputEvent) -> void:
	if wave == null:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				press(event.position, event.ctrl_pressed)
			else:
				release()
		elif event.pressed and held == -1 and held_point == -1:
			match event.button_index:
				MOUSE_BUTTON_RIGHT when path_point_at(event.position) >= 0:
					remove_path_point(path_point_at(event.position))
				_ when route_view():
					pass
				MOUSE_BUTTON_RIGHT:
					var hit := enemy_at(event.position)
					if hit.x >= 0:
						remove_requested.emit(hit.x)
				MOUSE_BUTTON_WHEEL_UP:
					wheel(1.0, event.ctrl_pressed)
				MOUSE_BUTTON_WHEEL_DOWN:
					wheel(-1.0, event.ctrl_pressed)
	elif event is InputEventMouseMotion and (held >= 0 or held_point >= 0):
		if not dragging and event.position.distance_to(press_position) > 3.0:
			dragging = true
		if dragging:
			drag(event.position, event.shift_pressed)


func press(at: Vector2, add_point := false) -> void:
	dragging = false
	press_position = at
	placed = false
	held_point = path_point_at(at)
	var group := selected_group()
	if route_view():
		if held_point == -1 and add_point:
			add_route_point(at)
			placed = true
		if held_point >= 0:
			grab_offset = route_to_canvas(group.route[held_point]) - at
		else:
			selected.emit(-1) # back to the timeline
		return
	if held_point == -1 and add_point and group and not group.path.is_empty():
		add_path_point(at)
		placed = true
	if held_point >= 0:
		grab_offset = to_canvas(path_point(group, held_point)) - at
		return
	var hit := enemy_at(at)
	placed = hit.x < 0
	if placed:
		if brush == null:
			return
		var new_group := SpawnEvent.new()
		new_group.enemy = brush
		var point := snap_point(from_canvas(at), false)
		new_group.x = point.x
		new_group.delay = point.y
		wave.events.append(new_group)
		hit = Vector2i(wave.events.size() - 1, 0)
	selected_index = hit.x
	held = hit.y
	var e := wave.events[hit.x]
	if e.path.is_empty():
		grab_offset = to_canvas(spawn_point(e, held)) - at
	else: # any enemy on a path moves the whole group
		held = 0
		grab_offset = to_canvas(Vector2(e.x, e.delay)) - at
	selected.emit(selected_index)


func release() -> void:
	if held == -1 and held_point == -1:
		return
	held = -1
	held_point = -1
	queue_redraw()
	if dragging or placed:
		edited.emit()
	dragging = false


## Adds a path point: in between if clicked near the curve, otherwise at the end. Then holds it.
func add_path_point(at: Vector2) -> void:
	var e := selected_group()
	var line := e.curve()
	held_point = e.path.size()
	var best := 12.0
	for i in line.size():
		var distance := at.distance_to(to_canvas(Vector2(e.x, e.delay) + line[i]))
		if distance < best:
			best = distance
			held_point = mini(maxi(i - 1, 0) / SpawnEvent.PATH_STEPS, e.path.size() - 1)
	var path := e.path.duplicate() # always a new array: undo copies may share the old one
	path.insert(held_point, snap_point(from_canvas(at), false) - Vector2(e.x, e.delay))
	e.path = path
	moved.emit()


## Same for a route.
func add_route_point(at: Vector2) -> void:
	var e := selected_group()
	var line := SpawnEvent.smooth(e.route)
	held_point = e.route.size()
	var best := 12.0
	for i in line.size():
		var distance := at.distance_to(route_to_canvas(line[i]))
		if distance < best:
			best = distance
			held_point = mini(maxi(i - 1, 0) / SpawnEvent.PATH_STEPS + 1, e.route.size() - 1)
	var route := e.route.duplicate()
	route.insert(held_point, canvas_to_route(at, false))
	e.route = route
	moved.emit()


## Removing the last point turns the group back into a straight line.
func remove_path_point(i: int) -> void:
	if route_view():
		if selected_group().route.size() > 2: # a route needs two ends
			var route := selected_group().route.duplicate()
			route.remove_at(i)
			selected_group().route = route
			edited.emit()
		return
	var path := selected_group().path.duplicate()
	path.remove_at(i)
	selected_group().path = path
	edited.emit()


## The first enemy moves the whole group. Any other one stretches it: spacing and timing.
func drag(at: Vector2, free: bool) -> void:
	var e := wave.events[selected_index]
	var point := snap_point(from_canvas(at + grab_offset), free)
	if held_point >= 0 and not e.route.is_empty():
		var route := e.route.duplicate()
		route[held_point] = canvas_to_route(at + grab_offset, free)
		e.route = route
	elif held_point >= 0:
		var path := e.path.duplicate()
		path[held_point] = point - Vector2(e.x, e.delay)
		e.path = path
	elif held == 0:
		if e.route.is_empty(): # otherwise the route decides
			e.x = point.x
		e.delay = point.y
	else:
		if e.route.is_empty():
			e.x_step = snappedf((point.x - e.x) / held, 0.001)
		e.interval = snappedf(maxf(point.y - e.delay, 0.0) / held, 0.001)
	moved.emit()


func snap_point(point: Vector2, free: bool) -> Vector2:
	return Vector2(
		snappedf(clampf(point.x, 0.0, 1.0), 0.01 if free else SNAP_X),
		snappedf(maxf(point.y, 0.0), 0.01 if free else SNAP_TIME))


func wheel(direction: float, zoom: bool) -> void:
	if zoom:
		pixels_per_second = clampf(pixels_per_second * (1.0 + 0.2 * direction), 10.0, 160.0)
	else:
		scroll = maxf(scroll + direction * 40.0 / pixels_per_second, 0.0)
	queue_redraw()


func _draw() -> void:
	var area := Rect2(Vector2.ZERO, size)
	draw_rect(area, Palette.color(Palette.NAVY))
	if wave and route_view():
		draw_route()
		return
	if floor_texture:
		draw_floor(area)
	draw_grid()
	if wave == null:
		return
	for i in wave.events.size():
		if i != selected_index:
			draw_group(i)
	if selected_index >= 0 and selected_index < wave.events.size():
		draw_group(selected_index)
	elif wave.events.is_empty():
		text(Vector2(0, size.y / 2.0), "Pick an enemy above,\nthen click here to place it", Palette.color(Palette.WHITE), size.x)


## A see-through mesh that darkens what's under it without mixing any new colours.
static func mesh(swatch: int) -> ImageTexture:
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Palette.color(swatch))
	image.set_pixel(0, 0, Color.TRANSPARENT)
	return ImageTexture.create_from_image(image)


func draw_floor(area: Rect2) -> void:
	draw_texture_rect(floor_texture, area, true)
	draw_texture_rect(floor_mesh, area, true)


func draw_route() -> void:
	var e := selected_group()
	var color := Palette.color(COLORS[selected_index % COLORS.size()])
	if floor_texture:
		draw_floor(screen_rect())
	draw_rect(screen_rect(), Palette.color(Palette.YELLOW), false, 1.0)
	text(Vector2(0, 14), "GAME SCREEN: where this group flies", Palette.color(Palette.YELLOW), size.x)
	text(Vector2(0, size.y - 8), "Click empty space to go back", Palette.color(Palette.WHITE), size.x)
	var line := PackedVector2Array()
	for point in SpawnEvent.smooth(e.route):
		line.append(route_to_canvas(point))
	draw_polyline(line, color, 2.0)
	for i in range(SpawnEvent.PATH_STEPS / 2, line.size(), SpawnEvent.PATH_STEPS): # arrows
		var way := line[i - 1].direction_to(line[i])
		if way != Vector2.ZERO:
			for turn in [2.5, -2.5]:
				draw_line(line[i], line[i] + way.rotated(turn) * 9.0, color, 2.0)
	for i in e.route.size():
		draw_diamond(route_to_canvas(e.route[i]).round())
	text(line[0] + Vector2(10, -6), "START", Palette.color(Palette.WHITE))


func draw_diamond(at: Vector2) -> void:
	for radius in [7, 5]:
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, 0),
			at + Vector2(0, radius), at + Vector2(-radius, 0)]), Palette.color(Palette.BLACK if radius == 7 else Palette.WHITE))


## Drawn as thin boxes, because one pixel lines can fall between pixels and vanish.
func draw_grid() -> void:
	for i in range(1, 10):
		var x := roundf(size.x * i / 10.0)
		draw_rect(Rect2(x, 0, 1, size.y), Palette.color(Palette.VIOLET if i == 5 else Palette.INDIGO))
	var every := 1 if pixels_per_second >= 20.0 else 5
	var second := ceili(scroll)
	while true:
		var y := roundf(to_canvas(Vector2(0, second)).y)
		if y < 0.0:
			break
		if second == 0:
			draw_rect(Rect2(0, y, size.x, 1), Palette.color(Palette.YELLOW))
			text(Vector2(3, y + 14), "WAVE START", Palette.color(Palette.YELLOW))
		elif second % every == 0:
			draw_rect(Rect2(0, y, size.x, 1), Palette.color(Palette.INDIGO))
			text(Vector2(3, y - 2), "%ds" % second, Palette.color(Palette.SILVER))
		second += 1


func draw_group(index: int) -> void:
	var e := wave.events[index]
	var is_selected := index == selected_index
	var color := Palette.color(COLORS[index % COLORS.size()])
	var bad := wrong_view(e)
	var spawns := e.spawns()
	var line := PackedVector2Array()
	if e.path.is_empty():
		for spawn in spawns:
			line.append(to_canvas(Vector2(spawn.x, spawn.y)))
	else:
		for point in e.curve():
			line.append(to_canvas(Vector2(e.x, e.delay) + point))
	if line.size() > 1:
		draw_polyline(line, color, 2.0 if is_selected else 1.0)
	for k in spawns.size():
		var at := to_canvas(Vector2(spawns[k].x, spawns[k].y)).round()
		var icon: Texture2D
		if e.enemy and catalog.has(e.enemy.resource_path):
			icon = catalog[e.enemy.resource_path].icon
		if icon:
			var fit := minf(1.0, 32.0 / maxf(icon.get_width(), icon.get_height()))
			var icon_size := icon.get_size() * fit
			draw_texture_rect(icon, Rect2(at - icon_size / 2.0, icon_size), false,
				Palette.color(Palette.SCARLET) if bad else Palette.color(Palette.WHITE))
		else:
			draw_circle(at, 7.0, color)
		if bad:
			text(at + Vector2(-2, 4), "!", Palette.color(Palette.WHITE))
		if is_selected:
			draw_rect(Rect2(at - Vector2(13, 13), Vector2(26, 26)), color, false, 2.0 if k == 0 else 1.0)
			if wave.mode7:
				text(at + Vector2(16, 4), "h%.2f" % spawns[k].z, color)
	if is_selected:
		for i in e.path.size():
			draw_diamond(to_canvas(path_point(e, i)).round())


func text(at: Vector2, words: String, color: Color, width := -1.0) -> void:
	var font := get_theme_default_font()
	var font_size := get_theme_default_font_size()
	var align := HORIZONTAL_ALIGNMENT_LEFT if width < 0.0 else HORIZONTAL_ALIGNMENT_CENTER
	draw_multiline_string_outline(font, at, words, align, width, font_size, -1, 4, Palette.color(Palette.BLACK))
	draw_multiline_string(font, at, words, align, width, font_size, -1, color)
