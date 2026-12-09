extends Node2D

var faction_id: int = 0
var origin: Vector2
var endpoint: Vector2
var direction: Vector2 = Vector2.RIGHT
var speed: float = 900.0
var damage: float = 28.0
var height: float = 12.0
var travelled: float = 0.0
var total_distance: float = 0.0
var stuck: bool = false
var fade_time: float = 1.5
var penetration: float = 0.30

func configure(start: Vector2, finish: Vector2, shot_speed: float, shot_damage: float, shot_direction: Vector2, shooter_faction: int = 0, shot_penetration: float = 0.30) -> void:
	faction_id = shooter_faction
	origin = start
	endpoint = finish
	direction = shot_direction.normalized()
	total_distance = start.distance_to(finish)
	speed = shot_speed
	damage = shot_damage
	penetration = shot_penetration

func _ready() -> void:
	add_to_group("battle_projectiles")

func _physics_process(delta: float) -> void:
	if get_parent().get("battle_finished"):
		queue_free()
		return
	if stuck:
		fade_time -= delta
		if fade_time <= 0.0:
			queue_free()
		return

	var previous := global_position
	travelled = minf(total_distance, travelled + speed * delta)
	var next := origin + direction * travelled
	var segment := next - previous
	var segment_length_squared := segment.length_squared()
	var best_enemy: Node2D = null
	var best_t: float = INF
	# Use the first circle intersection along the swept ground segment.
	# Height is visual only, so charge cannot cause an otherwise valid shot to miss.
	for enemy in get_tree().get_nodes_in_group("battle_units"):
		if not is_instance_valid(enemy) or not enemy.call("is_alive") or enemy.get("faction_id") == faction_id:
			continue
		var offset := previous - (enemy as Node2D).global_position
		var radius := 18.0
		var c := offset.length_squared() - radius * radius
		var hit_t := INF
		if c <= 0.0:
			hit_t = 0.0
		elif segment_length_squared > 0.0001:
			var b := offset.dot(segment)
			var discriminant := b * b - segment_length_squared * c
			if discriminant >= 0.0:
				var entry := (-b - sqrt(discriminant)) / segment_length_squared
				if entry >= 0.0 and entry <= 1.0:
					hit_t = entry
		if hit_t < best_t:
			best_t = hit_t
			best_enemy = enemy

	if best_enemy != null:
		global_position = previous + segment * best_t
		best_enemy.call("receive_hit", damage, -direction, true, penetration)
		height = 0.0
		stuck = true
		fade_time = 0.65
	else:
		global_position = next
		var progress := travelled / maxf(total_distance, 0.01)
		height = 12.0 * (1.0 - progress) + sin(progress * PI) * 16.0
		if travelled >= total_distance:
			global_position = endpoint
			height = 0.0
			stuck = true
	queue_redraw()

func _draw() -> void:
	draw_circle(Vector2(0, 3), 3.2, Color(0.08, 0.06, 0.04, 0.24))
	draw_set_transform(Vector2(0, -height), direction.angle(), Vector2.ONE)
	var arrow_color := Color("#e6d5a7") if not stuck else Color("#9e8155")
	if not stuck:
		draw_line(Vector2(-30, 0), Vector2(-10, 0), Color(0.95, 0.88, 0.65, 0.4), 2.0)
	draw_line(Vector2(-10, 0), Vector2(8, 0), arrow_color, 2.5)
	draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(3, -3), Vector2(3, 3)]), Color("#d8d0bb"))
	draw_line(Vector2(-9, 0), Vector2(-13, -3), Color("#8b5138"), 1.2)
	draw_line(Vector2(-9, 0), Vector2(-13, 3), Color("#8b5138"), 1.2)
