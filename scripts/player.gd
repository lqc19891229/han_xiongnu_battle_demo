extends CharacterBody2D

const ARROW_SCRIPT = preload("res://scripts/arrow.gd")

@export var move_speed: float = 225.0
@export var gallop_speed: float = 335.0
@export var max_charge_time: float = 0.7
@export var min_shot_range: float = 300.0
@export var max_shot_range: float = 650.0

var move_dir: Vector2 = Vector2.RIGHT
var aim_dir: Vector2 = Vector2.LEFT
var health: float = 100.0
var stamina: float = 100.0
var arrows: int = 40
var is_drawing: bool = false
var charge_time: float = 0.0
var cooldown: float = 0.0
var reload_cooldown: float = 0.0
var max_stamina: float = 100.0

func _ready() -> void:
	collision_layer = 1
	collision_mask = 0

func _physics_process(delta: float) -> void:
	if health <= 0.0:
		velocity = Vector2.ZERO
		return

	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var galloping := Input.is_key_pressed(KEY_SHIFT) and stamina > 0.0 and input_dir.length() > 0.1
	var current_speed := move_speed
	if galloping:
		current_speed = gallop_speed
		stamina = maxf(0.0, stamina - 27.0 * delta)
	else:
		stamina = minf(max_stamina, stamina + 17.0 * delta)

	velocity = input_dir * current_speed
	move_and_slide()
	if input_dir.length() > 0.1:
		move_dir = input_dir.normalized()

	var mouse_vector := get_global_mouse_position() - global_position
	if mouse_vector.length() > 4.0:
		aim_dir = mouse_vector.normalized()

	cooldown = maxf(0.0, cooldown - delta)
	reload_cooldown = maxf(0.0, reload_cooldown - delta)
	if is_drawing:
		charge_time = minf(max_charge_time, charge_time + delta)
	queue_redraw()

func handle_battle_input(event: InputEvent) -> void:
	if health <= 0.0:
		if event is InputEventKey and event.pressed and event.keycode == KEY_F5:
			get_tree().reload_current_scene()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if arrows > 0 and cooldown <= 0.0 and reload_cooldown <= 0.0 and not is_drawing:
				is_drawing = true
				charge_time = 0.0
		else:
			if is_drawing:
				_fire_arrow()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R and arrows < 40 and reload_cooldown <= 0.0:
			reload_cooldown = 1.0
			arrows = 40
			is_drawing = false
			charge_time = 0.0
	queue_redraw()

func _shot_power() -> float:
	return clampf(charge_time / maxf(max_charge_time, 0.01), 0.18, 1.0)

func _shot_origin() -> Vector2:
	return global_position + aim_dir * 22.0

func _shot_endpoint() -> Vector2:
	var origin := _shot_origin()
	var distance := (get_global_mouse_position() - origin).dot(aim_dir)
	return origin + aim_dir * clampf(distance, 0.0, lerpf(min_shot_range, max_shot_range, _shot_power()))

func _fire_arrow() -> void:
	is_drawing = false
	if arrows <= 0:
		charge_time = 0.0
		return
	var mouse_vector := get_global_mouse_position() - global_position
	if mouse_vector.length() > 4.0:
		aim_dir = mouse_vector.normalized()
	var power := _shot_power()
	var origin := _shot_origin()
	var endpoint := _shot_endpoint()
	var arrow: Variant = ARROW_SCRIPT.new()
	arrow.configure(origin, endpoint, lerpf(750.0, 1150.0, power), lerpf(18.0, 44.0, power), aim_dir)
	get_parent().add_child(arrow)
	arrow.global_position = origin
	arrows -= 1
	cooldown = 0.30
	charge_time = 0.0

func take_damage(amount: float) -> void:
	health = maxf(0.0, health - amount)
	queue_redraw()

func _draw() -> void:
	# Ground shadow.
	draw_set_transform(Vector2(0, 9), 0.0, Vector2(1.7, 0.75))
	draw_circle(Vector2.ZERO, 13.0, Color(0.08, 0.07, 0.05, 0.28))

	# Horse body follows movement direction; this is deliberately independent from aim_dir.
	draw_set_transform(Vector2(0, 1), move_dir.angle(), Vector2(1.45, 1.0))
	draw_circle(Vector2.ZERO, 12.0, Color("#75462e"))
	draw_circle(Vector2(10, -1), 6.0, Color("#8d5b38"))
	draw_circle(Vector2(15, -3), 4.0, Color("#4c3023"))
	draw_line(Vector2(-5, 8), Vector2(-9, 15), Color("#3d2a20"), 3.0)
	draw_line(Vector2(6, 8), Vector2(9, 15), Color("#3d2a20"), 3.0)
	draw_line(Vector2(-7, -7), Vector2(-14, -12), Color("#2d241b"), 3.0)
	draw_line(Vector2(4, -8), Vector2(8, -14), Color("#2d241b"), 3.0)

	# Rider torso and head.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_colored_polygon(PackedVector2Array([Vector2(-7, -8), Vector2(5, -10), Vector2(8, 2), Vector2(-4, 5)]), Color("#8b3f2c"))
	draw_circle(Vector2(1, -14), 5.5, Color("#d3a276"))
	draw_arc(Vector2(1, -15), 6.0, PI, TAU, 12, Color("#30251d"), 3.0)
	draw_line(Vector2(-4, -19), Vector2(7, -19), Color("#c2a36b"), 3.0)

	# Bow, arrow and arm point toward the mouse, not the horse's travel direction.
	draw_set_transform(Vector2(4, -9), aim_dir.angle(), Vector2.ONE)
	draw_arc(Vector2(8, 0), 10.5, -1.18, 1.18, 18, Color("#d8b16e"), 2.4)
	draw_line(Vector2(12, -9), Vector2(12, 9), Color("#e7d3a9"), 1.0)
	draw_line(Vector2(0, 0), Vector2(8, 0), Color("#d3a276"), 3.0)
	if is_drawing:
		var pull := clampf(charge_time / max_charge_time, 0.0, 1.0)
		draw_line(Vector2(1, 0), Vector2(25.0 + pull * 4.0, 0), Color("#ead6ae"), 2.0)
		draw_circle(Vector2(25.0 + pull * 4.0, 0), 2.0, Color("#f4e5bd"))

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
