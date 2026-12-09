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
var formation_names: Array[String] = ["Line", "Shield wall", "Square", "Wedge", "Loose"]
var group_formations: Array[int] = [0, 0, 0, 0]
var formation_preview: Array[Vector2] = []
var preview_timer: float = 0.0
var tactic_timer: float = 0.0
var tactic_elapsed: float = 0.0
var enemy_tactic: String = "Deploy"
var enemy_phase: String = "probe"
var enemy_phase_time: float = 0.0
var reserve_released: bool = false
var formation_serial: int = 0
var formation_timer: float = 0.0
var formations: Dictionary = {}

func _update_formations(delta: float) -> void:
	formation_timer -= delta
	if formation_timer > 0.0:
		return
	formation_timer = 0.5
	var cohorts: Dictionary = {}
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit == player or unit.get("faction_id") != 0 or not unit.call("is_alive") or unit.get("routing"):
			continue
		var id: int = unit.get("formation_id")
		if id <= 0 or unit.get("wedge_charge"):
			continue
		if not cohorts.has(id):
			cohorts[id] = []
		cohorts[id].append(unit)
	for id in formations.keys():
		if not cohorts.has(id):
			formations.erase(id)
			continue
		var state: Dictionary = formations[id]
		var members: Array[Node2D] = []
		for unit in cohorts[id]:
			members.append(unit as Node2D)
		var ready := 0
		for unit in members:
			if unit.call("formation_in_position"):
				ready += 1
		var integrity := float(ready) / float(maxi(1, int(state.count)))
		if bool(state.established) and integrity < 0.4:
			for unit in members:
				unit.call("formation_break_shock")
			state.established = false
		elif integrity >= 0.7 and members.size() >= 3:
			state.established = true
		for unit in members:
			unit.set("formation_integrity", integrity)
		# Compact the surviving static/follow slots after losses, not every frame.
		if members.size() < int(state.count):
			var center: Vector2 = state.center
			var heading: Vector2 = state.heading
			if state.order == "follow":
				heading = player.move_dir
				center = player.global_position + (state.follow_center as Vector2).rotated(heading.angle())
			_assign_formation(members, str(state.order), center, heading, int(state.kind), int(id), false)

func _selected_integrity() -> String:
	var units := _selected_units()
	var total := 0.0
	var count := 0
	for unit in units:
		if int(unit.get("formation_id")) > 0:
			total += float(unit.get("formation_integrity"))
			count += 1
	return "%d%%" % roundi(total / float(count) * 100.0) if count > 0 else "--"


func _update_enemy_tactics(delta: float) -> void:
	tactic_elapsed += delta
	enemy_phase_time += delta
	tactic_timer -= delta
	if tactic_timer > 0.0:
		return
	tactic_timer = 0.8
	var han: Array[Node2D] = []
	var xiongnu: Array[Node2D] = []
	var han_center := Vector2.ZERO
	var enemy_center := Vector2.ZERO
	var morale_total := 0.0
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if not unit.call("is_alive") or unit.get("routing"):
			continue
		var soldier := unit as Node2D
		if unit.get("faction_id") == 0:
			han.append(soldier)
			han_center += soldier.global_position
		else:
			xiongnu.append(soldier)
			enemy_center += soldier.global_position
			morale_total += float(unit.get("morale"))
	if han.is_empty() or xiongnu.is_empty():
		return
	han_center /= float(han.size())
	enemy_center /= float(xiongnu.size())
	var average_morale := morale_total / float(xiongnu.size())
	var advance := enemy_center.direction_to(han_center)
	if advance.length_squared() < 0.01:
		advance = Vector2.LEFT
	var side := advance.orthogonal()
	var next_phase := enemy_phase
	if enemy_phase == "regroup":
		if (average_morale >= 48.0 and enemy_phase_time >= 5.0) or enemy_phase_time >= 12.0:
			next_phase = "assault"
	elif enemy_phase_time >= 8.0 and (average_morale < 35.0 or (xiongnu.size() <= 10 and han.size() > xiongnu.size() * 1.5)):
		next_phase = "regroup"
	elif enemy_phase == "probe" and (tactic_elapsed >= 14.0 or han.size() <= 24 or enemy_center.distance_to(han_center) < 240.0):
		next_phase = "assault"
	if next_phase != enemy_phase:
		enemy_phase = next_phase
		enemy_phase_time = 0.0
	if enemy_phase == "assault" and (tactic_elapsed >= 25.0 or han.size() <= 20 or xiongnu.size() <= 20):
		reserve_released = true
	enemy_tactic = "Regroup" if enemy_phase == "regroup" else ("Harass / flank" if enemy_phase == "probe" else ("Full assault" if reserve_released else "Flank assault"))
	# Fixed role IDs are assigned at spawn; surviving units retain roles.
	for unit in xiongnu:
		var role: String = unit.get("tactical_role")
		var local_offset: Vector2 = unit.get("tactical_offset")
		if unit.get("lost_mount") or unit.get("using_backup"):
			unit.call("apply_tactic", "attack", han_center)
			continue
		var goal := enemy_center
		var mode := "attack"
		if enemy_phase == "regroup":
			goal = han_center - advance * 360.0 + side * local_offset.y
			mode = "regroup"
		elif role == "screen":
			mode = "harass"
			goal = han_center
		elif role == "reserve" and not reserve_released:
			goal = han_center - advance * 420.0 + side * local_offset.y
			mode = "stage"
		elif role in ["left", "right"] and enemy_phase == "probe":
			var wing := -1.0 if role == "left" else 1.0
			goal = han_center - advance * 110.0 + side * (wing * 300.0 + local_offset.y)
			mode = "stage"
		elif role in ["left", "right"]:
			# Prefer vulnerable ranged targets; release individual cavalry once assault starts.
			mode = "flank_attack"
		unit.call("apply_tactic", mode, goal.clamp(Vector2(-1250, -760), Vector2(1250, 760)))


