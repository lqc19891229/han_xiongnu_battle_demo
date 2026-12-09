extends Resource
@export var display_name: String = "Ring-pommel saber"
@export var damage: float = 30.0
@export var penetration: float = 0.10
@export var reach: float = 55.0
@export var half_angle_degrees: float = 65.0
@export var cooldown: float = 0.48
@export var windup: float = 0.13
@export var stamina_cost: float = 8.0
@export var ammo_capacity: int = 0
@export var reload_time: float = 0.0
@export var projectile_speed: float = 850.0
@export var ranged: bool = false
@export var min_damage: float = 18.0
@export var min_reach: float = 300.0
@export var min_projectile_speed: float = 750.0
@export var charge_time: float = 0.7

static func profile(kind: String) -> Resource:
	var w: Variant = load("res://scripts/weapon_data.gd").new()
	match kind:
		"player_spear":
			w.display_name = "Spear"
			w.damage = 38.0
			w.reach = 86.0
			w.half_angle_degrees = 20.0
			w.cooldown = 0.66
			w.windup = 0.20
			w.penetration = 0.45
			w.stamina_cost = 12.0
		"player_bow":
			w.display_name = "Composite Bow"
			w.ranged = true
			w.damage = 44.0
			w.reach = 650.0
			w.projectile_speed = 1150.0
			w.penetration = 0.30
			w.cooldown = 0.30
			w.windup = 0.0
			w.stamina_cost = 6.0
			w.ammo_capacity = 40
			w.reload_time = 0.65
		"infantry", "spearman", "archer", "crossbow", "cavalry", "horse_archer", "dismounted_archer":
			w.display_name = "Saber"
			w.damage = 9.0
			w.reach = 34.0
			w.cooldown = 1.05
			w.windup = 0.28
			w.stamina_cost = 7.0
			match kind:
				"spearman":
					w.display_name = "Spear"
					w.damage = 11.0
					w.reach = 58.0
					w.windup = 0.34
					w.penetration = 0.45
					w.stamina_cost = 9.0
				"cavalry":
					w.display_name = "Cavalry saber"
					w.damage = 15.0
					w.reach = 48.0
					w.cooldown = 1.2
					w.windup = 0.24
					w.stamina_cost = 10.0
				"archer", "crossbow", "horse_archer", "dismounted_archer":
					w.ranged = true
					w.display_name = "Bow"
					w.damage = 13.0
					w.reach = 280.0
					w.cooldown = 1.3
					w.windup = 0.48
					w.penetration = 0.30
					w.stamina_cost = 5.0
					w.ammo_capacity = 24
					if kind == "crossbow":
						w.display_name = "Crossbow"
						w.damage = 22.0
						w.reach = 320.0
						w.cooldown = 2.2
						w.windup = 0.55
						w.penetration = 0.65
						w.stamina_cost = 7.0
						w.ammo_capacity = 18
					elif kind in ["horse_archer", "dismounted_archer"]:
						w.damage = 12.0
						w.reach = 260.0
						w.cooldown = 1.4
						w.windup = 0.38 if kind == "horse_archer" else 0.48
						w.ammo_capacity = 30
					w.reload_time = w.cooldown - w.windup
	return w

func hits(offset: Vector2, facing: Vector2) -> bool:
	if offset.length() > reach:
		return false
	return offset.length_squared() < 0.01 or facing.dot(offset.normalized()) >= cos(deg_to_rad(half_angle_degrees))
