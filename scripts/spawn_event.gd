class_name SpawnEvent
extends Resource
## One line of a wave: "spawn COUNT of ENEMY, starting DELAY seconds in, one every INTERVAL".

@export var enemy: PackedScene
@export var delay := 0.0 ## Seconds after the wave starts.
@export var count := 1
@export var interval := 0.4 ## Seconds between each enemy.
@export_range(0.0, 1.0) var x := 0.5 ## Spawn position across the screen (0 = left, 1 = right).
@export_range(-1.0, 1.0) var x_step := 0.0 ## Added to x for each next enemy (makes lines/diagonals).
@export_range(0.0, 1.0) var height := 0.4 ## Mode 7 waves: how high they fly (0 = just over the floor, 1 = top of the screen).
@export_range(-1.0, 1.0) var height_step := 0.0 ## Added to height for each next enemy.
@export var bonus := false ## Shooting down the whole group scores the enemy's group_bonus.
## Optional curve to spawn along, instead of x_step and interval. Each point is (screens to the right
## of x, seconds after delay). It starts at x and delay, and enemies are spread evenly along it.
@export var path := PackedVector2Array()
## The way popcorn flies: points on the screen from (0, 0) = top left to (1, 1) = bottom right.
## They all start at the first point and follow each other. Empty = the enemy's own default.
@export var route := PackedVector2Array()

const PATH_STEPS := 16 ## Straight pieces per curve section.
const SECONDS_PER_SCREEN := 7.0 ## How much time counts as the width of the screen when spacing enemies evenly.


## Where and when each enemy spawns: (x across the screen, seconds into the wave, height).
func spawns() -> Array[Vector3]:
	var spots := PackedVector2Array()
	if path.is_empty():
		for k in count:
			spots.append(Vector2(x_step, interval) * k)
	else:
		spots = spread_along(curve())
	var found: Array[Vector3] = []
	for k in count:
		found.append(Vector3(clampf(x + spots[k].x, 0.0, 1.0), maxf(delay + spots[k].y, 0.0),
			clampf(height + height_step * k, 0.0, 1.0)))
	return found


## The path as a smooth line through all its points, still relative to x and delay.
func curve() -> PackedVector2Array:
	var points := PackedVector2Array([Vector2.ZERO])
	points.append_array(path)
	return smooth(points)


## A smooth line through some points, with PATH_STEPS pieces between each two.
static func smooth(points: PackedVector2Array) -> PackedVector2Array:
	var line := points.slice(0, 1)
	for i in points.size() - 1:
		var before := points[maxi(i - 1, 0)]
		var after := points[mini(i + 2, points.size() - 1)]
		for step in range(1, PATH_STEPS + 1):
			line.append(points[i].cubic_interpolate(points[i + 1], before, after, float(step) / PATH_STEPS))
	return line


## One spot per enemy, evenly spaced from the start of a line to its end.
func spread_along(line: PackedVector2Array) -> PackedVector2Array:
	var metric := Vector2(SECONDS_PER_SCREEN, 1.0)
	var lengths := PackedFloat32Array([0.0]) # distance travelled at each point of the line
	for i in range(1, line.size()):
		lengths.append(lengths[i - 1] + ((line[i] - line[i - 1]) * metric).length())
	var spots := PackedVector2Array()
	var i := 1
	for k in count:
		var goal := lengths[-1] * k / maxi(count - 1, 1)
		while i < line.size() - 1 and lengths[i] < goal:
			i += 1
		var piece := lengths[i] - lengths[i - 1]
		spots.append(line[i - 1].lerp(line[i], clampf((goal - lengths[i - 1]) / piece, 0.0, 1.0) if piece > 0.0 else 0.0))
	return spots
