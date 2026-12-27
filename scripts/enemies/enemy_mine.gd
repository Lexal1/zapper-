extends Enemy
## Mine: drifts down without shooting. Shooting it sets off a ring of orange bullets that hurt
## everyone, so it can take out other enemies and set off nearby mines.

const TUMBLE_SPEED := 1.5 ## Radians per second.
const HITS_EVERYONE := 3 ## Collision mask: the player (1) and enemies (2).


func _ready() -> void:
	super()
	died.connect(detonate)


func move(delta: float) -> void:
	super(delta)
	face(age * TUMBLE_SPEED)


## Orange bullets always set it off in one hit, whatever its hp.
func damage(amount: float, type: Bullet.Type) -> void:
	super(maxf(amount, hp) if type == Bullet.Type.ORANGE else amount, type)


func death_effect() -> void:
	super()
	Effect.spawn(self, Effect.Kind.RING, Effect.COLORS[Bullet.Type.ORANGE])


## Same blast as the player's orange mix.
func detonate() -> void:
	var blast := make_bullet(0.0)
	blast.type = Bullet.Type.ORANGE
	blast.collision_mask = HITS_EVERYONE
	get_tree().current_scene.add_child.call_deferred(blast) # deferred: we're inside a physics callback
	blast.explode.call_deferred()
