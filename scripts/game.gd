extends Node2D
## Runs a play session: score, lives, powerup effects, game over and stage clear.
## The floor and mode 7 view live in mode7.gd, the on-screen display in hud.gd.

const STAGE_CLEAR := preload("uid://dyd7y2c4ro4cr")

@export var levels: Array[Level] = [] ## Stages, in order.
@export var blackout_time := 2.0 ## Seconds of black screen between stages.
@export var lives := 3
@export var extra_life_score := 65536 ## An extra life every time the score passes a multiple of this.
@export var mixed_set_score := 10000 ## Bonus for one of each powerup.
@export var same_type_score := 1000 ## Bonus for three powerups matching the ship's current type.

var score := 0
var shown_score := 0 ## What the HUD displays; lags behind score while the tally counts up.
var extra_lives := 0 ## Extra lives earned from score so far.
var game_over := false
var stage_cleared := false
var level_index := 0

@onready var mode7: Mode7 = $SubViewportContainer
@onready var player: CharacterBody2D = $Player
@onready var hud: Hud = $HUD
@onready var tally: Label = $HUD/Tally
@onready var wave_runner: Node = $WaveRunner
@onready var blackout: CanvasLayer = $Blackout

@onready var music: AudioStreamPlayer = $Music
@onready var default_music: AudioStream = music.stream ## For levels without their own.
@onready var explode_sfx: AudioStreamPlayer = $ExplodeSfx
@onready var kill_sfx: AudioStreamPlayer = $KillSfx
@onready var type_change_fail_sfx: AudioStreamPlayer = $TypeChangeFailSfx
@onready var excellent_sfx: AudioStreamPlayer = $ExcellentSfx
@onready var enemy_shoot_sfx: AudioStreamPlayer = $EnemyShootSfx
@onready var extra_life_sfx: AudioStreamPlayer = $ExtraLifeSfx


func _ready() -> void:
	update_hud()
	if not levels.is_empty():
		start_level.call_deferred()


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


## Cuts to black, tidies up the old stage and starts the next one.
func next_level() -> void:
	level_index += 1
	blackout.show()
	music.stop()
	hud.banner.hide()
	tally.hide()
	for group in ["enemies", "enemy_bullets", "player_bullets", "powerups"]:
		get_tree().call_group(group, "queue_free")
	var black := get_tree().create_timer(blackout_time)
	await mode7.reset()
	if black.time_left > 0.0:
		await black.timeout
	start_level()
	blackout.hide()


func _unhandled_input(event: InputEvent) -> void:
	if game_over and event.is_action_pressed("2"):
		get_tree().reload_current_scene()


## An enemy (not the boss) was shot down.
func enemy_killed() -> void:
	kill_sfx.play()


## An enemy fired a volley. Shared by all enemies, so it isn't cut off when the shooter dies.
func enemy_shot() -> void:
	enemy_shoot_sfx.play()


func add_score(points: int) -> void:
	score += points
	shown_score += points
	update_hud()
	award_extra_lives(shown_score)


## Hands out any extra lives earned by reaching this score.
func award_extra_lives(reached: int) -> void:
	var earned := reached / extra_life_score - extra_lives
	if earned <= 0 or game_over:
		return
	extra_lives += earned
	lives += earned
	update_hud()
	extra_life_sfx.play()
	Hud.pop(hud.lives_label, 1.6)
	if not stage_cleared: # don't cover up the stage clear banner
		hud.show_banner("EXTRA LIFE!", 1.2)


func update_hud() -> void:
	hud.show_score(shown_score)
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
		hud.show_banner("%s SHIP!" % Bullet.Type.find_key(collected[0]), 1.2)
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
	Hud.pop(hud.score_label, 1.3)
	add_score(same_type_score)


func _on_player_hit_taken() -> void:
	if stage_cleared:
		return
	lives -= 1
	player.die_sfx.play()
	update_hud()
	if lives <= 0:
		game_over = true
		player.die()
		mode7.stop_ground()
		hud.show_banner("GAME OVER\npress X to retry")


## Boss down: cut the music and boom. The stage clear plays once the wave
## runner finishes (after the final wave's pause_after).
func boss_defeated() -> void:
	if game_over or stage_cleared:
		return
	stage_cleared = true
	get_tree().call_group("enemy_bullets", "queue_free")
	music.stop()
	explode_sfx.play()


## Stage clear theme while the ship flies off and the ground stops.
func stage_clear() -> void:
	stage_cleared = true
	if explode_sfx.playing:
		await explode_sfx.finished # let the boom finish first
	music.stream = STAGE_CLEAR
	music.play()
	player.fly_away()
	mode7.stop_ground()
	hud.show_banner("STAGE CLEAR!")
	await tally_lives()
	if level_index + 1 >= levels.size():
		return # that was the last stage
	await get_tree().create_timer(1.5).timeout # time to read the total
	if music.playing:
		await music.finished
	next_level()


## Multiplies the score by the lives left. Skipped with a single life left.
func tally_lives() -> void:
	if lives <= 1:
		return
	await get_tree().create_timer(2.5).timeout
	var base := score
	var multiplier := lives # extra lives earned during the tally don't count
	score = base * multiplier
	await tally.count_up(base, multiplier)
	# Land on the real score, including anything scored during the count.
	shown_score = score
	update_hud()
	award_extra_lives(score)
	tally.show_total(score)
	hud.score_label.modulate = Color.WHITE
	Hud.pop(hud.score_label, 1.3)
	excellent_sfx.play()


func _on_tally_life_counted() -> void:
	Hud.pop(hud.lives_label, 1.3)


func _on_tally_score_counted(shown: int) -> void:
	shown_score = shown
	hud.score_label.modulate = tally.modulate
	update_hud()
	award_extra_lives(shown_score)


func _on_wave_runner_wave_started(number: int, final: bool) -> void:
	if not game_over:
		hud.show_banner("FINAL WAVE" if final else "WAVE %d" % number, 1.5)


func _on_wave_runner_level_finished() -> void:
	if not game_over:
		stage_clear()
