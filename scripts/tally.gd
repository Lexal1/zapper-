extends Label
## End of level tally: multiplies the score by the lives left. The multiplier ticks
## up one life at a time, then the score races up to the new total.

signal life_counted
signal score_counted(shown: int)

@export var count_time := 1.25 ## Seconds the score takes to count up to its multiplied total.

const TICK := 0.06 ## Seconds between blips (and colour flashes) while counting.
const COLORS: Array[Color] = [Color.WHITE, Color("ffe040"), Color("ff9030"), Color("60e0ff")]

var last_tick := -1

@onready var blip_sfx: AudioStreamPlayer = $BlipSfx


## Await this, then call show_total.
func count_up(base: int, multiplier: int) -> void:
	text = "%d" % base
	show()
	await get_tree().create_timer(0.5).timeout
	for i in multiplier:
		text = "%d x %d" % [base, i + 1]
		play_blip(1.0 + i * 0.2)
		Hud.pop(self, 1.4, true)
		life_counted.emit()
		await get_tree().create_timer(0.4).timeout
	await get_tree().create_timer(0.25).timeout

	var total := base * multiplier
	if total > base:
		var count := create_tween()
		count.tween_method(show_count.bind(base, total), 0.0, 1.0, count_time)
		await count.finished


func show_total(total: int) -> void:
	text = "TOTAL %d" % total
	modulate = COLORS[1]
	Hud.pop(self, 1.6, true)


## One frame of the count up; progress goes from 0 to 1.
func show_count(progress: float, from: int, to: int) -> void:
	var shown := from + roundi((to - from) * ease(progress, -1.6)) # ease in and out
	text = "%d" % shown
	var tick := int(progress * count_time / TICK)
	if tick != last_tick:
		last_tick = tick
		modulate = COLORS[tick % COLORS.size()]
		play_blip(1.0 + progress)
	score_counted.emit(shown)


func play_blip(pitch: float) -> void:
	blip_sfx.pitch_scale = pitch
	blip_sfx.play()
