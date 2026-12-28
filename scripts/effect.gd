class_name Effect
extends Node2D
## Short-lived hit sparks, rings and explosions, animated from the sprite sheet's effect sprites
## at a low frame rate: nothing fades or scales smoothly.

enum Kind { SPARK, WEAK_SPARK, FIZZLE, RING, SQUARE_RING, BALL, EXPLOSION, BIG_EXPLOSION }

const SHEET := preload("res://assets/zapper!.png")
const FPS := 20.0
const PIXEL := 2.0 ## Screen pixels per sprite pixel, unless the source is drawn bigger (the boss).
const Z := 8 ## Over enemies, but under the ship (9) and bullets (10), so danger is never hidden.

## The small white sprites under the white bullet. They get tinted.
const PLUS := Rect2(48, 128, 8, 8)
const STAR := Rect2(56, 128, 8, 8)
const DOTS := Rect2(64, 128, 8, 8)
const SMALL_BALL := Rect2(48, 136, 8, 8)
const SQUARE := Rect2(56, 136, 8, 8)
const CROSS := Rect2(64, 136, 8, 8)
## The explosion graphic. The white ball only shows when something dies (see die).
const BALL := Rect2(72, 120, 24, 24)
const SMALL_BLAST := Rect2(96, 120, 24, 24)
const BIG_BLAST := Rect2(120, 120, 24, 24)
const NOTHING := Rect2()

## Sprite shown on each frame. Blasts blink out at the end.
const TWINKLE: Array[Rect2] = [PLUS, STAR, DOTS]
const FIZZLE: Array[Rect2] = [SMALL_BALL, STAR, DOTS]
const WEAK_HIT: Array[Rect2] = [CROSS, CROSS, STAR, DOTS]
const RING: Array[Rect2] = [SMALL_BALL, SMALL_BALL, SMALL_BALL, STAR, PLUS, DOTS]
const SQUARE_RING: Array[Rect2] = [SQUARE, SQUARE, SQUARE, SMALL_BALL, PLUS, DOTS]
const DEATH_BALL: Array[Rect2] = [BALL, BALL]
const BLAST: Array[Rect2] = [SMALL_BLAST, SMALL_BLAST, BIG_BLAST, BIG_BLAST, BIG_BLAST, NOTHING, BIG_BLAST, NOTHING, SMALL_BLAST]

const RING_SPRITES := 8
const BIG_BLASTS := 7 ## Blasts in a big explosion.
const BIG_SCATTER := 18.0 ## How far from the middle they go off, in sprite pixels.

## Tints for the white sprites, by bullet type. The blasts are drawn as they are on the sheet.
static var COLORS := {
	Bullet.Type.RED: Palette.color(Palette.CRIMSON),
	Bullet.Type.BLUE: Palette.color(Palette.CYAN),
	Bullet.Type.YELLOW: Palette.color(Palette.YELLOW),
	Bullet.Type.GREEN: Palette.color(Palette.LIME),
	Bullet.Type.PURPLE: Palette.color(Palette.LILAC),
	Bullet.Type.ORANGE: Palette.color(Palette.ORANGE),
	Bullet.Type.WHITE: Palette.color(Palette.WHITE),
}

static var _white: ShaderMaterial
static var _hurt: ShaderMaterial
static var _snap: ShaderMaterial

var kind := Kind.SPARK
var color := Color.WHITE
var frame := 0 ## Below 0 = hasn't started yet.
var frames := 0
var delay := 0
var age := 0.0
var blasts: Array[Vector3] = [] ## Explosions: x, y and starting frame of each blast.


## Shows an effect where a node is on screen, taking mode 7 into account.
## offset is in screen pixels, start_delay in effect frames.
static func spawn(source: Node2D, effect_kind: Kind, tint := Color.WHITE, offset := Vector2.ZERO, start_delay := 0) -> void:
	var effect := Effect.new()
	effect.kind = effect_kind
	effect.color = tint
	effect.delay = start_delay
	effect.frame = -start_delay
	var spot := Vector3(source.global_position.x, source.global_position.y, 1.0)
	var mode7: Mode7 = source.get_tree().get_first_node_in_group("mode7")
	var alt = source.get("alt")
	if mode7:
		spot = mode7.project(source.global_position, alt if alt != null else 0.0)
	effect.position = ((Vector2(spot.x, spot.y) + offset * spot.z) / PIXEL).round() * PIXEL
	effect.scale = Vector2.ONE * maxf(PIXEL, floorf(source.global_scale.x)) * spot.z
	source.get_parent().add_child(effect)


