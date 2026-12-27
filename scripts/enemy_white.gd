extends Enemy
## Drifter: floats straight down, spraying a fan of shots below it.


func fire_volley() -> void:
	fan(PI / 2) # straight down
