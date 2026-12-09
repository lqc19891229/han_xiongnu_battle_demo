extends "res://scripts/battle_unit.gd"
const ARROW_SCRIPT = preload("res://scripts/arrow.gd")
var leader: Node2D
var target: Node2D
var is_cavalry: bool = false
var body_color: Color
var trim_color: Color = Color("#d6b28a")
var speed: float = 95.0
var attack_timer: float = 0.0
var decision_timer: float = 0.0
var facing: Vector2 = Vector2.RIGHT
var attack_flash: float = 0.0
var order: String = "charge"
var slot: Vector2
var hold_position: Vector2
var disengage: float = 0.0
var orbit_sign: float = 1.0
var weapon_range: float = 34.0
var weapon_damage: float = 9.0
var weapon_interval: float = 1.05
var armor: float = 0.0
var escape_direction: Vector2 = Vector2.RIGHT

func configure(team: int, kind: String, commander: Node2D, formation_slot: Vector2) -> void:
	faction_id = team
	troop_type = kind
	leader = commander
	slot = formation_slot
	is_cavalry = kind == "cavalry" or kind == "horse_archer"
	body_color = Color("#527eaa") if team == 0 else Color("#a6533c")
	max_health = 75.0 if is_cavalry else 85.0
	health = max_health
	speed = 175.0 if is_cavalry else 85.0
	match kind:
		"infantry":
			armor = 3.0
		"spearman":
			weapon_range = 58.0
			weapon_damage = 11.0
			armor = 2.0
		"archer":
			weapon_range = 280.0
			weapon_damage = 13.0
			weapon_interval = 1.3
		"crossbow":
			weapon_range = 320.0
			weapon_damage = 22.0
			weapon_interval = 2.2
		"cavalry":
			weapon_range = 48.0
			weapon_damage = 15.0
			weapon_interval = 1.2
			armor = 3.0
		"horse_archer":
			weapon_range = 260.0
			weapon_damage = 12.0
			weapon_interval = 1.4
	orbit_sign = 1.0 if formation_slot.y >= 0.0 else -1.0
	attack_timer = randf_range(0.1, 0.8)
	decision_timer = randf_range(0.0, 0.2)

func set_order(value: String, destination: Vector2 = Vector2.ZERO) -> void:
	order = value
	hold_position = destination + slot if value == "move" else global_position
	disengage = 0.0

func _physics_process(delta: float) -> void:
	if not is_alive():
		return
	var battle := get_parent()
	if battle.get("battle_finished"):
		velocity = Vector2.ZERO
		return
	attack_timer = maxf(0.0, attack_timer - delta)
	attack_flash = maxf(0.0, attack_flash - delta)
	hit_flash = maxf(0.0, hit_flash - delta)
	decision_timer -= delta
	disengage = maxf(0.0, disengage - delta)
	if decision_timer <= 0.0 or not is_instance_valid(target) or not target.call("is_alive"):
		decision_timer = 0.22
		target = _nearest_enemy()
	var desired := Vector2.ZERO
	var ranged := troop_type in ["archer", "crossbow", "horse_archer"]
	var attack_range := weapon_range
	var anchor := hold_position
	var constrained := order in ["hold", "follow", "move"]
	if order == "follow" and is_instance_valid(leader):
		anchor = leader.global_position + slot
	if order == "retreat":
		desired = Vector2.LEFT if faction_id == 0 else Vector2.RIGHT
	elif constrained and global_position.distance_to(anchor) > 20.0:
		desired = global_position.direction_to(anchor)
	elif is_instance_valid(target):
		var offset := target.global_position - global_position
		var distance := offset.length()
		var toward := offset.normalized()
		if distance <= attack_range and attack_timer <= 0.0 and disengage <= 0.0:
			_attack(target, ranged)
			if troop_type == "cavalry" and not constrained:
				disengage = 0.85
				escape_direction = -toward
		if not constrained:
			if troop_type == "horse_archer" or (order == "harass" and ranged):
				desired = toward.orthogonal() * orbit_sign
				desired += toward * clampf((distance - 220.0) / 75.0, -1.0, 1.0)
			elif disengage > 0.0:
				desired = escape_direction
			elif ranged and distance < attack_range * 0.45:
				desired = -toward
			elif distance > attack_range * 0.85:
				desired = toward
		if desired.length_squared() < 0.01:
			facing = toward
	var steer := (desired + separation() * 0.85).limit_length(1.0)
	velocity = velocity.move_toward(steer * speed, (340.0 if is_cavalry else 650.0) * delta)
	if velocity.length() > 8.0:
		facing = velocity.normalized()
	move_and_slide()
	clamp_to_field()
	queue_redraw()

