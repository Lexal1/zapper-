extends Label
## End of level tally: multiplies the stage score by the lives left. The multiplier ticks
## up one life at a time, then the score races up to the new total.
## On game over it adds up the final score instead.

signal life_counted
signal score_counted(shown: int)

@export var count_time := 1.25 ## Seconds the score takes to count up to its multiplied total.

const TICK := 0.06 ## Seconds between blips (and colour flashes) while counting.
const COLORS: Array[int] = [Palette.WHITE, Palette.YELLOW, Palette.ORANGE, Palette.CYAN]

var last_tick := -1
var swatch := Palette.WHITE ## Its current colour. The HUD scores flash along with it.

@onready var blip_sfx: AudioStreamPlayer = $BlipSfx


## Await this, then call show_total.
func count_up(base: int, multiplier: int) -> void:
	text = "%d" % base
	show()
	await get_tree().create_timer(0.5, false).timeout
	for i in multiplier:
		text = "%d x %d" % [base, i + 1]
		play_blip(1.0 + i * 0.2)
		Hud.hop(self)
		life_counted.emit()
		await get_tree().create_timer(0.4, false).timeout
	await get_tree().create_timer(0.25, false).timeout

	var total := base * multiplier
	if total > base:
		await race(base, total)


## Game over: adds the last stage's score to the earlier stages' and races up to the sum.
## On the first stage there's nothing to add to, so it races up from 0. Await this, then call show_total.
func count_final(banked: int, stage: int) -> void:
	text = "%d" % banked
	show()
	await get_tree().create_timer(0.5, false).timeout
	if banked > 0 and stage > 0:
		text = "%d + %d" % [banked, stage]
		play_blip(1.0)
		Hud.hop(self)
		await get_tree().create_timer(0.8, false).timeout # time to read it
	if stage > 0:
		await race(banked, banked + stage)


func race(from: int, to: int) -> void:
	var count := create_tween()
	count.tween_method(show_count.bind(from, to), 0.0, 1.0, count_time)
	await count.finished


func show_total(total: int, title := "STAGE TOTAL") -> void:
	text = "%s %d" % [title, total]
	set_swatch(COLORS[1])
	Hud.hop(self, 12.0)


## One frame of the count up; progress goes from 0 to 1.
func show_count(progress: float, from: int, to: int) -> void:
	var shown := from + roundi((to - from) * ease(progress, -1.6)) # ease in and out
	text = "%d" % shown
	var tick := int(progress * count_time / TICK)
	if tick != last_tick:
		last_tick = tick
		set_swatch(COLORS[tick % COLORS.size()])
		play_blip(1.0 + progress)
	score_counted.emit(shown)


func set_swatch(value: int) -> void:
	swatch = value
	Hud.tint(self, swatch)


func play_blip(pitch: float) -> void:
	blip_sfx.pitch_scale = pitch
	blip_sfx.play()
