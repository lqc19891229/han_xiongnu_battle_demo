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
var battle_finished: bool = false
var dead: Array[int] = [0, 0]
var escaped: Array[int] = [0, 0]

func record_casualty(team: int, fled: bool) -> void:
	if fled:
		escaped[team] += 1
	else:
		dead[team] += 1

func team_losses(team: int) -> int:
	return dead[team] + escaped[team]
var selected_group: int = 0
var group_orders: Array[String] = ["Charge", "Charge", "Charge", "Charge"]
var command_names: Array[String] = ["All", "Infantry", "Ranged", "Cavalry"]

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
	player.global_position = Vector2(-300, 0)
	add_child(player)
	var camera := Camera2D.new()
	camera.name = "BattleCamera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	camera.zoom = Vector2(1.0, 1.0)
	player.add_child(camera)
	camera.make_current()

func _spawn_enemies() -> void:
	for i in range(29):
		var kind := "infantry" if i < 10 else ("spearman" if i < 15 else ("archer" if i < 20 else ("crossbow" if i < 25 else "cavalry")))
		_spawn_unit(0, kind, i, Vector2(-460 - floorf(float(i) / 10.0) * 42.0, float(i % 10 - 5) * 42.0))
	for i in range(30):
		var kind := "cavalry" if i < 15 else "horse_archer"
		_spawn_unit(1, kind, i, Vector2(430 + floorf(float(i) / 10.0) * 45.0, float(i % 10 - 5) * 42.0))

func _spawn_unit(team: int, kind: String, index: int, pos: Vector2) -> void:
	var unit: Variant = ENEMY_SCRIPT.new()
	unit.name = "Unit_%d_%02d" % [team, index]
	unit.configure(team, kind, player, Vector2(-65.0 - floorf(float(index) / 8.0) * 35.0, float(index % 8) * 35.0 - 120.0))
	unit.position = pos
	add_child(unit)

func _matches_group(unit: Node) -> bool:
	var kind: String = unit.get("troop_type")
	match selected_group:
		1: return kind in ["infantry", "spearman"]
		2: return kind in ["archer", "crossbow"]
		3: return kind in ["cavalry", "horse_archer"]
	return true

func _issue_order(order: String) -> void:
	if selected_group == 0:
		group_orders.fill(order.capitalize())
	else:
		group_orders[selected_group] = order.capitalize()
		group_orders[0] = "Mixed"
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit != player and unit.get("faction_id") == 0 and _matches_group(unit):
			unit.call("set_order", order, get_global_mouse_position())

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# This root is only a visual HUD container. It must not consume world mouse input.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)

	var top_panel := _make_panel(root, Vector2(18, 16), Vector2(350, 145))
	top_label = _make_label(top_panel, "FRONTIER SKIRMISH\nHan 30 vs Xiongnu 30", 17)

	var player_panel := _make_panel(root, Vector2(18, 585), Vector2(300, 112))
	player_label = _make_label(player_panel, "Mounted Archer\nHealth: 100 / 100\nStamina: 100 / 100", 16)

	var weapon_panel := _make_panel(root, Vector2(965, 585), Vector2(295, 112))
	weapon_label = _make_label(weapon_panel, "Composite Bow\nArrows: 40 / 40\nDraw: 0%", 16)

	var help_panel := _make_panel(root, Vector2(330, 585), Vector2(625, 112))
	help_label = _make_label(help_panel, "WASD Move | Shift Gallop | Q Weapon | R Refill\nLMB Attack / Bow | RMB Guard (melee)\n1 All  2 Infantry  3 Ranged  4 Cavalry\nF1 Follow  F2 Move  F3 Hold  F4 Charge  F5 Harass  F6 Retreat", 14)

	result_label = Label.new()
	result_label.position = Vector2(290, 255)
	result_label.size = Vector2(700, 150)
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
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F5 and battle_finished:
			get_tree().reload_current_scene()
			return
		if battle_finished:
			return
		match event.keycode:
			KEY_1: selected_group = 0
			KEY_2: selected_group = 1
			KEY_3: selected_group = 2
			KEY_4: selected_group = 3
			KEY_F1: _issue_order("follow")
			KEY_F2: _issue_order("move")
			KEY_F3: _issue_order("hold")
			KEY_F4: _issue_order("charge")
			KEY_F5: _issue_order("harass")
			KEY_F6: _issue_order("retreat")
	if not battle_finished and is_instance_valid(player):
		player.handle_battle_input(event)

func _process(_delta: float) -> void:
	if not is_instance_valid(player):
		return
	var allies := 0
	var enemies := 0
	var han_routing := 0
	var xiongnu_routing := 0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not unit.call("is_alive"):
			continue
		if unit.get("faction_id") == 0:
			allies += 1
			if unit.get("routing"):
				han_routing += 1
		else:
			enemies += 1
			if unit.get("routing"):
				xiongnu_routing += 1
	top_label.text = "FRONTIER SKIRMISH\nHan: %d / 30   Xiongnu: %d / 30\nRouting: %d / %d | Escaped: %d / %d\nGroup: %s | Order: %s" % [allies, enemies, han_routing, xiongnu_routing, escaped[0], escaped[1], command_names[selected_group], group_orders[selected_group]]
	player_label.text = "Mounted Warrior\nHealth: %d / 100\nStamina: %d / 100 | Speed: %d" % [roundi(player.health), roundi(player.stamina), roundi(player.horse_speed)]
	player_label.text += "\n" + player.defense_status()
	var draw_percent := roundi(clampf(player.charge_time / player.max_charge_time, 0.0, 1.0) * 100.0)
	weapon_label.text = "%s (Q)\nArrows: %d / 40\nDraw: %d%%" % [player.weapon_name(), player.arrows, draw_percent]
	if not battle_finished and (player.health <= 0.0 or enemies - xiongnu_routing == 0):
		battle_finished = true
		player.is_drawing = false
		player.guarding = false
		player.guard_flash = 0.0
		player.guard_break = 0.0
		player.attack_windup = 0.0
		player.set_physics_process(false)
		player.queue_redraw()
		for arrow in get_tree().get_nodes_in_group("battle_projectiles"):
			arrow.queue_free()
		var outcome := "VICTORY" if enemies - xiongnu_routing == 0 and player.health > 0.0 else "DEFEAT"
		result_label.text = "%s\nHan: dead %d | escaped %d | routing %d\nXiongnu: dead %d | escaped %d | routing %d\nPress F5 to restart" % [outcome, dead[0], escaped[0], han_routing, dead[1], escaped[1], xiongnu_routing]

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
