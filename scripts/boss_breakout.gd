extends Boss
## Breakout boss: this is the ball. The ship is the paddle, and bouncing the ball into the bars is the
## only way to break them. Shooting the ball knocks it back up too. It speeds up as they go, and blows up with the last one.
## Dropping it off the bottom of the screen costs a life.

enum Stage { ENTER, SERVE, PLAY, LOST, EXPLODE }

const BAR := preload("res://scenes/enemies/breakout_bar.tscn")
const OUTLINES := { Palette.CYAN: Palette.INDIGO, Palette.LIME: Palette.SEA_GREEN} ## Bar colours that get an outline of their own, instead of a darker shade.
const SHOT_WIDTH := 26.0 ## A shot this far off the middle of the ball knocks it away at the full angle.
const KNOCK_GAP := 0.6 ## Least seconds between knocks from shots, so rapid fire can't pin it to the ceiling.
const MAX_MISSES := 4 ## Knocks in a row without breaking a bar before the aim help steps in early.
const ENTER_DROP := 200.0 ## How far above their places the bars start out.
const MAX_ANGLE := deg_to_rad(60) ## Steepest sideways bounce off the ship, so the ball never gets stuck going sideways.
const SERVE_ANGLE := deg_to_rad(20) ## Most a served ball leans to either side.
const BLASTS := 8 ## Little explosions before the big one.
const BLAST_GAP := 0.125 ## Seconds between them.

@export_group("Bars")
@export var columns := 6 ## Leaves a lane on both sides, clear of the powerup slots, for sneaking the ball over the top.
@export var spacing := Vector2(76.0, 28.0) ## From the middle of one bar to the next, in screen pixels.
@export var top_y := 84.0 ## Height of the top row.
@export var row_swatches: Array[int] = [Palette.CRIMSON, Palette.ORANGE, Palette.YELLOW, Palette.LIME, Palette.CYAN] ## Palette colour of each row, from the top down.

@export_group("Ball")
@export var slow_speed := 210.0 ## With every bar still there.
@export var fast_speed := 400.0 ## With one bar left.
@export var serve_y := 240.0 ## Height it's served from.
@export var serve_time := 1.0 ## Seconds it blinks in place before it's off.
@export var lost_time := 1.0 ## Seconds before a dropped ball comes back.
@export var catch_size := Vector2(36.0, 14.0) ## How far from the ship's middle it still bounces the ball. Generous, to go easy on people.
@export var help_bars := 6 ## With this few bars left, knocks from the ship or its shots bend toward the nearest one, so the end doesn't drag. 0 = off.
@export_range(0.0, 60.0, 1.0, "radians_as_degrees") var help_angle := deg_to_rad(25) ## The most they bend, times the bounces since a bar last broke. So it always gets there.

var stage := Stage.ENTER:
	set(value):
		stage = value
		collision_layer = 2 if value == Stage.PLAY else 0 # shots only hit it in play
var timer := 0.0 ## Seconds left of a stage that waits.
var bars := {} ## Every bar left -> its palette swatch.
var bar_total := 0
var drop := ENTER_DROP ## How far the bars still have to come down.
var direction := Vector2.DOWN
var combo := 0 ## Bars broken since the ship or a shot last hit the ball. Each one sounds higher.
var misses := 0 ## Knocks from the ship or its shots since a bar last broke.
var next_knock := 0.0 ## Age at which shots can knock it again.
var blasts_left := BLASTS

@onready var radius: float = ($CollisionShape2D.shape as CircleShape2D).radius * scale.x
@onready var bounce_sfx: AudioStreamPlayer = $BounceSfx


func _ready() -> void:
	super()
	sprite.hide()
	position = serve_spot()
	for row in row_swatches.size():
		var material_for_row := bar_material(row_swatches[row])
		for column in columns:
			var bar: BreakoutBar = BAR.instantiate()
			bar.position = Vector2(position.x + (column - (columns - 1) / 2.0) * spacing.x, top_y + row * spacing.y - drop)
			bar.get_node("Sprite2D").material = material_for_row
			bars[bar] = row_swatches[row]
			get_parent().add_child.call_deferred(bar) # deferred: the parent is still busy adding the ball
	bar_total = bars.size()


## It has no health to run out of, so it only blinks while it's blowing up.
func blink_speed() -> float:
	return 12.0 if stage == Stage.EXPLODE else 0.0


func bar_material(swatch: int) -> ShaderMaterial:
	var outline_color := Palette.color(OUTLINES[swatch]) if swatch in OUTLINES else Color.TRANSPARENT
	return Effect.tint_material(Palette.color(swatch), outline_color)


func move(delta: float) -> void:
	timer -= delta
	match stage:
		Stage.ENTER:
			var step := minf(speed * delta, drop)
			drop -= step
			for bar: BreakoutBar in bars:
				bar.position.y += step
			if drop <= 0.0:
				serve()
		Stage.SERVE:
			sprite.visible = int(timer * 10.0) % 2 == 0
			if timer <= 0.0:
				sprite.show()
				stage = Stage.PLAY
		Stage.PLAY:
			fly(delta)
		Stage.LOST:
			if timer <= 0.0 and not get_player().dead:
				serve()
		Stage.EXPLODE:
			explode()


func serve_spot() -> Vector2:
	return Vector2(get_viewport_rect().size.x / 2.0, serve_y)


