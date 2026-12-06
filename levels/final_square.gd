extends Node3D


func _ready() -> void:
	Events.level_won.connect(_light_star)


func _light_star(_time: float, _gifts: int) -> void:
	$GoalTree/TopStar.show()