func _unit_group(unit: Node) -> int:
	var kind: String = unit.get("original_troop_type")
	if kind in ["infantry", "spearman"]:
		return 1
	if kind in ["archer", "crossbow"]:
		return 2
	return 3

func _formation_slots(kind: int, count: int) -> Array[Vector2]:
	var points: Array[Vector2] = []
	if count <= 0:
		return points
	var spacing := 38.0
	var columns := mini(count, 8)
	match kind:
		1:
			spacing = 30.0
			columns = mini(count, 10)
		2:
			columns = ceili(sqrt(float(count)))
		4:
			spacing = 65.0
			columns = mini(count, 6)
	if kind == 3:
		var row := 0
		while points.size() < count:
			var row_count := mini(row + 1, count - points.size())
			for col in range(row_count):
				points.append(Vector2(-float(row) * 42.0, (float(col) - float(row_count - 1) * 0.5) * 42.0))
			row += 1
	else:
		for i in range(count):
			var row := floori(float(i) / float(columns))
			var row_count := mini(columns, count - row * columns)
			var col := i % columns
			points.append(Vector2(-float(row) * spacing, (float(col) - float(row_count - 1) * 0.5) * spacing))
	var center := Vector2.ZERO
	for point in points:
		center += point
	center /= float(count)
	for i in range(points.size()):
		points[i] -= center
	return points

func _selected_units() -> Array[Node2D]:
	var units: Array[Node2D] = []
	for unit in get_tree().get_nodes_in_group("battle_units"):
		if unit != player and unit.get("faction_id") == 0 and unit.call("is_alive") and not unit.get("routing") and _matches_group(unit):
			units.append(unit as Node2D)
	return units

func _set_formation(kind: int) -> void:
	if selected_group == 0:
		group_formations.fill(kind)
	else:
		group_formations[selected_group] = kind
		group_formations[0] = -1
	# Switching formation explicitly regroups at the current group center.
	_issue_order("hold")

func _formation_label() -> String:
	var kind := group_formations[selected_group]
	return "Mixed" if kind < 0 else formation_names[kind]

func _assign_formation(units: Array[Node2D], order: String, center: Vector2, heading: Vector2, kind: int, cohort_id: int = 0, preview: bool = true) -> void:
	var slots := _formation_slots(kind, units.size())
	if slots.is_empty():
		return
	var remaining := units.duplicate()
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for local_slot in slots:
		var offset := local_slot.rotated(heading.angle())
		low = low.min(offset)
		high = high.max(offset)
	center = center.clamp(Vector2(-1370, -870) - low, Vector2(1370, 870) - high)
	if cohort_id == 0:
		formation_serial += 1
		cohort_id = formation_serial
	var established := false
	if formations.has(cohort_id):
		established = bool(formations[cohort_id].established)
	formations[cohort_id] = {"count": units.size(), "center": center, "heading": heading, "kind": kind, "order": order, "established": established, "follow_center": (center - player.global_position).rotated(-heading.angle())}
	for local_slot in slots:
		var offset := local_slot.rotated(heading.angle())
		var goal := center + offset
		var best := 0
		var best_distance := INF
		for i in range(remaining.size()):
			var distance := remaining[i].global_position.distance_squared_to(goal)
			if distance < best_distance:
				best = i
				best_distance = distance
		var unit: Node2D = remaining.pop_at(best)
		unit.call("set_formation_order", order, goal, offset, heading, kind)
		unit.set("formation_id", cohort_id)
		unit.set("formation_integrity", 0.0)
		if preview:
			formation_preview.append(goal)


func _ready() -> void:
	_add_grass()
	_spawn_player()
	_spawn_enemies()
	_build_hud()
	_update_enemy_tactics(0.0)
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
	if team == 1:
		unit.tactical_role = "left" if index < 6 else ("right" if index < 12 else ("reserve" if index < 15 else "screen"))
		unit.tactical_offset = Vector2(0.0, float(index % 6 - 2) * 34.0)
	add_child(unit)

