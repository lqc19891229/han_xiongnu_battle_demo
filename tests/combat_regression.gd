extends SceneTree

const BATTLE = preload("res://scenes/battle.tscn")
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + message)

func _run() -> void:
	seed(12345)
	var battle: Variant = BATTLE.instantiate()
	root.add_child(battle)
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	var player: Variant = battle.player
	var units: Array[Node] = get_nodes_in_group("battle_units")
	check(units.size() == 60, "60 initial units")
	var enemies: Array[Node] = []
	var allies: Array[Node2D] = []
	for unit in units:
		if unit.get("faction_id") == 1:
			enemies.append(unit)
		elif unit != player:
			allies.append(unit as Node2D)
	check(enemies.size() == 30 and allies.size() == 29, "team sizes")
	if enemies.is_empty() or allies.is_empty():
		quit(1)
		return
	for kind in range(5):
		for count in [0, 1, 5, 15, 29]:
			var slots: Array[Vector2] = battle._formation_slots(kind, count)
			check(slots.size() == count, "slot count")
			var seen := {}
			var sum := Vector2.ZERO
			for point in slots:
				seen[point] = true
				sum += point
			check(seen.size() == count, "unique slots")
			check(sum.length() < 0.01, "centered slots")
	battle.formation_preview.clear()
	battle._assign_formation(allies, "hold", Vector2(1390, 890), Vector2.RIGHT, 4)
	var goals := {}
	for ally in allies:
		var goal: Vector2 = ally.get("hold_position")
		goals[goal] = true
		check(absf(goal.x) <= 1370.01 and absf(goal.y) <= 870.01, "edge slot within field")
	check(goals.size() == allies.size(), "edge slots stay unique")
	battle.selected_group = 2
	battle._issue_order("harass")
	for ally in allies:
		if ally.get("troop_type") in ["archer", "crossbow"]:
			check(ally.get("order") == "harass", "ranged group command")
		else:
			check(ally.get("order") == "hold", "other groups unchanged")
	# Preserve legacy unarmored weapon-guard checks.
	player.configure_protection("unarmored", 0.0, 0.0)
	player.weapon_index = 1
	player.guarding = true
	player.aim_dir = Vector2.RIGHT
	player.receive_hit(0.0, Vector2.RIGHT, false)
	check(is_equal_approx(player.stamina, 100.0), "zero hit costs no stamina")
	player.receive_hit(20.0, Vector2.RIGHT, false)
	check(is_equal_approx(player.health, 95.0), "guard reduces damage")
	check(is_equal_approx(player.stamina, 84.0), "guard stamina")
	check(is_equal_approx(player.horse_health, 60.0), "guard protects mount")
	player.guarding = false
	player._toggle_mount()
	check(not player.mounted and player.troop_type == "infantry", "dismount")
	player._toggle_mount()
	check(player.mounted and player.troop_type == "cavalry", "remount")
	player.horse_health = 5.0
	player.receive_hit(20.0, Vector2.LEFT, true)
	check(not player.mounted and player.fall_timer > 0.0, "forced dismount")
	check(is_equal_approx(player.health, 80.0), "mount overflow transferred")
	var attacker: Variant = enemies[1]
	var dummy: Variant = allies[0]
	attacker.global_position = Vector2(0, 0)
	dummy.global_position = Vector2(20, 0)
	attacker.attack_timer = 0.0
	var initial_hp: float = dummy.health
	attacker._begin_attack(dummy, false)
	check(is_equal_approx(dummy.health, initial_hp), "windup does not deal immediate damage")
	dummy.global_position = Vector2(500, 0)
	attacker._advance_attack(1.0)
	check(is_equal_approx(dummy.health, initial_hp), "out of range attack misses")
	dummy.global_position = Vector2(20, 0)
	attacker.attack_timer = 0.0
	attacker._begin_attack(dummy, false)
	attacker._advance_attack(1.0)
	check(dummy.health < initial_hp, "in range attack resolves")
	var rider: Variant = enemies[2]
	var rider_hp: float = rider.health
	rider.receive_hit(20.0, Vector2.LEFT, true)
	check(is_equal_approx(rider.horse_health, 34.0), "AI mount damage split")
	check(rider.health < rider_hp, "AI rider takes remaining damage")
	check(rider.mount_speed_factor() < 1.0, "injured AI mount slows")
	rider.horse_health = 2.0
	rider.receive_hit(10.0, Vector2.LEFT, true)
	check(not rider.is_cavalry and rider.lost_mount and rider.fall_timer > 0.0, "AI forced dismount")
	check(rider.troop_type == "infantry" and rider.original_troop_type == "cavalry", "dismounted role and original group")
	var charger: Variant = enemies[3]
	var contact_dummy: Variant = allies[1]
	charger.global_position = Vector2(1010, 700)
	charger.velocity = Vector2(175, 0)
	contact_dummy.global_position = Vector2(1025, 700)
	var contact_hp: float = contact_dummy.health
	check(charger._charge_contact(Vector2(990, 700), 125.0, 175.0), "swept charge contact")
	check(contact_dummy.health < contact_hp, "charge contact damage")
	check(is_equal_approx(charger.velocity.length(), 175.0 * 0.55), "charge slows attacker")
	charger.velocity = Vector2(175, 0)
	check(not charger._charge_contact(Vector2(990, 700), 125.0, 175.0), "charge cooldown prevents repeat")
	player.configure_protection("lamellar", 4.0, 75.0)
	check(is_equal_approx(player.armor_damage(20.0, 0.0), 16.0), "armor reduces damage")
	check(is_equal_approx(player.armor_damage(20.0, 0.5), 18.0), "penetration ignores part of armor")
	check(is_equal_approx(player.shield_damage(20.0, Vector2.RIGHT, Vector2.RIGHT, true), 3.0), "front shield blocks arrows")
	check(is_equal_approx(player.shield_health, 58.0), "shield durability decreases")
	check(is_equal_approx(player.shield_damage(20.0, Vector2.LEFT, Vector2.RIGHT, true), 20.0), "rear hit bypasses shield")
	player.shield_health = 2.0
	check(is_equal_approx(player.shield_damage(20.0, Vector2.RIGHT, Vector2.RIGHT, false), 18.0), "shield break passes overflow")
	check(is_zero_approx(player.shield_health), "shield broken")
	var bowman: Variant = enemies[15]
	var old_ammo: int = bowman.ammo
	bowman.global_position = Vector2(0, 0)
	dummy.global_position = Vector2(20, 0)
	bowman.attack_timer = 0.0
	bowman._begin_attack(dummy, true)
	check(bowman.ammo == old_ammo, "AI windup does not spend ammo")
	bowman._advance_attack(1.0)
	check(bowman.ammo == old_ammo - 1 and bowman.reload_left > 0.0, "AI shot spends ammo and reloads")
	bowman.ammo = 0
	bowman._equip_backup_if_empty()
	check(bowman.using_backup and not bowman.active_weapon.ranged and bowman.original_troop_type == "horse_archer", "empty AI switches to backup")
	player.fall_timer = 0.0
	player.stamina = 5.0
	check(not player._spend_attack_stamina(8.0) and is_equal_approx(player.stamina, 5.0), "exhausted attack rejected")
	player.stamina = 20.0
	check(player._spend_attack_stamina(8.0) and is_equal_approx(player.stamina, 12.0), "attack consumes stamina")
	player.arrows = 35
	player.reserve_arrows = 3
	player._start_refill()
	check(player.arrows == 35 and player.refill_left > 0.0, "refill delayed")
	player._advance_refill(1.0)
	check(player.arrows == 38 and player.reserve_arrows == 0, "refill conserves total ammo")
	var wall: Array[Node2D] = [allies[0], allies[1], allies[2]]
	battle._assign_formation(wall, "hold", Vector2(-100, 300), Vector2.RIGHT, 1)
	for soldier in wall:
		soldier.global_position = soldier.get("hold_position")
		soldier.set("morale", 100.0)
		soldier.set("stagger", 0.0)
		soldier.set("shield_health", 55.0)
	battle.formation_timer = 0.0
	battle._update_formations(0.0)
	check(wall[0].call("formation_effect_active"), "formed wall with neighbors")
	wall[1].global_position += Vector2(500, 0)
	wall[2].global_position += Vector2(500, 0)
	battle.formation_timer = 0.0
	battle._update_formations(0.0)
	check(not wall[0].call("formation_effect_active"), "broken formation loses effect")
	check(is_equal_approx(float(wall[0].get("morale")), 92.0), "formation break morale shock")
	var square: Array[Node2D] = [allies[10], allies[11], allies[12]]
	battle._assign_formation(square, "hold", Vector2(-100, -300), Vector2.RIGHT, 2)
	for soldier in square:
		soldier.global_position = soldier.get("hold_position")
		soldier.set("morale", 100.0)
	battle.formation_timer = 0.0
	battle._update_formations(0.0)
	check(is_equal_approx(float(square[0].call("charge_resistance", Vector2.RIGHT)), 0.45), "formed spear square resists charge")
	square[1].set("routing", true)
	battle.formation_timer = 0.0
	battle._update_formations(0.0)
	check(is_equal_approx(float(square[0].call("charge_resistance", Vector2.RIGHT)), 1.0), "undersized square loses resistance")
	var victim: Variant = enemies[0]
	victim.take_damage(1000.0)
	victim.take_damage(1000.0)
	check(battle.dead[1] == 1, "death counted once")
	for enemy in enemies:
		if enemy.call("is_alive"):
			enemy.set("routing", true)
	battle._process(0.0)
	check(battle.battle_finished, "all hostile units routed or dead ends battle")
	check(battle.result_label.text.begins_with("VICTORY"), "victory result")
	print("Combat regression: ", checks, " checks, ", failures, " failures")
	battle.free()
	quit(0 if failures == 0 else 1)
