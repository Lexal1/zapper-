extends CanvasLayer
## Freezes the whole game while paused, and restarts it with the reset button.
## Always processes, so it can hear the buttons while paused.

@onready var pause_sfx: AudioStreamPlayer = $PauseSfx


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reset"):
		get_viewport().set_input_as_handled()
		reset()


func toggle() -> void:
	var paused := not get_tree().paused
	get_tree().paused = paused
	visible = paused
	pause_sfx.play()


## Starts the whole game over from the first stage.
func reset() -> void:
	get_tree().paused = false # the pause outlives the scene
	get_tree().reload_current_scene()
