extends Node2D
## Runs a play session: score, lives, powerup effects, game over and stage clear.
## The floor and mode 7 view live in mode7.gd, the on-screen display in hud.gd.

const STAGE_CLEAR := preload("uid://dyd7y2c4ro4cr")
const GAME_OVER := preload("uid://bryryhaeb6rt0")

@export var levels: Array[Level] = [] ## Stages, in order.
@export var blackout_time := 1.0 ## Seconds of black screen between stages.
@export var lives := 3
@export var music_stop_time := 2.5 ## Seconds the music takes to wind down on game over.
@export var game_over_fade_time := 2.0 ## Seconds the game over music takes to fade in, once the final score is counted.
@export var extra_life_score := 65536 ## An extra life every time the master score passes a multiple of this.
@export var mixed_set_score := 10000 ## Bonus for one of each powerup.
@export var same_type_score := 1000 ## Bonus for three powerups matching the ship's current type.

const GROUP_KILL_NOTES: Array[int] = [0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19, 21, 23, 24] ## Semitones the kill sound goes up by with each kill of a bonus group: a major scale. Stays on the last one.
const SHAKE_RATE := 30.0 ## Shake positions per second.
const SETTLE_FRAMES := 5 ## Frames of black before the first stage starts, while the game finishes loading.
const HIT_PAUSE := 0.1 ## Seconds the action nearly freezes when the player is hit.
const DEATH_PAUSE := 0.5 ## Same, when the boss dies or the player loses their last life.
const ALARM_BEATS := 2 ## The low health alarm sounds every this many beats of the music.
const ALARM_GAP := 0.25 ## Least seconds between alarms, so the music looping can't double one up.
const DEFAULT_BPM := 160.0 ## For music with no BPM in its import settings.
const MP3_DELAY := 0.03 ## MP3s start with a sliver of silence, so their beats land this much later.

var banked_score := 0 ## Final scores of the earlier stages added up. The master score is this plus the stage score.
var stage_score := 0 ## Points from the current stage. The only part the lives bonus multiplies.
var shown_stage_score := 0 ## What the HUD displays; lags behind stage_score while the tally counts up.
var extra_lives := 0 ## Extra lives earned from the master score so far.
var game_over := false
var can_retry := false ## The game over screen is done, and the retry prompt is up.
var stage_cleared := false
var level_index := 0
var alarm_on := false ## The boss is nearly dead.
var boss_wrecked := false ## The boss is falling apart, but hasn't blown up yet.
var alarm_step := -1 ## Which alarm slot of the music we're in.
var pauses := 0 ## Hit pauses so far, so an older one can't cut a newer one short.
var shake := 0.0 ## Seconds of screen shake left.
var shake_length := 1.0
var shake_size := 0.0 ## In pixels.

@onready var mode7: Mode7 = $SubViewportContainer
@onready var player: CharacterBody2D = $Player
@onready var hud: Hud = $HUD
@onready var tally: Label = $HUD/Tally
@onready var wave_runner: Node = $WaveRunner
@onready var blackout: ScreenFade = $Blackout
@onready var music: AudioStreamPlayer = $Music
@onready var default_music: AudioStream = music.stream ## For levels without their own.
@onready var explode_sfx: AudioStreamPlayer = $ExplodeSfx
@onready var kill_sfx: AudioStreamPlayer = $KillSfx
@onready var group_kill_sfx: AudioStreamPlayer = $GroupKillSfx ## Separate, so its pitch never bends the other kills.
@onready var type_change_fail_sfx: AudioStreamPlayer = $TypeChangeFailSfx
@onready var excellent_sfx: AudioStreamPlayer = $ExcellentSfx
@onready var enemy_shoot_sfx: AudioStreamPlayer = $EnemyShootSfx
@onready var extra_life_sfx: AudioStreamPlayer = $ExtraLifeSfx
@onready var alarm_sfx: AudioStreamPlayer = $AlarmSfx


func _ready() -> void:
	update_hud()
	if levels.is_empty():
		blackout.fade_in()
		return
	# Loading makes the first frames long, which would skip the start of the fade and the fly-in.
	blackout.black()
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	while get_tree().paused:
		await get_tree().process_frame
	start_level()
	blackout.fade_in()


func _process(delta: float) -> void:
	update_alarm()
	if can_retry:
		hud.flash_retry(music_beat())
	shake = maxf(shake - delta, 0.0)
	# Whole sprite pixels, and only upwards: the floor has spare rows at the bottom, so no edge shows.
	# Moves the playfield's canvas only, so positions, aiming and the HUD aren't affected.
	var down := int(shake * SHAKE_RATE) % 2 == 0
	var height := 0.0 if down else ceilf(shake_size * shake / shake_length / 2.0) * 2.0
	get_viewport().canvas_transform = Transform2D(0.0, Vector2(0.0, -height))


## The viewport and time scale outlive this scene (on a retry, or in the wave builder).
func _exit_tree() -> void:
	get_viewport().canvas_transform = Transform2D.IDENTITY
	Engine.time_scale = 1.0


