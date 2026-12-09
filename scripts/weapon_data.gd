extends Resource
@export var display_name: String = "Ring-pommel saber"
@export var damage: float = 30.0
@export var penetration: float = 0.10
@export var reach: float = 55.0
@export var half_angle_degrees: float = 65.0
@export var cooldown: float = 0.48
@export var windup: float = 0.13

func hits(offset: Vector2, facing: Vector2) -> bool:
	if offset.length() > reach:
		return false
	return offset.length_squared() < 0.01 or facing.dot(offset.normalized()) >= cos(deg_to_rad(half_angle_degrees))
