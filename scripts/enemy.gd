extends Node2D

var target
var is_cavalry: bool = true
var body_color: Color = Color("#8d5637")
var trim_color: Color = Color("#d4a56b")
var health: float = 55.0
var max_health: float = 55.0
var speed: float = 78.0
var attack_timer: float = 0.0
var facing: Vector2 = Vector2.LEFT
var hit_flash: float = 0.0

func configure(follow_target: Node2D, cavalry: bool, main_color: Color, accent_color: Color) -> void:
	target = follow_target
	is_cavalry = cavalry
	body_color = main_color
	trim_color = accent_color
	if is_cavalry:
		health = 68.0
		max_health = 68.0
		speed = 88.0
	else:
		health = 82.0
		max_health = 82.0
		speed = 54.0

func _ready() -> void:
	add_to_group("enemies")

func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target) or target.health <= 0.0:
		return
	var to_target = target.global_position - global_position
	var distance = to_target.length()
	if distance > 28.0:
		facing = to_target.normalized()
		var move_speed := speed
		if is_cavalry and distance > 180.0:
			move_speed *= 1.22
		global_position += facing * move_speed * delta
	else:
		attack_timer -= delta
		if attack_timer <= 0.0:
			attack_timer = 1.25 if is_cavalry else 1.55
			target.take_damage(5.0 if is_cavalry else 7.0)
	hit_flash = maxf(0.0, hit_flash - delta)
	queue_redraw()

func take_damage(amount: float) -> void:
	health -= amount
	hit_flash = 0.12
	if health <= 0.0:
		queue_free()
	else:
		queue_redraw()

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
	draw_rect(Rect2(-bar_width / 2.0, -25.0, bar_width * clampf(health / max_health, 0.0, 1.0), 3.0), Color("#c85a43"), true)
	if hit_flash > 0.0:
		draw_circle(Vector2.ZERO, 14.0, Color(1.0, 0.85, 0.72, 0.35))