func shake_screen(pixels: float, seconds: float) -> void:
	shake_size = pixels
	shake_length = seconds
	shake = seconds


## A short freeze that gives a hit (or a death) some weight.
func hit_pause(seconds := HIT_PAUSE) -> void:
	pauses += 1
	var id := pauses
	Engine.time_scale = 0.05
	await get_tree().create_timer(seconds, false, false, true).timeout
	if id == pauses:
		Engine.time_scale = 1.0


## The boss is on its last legs: sound the alarm until it (or the player) is done for.
func boss_weak() -> void:
	if game_over or stage_cleared:
		return
	alarm_on = true
	alarm_step = current_alarm_step() # wait for the next beat instead of starting between two


## Follows the music's own position rather than a timer, so it can't drift off the beat.
func update_alarm() -> void:
	if not alarm_on or not music.playing:
		return
	var step := current_alarm_step()
	if step == alarm_step:
		return
	alarm_step = step
	if not alarm_sfx.playing or alarm_sfx.get_playback_position() > ALARM_GAP:
		alarm_sfx.play()


## The music's position, counted in alarms.
func current_alarm_step() -> int:
	return floori(music_beat() / ALARM_BEATS)


## The music's position in beats.
func music_beat() -> float:
	var bpm: float = music.stream.get("bpm") if music.stream.get("bpm") else DEFAULT_BPM
	var time := music.get_playback_position() + AudioServer.get_time_since_last_mix()
	if music.stream is AudioStreamMP3:
		time -= MP3_DELAY
	return time * bpm / 60.0


## One of the little explosions on the boss's wreck. Each one cuts off the last one's sound.
func small_blast() -> void:
	player.die_sfx.play()


## The boss's wreck went up.
func big_blast() -> void:
	boss_wrecked = false
	player.die_sfx.stop()
	explode_sfx.play()
	shake_screen(12.0, 0.7)
	blackout.flash()


## Sets up the current stage, plays its intro if it has one, then starts the music and waves.
func start_level() -> void:
	var level := levels[level_index]
	stage_cleared = false
	mode7.set_background(level.background)
	player.reset()
	if level.intro:
		await player.fly_in()
	music.stream = level.music if level.music else default_music
	music.play()
	wave_runner.run(level)


## Fades to black, tidies up the old stage and starts the next one.
func next_level() -> void:
	level_index += 1
	await blackout.fade_out()
	bank_stage_score()
	music.stop()
	hud.banner.hide()
	tally.hide()
	for group in ["enemies", "enemy_bullets", "player_bullets", "powerups"]:
		get_tree().call_group(group, "queue_free")
	var black := get_tree().create_timer(blackout_time, false)
	await mode7.reset()
	if black.time_left > 0.0:
		await black.timeout
	start_level()
	blackout.fade_in()


func _unhandled_input(event: InputEvent) -> void:
	if can_retry and event.is_action_pressed("2"):
		get_tree().reload_current_scene()


## An enemy (not the boss) was shot down. In a group with a bonus, each kill sounds higher than the last.
func enemy_killed(group_kill := 0) -> void:
	if group_kill == 0:
		kill_sfx.play()
		return
	var note := GROUP_KILL_NOTES[mini(group_kill, GROUP_KILL_NOTES.size()) - 1]
	group_kill_sfx.pitch_scale = pow(2.0, note / 12.0)
	group_kill_sfx.play()


## Every enemy of a group with a bonus was shot down.
func group_cleared(bonus: int) -> void:
	if game_over:
		return
	if not stage_cleared: # don't cover up the stage clear banner
		hud.show_banner("BONUS +%d" % bonus, 1.2)
	excellent_sfx.play()
	add_score(bonus)


## An enemy fired a volley. Shared by all enemies, so it isn't cut off when the shooter dies.
func enemy_shot() -> void:
	enemy_shoot_sfx.play()


func add_score(points: int) -> void:
	stage_score += points
	shown_stage_score += points
	update_hud()
	award_extra_lives(banked_score + shown_stage_score)


## Moves the finished stage's score into the master score, so the next stage starts from 0.
func bank_stage_score() -> void:
	banked_score += stage_score
	stage_score = 0
	shown_stage_score = 0
	update_hud()


## Hands out any extra lives earned by reaching this master score.
func award_extra_lives(reached: int) -> void:
	var earned := reached / extra_life_score - extra_lives
	if earned <= 0 or game_over:
		return
	extra_lives += earned
	lives += earned
	update_hud()
	extra_life_sfx.play()
	Hud.hop(hud.lives_label, 12.0)
	if not stage_cleared: # don't cover up the stage clear banner
		hud.show_banner("EXTRA LIFE!", 1.2)


func update_hud() -> void:
	hud.show_score(banked_score + shown_stage_score)
	hud.show_stage_score(shown_stage_score)
	hud.show_lives(lives)


