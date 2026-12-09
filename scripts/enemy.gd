extends "res://scripts/battle_unit.gd"
const ARROW_SCRIPT = preload("res://scripts/arrow.gd")
const WEAPON_SCRIPT = preload("res://scripts/weapon_data.gd")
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
var escape_direction: Vector2 = Vector2.RIGHT
var morale: float = 100.0
var morale_timer: float = 0.0
var formation_kind: int = -1
var formation_heading: Vector2 = Vector2.RIGHT
var follow_offset: Vector2 = Vector2.ZERO
var formation_ready: bool = false
var formation_id: int = 0
var formation_integrity: float = 0.0
var wedge_charge: bool = false

func formation_in_position() -> bool:
	if formation_id <= 0 or not is_alive() or routing or fall_timer > 0.0 or stagger > 0.0 or morale < 40.0:
		return false
	if order not in ["hold", "move", "follow"]:
		return false
	var anchor := hold_position
	if order == "follow" and is_instance_valid(leader):
		var heading: Vector2 = leader.get("move_dir")
		anchor = leader.global_position + follow_offset.rotated(heading.angle())
	return global_position.distance_to(anchor.clamp(Vector2(-1370, -870), Vector2(1370, 870))) <= 22.0

func formation_break_shock() -> void:
	morale = maxf(0.0, morale - 8.0)

func _formation_neighbors(kind: String, radius: float = 95.0) -> int:
	if formation_id <= 0:
		return 0
	var count := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit == self or unit.get("faction_id") != faction_id or unit.is_in_group("player") or not unit.call("is_alive") or unit.get("routing"):
			continue
		if int(unit.get("formation_id")) != formation_id or global_position.distance_squared_to((unit as Node2D).global_position) > radius * radius:
			continue
		if kind == "wedge":
			if unit.get("wedge_charge") and unit.get("is_cavalry") and float(unit.get("morale")) >= 40.0 and float(unit.get("fall_timer")) <= 0.0 and float(unit.get("stagger")) <= 0.0:
				count += 1
		elif unit.call("formation_in_position"):
			if kind == "shield" and float(unit.get("shield_health")) > 0.0:
				count += 1
			elif kind == "spear" and unit.get("troop_type") == "spearman":
				count += 1
			elif kind == "any":
				count += 1
	return count

func formation_effect_active() -> bool:
	return formation_integrity >= 0.7 and formation_in_position() and _formation_neighbors("any") >= 2

func charge_resistance(source_direction: Vector2) -> float:
	if formation_kind == 2 and troop_type == "spearman" and order in ["hold", "move"] and formation_effect_active() and _formation_neighbors("spear") >= 1:
		# Square defends all sides; no bonus while moving or scattered.
		return 0.45
	return 1.0

func charge_damage_factor() -> float:
	if wedge_charge and not routing and fall_timer <= 0.0 and is_cavalry and troop_type == "cavalry" and morale >= 40.0 and stagger <= 0.0 and _formation_neighbors("wedge", 125.0) >= 2:
		return 1.25
	return 1.0

var tactical_role: String = ""
var tactical_offset: Vector2 = Vector2.ZERO
var tactical_mode: String = ""
var tactical_goal: Vector2 = Vector2.ZERO
var windup_duration: float = 0.28
var windup_left: float = 0.0
var pending_target: Node2D
var pending_ranged: bool = false
var pending_direction: Vector2 = Vector2.RIGHT
var pending_charge_bonus: float = 0.0
var stagger: float = 0.0
var gait_phase: float = 0.0
var original_troop_type: String = "infantry"
var max_horse_health: float = 0.0
var horse_health: float = 0.0
var fall_timer: float = 0.0
var lost_mount: bool = false
var active_weapon: Variant
var ammo: int = 0
var reload_left: float = 0.0
var combat_stamina: float = 100.0
var using_backup: bool = false

