extends Node

signal turbo_upgraded(new_stage: int, boost_kmh: float)

const TURBO_NAMES: Array[String] = [
	"NONE (NA)",
	"STAGE 1 // SMALL TURBO",
	"STAGE 2 // MEDIUM TURBO",
	"STAGE 3 // BIG TWIN-TURBO"
]
const TURBO_BOOST_KMH: Array[float] = [0.0, 10.0, 20.0, 30.0]
const TURBO_COSTS: Array[int] = [60, 120, 250]
const CAR_STYLES: Array[String] = ["ae86", "rx7", "s13"]

var active_car_style: String = "ae86"
var turbo_unlocked_by_car: Dictionary = {"ae86": 0, "rx7": 0, "s13": 0}
var turbo_equipped_by_car: Dictionary = {"ae86": 0, "rx7": 0, "s13": 0}

var turbo_stage: int:
	get:
		return get_equipped_turbo_stage(active_car_style)
	set(val):
		var key := _norm_style(active_car_style)
		var clamped := clampi(val, 0, TURBO_COSTS.size())
		if clamped == 0:
			turbo_unlocked_by_car[key] = 0
		else:
			turbo_unlocked_by_car[key] = maxi(int(turbo_unlocked_by_car.get(key, 0)), clamped)
		turbo_equipped_by_car[key] = clamped

var save_path: String = "user://turbo_upgrades.save"

func _ready() -> void:
	load_upgrades()

func _norm_style(style: String) -> String:
	var s := style.to_lower()
	if s.contains("rx7"):
		return "rx7"
	if s.contains("s13") or s.contains("silvia") or s.contains("s15"):
		return "s13"
	return "ae86"

func set_active_car_style(style: String) -> void:
	active_car_style = _norm_style(style)

func get_unlocked_turbo_stage(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	return clampi(int(turbo_unlocked_by_car.get(key, 0)), 0, TURBO_COSTS.size())

func get_equipped_turbo_stage(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_turbo_stage(key)
	return clampi(int(turbo_equipped_by_car.get(key, 0)), 0, max_u)

func get_speed_boost_kmh(stage_override: int = -1, style: String = "") -> float:
	var idx: int = get_equipped_turbo_stage(style) if stage_override < 0 else clampi(stage_override, 0, TURBO_BOOST_KMH.size() - 1)
	return TURBO_BOOST_KMH[idx]

func get_stage_name(stage: int = -1, style: String = "") -> String:
	var idx: int = get_equipped_turbo_stage(style) if stage < 0 else stage
	idx = clampi(idx, 0, TURBO_NAMES.size() - 1)
	return TURBO_NAMES[idx]

func is_max_turbo_stage(style: String = "") -> bool:
	return get_unlocked_turbo_stage(style) >= TURBO_COSTS.size()

func get_next_upgrade_cost(style: String = "") -> int:
	var unlocked := get_unlocked_turbo_stage(style)
	if unlocked >= TURBO_COSTS.size():
		return -1
	return TURBO_COSTS[unlocked]

func set_equipped_turbo_stage(stage: int, style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_turbo_stage(key)
	var target := clampi(stage, 0, max_u)
	turbo_equipped_by_car[key] = target
	save_upgrades()
	turbo_upgraded.emit(target, get_speed_boost_kmh(target, key))
	return target

func cycle_turbo_stage(style: String = "") -> int:
	var key := _norm_style(style if style != "" else active_car_style)
	var max_u := get_unlocked_turbo_stage(key)
	if max_u <= 0:
		return 0
	var next_s := (get_equipped_turbo_stage(key) + 1) % (max_u + 1)
	return set_equipped_turbo_stage(next_s, key)

func try_buy_turbo_upgrade(style: String = "") -> bool:
	var key := _norm_style(style if style != "" else active_car_style)
	var unlocked := get_unlocked_turbo_stage(key)
	if unlocked >= TURBO_COSTS.size():
		return false
	var cost: int = TURBO_COSTS[unlocked]
	if CoinManager.player_money < cost:
		return false
	if not CoinManager.spend_money(cost):
		return false
	unlocked += 1
	turbo_unlocked_by_car[key] = unlocked
	turbo_equipped_by_car[key] = unlocked
	save_upgrades()
	var boost: float = get_speed_boost_kmh(unlocked, key)
	print("TURBO UPGRADED (%s)! %s (+%.0f KM/H)" % [key.to_upper(), get_stage_name(unlocked, key), boost])
	turbo_upgraded.emit(unlocked, boost)
	return true

func save_upgrades() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"unlocked": turbo_unlocked_by_car,
			"equipped": turbo_equipped_by_car,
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
					turbo_unlocked_by_car[k] = clampi(int(u[k]), 0, TURBO_COSTS.size())
				if e is Dictionary and e.has(k):
					turbo_equipped_by_car[k] = clampi(int(e[k]), 0, int(turbo_unlocked_by_car[k]))
			file.close()
			return
	# Legacy 8-byte binary save fallback
	if file.get_length() == 8:
		file.seek(0)
		var legacy := clampi(int(file.get_64()), 0, TURBO_COSTS.size())
		for k in CAR_STYLES:
			turbo_unlocked_by_car[k] = legacy
			turbo_equipped_by_car[k] = legacy
	file.close()
