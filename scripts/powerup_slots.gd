extends VBoxContainer
## The HUD's row of canisters: collects powerups until there's a full set, then
## hands it to game.gd and starts over.

signal set_completed(collected: Array[Bullet.Type])

const POWERUP_SET := 3 ## Canisters in a set.
const PICKUP_PITCHES: Array[float] = [1.0, 1.26, 1.5] ## Pickup sound for each canister in the set: a rising major chord.
const EMPTY_SLOT := {
	Bullet.Type.YELLOW: Color(0.75, 0.6, 0.0, 0.35),
	Bullet.Type.BLUE: Color(0.0, 0.4, 0.85, 0.35),
	Bullet.Type.RED: Color(0.8, 0.05, 0.1, 0.35),
	Bullet.Type.WHITE: Color(0.6, 0.6, 0.7, 0.35),
} ## Tint of the empty slots for each ship type.
const SHEET_COLUMNS := 10
const SHEET_CELL := 24 ## Pixels per sprite sheet frame.

var powerups: Array[Bullet.Type] = [] ## Collected so far; used up at three.

@onready var slots: Array[Node] = get_children()
@onready var pickup_sfx: AudioStreamPlayer = $"../PickupSfx" ## Not a child, since those are all slots.
@onready var player: Node2D = get_tree().get_first_node_in_group("player")


func _ready() -> void:
	update_slots()


func collect_powerup(type: Bullet.Type) -> void:
	powerups.append(type)
	pickup_sfx.pitch_scale = PICKUP_PITCHES[powerups.size() - 1]
	pickup_sfx.play()
	update_slots()
	if powerups.size() < POWERUP_SET:
		return
	var collected := powerups.duplicate()
	powerups.clear()
	set_completed.emit(collected)
	# Leave the full set up for a moment, unless a new one has already started.
	await get_tree().create_timer(0.8, false).timeout
	if powerups.is_empty():
		update_slots()


func update_slots() -> void:
	for i in slots.size():
		var filled := i < powerups.size()
		# White has no canister of its own, so its empty slots borrow the yellow one.
		var frame: int = Powerup.FRAMES.get(powerups[i] if filled else player.bullet_type, Powerup.FRAMES[Bullet.Type.YELLOW])
		# The canisters share a sheet row, so only the region's x changes.
		var icon: AtlasTexture = slots[i].texture
		icon.region.position.x = frame % SHEET_COLUMNS * SHEET_CELL
		slots[i].modulate = Color.WHITE if filled else EMPTY_SLOT[player.bullet_type]