func _equip_weapon(kind: String, fill_ammo: bool = false) -> void:
	active_weapon = WEAPON_SCRIPT.profile(kind)
	weapon_range = active_weapon.reach
	weapon_damage = active_weapon.damage
	weapon_interval = active_weapon.cooldown
	windup_duration = active_weapon.windup
	if fill_ammo:
		ammo = active_weapon.ammo_capacity

func _equip_backup_if_empty() -> void:
	if active_weapon == null or not active_weapon.ranged or ammo > 0:
		return
	_cancel_attack()
	using_backup = true
	reload_left = 0.0
	troop_type = "cavalry" if is_cavalry else "infantry"
	_equip_weapon(troop_type)
	attack_timer = maxf(attack_timer, 0.4)
	decision_timer = 0.0


func mount_speed_factor() -> float:
	return lerpf(0.5, 1.0, clampf(horse_health / maxf(max_horse_health, 1.0), 0.0, 1.0)) if is_cavalry else 1.0

func _lose_mount() -> void:
	if not is_cavalry or not is_alive():
		return
	is_cavalry = false
	lost_mount = true
	horse_health = 0.0
	fall_timer = 0.9
	speed = 85.0
	velocity = Vector2.ZERO
	disengage = 0.0
	_cancel_attack()
	attack_timer = maxf(attack_timer, fall_timer)
	morale = maxf(0.0, morale - 15.0)
	if morale < 20.0:
		routing = true
		order = "route"
		target = null
	if original_troop_type == "horse_archer" and not using_backup and ammo > 0:
		troop_type = "archer"
		_equip_weapon("dismounted_archer")
	else:
		troop_type = "infantry"
		_equip_weapon("infantry")
	queue_redraw()

func receive_hit(amount: float, source_direction: Vector2, ranged: bool = false, penetration: float = 0.0) -> void:
	if not is_alive() or amount <= 0.0:
		return
	var incoming := amount
	if not routing and fall_timer <= 0.0 and stagger <= 0.0 and windup_left <= 0.0 and order != "retreat":
		var defense_facing := formation_heading if formation_in_position() else facing
		incoming = shield_damage(incoming, source_direction, defense_facing, ranged, 0.15 if formation_kind == 1 and formation_effect_active() and _formation_neighbors("shield") >= 1 else 0.0)
	if not is_cavalry:
		_apply_rider_damage(armor_damage(incoming, penetration))
		return
	var horse_damage := minf(horse_health, incoming * (0.55 if ranged else 0.40))
	horse_health -= horse_damage
	_apply_rider_damage(armor_damage(incoming - horse_damage, penetration))
	if horse_health <= 0.0 and is_alive():
		_lose_mount()


func _cancel_attack() -> void:
	windup_left = 0.0
	pending_target = null

func _begin_attack(victim: Node2D, ranged: bool) -> void:
	if windup_left > 0.0 or attack_timer > 0.0 or reload_left > 0.0 or stagger > 0.0 or fall_timer > 0.0 or routing or not is_instance_valid(victim) or not is_hostile(victim):
		return
	if active_weapon == null or ranged != bool(active_weapon.ranged) or (ranged and ammo <= 0) or combat_stamina < float(active_weapon.stamina_cost):
		return
	combat_stamina -= float(active_weapon.stamina_cost)
	pending_target = victim
	pending_ranged = ranged
	pending_direction = global_position.direction_to(victim.global_position)
	windup_left = windup_duration
	pending_charge_bonus = 0.6 * clampf(velocity.length() / speed, 0.0, 1.0) * maxf(0.0, velocity.normalized().dot(pending_direction))
	attack_timer = weapon_interval * randf_range(0.9, 1.1)

func _advance_attack(delta: float) -> void:
	if windup_left <= 0.0:
		return
	windup_left = maxf(0.0, windup_left - delta)
	if windup_left > 0.0:
		return
	var victim := pending_target
	pending_target = null
	if routing or not is_instance_valid(victim) or not is_hostile(victim):
		return
	var offset := victim.global_position - global_position
	if offset.length() > weapon_range:
		return
	if not pending_ranged and offset.length_squared() > 0.01 and pending_direction.dot(offset.normalized()) < 0.5:
		return
	_attack(victim, pending_ranged)
	if troop_type == "cavalry" and order not in ["hold", "follow", "move"]:
		disengage = 0.85
		escape_direction = -pending_direction