func _matches_group(unit: Node) -> bool:
	var kind: String = unit.get("original_troop_type")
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
	var units := _selected_units()
	if units.is_empty():
		return
	if order not in ["follow", "move", "hold"]:
		var wedge_units: Array[Node2D] = []
		if order == "charge":
			for unit in units:
				if unit.get("formation_kind") == 3 and unit.get("is_cavalry") and unit.get("troop_type") == "cavalry" and unit.call("formation_effect_active"):
					wedge_units.append(unit)
		for unit in units:
			unit.call("set_order", order, get_global_mouse_position(), unit in wedge_units)
		formation_preview.clear()
		queue_redraw()
		return
	var center := Vector2.ZERO
	for unit in units:
		center += unit.global_position
	center /= float(units.size())
	var heading := center.direction_to(get_global_mouse_position())
	if heading.length_squared() < 0.01:
		heading = Vector2.RIGHT
	if order == "move":
		center = get_global_mouse_position()
	elif order == "follow":
		center = player.global_position - player.move_dir * 150.0
		heading = player.move_dir
	formation_preview.clear()
	if selected_group == 0 and group_formations[0] < 0:
		for group in range(1, 4):
			var subgroup: Array[Node2D] = []
			for unit in units:
				if _unit_group(unit) == group:
					subgroup.append(unit)
			var group_center := center + heading.orthogonal() * float(group - 2) * 420.0
			_assign_formation(subgroup, order, group_center, heading, group_formations[group])
	else:
		_assign_formation(units, order, center, heading, group_formations[selected_group])
	preview_timer = 2.5
	queue_redraw()

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# This root is only a visual HUD container. It must not consume world mouse input.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)

	var top_panel := _make_panel(root, Vector2(18, 16), Vector2(390, 188))
	top_label = _make_label(top_panel, "FRONTIER SKIRMISH\nHan 30 vs Xiongnu 30", 17)

	var player_panel := _make_panel(root, Vector2(18, 560), Vector2(300, 137))
	player_label = _make_label(player_panel, "Mounted Archer\nHealth: 100 / 100\nStamina: 100 / 100", 16)

	var weapon_panel := _make_panel(root, Vector2(965, 585), Vector2(295, 112))
	weapon_label = _make_label(weapon_panel, "Composite Bow\nArrows: 40 / 40\nDraw: 0%", 16)

	var help_panel := _make_panel(root, Vector2(330, 585), Vector2(625, 112))
	help_label = _make_label(help_panel, "WASD Move | Shift Gallop | Q Weapon | R Refill (finite) | E Mount\nLMB Attack / Bow | RMB Guard (melee)\n1 All  2 Infantry  3 Ranged  4 Cavalry\nF1 Follow  F2 Move  F3 Hold  F4 Charge  F5 Harass  F6 Retreat\n5 Line  6 Wall  7 Square  8 Wedge  9 Loose", 13)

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
			KEY_5: _set_formation(0)
			KEY_6: _set_formation(1)
			KEY_7: _set_formation(2)
			KEY_8: _set_formation(3)
			KEY_9: _set_formation(4)
			KEY_F1: _issue_order("follow")
			KEY_F2: _issue_order("move")
			KEY_F3: _issue_order("hold")
			KEY_F4: _issue_order("charge")
			KEY_F5: _issue_order("harass")
			KEY_F6: _issue_order("retreat")
	if not battle_finished and is_instance_valid(player):
		player.handle_battle_input(event)

func _process(_delta: float) -> void:
	if preview_timer > 0.0:
		preview_timer -= _delta
		if preview_timer <= 0.0:
			formation_preview.clear()
			queue_redraw()
	if not is_instance_valid(player):
		return
	if not battle_finished and player.health > 0.0:
		_update_enemy_tactics(_delta)
		_update_formations(_delta)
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
	top_label.text += "\nFormation: " + _formation_label() + " | " + _selected_integrity() + "\nEnemy: " + enemy_tactic
	player_label.text = "%s\nHealth: %d / 100 | Horse: %d / %d\nStamina: %d / 100 | Speed: %d" % [player.mount_status(), roundi(player.health), roundi(player.horse_health), roundi(player.max_horse_health), roundi(player.stamina), roundi(player.horse_speed)]
	player_label.text += "\n" + player.defense_status() + " | Shield: %d/%d" % [roundi(player.shield_health), roundi(player.max_shield_health)]
	var draw_percent := roundi(clampf(player.charge_time / player.max_charge_time, 0.0, 1.0) * 100.0)
	weapon_label.text = "%s (Q)\nArrows: %d/%d + %d\nDraw: %d%% | %s" % [player.weapon_name(), player.arrows, player.bow_weapon.ammo_capacity, player.reserve_arrows, draw_percent, player.ammo_status()]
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

	for point in formation_preview:
		draw_arc(to_local(point), 12.0, 0.0, TAU, 18, Color("#b9e5bd"), 1.5)
