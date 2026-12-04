class_name TokyoTrafficLightController
extends Node

## Synchronized 30-second red/green (+ 3s yellow transition) city traffic light controller.
## Phases:
##   [0.0, 27.0)  -> N/S GREEN,  E/W RED
##   [27.0, 30.0) -> N/S YELLOW, E/W RED
##   [30.0, 57.0) -> N/S RED,    E/W GREEN
##   [57.0, 60.0) -> N/S RED,    E/W YELLOW

const PHASE_DURATION: float = 30.0
const YELLOW_DURATION: float = 3.0
const GREEN_DURATION: float = PHASE_DURATION - YELLOW_DURATION
const FULL_CYCLE_DURATION: float = PHASE_DURATION * 2.0

enum SignalState { RED, YELLOW, GREEN }

var cycle_time: float = 0.0
var ns_state: int = SignalState.GREEN
var ew_state: int = SignalState.RED

var _ns_mats: Dictionary = {} # SignalState -> StandardMaterial3D
var _ew_mats: Dictionary = {} # SignalState -> StandardMaterial3D

func _ready() -> void:
	_ensure_materials()
	_apply_signal_states()

func _process(delta: float) -> void:
	advance_time(delta)

func advance_time(delta: float) -> void:
	if delta <= 0.0:
		return
	cycle_time = fmod(cycle_time + delta, FULL_CYCLE_DURATION)
	_apply_signal_states()

func set_cycle_time(t: float) -> void:
	cycle_time = fposmod(t, FULL_CYCLE_DURATION)
	_apply_signal_states()

func get_material_for(is_ns_facing: bool, lens_state: int) -> StandardMaterial3D:
	_ensure_materials()
	if is_ns_facing:
		return _ns_mats[lens_state] as StandardMaterial3D
	return _ew_mats[lens_state] as StandardMaterial3D

func _ensure_materials() -> void:
	if not _ns_mats.is_empty():
		return
	_ns_mats[SignalState.RED] = _make_lens_mat(Color(1.0, 0.12, 0.10))
	_ns_mats[SignalState.YELLOW] = _make_lens_mat(Color(1.0, 0.72, 0.06))
	_ns_mats[SignalState.GREEN] = _make_lens_mat(Color(0.08, 1.0, 0.42))
	_ew_mats[SignalState.RED] = _make_lens_mat(Color(1.0, 0.12, 0.10))
	_ew_mats[SignalState.YELLOW] = _make_lens_mat(Color(1.0, 0.72, 0.06))
	_ew_mats[SignalState.GREEN] = _make_lens_mat(Color(0.08, 1.0, 0.42))

func _make_lens_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col * 0.25
	mat.roughness = 0.18
	mat.metallic = 0.05
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.0
	return mat

func _apply_signal_states() -> void:
	_ensure_materials()
	if cycle_time < GREEN_DURATION:
		ns_state = SignalState.GREEN
		ew_state = SignalState.RED
	elif cycle_time < PHASE_DURATION:
		ns_state = SignalState.YELLOW
		ew_state = SignalState.RED
	elif cycle_time < PHASE_DURATION + GREEN_DURATION:
		ns_state = SignalState.RED
		ew_state = SignalState.GREEN
	else:
		ns_state = SignalState.RED
		ew_state = SignalState.YELLOW

	_update_group_materials(_ns_mats, ns_state)
	_update_group_materials(_ew_mats, ew_state)

func _update_group_materials(mats: Dictionary, active_state: int) -> void:
	var active_colors := {
		SignalState.RED: Color(1.0, 0.14, 0.10),
		SignalState.YELLOW: Color(1.0, 0.75, 0.08),
		SignalState.GREEN: Color(0.10, 1.0, 0.45),
	}
	for st_key in [SignalState.RED, SignalState.YELLOW, SignalState.GREEN]:
		var mat := mats[st_key] as StandardMaterial3D
		if mat == null:
			continue
		var is_on: bool = (st_key == active_state)
		var base_col: Color = active_colors[st_key]
		mat.albedo_color = base_col if is_on else base_col * 0.18
		mat.emission_energy_multiplier = 5.2 if is_on else 0.04
