extends "res://scripts/battle_unit.gd"

const ARROW_SCRIPT = preload("res://scripts/arrow.gd")
const WEAPON_SCRIPT = preload("res://scripts/weapon_data.gd")
@export var acceleration: float = 420.0
@export var braking: float = 650.0
@export var slow_turn_rate: float = 6.0
@export var fast_turn_rate: float = 2.2
var weapon_index: int = 0
var melee_weapons: Array = []
var attack_windup: float = 0.0
var attack_flash: float = 0.0
var attack_direction: Vector2 = Vector2.RIGHT
var attack_weapon: Variant
var horse_speed: float = 0.0

@export var move_speed: float = 225.0
@export var gallop_speed: float = 335.0
@export var max_charge_time: float = 0.7
@export var min_shot_range: float = 300.0
@export var max_shot_range: float = 650.0

var move_dir: Vector2 = Vector2.RIGHT
var aim_dir: Vector2 = Vector2.LEFT
var stamina: float = 100.0
var arrows: int = 40
var reserve_arrows: int = 40
var refill_left: float = 0.0
var bow_weapon: Variant
var stamina_recovery_delay: float = 0.0
var is_drawing: bool = false
var charge_time: float = 0.0
var cooldown: float = 0.0
var reload_cooldown: float = 0.0
var max_stamina: float = 100.0
var guarding: bool = false
var guard_break: float = 0.0
var guard_flash: float = 0.0
@export var max_horse_health: float = 60.0
@export var foot_speed: float = 105.0
@export var remount_radius: float = 55.0
var horse_health: float = 60.0
var mounted: bool = true
var parked_horse_position: Vector2 = Vector2.ZERO
var parked_horse_heading: Vector2 = Vector2.RIGHT
var fall_timer: float = 0.0
var gait_phase: float = 0.0

func mount_status() -> String:
	if fall_timer > 0.0:
		return "Fallen"
	if mounted:
		return "Mounted"
	if horse_health <= 0.0:
		return "On foot (horse lost)"
	return "On foot"

func _dismount(forced: bool) -> void:
	parked_horse_position = global_position
	parked_horse_heading = move_dir
	mounted = false
	troop_type = "infantry"
	horse_speed = 0.0
	velocity = Vector2.ZERO
	guarding = false
	refill_left = 0.0
	is_drawing = false
	charge_time = 0.0
	attack_windup = 0.0
	attack_flash = 0.0
	if forced:
		fall_timer = 0.9
		cooldown = maxf(cooldown, fall_timer)
		global_position += move_dir.orthogonal() * 24.0
	else:
		global_position += move_dir.orthogonal() * 32.0
	clamp_to_field()
	queue_redraw()

func _toggle_mount() -> void:
	if fall_timer > 0.0 or guard_break > 0.0 or guarding or attack_windup > 0.0 or is_drawing:
		return
	if mounted:
		if horse_speed <= 80.0:
			_dismount(false)
	elif horse_health > 0.0 and global_position.distance_to(parked_horse_position) <= remount_radius:
		global_position = parked_horse_position
		move_dir = parked_horse_heading
		mounted = true
		troop_type = "cavalry"
		horse_speed = 0.0
		velocity = Vector2.ZERO
		queue_redraw()

func _apply_unblocked_hit(amount: float, ranged: bool, penetration: float = 0.0) -> void:
	var incoming := maxf(0.0, amount)
	if mounted:
		var horse_share := 0.55 if ranged else 0.40
		var horse_damage := minf(horse_health, incoming * horse_share)
		horse_health = maxf(0.0, horse_health - horse_damage)
		super.take_damage(armor_damage(incoming - horse_damage, penetration))
		if horse_health <= 0.0 and is_alive():
			_dismount(true)
	else:
		super.take_damage(armor_damage(incoming, penetration))


