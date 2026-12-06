extends Node2D

const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const ENEMY_SCRIPT = preload("res://scripts/enemy.gd")

var player: Variant
var grass: Array[Vector2] = []
var hud_layer: CanvasLayer
var top_label: Label
var player_label: Label
var weapon_label: Label
var help_label: Label
var result_label: Label
var initial_enemy_count: int = 0

func _ready() -> void:
	_add_grass()
	_spawn_player()
	_spawn_enemies()
	_build_hud()
	queue_redraw()

func _add_grass() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 240619
	for i in range(850):
		grass.append(Vector2(rng.randf_range(-1500.0, 1500.0), rng.randf_range(-1000.0, 1000.0)))

func _spawn_player() -> void:
	player = PLAYER_SCRIPT.new()
	player.name = "PlayerMountedArcher"
	player.global_position = Vector2.ZERO
	add_child(player)
	var camera := Camera2D.new()
	camera.name = "BattleCamera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	camera.zoom = Vector2(1.0, 1.0)
	player.add_child(camera)
	camera.make_current()

func _spawn_enemies() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Pursuing steppe cavalry approach from the west.
	for i in range(12):
		var enemy: Variant = ENEMY_SCRIPT.new()
		enemy.name = "XiongnuCavalry_%02d" % i
		enemy.configure(player, true, Color("#8d5637"), Color("#d4a56b"))
		enemy.global_position = Vector2(-420.0 - rng.randf_range(0.0, 220.0), rng.randf_range(-330.0, 330.0))
		add_child(enemy)
	# Han infantry form a loose line to the east.
	for i in range(8):
		var enemy: Variant = ENEMY_SCRIPT.new()
		enemy.name = "HanInfantry_%02d" % i
		enemy.configure(player, false, Color("#7b3030"), Color("#d6b28a"))
		enemy.global_position = Vector2(390.0 + rng.randf_range(0.0, 120.0), -260.0 + float(i) * 72.0)
		add_child(enemy)
	initial_enemy_count = 20

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# This root is only a visual HUD container. It must not consume world mouse input.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)

	var top_panel := _make_panel(root, Vector2(18, 16), Vector2(310, 104))
	top_label = _make_label(top_panel, "FRONTIER SKIRMISH\nMounted Archery Test\nEnemies remaining: 20", 17)

	var player_panel := _make_panel(root, Vector2(18, 585), Vector2(300, 112))
	player_label = _make_label(player_panel, "Mounted Archer\nHealth: 100 / 100\nStamina: 100 / 100", 16)

	var weapon_panel := _make_panel(root, Vector2(965, 585), Vector2(295, 112))
	weapon_label = _make_label(weapon_panel, "Composite Bow\nArrows: 40 / 40\nDraw: 0%", 16)

	var help_panel := _make_panel(root, Vector2(350, 620), Vector2(580, 76))
	help_label = _make_label(help_panel, "WASD Move   SHIFT Gallop   Hold LMB Draw / Release Shoot\nR Refill arrows   Aim with mouse — shoot independently of horse direction", 14)

	result_label = Label.new()
	result_label.position = Vector2(430, 275)
	result_label.size = Vector2(420, 80)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result_label.add_theme_font_size_override("font_size", 28)
	result_label.add_theme_color_override("font_color", Color("#fff0cf"))
	result_label.add_theme_color_override("font_outline_color", Color("#2b2118"))
	result_label.add_theme_constant_override("outline_size", 5)
	result_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(result_label)
	result_label.text = ""

func _make_panel(parent: Control, pos: Vector2, size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = pos
	panel.custom_minimum_size = size
	# HUD panels are decorative; let clicks pass through to the battlefield.
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.085, 0.065, 0.88)
	style.border_color = Color(0.68, 0.52, 0.30, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _make_label(parent: Control, value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#f5e6c8"))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _unhandled_input(event: InputEvent) -> void:
	if player != null and is_instance_valid(player):
		player.handle_battle_input(event)

func _process(_delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var alive := get_tree().get_nodes_in_group("enemies").size()
	top_label.text = "FRONTIER SKIRMISH\nMounted Archery Test\nEnemies remaining: %d / %d" % [alive, initial_enemy_count]
	player_label.text = "Mounted Archer\nHealth: %d / 100\nStamina: %d / 100" % [roundi(player.health), roundi(player.stamina)]
	var draw_percent := 0
	if player.is_drawing:
		draw_percent = roundi(clampf(player.charge_time / player.max_charge_time, 0.0, 1.0) * 100.0)
	weapon_label.text = "Composite Bow\nArrows: %d / 40\nDraw: %d%%" % [player.arrows, draw_percent]
	if player.health <= 0.0:
		result_label.text = "YOU HAVE FALLEN\nPress F5 to restart"
	elif alive == 0:
		result_label.text = "FIELD CLEARED\nMounted archery demonstration complete"
	else:
		result_label.text = ""

func _draw() -> void:
	draw_rect(Rect2(-3000, -3000, 6000, 6000), Color("#777447"), true)
	# Broad, subtle strips create a dry steppe texture without a tile asset dependency.
	draw_rect(Rect2(-3000, -180, 6000, 360), Color(0.62, 0.57, 0.34, 0.16), true)
	for p in grass:
		draw_line(p, p + Vector2(3.0, -5.0), Color(0.30, 0.34, 0.17, 0.48), 1.4)
		draw_line(p + Vector2(2.0, 1.0), p + Vector2(6.0, -3.0), Color(0.85, 0.76, 0.47, 0.30), 1.0)
	# Sparse scrub patches.
	for i in range(26):
		var x := float((i * 173) % 2200) - 1100.0
		var y := float((i * 97) % 1400) - 700.0
		draw_circle(Vector2(x, y), 8.0 + float(i % 4) * 2.0, Color(0.34, 0.36, 0.20, 0.25))
