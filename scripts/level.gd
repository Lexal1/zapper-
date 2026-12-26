class_name Level
extends Resource
## A list of waves played in order, plus how the stage looks and starts.

@export var waves: Array[Wave] = []
@export var loop := false ## Start over from wave 1 when finished.
@export var background: Texture2D ## Scrolling floor tile (64x64). Empty = keep the previous one.
@export var music: AudioStream ## Stage music. Empty = the default track (the Music node's stream in game.tscn).
@export var intro := true ## The ship flies in from the bottom before the music and waves start.