func apply_tactic(mode: String, goal: Vector2) -> void:
	if routing or faction_id != 1:
		return
	if tactical_mode != mode:
		_cancel_attack()
		disengage = 0.0
		decision_timer = 0.0
	tactical_mode = mode
	tactical_goal = goal


func set_formation_order(value: String, goal: Vector2, offset: Vector2, heading: Vector2, kind: int) -> void:
	if routing:
		return
	_cancel_attack()
	order = value
	hold_position = goal
	formation_heading = heading
	formation_kind = kind
	wedge_charge = false
	formation_ready = false
	disengage = 0.0
	if value == "follow" and is_instance_valid(leader):
		follow_offset = (goal - leader.global_position).rotated(-heading.angle())


func _update_morale(elapsed: float) -> void:
	var friends := 0
	var foes := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit == self or not unit.call("is_alive") or unit.get("routing"):
			continue
		if global_position.distance_squared_to((unit as Node2D).global_position) > 220.0 * 220.0:
			continue
		if unit.get("faction_id") == faction_id:
			friends += 1
		else:
			foes += 1
	var battle := get_parent()
	var losses: float = float(battle.call("team_losses", faction_id))
	var health_ratio := health / max_health
	var pressure := clampf(float(foes - friends) * 4.0, 0.0, 32.0)
	var commander_bonus := 0.0
	if faction_id == 0 and is_instance_valid(leader) and leader.call("is_alive") and global_position.distance_to(leader.global_position) < 220.0:
		commander_bonus = 12.0
	var goal := clampf(100.0 - (1.0 - health_ratio) * 60.0 - losses / 30.0 * 65.0 - pressure + commander_bonus, 0.0, 100.0)
	morale = move_toward(morale, goal, (18.0 if goal < morale else 8.0) * elapsed)
	if morale < 20.0:
		routing = true
		target = null
		order = "route"
		disengage = 0.0

func _route_step(delta: float) -> void:
	var exit_direction := Vector2.LEFT if faction_id == 0 else Vector2.RIGHT
	var steer := (exit_direction + separation() * 0.35).normalized()
	velocity = velocity.move_toward(steer * speed * mount_speed_factor() * 1.15, 650.0 * delta)
	facing = velocity.normalized()
	move_and_slide()
	clamp_to_field()
	if (faction_id == 0 and global_position.x <= -1395.0) or (faction_id == 1 and global_position.x >= 1395.0):
		get_parent().call("record_casualty", faction_id, true)
		queue_free()
	queue_redraw()

func configure(team: int, kind: String, commander: Node2D, formation_slot: Vector2) -> void:
	faction_id = team
	troop_type = kind
	original_troop_type = kind
	leader = commander
	slot = formation_slot
	is_cavalry = kind == "cavalry" or kind == "horse_archer"
	max_horse_health = 45.0 if is_cavalry else 0.0
	horse_health = max_horse_health
	body_color = Color("#527eaa") if team == 0 else Color("#a6533c")
	max_health = 75.0 if is_cavalry else 85.0
	health = max_health
	speed = 175.0 if is_cavalry else 85.0
	match kind:
		"infantry": configure_protection("lamellar", 5.0, 55.0)
		"spearman": configure_protection("light", 3.0, 0.0)
		"archer": configure_protection("light", 1.0, 0.0)
		"crossbow": configure_protection("light", 2.0, 0.0)
		"cavalry": configure_protection("lamellar", 5.0, 0.0)
		"horse_archer": configure_protection("light", 2.0, 0.0)
	_equip_weapon(kind, true)
	orbit_sign = 1.0 if formation_slot.y >= 0.0 else -1.0
	attack_timer = randf_range(0.1, 0.8)
	decision_timer = randf_range(0.0, 0.2)