func _nearest_enemy() -> Node2D:
	var nearest: Node2D = null
	var best := INF
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_hostile(unit):
			continue
		var distance := global_position.distance_squared_to((unit as Node2D).global_position)
		if distance < best:
			best = distance
			nearest = unit as Node2D
	return nearest

func _attack(victim: Node2D, ranged: bool) -> void:
	attack_flash = 0.17
	if ranged:
		var shot_direction := global_position.direction_to(victim.global_position)
		var start := global_position + shot_direction * 12.0
		var aim := victim.global_position + (victim as CharacterBody2D).velocity * (start.distance_to(victim.global_position) / 850.0)
		var arrow_direction := start.direction_to(aim)
		var finish := start + arrow_direction * minf(start.distance_to(aim), 330.0)
		var arrow: Variant = ARROW_SCRIPT.new()
		arrow.configure(start, finish, 850.0, weapon_damage, arrow_direction, faction_id)
		get_parent().add_child(arrow)
		arrow.global_position = start
		attack_timer = weapon_interval * randf_range(0.9, 1.1)
	else:
		var damage := weapon_damage
		if troop_type == "spearman" and victim.get("troop_type") in ["cavalry", "horse_archer"]:
			damage *= 1.65
		if troop_type == "cavalry":
			var alignment := maxf(0.0, velocity.normalized().dot(global_position.direction_to(victim.global_position)))
			damage *= 1.0 + 0.6 * clampf(velocity.length() / speed, 0.0, 1.0) * alignment
		victim.call("receive_hit", damage, victim.global_position.direction_to(global_position), false)
		attack_timer = weapon_interval * randf_range(0.9, 1.1)

func take_damage(amount: float) -> void:
	super.take_damage(maxf(0.0, amount - minf(armor, amount * 0.5)))

func _draw() -> void:
	# Ground shadow.
	draw_set_transform(Vector2(0, 7), 0.0, Vector2(1.5, 0.7))
	draw_circle(Vector2.ZERO, 10.0 if is_cavalry else 8.0, Color(0.05, 0.04, 0.03, 0.28))

	draw_set_transform(Vector2.ZERO, facing.angle(), Vector2.ONE)
	if is_cavalry:
		draw_circle(Vector2.ZERO, 10.0, body_color)
		draw_circle(Vector2(9, -1), 5.0, trim_color)
		draw_circle(Vector2(13, -3), 3.0, Color("#38251d"))
		draw_line(Vector2(-4, 7), Vector2(-7, 13), Color("#34231b"), 2.5)
		draw_line(Vector2(5, 7), Vector2(7, 13), Color("#34231b"), 2.5)
		draw_circle(Vector2(-1, -2), 4.5, Color("#c49a70"))
		draw_line(Vector2(-3, -6), Vector2(5, -6), Color("#30251d"), 2.5)
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(-6, -7), Vector2(5, -7), Vector2(7, 6), Vector2(-5, 7)]), body_color)
		draw_circle(Vector2(0, -10), 4.5, Color("#c49a70"))
		draw_rect(Rect2(-10, -4, 5, 11), trim_color, true)
		draw_line(Vector2(5, 1), Vector2(13, 1), Color("#b8a27c"), 2.0)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var bar_width := 25.0
	draw_rect(Rect2(-bar_width / 2.0, -25.0, bar_width, 3.0), Color(0.12, 0.08, 0.06, 0.85), true)
	draw_rect(Rect2(-bar_width / 2.0, -25.0, bar_width * clampf(health / max_health, 0.0, 1.0), 3.0), body_color, true)
	if hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 14.0, Color(1.0, 0.85, 0.72, 0.35))

	if attack_flash > 0.0:
		draw_arc(Vector2.ZERO, 20.0, facing.angle() - 0.5, facing.angle() + 0.5, 12, Color("#f3d8a4"), 2.0)
	if troop_type in ["archer", "crossbow", "horse_archer"]:
		draw_arc(Vector2(12, 0), 7.0, -1.1, 1.1, 12, trim_color, 2.0)
