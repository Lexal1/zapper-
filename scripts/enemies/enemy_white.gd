extends Enemy
## Drifter: floats straight down, spraying a fan of shots below it.

@export_range(0.0, 1.0) var mixed_drop_chance := 0.5 ## Chance to drop the third colour when the player holds two different ones.


func fire_volley() -> void:
	fan(PI / 2) # straight down


## Without an outline it helps with the player's set instead: any colour to start one,
## the third of a kind to finish one, or sometimes the last colour for the mixed bonus.
func drop_powerup() -> void:
	if outline != Bullet.Outline.NONE:
		super()
		return
	var held: Array[Bullet.Type] = get_tree().get_first_node_in_group("powerup_slots").powerups
	if held.is_empty():
		spawn_powerup(Powerup.FRAMES.keys().pick_random())
	elif held.size() == 2 and held[0] == held[1]:
		spawn_powerup(held[0])
	elif held.size() == 2 and randf() < mixed_drop_chance:
		for type: Bullet.Type in Powerup.FRAMES:
			if type not in held:
				spawn_powerup(type)
