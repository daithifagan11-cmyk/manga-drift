extends Node

signal speed_upgraded(new_tier: int, new_max_speed_kmh: float)
signal widebody_changed(car_style: String, installed: bool)

const SPEED_TIERS_KMH: Array[float] = [60.0, 70.0, 80.0]
const SPEED_TIER_LABELS: Array[String] = ["TIER 1 (STOCK)", "TIER 2 (SPORT)", "TIER 3 (MAX)"]
const UPGRADE_COSTS: Array[int] = [50, 100]
const WIDEBODY_COST: int = 500
const CAR_STYLES: Array[String] = ["ae86", "rx7", "s13"]

var active_car_style: String = "ae86"
var speed_unlocked_by_car: Dictionary = {"ae86": 0, "rx7": 0, "s13": 0}
var speed_equipped_by_car: Dictionary = {"ae86": 0, "rx7": 0, "s13": 0}

var speed_tier: int:
	get:
		return get_equipped_speed_tier(active_car_style)
	set(val):
		var key := _norm_style(active_car_style)
		var clamped := clampi(val, 0, UPGRADE_COSTS.size())
		if clamped == 0:
			speed_unlocked_by_car[key] = 0
		else:
			speed_unlocked_by_car[key] = maxi(int(speed_unlocked_by_car.get(key, 0)), clamped)
		speed_equipped_by_car[key] = clamped

var save_path: String = "user://car_upgrades.save"
var widebody_save_path: String = "user://widebody_upgrades.save"
var widebody_unlocked: Dictionary = {"ae86": false, "rx7": false, "s13": false}
var widebody_equipped: Dictionary = {"ae86": false, "rx7": false, "s13": false}

func _ready() -> void:
	load_upgrades()
	load_widebody()

func _norm_style(style: String) -> String:
	var s := style.to_lower()
	if s.contains("rx7"):
		return "rx7"
	if s.contains("s13") or s.contains("silvia") or s.contains("s15"):
		return "s13"
	return "ae86"

func set_active_car_style(style: String) -> void:
	active_car_style = _norm_style(style)

