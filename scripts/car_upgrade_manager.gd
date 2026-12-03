extends Node

signal speed_upgraded(new_tier: int, new_max_speed_kmh: float)
signal widebody_changed(car_style: String, installed: bool)

const SPEED_TIERS_KMH: Array[float] = [60.0, 70.0, 80.0]
const UPGRADE_COSTS: Array[int] = [50, 100]
const WIDEBODY_COST: int = 500

var speed_tier: int = 0
var save_path: String = "user://car_upgrades.save"
var widebody_save_path: String = "user://widebody_upgrades.save"
var widebody_unlocked: Dictionary = {"ae86": false, "rx7": false, "s13": false}
var widebody_equipped: Dictionary = {"ae86": false, "rx7": false, "s13": false}

func _ready() -> void:
	load_upgrades()
	load_widebody()

func get_max_speed_kmh() -> float:
	var idx: int = clampi(speed_tier, 0, SPEED_TIERS_KMH.size() - 1)
	return SPEED_TIERS_KMH[idx]

func is_max_speed_tier() -> bool:
	return speed_tier >= UPGRADE_COSTS.size()

func get_next_upgrade_cost() -> int:
	if is_max_speed_tier():
		return -1
	return UPGRADE_COSTS[speed_tier]

func try_buy_speed_upgrade() -> bool:
	if is_max_speed_tier():
		return false
	var cost: int = UPGRADE_COSTS[speed_tier]
	if CoinManager.player_money < cost:
		return false
	if not CoinManager.spend_money(cost):
		return false
	speed_tier += 1
	save_upgrades()
	var new_speed: float = get_max_speed_kmh()
	print("SPEED UPGRADED! Tier %d (Max Speed: %.0f KM/H)" % [speed_tier, new_speed])
	speed_upgraded.emit(speed_tier, new_speed)
	return true

func save_upgrades() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file != null:
		file.store_64(speed_tier)
		file.close()

func load_upgrades() -> void:
	if FileAccess.file_exists(save_path):
		var file := FileAccess.open(save_path, FileAccess.READ)
		if file != null:
			speed_tier = clampi(int(file.get_64()), 0, UPGRADE_COSTS.size())
			file.close()

func _norm_style(style: String) -> String:
	var s := style.to_lower()
	if s.contains("rx7"):
		return "rx7"
	if s.contains("s13") or s.contains("silvia") or s.contains("s15"):
		return "s13"
	return "ae86"

func is_widebody_unlocked(style: String) -> bool:
	return bool(widebody_unlocked.get(_norm_style(style), false))

func is_widebody_installed(style: String) -> bool:
	var key := _norm_style(style)
	return bool(widebody_unlocked.get(key, false)) and bool(widebody_equipped.get(key, false))

func try_buy_widebody(style: String) -> bool:
	var key := _norm_style(style)
	if is_widebody_unlocked(key):
		widebody_equipped[key] = true
		save_widebody()
		widebody_changed.emit(key, true)
		return true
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
		for k in ["ae86", "rx7", "s13"]:
			if u is Dictionary and u.has(k):
				widebody_unlocked[k] = bool(u[k])
			if e is Dictionary and e.has(k):
				widebody_equipped[k] = bool(e[k])