func set_order(value: String, destination: Vector2 = Vector2.ZERO, coordinated_charge: bool = false) -> void:
	if routing:
		return
	_cancel_attack()
	wedge_charge = value == "charge" and coordinated_charge and formation_kind == 3 and is_cavalry and troop_type == "cavalry"
	if not wedge_charge:
		formation_id = 0
		formation_integrity = 0.0
		formation_kind = -1
	formation_ready = false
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
	reload_left = maxf(0.0, reload_left - delta)
	if windup_left <= 0.0:
		combat_stamina = minf(100.0, combat_stamina + 6.0 * delta)
	attack_flash = maxf(0.0, attack_flash - delta)
	hit_flash = maxf(0.0, hit_flash - delta)
	stagger = maxf(0.0, stagger - delta)
	_tick_impact(delta)
	if fall_timer > 0.0:
		fall_timer = maxf(0.0, fall_timer - delta)
		velocity = Vector2.ZERO
		queue_redraw()
		return
	if routing:
		_cancel_attack()
		_route_step(delta)
		return
	morale_timer += delta
	if morale_timer >= 0.5:
		_update_morale(morale_timer)
		morale_timer = 0.0
		if routing:
			_cancel_attack()
			_route_step(delta)
			return
	_advance_attack(delta)
	_equip_backup_if_empty()
	decision_timer -= delta
	disengage = maxf(0.0, disengage - delta)
	if decision_timer <= 0.0 or not is_instance_valid(target) or not target.call("is_alive"):
		decision_timer = 0.22
		target = _nearest_enemy()
	var desired := Vector2.ZERO
	var ranged := bool(active_weapon.ranged)
	var attack_range := weapon_range
	var anchor := hold_position
	var constrained := order in ["hold", "follow", "move"]
	if order == "follow" and is_instance_valid(leader):
		if formation_kind >= 0:
			var leader_heading: Vector2 = leader.get("move_dir")
			formation_heading = leader_heading
			anchor = leader.global_position + follow_offset.rotated(leader_heading.angle())
		else:
			anchor = leader.global_position + slot
	anchor = anchor.clamp(Vector2(-1370, -870), Vector2(1370, 870))
	formation_ready = constrained and formation_kind >= 0 and global_position.distance_to(anchor) <= 22.0
	if faction_id == 1 and tactical_mode in ["stage", "regroup"]:
		if global_position.distance_to(tactical_goal) > 30.0:
			desired = global_position.direction_to(tactical_goal)
		if is_instance_valid(target) and global_position.distance_to(target.global_position) <= attack_range and attack_timer <= 0.0:
			_begin_attack(target, ranged)
	elif order == "retreat":
		desired = Vector2.LEFT if faction_id == 0 else Vector2.RIGHT
	elif constrained and not formation_ready and global_position.distance_to(anchor) > 20.0:
		desired = global_position.direction_to(anchor)
	elif not constrained and troop_type == "cavalry" and disengage > 0.0:
		desired = escape_direction
	elif is_instance_valid(target):
		var offset := target.global_position - global_position
		var distance := offset.length()
		var toward := offset.normalized()
		if distance <= attack_range and attack_timer <= 0.0 and disengage <= 0.0:
			_begin_attack(target, ranged)
		if not constrained:
			if troop_type == "horse_archer" or (order == "harass" and ranged):
				desired = toward.orthogonal() * orbit_sign
				desired += toward * clampf((distance - 220.0) / 75.0, -1.0, 1.0)
			elif ranged and distance < attack_range * 0.45:
				desired = -toward
			elif distance > attack_range * 0.85:
				desired = toward
		if desired.length_squared() < 0.01:
			facing = toward
	if formation_ready and desired.length_squared() < 0.01 and not is_instance_valid(target):
		facing = formation_heading
	var avoidance := 0.3 if formation_kind >= 0 and constrained else 0.85
	var steer := (desired + separation() * avoidance).limit_length(1.0)
	if formation_ready:
		steer = Vector2.ZERO
	var motion_factor := (0.55 if stagger > 0.0 else (0.65 if windup_left > 0.0 and not is_cavalry else 1.0)) * lerpf(0.7, 1.0, clampf(combat_stamina / 25.0, 0.0, 1.0))
	if formation_kind in [1, 2] and constrained:
		motion_factor *= 0.85
	velocity = velocity.move_toward(steer * speed * mount_speed_factor() * motion_factor, (340.0 if is_cavalry else 650.0) * delta)
	gait_phase = fmod(gait_phase + velocity.length() * delta * 0.07, TAU)
	if velocity.length() > 8.0:
		facing = velocity.normalized()
	var previous := global_position
	move_and_slide()
	clamp_to_field()
	if is_cavalry and troop_type == "cavalry" and not constrained and order != "retreat" and tactical_mode not in ["stage", "regroup"]:
		if _charge_contact(previous, 125.0, speed):
			_cancel_attack()
			attack_timer = maxf(attack_timer, 0.25)
	queue_redraw()