func receive_hit(amount: float, source_direction: Vector2, ranged: bool = false, penetration: float = 0.0) -> void:
	if not is_alive() or amount <= 0.0:
		return
	if guarding and shield_health > 0.0 and source_direction.length_squared() > 0.001 and aim_dir.dot(source_direction.normalized()) >= 0.5:
		var shield_cost := maxf(4.0, amount * 0.35)
		if stamina >= shield_cost:
			stamina -= shield_cost
			var residual := shield_damage(amount, source_direction, aim_dir, ranged)
			_apply_unblocked_hit(residual, ranged, penetration)
			if stamina <= 0.0:
				_break_guard()
			return
		_break_guard()
	if not ranged and guarding and source_direction.length_squared() > 0.001 and aim_dir.dot(source_direction.normalized()) >= 0.5:
		var cost := maxf(8.0, amount * 0.8)
		if stamina >= cost:
			stamina -= cost
			guard_flash = 0.2
			super.take_damage(armor_damage(amount * 0.25, penetration))
			if stamina <= 0.0:
				_break_guard()
			return
		_break_guard()
	_apply_unblocked_hit(amount, ranged, penetration)

func _break_guard() -> void:
	stamina = 0.0
	guarding = false
	guard_break = 0.8
	attack_windup = 0.0
	is_drawing = false

func defense_status() -> String:
	if guard_break > 0.0:
		return "Guard broken"
	return "Guarding" if guarding else "Ready"

func _ready() -> void:
	super._ready()
	horse_health = max_horse_health
	configure_protection("lamellar", 4.0, 75.0)
	add_to_group("player")
	bow_weapon = WEAPON_SCRIPT.profile("player_bow")
	melee_weapons = [WEAPON_SCRIPT.profile("player_saber"), WEAPON_SCRIPT.profile("player_spear")]
	arrows = bow_weapon.ammo_capacity
	reserve_arrows = bow_weapon.ammo_capacity
	max_charge_time = bow_weapon.charge_time
	min_shot_range = bow_weapon.min_reach
	max_shot_range = bow_weapon.reach

func _spend_attack_stamina(cost: float) -> bool:
	if stamina < cost:
		return false
	stamina -= cost
	stamina_recovery_delay = 0.6
	return true

func _start_refill() -> void:
	if refill_left > 0.0 or reload_cooldown > 0.0 or arrows >= int(bow_weapon.ammo_capacity) or reserve_arrows <= 0:
		return
	refill_left = 1.0
	is_drawing = false
	charge_time = 0.0

func _advance_refill(delta: float) -> void:
	if refill_left <= 0.0:
		return
	refill_left = maxf(0.0, refill_left - delta)
	if refill_left <= 0.0:
		var count := mini(reserve_arrows, maxi(0, int(bow_weapon.ammo_capacity) - arrows))
		arrows += count
		reserve_arrows -= count

func ammo_status() -> String:
	if refill_left > 0.0:
		return "Refill %.1fs" % refill_left
	if reload_cooldown > 0.0:
		return "Nocking %.1fs" % reload_cooldown
	return "Ready" if arrows > 0 else "Empty"

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		velocity = Vector2.ZERO
		is_drawing = false
		attack_windup = 0.0
		queue_redraw()
		return

	_tick_impact(delta)
	stamina_recovery_delay = maxf(0.0, stamina_recovery_delay - delta)
	fall_timer = maxf(0.0, fall_timer - delta)
	guard_break = maxf(0.0, guard_break - delta)
	guard_flash = maxf(0.0, guard_flash - delta)
	var guard_aim := get_global_mouse_position() - global_position
	if guard_aim.length_squared() > 16.0:
		aim_dir = guard_aim.normalized()
	guarding = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and weapon_index != 0 and attack_windup <= 0.0 and guard_break <= 0.0 and stamina > 0.0 and fall_timer <= 0.0
	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var galloping := mounted and Input.is_key_pressed(KEY_SHIFT) and stamina > 0.0 and input_dir.length() > 0.1 and not guarding and guard_break <= 0.0
	var current_speed := move_speed if mounted else foot_speed
	if galloping:
		current_speed = gallop_speed
		stamina = maxf(0.0, stamina - 27.0 * delta)
	elif not guarding and guard_break <= 0.0 and stamina_recovery_delay <= 0.0 and not is_drawing and attack_windup <= 0.0:
		stamina = minf(max_stamina, stamina + 17.0 * delta)
	current_speed *= lerpf(0.7, 1.0, clampf(stamina / 25.0, 0.0, 1.0))
	if mounted:
		current_speed *= lerpf(0.5, 1.0, clampf(horse_health / maxf(max_horse_health, 1.0), 0.0, 1.0))
	if fall_timer > 0.0:
		current_speed = 0.0
		input_dir = Vector2.ZERO
	if guarding:
		current_speed *= 0.55
	elif guard_break > 0.0:
		current_speed *= 0.35

	var desired_speed := 0.0
	if input_dir.length() > 0.1:
		if mounted:
			var turn_rate := lerpf(slow_turn_rate, fast_turn_rate, clampf(horse_speed / gallop_speed, 0.0, 1.0))
			var turn := wrapf(input_dir.angle() - move_dir.angle(), -PI, PI)
			move_dir = move_dir.rotated(clampf(turn, -turn_rate * delta, turn_rate * delta)).normalized()
			desired_speed = current_speed * lerpf(0.38, 1.0, maxf(0.0, move_dir.dot(input_dir.normalized())))
		else:
			move_dir = input_dir.normalized()
			desired_speed = current_speed
	horse_speed = move_toward(horse_speed, desired_speed, (acceleration if desired_speed > horse_speed else braking) * delta)
	velocity = move_dir * horse_speed + separation() * 35.0
	if fall_timer > 0.0:
		velocity = Vector2.ZERO
	var previous := global_position
	move_and_slide()
	var before_impact := velocity.length()
	if mounted and galloping and _charge_contact(previous, 200.0, gallop_speed):
		horse_speed *= velocity.length() / maxf(before_impact, 1.0)
	gait_phase = fmod(gait_phase + velocity.length() * delta * 0.07, TAU)
	clamp_to_field()
	hit_flash = maxf(0.0, hit_flash - delta)
	attack_flash = maxf(0.0, attack_flash - delta)
	if attack_windup > 0.0:
		attack_windup = maxf(0.0, attack_windup - delta)
		if attack_windup <= 0.0:
			_resolve_melee()

	var mouse_vector := get_global_mouse_position() - global_position
	if mouse_vector.length() > 4.0:
		aim_dir = mouse_vector.normalized()

	cooldown = maxf(0.0, cooldown - delta)
	reload_cooldown = maxf(0.0, reload_cooldown - delta)
	_advance_refill(delta)
	if is_drawing:
		charge_time = minf(max_charge_time, charge_time + delta)
	queue_redraw()

