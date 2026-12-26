class_name Wave
extends Resource
## A group of spawn events that play together.

@export var events: Array[SpawnEvent] = []
@export var wait_for_clear := true ## Don't start the next wave until every enemy is gone.
@export var pause_after := 3.0 ## Breather (seconds) before the next wave.
@export_range(0.0, 1.0) var revenge_chance := 0.0 ## Chance for each enemy shot down to fire a white bullet at the player.
@export var mode7 := false ## Play this wave in mode 7. Switches during the transition before the wave if needed.
