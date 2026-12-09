extends CharacterBody2D
# Shared runtime contract for the player and AI soldiers.
var faction_id: int = 0
var troop_type: String = "cavalry"
var health: float = 100.0
var max_health: float = 100.0
var hit_flash: float = 0.0
var routing: bool = false
var impact_cooldown: float = 0.0
var impact_flash: float = 0.0
var armor_type: String = "unarmored"
var armor: float = 0.0
var max_shield_health: float = 0.0
var shield_health: float = 0.0
var shield_flash: float = 0.0

func configure_protection(kind: String, protection: float, shield: float) -> void:
	armor_type = kind
	armor = protection
	max_shield_health = shield
	shield_health = shield

func armor_damage(amount: float, penetration: float = 0.0) -> float:
	var incoming := maxf(amount, 0.0)
	return incoming - minf(incoming * 0.5, armor * (1.0 - clampf(penetration, 0.0, 1.0)))

func shield_damage(amount: float, source_direction: Vector2, forward: Vector2, ranged: bool, bonus: float = 0.0) -> float:
	if amount <= 0.0 or shield_health <= 0.0 or source_direction.length_squared() < 0.001 or forward.dot(source_direction.normalized()) < 0.5:
		return amount
	var absorbed := minf(shield_health, amount * clampf((0.85 if ranged else 0.65) + bonus, 0.0, 1.0))
	shield_health -= absorbed
	shield_flash = 0.2
	queue_redraw()
	return amount - absorbed


func _tick_impact(delta: float) -> void:
	impact_cooldown = maxf(0.0, impact_cooldown - delta)
	impact_flash = maxf(0.0, impact_flash - delta)
	shield_flash = maxf(0.0, shield_flash - delta)

func charge_resistance(source_direction: Vector2) -> float:
	return 1.0

func charge_damage_factor() -> float:
	return 1.0

func _charge_contact(previous: Vector2, minimum_speed: float, reference_speed: float) -> bool:
	if impact_cooldown > 0.0 or not is_alive() or routing or velocity.length() < minimum_speed:
		return false
	var segment := global_position - previous
	var length_squared := segment.length_squared()
	if length_squared < 0.001:
		return false
	var victim: Node2D = null
	var best_t := INF
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_hostile(unit):
			continue
		var candidate := unit as Node2D
		var offset := candidate.global_position - previous
		if offset.dot(segment) <= 0.0:
			continue
		var t := clampf(offset.dot(segment) / length_squared, 0.0, 1.0)
		if candidate.global_position.distance_squared_to(previous + segment * t) <= 24.0 * 24.0 and t < best_t:
			best_t = t
			victim = candidate
	if victim == null:
		return false
	var damage := lerpf(5.0, 14.0, clampf((velocity.length() - minimum_speed) / maxf(reference_speed - minimum_speed, 1.0), 0.0, 1.0))
	impact_cooldown = 0.8
	impact_flash = 0.2
	var resistance: float = victim.call("charge_resistance", -segment.normalized())
	victim.call("receive_hit", damage * charge_damage_factor() * resistance, -segment.normalized(), false)
	velocity *= 0.55 if resistance >= 1.0 else 0.25
	return true


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0
	add_to_group("battle_units")

func is_alive() -> bool:
	return health > 0.0 and not is_queued_for_deletion()

func is_hostile(other: Node) -> bool:
	return other != self and other.get("faction_id") != faction_id and other.call("is_alive")

func receive_hit(amount: float, source_direction: Vector2, ranged: bool = false, penetration: float = 0.0) -> void:
	# Direction points from defender toward the incoming attack.
	take_damage(armor_damage(amount, penetration))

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