func handle_battle_input(event: InputEvent) -> void:
	if health <= 0.0:
		if event is InputEventKey and event.pressed and event.keycode == KEY_F5:
			get_tree().reload_current_scene()
		return
	if fall_timer > 0.0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if guarding or guard_break > 0.0 or (weapon_index != 0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
				return
			if weapon_index != 0:
				_start_melee()
				return
			if arrows > 0 and cooldown <= 0.0 and reload_cooldown <= 0.0 and refill_left <= 0.0 and not is_drawing and stamina >= float(bow_weapon.stamina_cost):
				is_drawing = true
				charge_time = 0.0
		else:
			if is_drawing:
				_fire_arrow()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E:
			if not (weapon_index != 0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
				_toggle_mount()
		elif event.keycode == KEY_Q and attack_windup <= 0.0 and not guarding and guard_break <= 0.0:
			refill_left = 0.0
			weapon_index = (weapon_index + 1) % 3
			is_drawing = false
			charge_time = 0.0
		elif event.keycode == KEY_R and weapon_index == 0 and not guarding and guard_break <= 0.0:
			_start_refill()
	queue_redraw()

func _shot_power() -> float:
	return clampf(charge_time / maxf(max_charge_time, 0.01), 0.18, 1.0)

func _shot_origin() -> Vector2:
	return global_position + aim_dir * (22.0 if mounted else 14.0)

func _shot_endpoint() -> Vector2:
	var origin := _shot_origin()
	var distance := (get_global_mouse_position() - origin).dot(aim_dir)
	return origin + aim_dir * clampf(distance, 0.0, lerpf(min_shot_range, max_shot_range, _shot_power()))

func _fire_arrow() -> void:
	is_drawing = false
	if arrows <= 0 or reload_cooldown > 0.0 or refill_left > 0.0 or not _spend_attack_stamina(float(bow_weapon.stamina_cost)):
		charge_time = 0.0
		return
	var mouse_vector := get_global_mouse_position() - global_position
	if mouse_vector.length() > 4.0:
		aim_dir = mouse_vector.normalized()
	var power := _shot_power()
	var origin := _shot_origin()
	var endpoint := _shot_endpoint()
	var arrow: Variant = ARROW_SCRIPT.new()
	arrow.configure(origin, endpoint, lerpf(float(bow_weapon.min_projectile_speed), float(bow_weapon.projectile_speed), power), lerpf(float(bow_weapon.min_damage), float(bow_weapon.damage), power), aim_dir, faction_id, bow_weapon.penetration)
	get_parent().add_child(arrow)
	arrow.global_position = origin
	arrows -= 1
	cooldown = bow_weapon.cooldown
	reload_cooldown = bow_weapon.reload_time
	charge_time = 0.0

func weapon_name() -> String:
	return str(bow_weapon.display_name) if weapon_index == 0 else str(melee_weapons[weapon_index - 1].display_name)

func _start_melee() -> void:
	if cooldown > 0.0 or attack_windup > 0.0 or refill_left > 0.0:
		return
	if not _spend_attack_stamina(float(melee_weapons[weapon_index - 1].stamina_cost)):
		return
	var mouse_vector := get_global_mouse_position() - global_position
	if mouse_vector.length() > 4.0:
		aim_dir = mouse_vector.normalized()
	attack_direction = aim_dir
	attack_weapon = melee_weapons[weapon_index - 1]
	attack_windup = attack_weapon.windup
	cooldown = attack_weapon.cooldown + attack_windup

func _resolve_melee() -> void:
	attack_flash = 0.18
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not is_hostile(unit):
			continue
		if attack_weapon.hits((unit as Node2D).global_position - global_position, attack_direction):
			unit.call("receive_hit", attack_weapon.damage * (1.0 + (0.35 * horse_speed / gallop_speed if mounted else 0.0)), (global_position - (unit as Node2D).global_position).normalized(), false, attack_weapon.penetration)

func _draw() -> void:
	# Ground shadow.
	draw_set_transform(Vector2(0, 9), 0.0, Vector2(1.7, 0.75))
	draw_circle(Vector2.ZERO, 13.0, Color(0.08, 0.07, 0.05, 0.28))

	# The parked horse is drawn at its stored world position.
	if mounted or horse_health > 0.0:
		var horse_offset := Vector2.ZERO if mounted else to_local(parked_horse_position)
		var horse_heading := move_dir if mounted else parked_horse_heading
		draw_set_transform(horse_offset + Vector2(0, 1), horse_heading.angle(), Vector2(1.45, 1.0))
		draw_circle(Vector2.ZERO, 12.0, Color("#75462e"))
		draw_circle(Vector2(10, -1), 6.0, Color("#8d5b38"))
		draw_circle(Vector2(15, -3), 4.0, Color("#4c3023"))
		draw_line(Vector2(-5, 8), Vector2(-9 + (sin(gait_phase) * 6.0 if mounted else 0.0), 15), Color("#3d2a20"), 3.0)
		draw_line(Vector2(6, 8), Vector2(9 - (sin(gait_phase) * 6.0 if mounted else 0.0), 15), Color("#3d2a20"), 3.0)
		draw_line(Vector2(-7, -7), Vector2(-14, -12), Color("#2d241b"), 3.0)
		draw_line(Vector2(4, -8), Vector2(8, -14), Color("#2d241b"), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if not mounted:
			draw_arc(horse_offset, remount_radius, 0.0, TAU, 32, Color(0.8, 0.9, 0.65, 0.4), 1.5)
		draw_rect(Rect2(horse_offset + Vector2(-20, -35), Vector2(40, 4)), Color("#34291f"))
		draw_rect(Rect2(horse_offset + Vector2(-20, -35), Vector2(40 * horse_health / maxf(max_horse_health, 1.0), 4)), Color("#c5a36b"))

	# Rider torso and head.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -8), Vector2(5, -10), Vector2(8, 2), Vector2(-4, 5)]), Color("#527eaa"))
	draw_circle(Vector2(1, -14), 5.5, Color("#d3a276"))
	draw_arc(Vector2(1, -15), 6.0, PI, TAU, 12, Color("#30251d"), 3.0)
	draw_line(Vector2(-4, -19), Vector2(7, -19), Color("#c2a36b"), 3.0)

	# Bow, arrow and arm point toward the mouse, not the horse's travel direction.
	draw_set_transform(Vector2(4, -9), aim_dir.angle(), Vector2.ONE)
	if weapon_index == 0:
		draw_arc(Vector2(8, 0), 10.5, -1.18, 1.18, 18, Color("#d8b16e"), 2.4)
		draw_line(Vector2(12, -9), Vector2(12, 9), Color("#e7d3a9"), 1.0)
		draw_line(Vector2(0, 0), Vector2(8, 0), Color("#d3a276"), 3.0)
		if is_drawing:
			var pull := clampf(charge_time / max_charge_time, 0.0, 1.0)
			draw_line(Vector2(1, 0), Vector2(25.0 + pull * 4.0, 0), Color("#ead6ae"), 2.0)
			draw_circle(Vector2(25.0 + pull * 4.0, 0), 2.0, Color("#f4e5bd"))

	else:
		var weapon_angle := aim_dir.angle()
		var weapon_length := 34.0 if weapon_index == 1 else 52.0
		if attack_windup > 0.0 and attack_weapon != null:
			var progress := 1.0 - attack_windup / maxf(float(attack_weapon.windup), 0.01)
			weapon_angle = attack_direction.angle() + (-1.2 * progress if weapon_index == 1 else 0.0)
			if weapon_index == 2:
				weapon_length *= 1.0 - 0.35 * progress
		elif attack_flash > 0.0 and attack_weapon != null:
			var progress := 1.0 - attack_flash / 0.18
			weapon_angle = attack_direction.angle() + (lerpf(-1.0, 1.0, progress) if weapon_index == 1 else 0.0)
			weapon_length *= 1.0 if weapon_index == 1 else lerpf(1.5, 1.0, progress)
		draw_set_transform(Vector2(4, -9), weapon_angle, Vector2.ONE)
		draw_line(Vector2.ZERO, Vector2(weapon_length, 0), Color("#e1d6be"), 3.0)

	# Selection marker and aim cue.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_arc(Vector2(0, 2), 22.0, 0.2, 2.8, 24, Color(0.45, 0.95, 0.38, 0.85), 2.2)
	draw_line(Vector2(0, -2), aim_dir * 42.0, Color(0.95, 0.88, 0.62, 0.22), 1.0)
	if is_drawing:
		var ratio := clampf(charge_time / max_charge_time, 0.0, 1.0)
		draw_arc(Vector2.ZERO, 29.0, -PI / 2.0, -PI / 2.0 + TAU * ratio, 32, Color("#f1c66d"), 3.0)
		var endpoint := to_local(_shot_endpoint())
		var origin := to_local(_shot_origin())
		var in_range := endpoint.distance_to(to_local(get_global_mouse_position())) < 5.0
		var cue := Color("#baf09a") if in_range else Color("#ffb46b")
		draw_dashed_line(origin, endpoint, Color(cue, 0.65), 1.5, 8.0)
		draw_arc(endpoint, 10.0, 0.0, TAU, 24, cue, 2.0)
		draw_line(endpoint - Vector2(5, 0), endpoint + Vector2(5, 0), cue, 1.5)
		draw_line(endpoint - Vector2(0, 5), endpoint + Vector2(0, 5), cue, 1.5)

	if attack_flash > 0.0 and attack_weapon != null:
		var half_angle := deg_to_rad(float(attack_weapon.half_angle_degrees))
		draw_arc(Vector2.ZERO, float(attack_weapon.reach), attack_direction.angle() - half_angle, attack_direction.angle() + half_angle, 24, Color(1.0, 0.85, 0.5, attack_flash / 0.18), 4.0)
	if shield_flash > 0.0:
		draw_arc(Vector2.ZERO, 37.0, aim_dir.angle() - PI / 3.0, aim_dir.angle() + PI / 3.0, 24, Color("#aee0ef"), 4.0)
	if guarding or guard_flash > 0.0:
		var guard_color := Color("#f4d37b") if guard_flash > 0.0 else Color("#78cfa0")
		draw_arc(Vector2.ZERO, 32.0, aim_dir.angle() - PI / 3.0, aim_dir.angle() + PI / 3.0, 24, guard_color, 4.0)
	if guard_break > 0.0:
		draw_arc(Vector2.ZERO, 34.0, 0.0, TAU, 32, Color("#e36a52"), 3.0)
	if impact_flash > 0.0:
		draw_arc(Vector2.ZERO, 26.0, 0.0, TAU, 24, Color("#efbd67"), 2.0)
	if fall_timer > 0.0:
		draw_arc(Vector2.ZERO, 28.0, 0.0, TAU, 24, Color("#e36a52"), 3.0)
	if hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 15.0, Color(1.0, 0.4, 0.3, 0.35))