func _nearest_enemy() -> Node2D:
	var nearest: Node2D = null
	var best := INF
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_hostile(unit):
			continue
		var distance := global_position.distance_squared_to((unit as Node2D).global_position)
		# Prefer active enemies over routers, and ranged targets for assault wings.
		if unit.get("routing"):
			distance *= 4.0
		if faction_id == 1 and tactical_mode == "flank_attack":
			if unit.get("troop_type") in ["archer", "crossbow"]:
				distance *= 0.65
			elif unit.get("troop_type") == "spearman":
				distance *= 1.6
		if distance < best:
			best = distance
			nearest = unit as Node2D
	return nearest

func _attack(victim: Node2D, ranged: bool) -> void:
	attack_flash = 0.17
	if ranged:
		if ammo <= 0:
			return
		ammo -= 1
		reload_left = float(active_weapon.reload_time)
		var projectile_speed: float = active_weapon.projectile_speed
		var shot_direction := global_position.direction_to(victim.global_position)
		var start := global_position + shot_direction * 12.0
		var aim := victim.global_position + (victim as CharacterBody2D).velocity * (start.distance_to(victim.global_position) / projectile_speed)
		var arrow_direction := start.direction_to(aim)
		var finish := start + arrow_direction * minf(start.distance_to(aim), weapon_range + 10.0)
		var arrow: Variant = ARROW_SCRIPT.new()
		arrow.configure(start, finish, projectile_speed, weapon_damage * (0.8 if morale < 40.0 else 1.0), arrow_direction, faction_id, active_weapon.penetration)
		get_parent().add_child(arrow)
		arrow.global_position = start
	else:
		var damage := weapon_damage * (0.8 if morale < 40.0 else 1.0)
		if troop_type == "spearman" and victim.get("troop_type") in ["cavalry", "horse_archer"]:
			damage *= 1.65
			if charge_resistance(Vector2.ZERO) < 1.0:
				damage *= 1.25
		if troop_type == "cavalry":
			damage *= (1.0 + pending_charge_bonus) * charge_damage_factor()
		victim.call("receive_hit", damage, victim.global_position.direction_to(global_position), false, active_weapon.penetration)

func take_damage(amount: float) -> void:
	_apply_rider_damage(armor_damage(amount))

func _apply_rider_damage(effective: float) -> void:
	if not is_alive() or effective <= 0.0:
		return
	if effective >= 18.0:
		stagger = 0.16
		_cancel_attack()
	morale = maxf(0.0, morale - effective * 0.35)
	super.take_damage(effective)
	if is_alive() and morale < 20.0:
		routing = true
		order = "route"
		target = null

