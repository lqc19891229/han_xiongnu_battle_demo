extends Node2D

var velocity: Vector2 = Vector2.RIGHT * 700.0
var height: float = 12.0
var vertical_velocity: float = 170.0
var gravity: float = 430.0
var damage: float = 28.0
var age: float = 0.0
var stuck: bool = false
var fade_time: float = 5.0

func _process(delta: float) -> void:
	age += delta
	if stuck:
		fade_time -= delta
		if fade_time <= 0.0:
			queue_free()
		return

	# Keep the previous and current positions so fast arrows cannot skip over a target between frames.
	var previous_position := global_position
	var previous_height := height
	global_position += velocity * delta
	height += vertical_velocity * delta
	vertical_velocity -= gravity * delta

	var segment := global_position - previous_position
	var segment_length_squared := segment.length_squared()
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy):
			continue
		var closest_t := 0.0
		if segment_length_squared > 0.001:
			closest_t = clampf((enemy.global_position - previous_position).dot(segment) / segment_length_squared, 0.0, 1.0)
		var closest_point := previous_position + segment * closest_t
		var impact_height := lerpf(previous_height, height, closest_t)
		if closest_point.distance_to(enemy.global_position) <= 16.0 and impact_height >= -1.0 and impact_height <= 43.0:
			enemy.take_damage(damage)
			global_position = closest_point
			height = impact_height
			stuck = true
			velocity = Vector2.ZERO
			vertical_velocity = 0.0
			fade_time = 0.65
			break

	if not stuck and height <= 0.0 and vertical_velocity < 0.0:
		height = 0.0
		stuck = true
		velocity = Vector2.ZERO
		fade_time = 5.0
	if age > 2.2:
		queue_free()
	queue_redraw()

func _draw() -> void:
	# The shadow stays on the ground; the arrow sprite is lifted by its simulated height.
	draw_circle(Vector2(0, 3), 3.2, Color(0.08, 0.06, 0.04, 0.24))
	var draw_angle := velocity.angle() if velocity.length() > 0.1 else 0.0
	draw_set_transform(Vector2(0, -height), draw_angle, Vector2.ONE)
	var arrow_color := Color("#e6d5a7") if not stuck else Color("#9e8155")
	draw_line(Vector2(-10, 0), Vector2(8, 0), arrow_color, 2.0)
	draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(3, -3), Vector2(3, 3)]), Color("#d8d0bb"))
	draw_line(Vector2(-9, 0), Vector2(-13, -3), Color("#8b5138"), 1.2)
	draw_line(Vector2(-9, 0), Vector2(-13, 3), Color("#8b5138"), 1.2)