## Blinks under the bars for a moment, then heads down.
func serve() -> void:
	stage = Stage.SERVE
	timer = serve_time
	combo = 0
	position = serve_spot()
	direction = Vector2.DOWN.rotated(randf_range(-SERVE_ANGLE, SERVE_ANGLE))


## The fewer bars, the faster.
func ball_speed() -> float:
	return remap(bars.size(), bar_total, 1, slow_speed, fast_speed) if bar_total > 1 else slow_speed


func fly(delta: float) -> void:
	position += direction * ball_speed() * delta
	bounce_off_walls()
	bounce_off_ship()
	bounce_off_bars()
	if stage == Stage.PLAY and position.y + radius >= get_viewport_rect().size.y:
		lose()


func bounce_off_walls() -> void:
	var right := get_viewport_rect().size.x - radius
	if position.x < radius:
		direction.x = absf(direction.x)
	elif position.x > right:
		direction.x = -absf(direction.x)
	if position.y < radius:
		direction.y = absf(direction.y)
	position = Vector2(clampf(position.x, radius, right), maxf(position.y, radius))


## Always sends it back up. Where it lands on the ship decides the angle, like a paddle.
func bounce_off_ship() -> void:
	var player := get_player()
	if direction.y <= 0.0 or player == null or player.dead:
		return
	var off := position - player.position
	if absf(off.x) > catch_size.x + radius / 2.0 or absf(off.y) > catch_size.y + radius:
		return
	knock_up(off.x / catch_size.x)
	Effect.spawn(self, Effect.Kind.SPARK, Color.WHITE, Vector2(0.0, radius))


## Shots don't hurt it, but they bounce it back up like the ship does, away from the side they came from.
func damage(_amount: float, _type: Bullet.Type) -> void:
	var player := get_player()
	if stage != Stage.PLAY or direction.y <= 0.0 or player == null or age < next_knock:
		return
	flash = FLASH_TIME
	sprite.material = Effect.white_material()
	next_knock = age + KNOCK_GAP
	knock_up((position.x - player.position.x) / SHOT_WIDTH)


## side: how far to the side it was hit, from -1 to 1. 0 sends it straight up.
func knock_up(side: float) -> void:
	var angle := clampf(side, -1.0, 1.0) * MAX_ANGLE
	misses += 1
	if help_bars > 0 and (bars.size() <= help_bars or misses > MAX_MISSES):
		angle = move_toward(angle, clampf(angle_to_bar(), -MAX_ANGLE, MAX_ANGLE), help_angle * misses)
	direction = Vector2.UP.rotated(angle)
	combo = 0
	bounce_sfx.play()


## Which way the nearest bar is, from straight up.
func angle_to_bar() -> float:
	var nearest := Vector2.INF
	for bar: BreakoutBar in bars:
		var way := bar.position - position
		if way.length_squared() < nearest.length_squared():
			nearest = way
	return Vector2.UP.angle_to(nearest)


## Breaks the nearest bar it's running into and bounces off.
func bounce_off_bars() -> void:
	var hit_bar: BreakoutBar = null
	var normal := Vector2.ZERO
	var nearest := radius
	for bar: BreakoutBar in bars:
		var area := bar.area()
		var gap := position - position.clamp(area.position, area.end)
		var away := gap.normalized() if gap != Vector2.ZERO else -direction
		if gap.length() < nearest and direction.dot(away) < 0.0: # not one it's already leaving
			nearest = gap.length()
			normal = away
			hit_bar = bar
	if hit_bar == null:
		return
	# Turn around on the side it hit. On a corner, that only counts if it was heading that way.
	var axis := normal.abs().max_axis_index()
	if direction[axis] * normal[axis] >= 0.0:
		axis = 1 - axis
	direction[axis] *= -1.0
	break_bar(hit_bar)


func break_bar(bar: BreakoutBar) -> void:
	bar.shatter(bars[bar])
	bars.erase(bar)
	combo += 1
	misses = 0
	get_tree().call_group("game", "add_score", points_for(bar_total - bars.size()) - points_for(bar_total - bars.size() - 1))
	get_tree().call_group("game", "enemy_killed", combo)
	if bars.is_empty():
		defeat()


## What breaking this many bars is worth altogether. Every bar is an equal share of the boss's points,
## and counting up from the total keeps rounding from losing any.
func points_for(broken: int) -> int:
	@warning_ignore("integer_division")
	return points * broken / bar_total


## Dropped: costs a life, even if the ship is still blinking from an earlier hit.
func lose() -> void:
	stage = Stage.LOST
	timer = lost_time
	sprite.hide()
	Effect.spawn(self, Effect.Kind.EXPLOSION)
	var player := get_player()
	if player:
		player.invuln = 0.0
		player.hit()


## That was the last bar: stop dead, then go up in smoke.
func defeat() -> void:
	stage = Stage.EXPLODE
	timer = 0.0
	died.emit()
	get_tree().call_group("game", "boss_defeated")


## A string of little explosions, then the big one.
func explode() -> void:
	if timer > 0.0:
		return
	timer = BLAST_GAP
	if blasts_left > 0:
		blasts_left -= 1
		var spot := Vector2(randf_range(-radius, radius), randf_range(-radius, radius))
		Effect.spawn(self, Effect.Kind.EXPLOSION, Color.WHITE, spot)
		get_tree().call_group("game", "small_blast")
		return
	Effect.die(self, Effect.Kind.BIG_EXPLOSION)
	get_tree().call_group("game", "big_blast")
	queue_free()