func _draw() -> void:
	# Ground shadow.
	draw_set_transform(Vector2(0, 7), 0.0, Vector2(1.5, 0.7))
	draw_circle(Vector2.ZERO, 10.0 if is_cavalry else 8.0, Color(0.05, 0.04, 0.03, 0.28))

	draw_set_transform(Vector2.ZERO, facing.angle(), Vector2.ONE)
	if is_cavalry:
		draw_circle(Vector2.ZERO, 10.0, body_color)
		draw_circle(Vector2(9, -1), 5.0, trim_color)
		draw_circle(Vector2(13, -3), 3.0, Color("#38251d"))
		draw_line(Vector2(-4, 7), Vector2(-7 + sin(gait_phase) * 5.0, 13), Color("#34231b"), 2.5)
		draw_line(Vector2(5, 7), Vector2(7 - sin(gait_phase) * 5.0, 13), Color("#34231b"), 2.5)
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
	var morale_color := Color("#82bc78") if morale >= 70.0 else (Color("#d6b759") if morale >= 40.0 else Color("#e47748"))
	draw_rect(Rect2(-bar_width / 2.0, -30.0, bar_width, 3.0), Color("#34291f"))
	draw_rect(Rect2(-bar_width / 2.0, -30.0, bar_width * morale / 100.0, 3.0), morale_color)
	if max_shield_health > 0.0:
		draw_rect(Rect2(-bar_width / 2.0, -35.0, bar_width, 3.0), Color("#34291f"))
		draw_rect(Rect2(-bar_width / 2.0, -35.0, bar_width * shield_health / max_shield_health, 3.0), Color("#8eb9c9"))
	if shield_flash > 0.0:
		draw_arc(Vector2.ZERO, 20.0, facing.angle() - PI / 3.0, facing.angle() + PI / 3.0, 18, Color("#aee0ef"), 3.0)
	if is_cavalry:
		draw_rect(Rect2(-bar_width / 2.0, -35.0, bar_width, 3.0), Color("#34291f"))
		draw_rect(Rect2(-bar_width / 2.0, -35.0, bar_width * horse_health / maxf(max_horse_health, 1.0), 3.0), Color("#c5a36b"))
	if fall_timer > 0.0:
		draw_arc(Vector2.ZERO, 19.0, 0.0, TAU, 24, Color("#e36a52"), 2.0)
	if impact_flash > 0.0:
		draw_arc(Vector2.ZERO, 25.0, 0.0, TAU, 24, Color("#efbd67"), 2.0)
	if routing:
		draw_arc(Vector2.ZERO, 17.0, 0.0, TAU, 20, Color("#efbd67"), 2.0)
	if formation_ready and formation_integrity >= 0.7:
		draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 20, Color("#e8d19a"), 1.5)
	if formation_ready and not routing:
		draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 18, Color("#a8d6ae"), 1.0)
	if hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 14.0, Color(1.0, 0.85, 0.72, 0.35))

	if windup_left > 0.0:
		var ratio := 1.0 - windup_left / windup_duration
		draw_arc(Vector2.ZERO, 22.0, -PI / 2.0, -PI / 2.0 + TAU * ratio, 20, Color("#efbd67"), 2.5)
		draw_line(Vector2.ZERO, pending_direction * minf(weapon_range, 65.0), Color(1.0, 0.75, 0.3, 0.65), 2.0)
	if attack_flash > 0.0:
		draw_arc(Vector2.ZERO, minf(weapon_range, 65.0), pending_direction.angle() - 0.5, pending_direction.angle() + 0.5, 12, Color("#f3d8a4"), 2.0)
	if active_weapon != null and active_weapon.ranged:
		draw_arc(Vector2(12, 0), 7.0, -1.1, 1.1, 12, trim_color, 2.0)
		if reload_left > 0.0:
			draw_arc(Vector2.ZERO, 18.0, -PI / 2.0, -PI / 2.0 + TAU * (1.0 - reload_left / maxf(float(active_weapon.reload_time), 0.01)), 18, Color("#9db2c5"), 1.5)
