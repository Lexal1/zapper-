extends CanvasLayer
## Freezes the whole game while paused. Always processes, so it can hear the button to unpause.

@onready var pause_sfx: AudioStreamPlayer = $PauseSfx


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	var paused := not get_tree().paused
	get_tree().paused = paused
	visible = paused
	pause_sfx.play()