func get_unlocked_speed_tier(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	return clampi(int(speed_unlocked_by_car.get(key, 0)), 0, UPGRADE_COSTS.size())

func get_equipped_speed_tier(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_speed_tier(key)
	return clampi(int(speed_equipped_by_car.get(key, 0)), 0, max_u)

func get_speed_label(tier: int) -> String:
	var idx := clampi(tier, 0, SPEED_TIER_LABELS.size() - 1)
	return SPEED_TIER_LABELS[idx]

func get_max_speed_kmh(tier_override: int = -1, style: String = "") -> float:
	var idx: int = get_equipped_speed_tier(style) if tier_override < 0 else clampi(tier_override, 0, SPEED_TIERS_KMH.size() - 1)
	return SPEED_TIERS_KMH[idx]

func is_max_speed_tier(style: String = "") -> bool:
	return get_unlocked_speed_tier(style) >= UPGRADE_COSTS.size()

func get_next_upgrade_cost(style: String = "") -> int:
	var unlocked := get_unlocked_speed_tier(style)
	if unlocked >= UPGRADE_COSTS.size():
		return -1
	return UPGRADE_COSTS[unlocked]

func set_equipped_speed_tier(tier: int, style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_speed_tier(key)
	var target := clampi(tier, 0, max_u)
	speed_equipped_by_car[key] = target
	save_upgrades()
	speed_upgraded.emit(target, get_max_speed_kmh(target, key))
	return target

func cycle_speed_tier(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_speed_tier(key)
	if max_u <= 0:
		return 0
	var next_t := (get_equipped_speed_tier(key) + 1) % (max_u + 1)
	return set_equipped_speed_tier(next_t, key)

func try_buy_speed_upgrade(style: String = "") -> bool:
	var key := _norm_style(style if style != "" else active_car_style)
	var unlocked := get_unlocked_speed_tier(key)
	if unlocked >= UPGRADE_COSTS.size():
		return false
	var cost: int = UPGRADE_COSTS[unlocked]
	if CoinManager.player_money < cost:
		return false
	if not CoinManager.spend_money(cost):
		return false
	unlocked += 1
	speed_unlocked_by_car[key] = unlocked
	speed_equipped_by_car[key] = unlocked
	save_upgrades()
	var new_speed: float = get_max_speed_kmh(unlocked, key)
	print("SPEED UPGRADED (%s)! Tier %d (Max Speed: %.0f KM/H)" % [key.to_upper(), unlocked, new_speed])
	speed_upgraded.emit(unlocked, new_speed)
	return true

func save_upgrades() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"unlocked": speed_unlocked_by_car,
			"equipped": speed_equipped_by_car,
		}))
		file.close()

func load_upgrades() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return
	var text := file.get_as_text().strip_edges()
	if text.begins_with("{"):
		var parsed = JSON.parse_string(text)
		if parsed is Dictionary:
			var u = parsed.get("unlocked", {})
			var e = parsed.get("equipped", {})
			for k in CAR_STYLES:
				if u is Dictionary and u.has(k):
					speed_unlocked_by_car[k] = clampi(int(u[k]), 0, UPGRADE_COSTS.size())
				if e is Dictionary and e.has(k):
					speed_equipped_by_car[k] = clampi(int(e[k]), 0, int(speed_unlocked_by_car[k]))
			file.close()
			return
	# Legacy 8-byte binary save fallback
	if file.get_length() == 8:
		file.seek(0)
		var legacy := clampi(int(file.get_64()), 0, UPGRADE_COSTS.size())
		for k in CAR_STYLES:
			speed_unlocked_by_car[k] = legacy
			speed_equipped_by_car[k] = legacy
	file.close()

func is_widebody_unlocked(style: String) -> bool:
	return bool(widebody_unlocked.get(_norm_style(style), false))

func is_widebody_installed(style: String) -> bool:
	var key := _norm_style(style)
	return bool(widebody_unlocked.get(key, false)) and bool(widebody_equipped.get(key, false))

func set_widebody_equipped(installed: bool, style: String = "") -> bool:
	var key := _norm_style(style if style != "" else active_car_style)
	if not is_widebody_unlocked(key):
		return false
	widebody_equipped[key] = installed
	save_widebody()
	widebody_changed.emit(key, installed)
	return installed

func toggle_widebody(style: String = "") -> bool:
	var key := _norm_style(style if style != "" else active_car_style)
	if not is_widebody_unlocked(key):
		return false
	return set_widebody_equipped(not is_widebody_installed(key), key)

func try_buy_widebody(style: String) -> bool:
	var key := _norm_style(style)
	if is_widebody_unlocked(key):
		return toggle_widebody(key)
	if CoinManager.player_money < WIDEBODY_COST:
		return false
	if not CoinManager.spend_money(WIDEBODY_COST):
		return false
	widebody_unlocked[key] = true
	widebody_equipped[key] = true
	save_widebody()
	print("WIDEBODY KIT INSTALLED FOR %s!" % key.to_upper())
	widebody_changed.emit(key, true)
	return true

func save_widebody() -> void:
	var file := FileAccess.open(widebody_save_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"unlocked": widebody_unlocked,
			"equipped": widebody_equipped,
		}))
		file.close()

func load_widebody() -> void:
	if not FileAccess.file_exists(widebody_save_path):
		return
	var file := FileAccess.open(widebody_save_path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		var u = parsed.get("unlocked", {})
		var e = parsed.get("equipped", {})
		for k in CAR_STYLES:
			if u is Dictionary and u.has(k):
				widebody_unlocked[k] = bool(u[k])
			if e is Dictionary and e.has(k):
				widebody_equipped[k] = bool(e[k])
