extends CharacterBody2D
# Shared runtime contract for the player and AI soldiers.
var faction_id: int = 0
var troop_type: String = "cavalry"
var health: float = 100.0
var max_health: float = 100.0
var hit_flash: float = 0.0
var routing: bool = false

func _ready() -> void:
	collision_layer = 0
	collision_mask = 0
	add_to_group("battle_units")

func is_alive() -> bool:
	return health > 0.0 and not is_queued_for_deletion()

func is_hostile(other: Node) -> bool:
	return other != self and other.get("faction_id") != faction_id and other.call("is_alive")

func receive_hit(amount: float, source_direction: Vector2, ranged: bool = false) -> void:
	# Direction points from defender toward the incoming attack.
	take_damage(amount)

func take_damage(amount: float) -> void:
	if not is_alive():
		return
	health = maxf(0.0, health - maxf(amount, 0.0))
	hit_flash = 0.14
	queue_redraw()
	if health <= 0.0:
		get_parent().call("record_casualty", faction_id, false)
		if not is_in_group("player"):
			queue_free()

func separation() -> Vector2:
	var force := Vector2.ZERO
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit == self or not unit.call("is_alive"):
			continue
		var offset := global_position - (unit as Node2D).global_position
		var distance := offset.length()
		if distance < 28.0:
			if distance < 0.01:
				offset = Vector2.RIGHT if get_instance_id() > unit.get_instance_id() else Vector2.LEFT
			force += offset.normalized() * (1.0 - distance / 28.0)
	return force.limit_length(1.0)

func clamp_to_field() -> void:
	global_position = global_position.clamp(Vector2(-1400, -900), Vector2(1400, 900))
