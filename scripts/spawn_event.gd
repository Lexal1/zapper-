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
