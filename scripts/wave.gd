class_name Wave
extends Resource
## A group of spawn events that play together.

@export var events: Array[SpawnEvent] = []
@export var wait_for_clear := true ## Don't start the next wave until every enemy is gone.
@export var pause_after := 3.0 ## Breather (seconds) before the next wave.
@export var mode7 := false ## Play this wave in mode 7. Switches during the transition before the wave if needed.