## Three of a kind changes the ship (or scores points if it's already that type),
## one of each scores a bonus, anything else does nothing.
func _on_powerups_set_completed(collected: Array[Bullet.Type]) -> void:
	var kinds := {}
	for type in collected:
		kinds[type] = true
	if kinds.size() == 1 and collected[0] == player.bullet_type:
		score_same_type()
	elif kinds.size() == 1:
		player.change_type(collected[0])
	elif kinds.size() == collected.size():
		add_score(mixed_set_score)
		excellent_sfx.play()
		hud.show_banner("BONUS +%d" % mixed_set_score, 1.2)
	else:
		type_change_fail_sfx.play()


## Collected three powerups of the type the ship already is.
func score_same_type() -> void:
	if not stage_cleared: # don't cover up the stage clear banner
		hud.show_banner("+%d" % same_type_score, 0.8)
	Hud.hop(hud.score_label)
	Hud.hop(hud.stage_score_label)
	add_score(same_type_score)


func _on_player_hit_taken() -> void:
	if stage_cleared:
		return
	lives -= 1
	player.die_sfx.play()
	update_hud()
	hud.show_life_lost()
	shake_screen(6.0, 0.35)
	hit_pause(DEATH_PAUSE if lives <= 0 else HIT_PAUSE)
	if lives <= 0:
		run_game_over()


## The music and ground wind down, the final score counts up, then the game over music
## fades in and the retry prompt shows.
func run_game_over() -> void:
	game_over = true
	wave_runner.stopped = true
	alarm_on = false
	player.die()
	mode7.stop_ground()
	hud.show_banner("GAME OVER")
	await wind_down_music()
	await tally.count_final(banked_score, stage_score)
	# Shots still in the air can score during the count, so read the total again.
	tally.show_total(banked_score + stage_score, "FINAL SCORE")
	fade_in_game_over_music()
	await get_tree().create_timer(0.6, false).timeout
	can_retry = true


## Slows the music to a stop, like a record player losing power.
func wind_down_music() -> void:
	var slow := create_tween()
	slow.tween_property(music, "pitch_scale", 0.01, music_stop_time) # can't be 0
	await slow.finished
	music.stop()


func fade_in_game_over_music() -> void:
	music.stream = GAME_OVER
	music.pitch_scale = 1.0 # winding down left it near 0
	music.volume_linear = 0.0
	music.play()
	create_tween().tween_property(music, "volume_linear", 1.0, game_over_fade_time)


## Boss down: cut the music. The wreck makes the noise (see small_blast and big_blast).
## The stage clear plays once the wave runner finishes (after the final wave's pause_after).
func boss_defeated() -> void:
	if game_over or stage_cleared:
		return
	stage_cleared = true
	alarm_on = false
	alarm_sfx.stop()
	get_tree().call_group("enemy_bullets", "fizzle")
	music.stop()
	boss_wrecked = true
	hit_pause(DEATH_PAUSE)


## Stage clear theme while the ship flies off and the ground stops.
func stage_clear() -> void:
	stage_cleared = true
	while boss_wrecked or explode_sfx.playing or get_tree().paused: # let the boom finish first (it counts as stopped while paused)
		await get_tree().process_frame
	music.stream = STAGE_CLEAR
	music.play()
	player.fly_away()
	mode7.stop_ground()
	hud.show_banner("STAGE CLEAR!")
	await tally_lives()
	if level_index + 1 >= levels.size():
		return # that was the last stage
	await get_tree().create_timer(1.5, false).timeout # time to read the total
	if music.playing:
		await music.finished
	next_level()


## Multiplies the stage score by the lives left. Skipped with a single life left.
func tally_lives() -> void:
	if lives <= 1:
		return
	await get_tree().create_timer(2.5, false).timeout
	var base := stage_score
	var multiplier := lives # extra lives earned during the tally don't count
	stage_score = base * multiplier
	await tally.count_up(base, multiplier)
	# Land on the real score, including anything scored during the count.
	shown_stage_score = stage_score
	update_hud()
	award_extra_lives(banked_score + stage_score)
	tally.show_total(stage_score)
	for label: Label in [hud.score_label, hud.stage_score_label]:
		Hud.tint(label, Palette.WHITE)
		Hud.hop(label)
	excellent_sfx.play()


func _on_tally_life_counted() -> void:
	Hud.hop(hud.lives_label)


func _on_tally_score_counted(shown: int) -> void:
	if game_over: # the final score counts up from 0, but the HUD already shows it
		return
	shown_stage_score = shown
	Hud.tint(hud.score_label, tally.swatch)
	Hud.tint(hud.stage_score_label, tally.swatch)
	update_hud()
	award_extra_lives(banked_score + shown_stage_score)


func _on_wave_runner_wave_started(number: int, final: bool) -> void:
	if not game_over:
		hud.show_banner("FINAL WAVE" if final else "WAVE %d" % number, 1.5)


func _on_wave_runner_level_finished() -> void:
	if not game_over:
		stage_clear()