## Something died: a flash of the white ball, and then the explosion.
static func die(source: Node2D, explosion := Kind.EXPLOSION, offset := Vector2.ZERO) -> void:
	spawn(source, Kind.BALL, Color.WHITE, offset)
	spawn(source, explosion, Color.WHITE, offset, DEATH_BALL.size())


## Paints a sprite solid white: the palette swap flash. Set material back to null to undo.
static func white_material() -> ShaderMaterial:
	if _white == null:
		_white = ShaderMaterial.new()
		_white.shader = preload("res://scripts/white_flash.gdshader")
		_white.set_shader_parameter("flash_color", Palette.color(Palette.WHITE))
	return _white


## Tints a sprite red using only palette colours. Set material back to null to undo.
static func hurt_material() -> ShaderMaterial:
	if _hurt == null:
		_hurt = tint_material(Palette.color(Palette.PINK))
	return _hurt


## Keeps tinted sprites on the palette, including their gray pixels.
static func snap_material() -> ShaderMaterial:
	if _snap == null:
		_snap = tint_material(Color.WHITE)
	return _snap


## outline: replaces the sprite's gray outline. Transparent = tint it like the rest.
static func tint_material(tint: Color, outline := Color.TRANSPARENT) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = preload("res://scripts/palette_tint.gdshader")
	made.set_shader_parameter("palette", Palette.TEXTURE)
	made.set_shader_parameter("tint", tint)
	made.set_shader_parameter("outline", outline)
	return made


func _ready() -> void:
	z_index = Z
	material = snap_material()
	match kind:
		Kind.EXPLOSION:
			blasts = [Vector3.ZERO]
			frames = BLAST.size()
		Kind.BIG_EXPLOSION: # one in the middle, then the rest go off around it
			for i in BIG_BLASTS:
				var spot := Vector2.from_angle(i * TAU * 0.4) * randf_range(0.6, 1.0) * BIG_SCATTER if i > 0 else Vector2.ZERO
				blasts.append(Vector3(roundf(spot.x), roundf(spot.y), i))
			frames = BLAST.size() + BIG_BLASTS - 1
		_:
			frames = animation().size()


func _process(delta: float) -> void:
	age += delta
	var now := int(age * FPS) - delay
	if now == frame:
		return
	frame = now
	if frame >= frames:
		queue_free()
	else:
		queue_redraw()


func animation() -> Array[Rect2]:
	match kind:
		Kind.WEAK_SPARK:
			return WEAK_HIT
		Kind.FIZZLE:
			return FIZZLE
		Kind.RING:
			return RING
		Kind.SQUARE_RING:
			return SQUARE_RING
		Kind.BALL:
			return DEATH_BALL
		Kind.EXPLOSION, Kind.BIG_EXPLOSION:
			return BLAST
	return TWINKLE


func _draw() -> void:
	if frame < 0:
		return
	match kind:
		Kind.EXPLOSION, Kind.BIG_EXPLOSION:
			for blast in blasts:
				stamp(frame - int(blast.z), Vector2(blast.x, blast.y))
		Kind.RING, Kind.SQUARE_RING:
			for i in RING_SPRITES:
				stamp(frame, Vector2.from_angle(i * TAU / RING_SPRITES) * (6.0 + frame * 3.0))
		Kind.WEAK_SPARK: # a cross with twinkles flying off its corners
			stamp(frame, Vector2.ZERO)
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				if frame > 0:
					stamp(frame, corner * (2.0 + frame * 2.0), TWINKLE, 1)
		_:
			stamp(frame, Vector2.ZERO)


## Draws one frame of an animation centred on a spot. Frames outside of it draw nothing.
func stamp(at_frame: int, center: Vector2, sprites := animation(), skip := 0) -> void:
	at_frame -= skip
	if at_frame < 0 or at_frame >= sprites.size() or sprites[at_frame] == NOTHING:
		return
	var region := sprites[at_frame]
	draw_texture_rect_region(SHEET, Rect2((center - region.size / 2.0).round(), region.size), region, color)
