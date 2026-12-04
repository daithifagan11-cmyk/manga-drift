class_name DriftCar
extends VehicleBody3D

const WebPerfUtils = preload("res://scripts/web_perf_utils.gd")
const JdmCarVisuals = preload("res://scripts/jdm_car_visuals.gd")
const JdmEngineAudio = preload("res://scripts/jdm_engine_audio.gd")

signal drift_updated(info: Dictionary)
signal combo_increased(new_multiplier: int)
signal wall_hit()
signal drift_banked(amount: float)
signal high_angle_drift_started()

@export var max_engine_force: float = 3400.0
@export var max_steer_angle: float = 0.68
@export var steer_speed: float = 5.8
@export var arcade_boost_accel: float = 20.0
@export var max_speed_kmh: float = 100.0

# 90s JDM Race ECU Rev Limiter settings
@export var rev_limiter_hz: float = 18.0 ## 16-20 Hz race-ECU ignition cut rate
@export var limiter_duty_cut: float = 0.50 ## Fraction of each cycle with spark cut (~28ms cut at 18 Hz)
@export var limiter_speed_ratio: float = 0.975 ## Top-speed ratio that engages limiter on throttle

# NOS Boost settings
@export var nos_duration: float = 2.5
@export var nos_cooldown: float = 20.0
@export var nos_speed_bonus_kmh: float = 28.0
@export var nos_accel_boost: float = 26.0

# Player Input & Split-Screen configuration
@export var player_id: int = 1 ## 1 = Player 1 (WASD / Gamepad 0), 2 = Player 2 (Arrows / Shift / Gamepad 1), 0 = Solo / Any
@export var is_split_screen: bool = false
@export var car_style: String = "" ## "ae86", "rx7", or "s13" (auto-detected from scene path if empty)

# Tuck factor to pull protruding rims flush inside the fenders
@export var wheel_track_half_width: float = 0.82

# Scoring & Stage settings
@export var combo_bank_time: float = 2.5 ## seconds of straight driving before combo banks
@export var score_rate_scale: float = 0.65 ## score multiplier
@export var stage_duration: float = 120.0 ## seconds stage timer

var current_speed_kmh: float = 0.0
var drift_angle_deg: float = 0.0
var drift_side: float = 0.0 # +1 = sliding left, -1 = sliding right
var is_drifting: bool = false
var is_high_angle: bool = false
var has_widebody: bool = false
var override_speed_tier: int = -1
var override_turbo_stage: int = -1
var override_widebody: int = -1
var equipped_speed_tier: int = 0
var equipped_turbo_stage: int = 0
var spawn_transform: Transform3D

# Scoring & State
var previous_drift_side: int = 0
var combo_multiplier: int = 1
var unbanked_score: float = 0.0
var total_banked_score: float = 0.0
var straight_driving_timer: float = 0.0
var stage_time_left: float = 120.0
var is_stage_running: bool = true
var time_up_triggered: bool = false
var time_left: float:
	get:
		return stage_time_left
	set(val):
		stage_time_left = val
		if stage_time_left <= 0.0 and not time_up_triggered:
			_trigger_return_to_main_menu()

var _last_high_angle_popup_time: float = 0.0
var onomatopoeia_scene: PackedScene = preload("res://scenes/onomatopoeia.tscn")

# Control inputs
var throttle_input: float = 0.0
var steer_input: float = 0.0
var handbrake: bool = false

# Wheel references
@onready var wheel_fl: VehicleWheel3D = $WheelFL
@onready var wheel_fr: VehicleWheel3D = $WheelFR
@onready var wheel_rl: VehicleWheel3D = $WheelRL
@onready var wheel_rr: VehicleWheel3D = $WheelRR

# Tire smoke particle references
@onready var smoke_left: GPUParticles3D = get_node_or_null("WheelRL/SmokeLeft")
@onready var smoke_right: GPUParticles3D = get_node_or_null("WheelRR/SmokeRight")

# Visual & Lighting references
@onready var neon_underglow: OmniLight3D = get_node_or_null("NeonUnderglow")
@onready var brake_light_omni: OmniLight3D = get_node_or_null("BrakeLight")
@onready var taillight_mesh: MeshInstance3D = get_node_or_null("CarModel/TaillightRed")
@onready var exhaust_flame: GPUParticles3D = get_node_or_null("ExhaustFlame")
@onready var exhaust_flash: OmniLight3D = get_node_or_null("ExhaustFlash")

var _taillight_mat: StandardMaterial3D
var _prev_throttle_input: float = 0.0
var _slip_speed: float = 0.0
var turbo_flutter_player: AudioStreamPlayer3D
var _turbo_flutter_2d: AudioStreamPlayer
var _turbo_spool_player: AudioStreamPlayer
var _had_hard_throttle: bool = false
var _hard_throttle_grace: float = 0.0
var _turbo_flutter_cooldown: float = 0.0

var engine_rpm: float = 950.0
var current_gear: int = 1
var is_rev_limiting: bool = false
var _engine_profile: Dictionary = {}
var _engine_low_player: AudioStreamPlayer
var _engine_high_player: AudioStreamPlayer
var _exhaust_crackle_player: AudioStreamPlayer
var _limiter_pop_player: AudioStreamPlayer
var _shift_cut_timer: float = 0.0
var _limiter_timer: float = 0.0
var _limiter_spark_cut: bool = false
var _prev_limiter_spark_cut: bool = false
var _limiter_pop_cooldown: float = 0.0
var _limiter_flame_timer: float = 0.0
var _crackle_cooldown: float = 0.0

var is_nos_active: bool = false
var _nos_active_timer: float = 0.0
var _nos_cooldown_timer: float = 0.0
var _nos_audio_player: AudioStreamPlayer
var _horn_audio_2d: AudioStreamPlayer

const SKID_MAX_MARKS: int = 800
var _skid_cap: int = SKID_MAX_MARKS
var _skid_pool: MultiMeshInstance3D
var _skid_write_idx: int = 0
var _skid_active_count: int = 0
var _wheel_skid_state: Dictionary = {}
var _prewarmed: bool = false

# Horn audio player & cooldown
var horn_audio: AudioStreamPlayer3D
var horn_cooldown: float = 0.0
var horn_player: AudioStreamPlayer3D:
	get:
		return horn_audio
	set(val):
		horn_audio = val

func _ready() -> void:
	_apply_speed_upgrade()
	spawn_transform = global_transform
	mass = 1150.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.30, 0.04)
	
	# Keeps rotation stable while allowing faster straight-line and drift speed
	angular_damp = 2.4
	linear_damp = 0.35
	
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	stage_time_left = stage_duration
	_skid_cap = 240 if WebPerfUtils.is_web() else SKID_MAX_MARKS
	_setup_tire_smoke()
	_setup_car_horn()
	_setup_engine_audio()
	_setup_turbo_flutter()
	_setup_nos_system()
	JdmCarVisuals.apply_car_visuals(self, "", override_widebody)
	if has_widebody:
		max_steer_angle = 0.72 # Extra wide-track lock stability
	_setup_visual_lighting()
	_setup_enhanced_car_visuals()
	WebPerfUtils.optimize_lights_for_web(self)
	neon_underglow = get_node_or_null("NeonUnderglow")
	call_deferred("_prewarm_effects")

	if is_split_screen:
		# In split screen, dedicated SubViewport cameras and HUDs are used
		var built_in_cam = get_node_or_null("CameraPivot")
		if built_in_cam:
			built_in_cam.queue_free()
		var built_in_hud = get_node_or_null("DriftHUD")
		if built_in_hud:
			built_in_hud.queue_free()
	
	for child in get_children():
		if child is CollisionShape3D and child.position.y < 0.55:
			child.position.y = 0.65
		elif child is VehicleWheel3D:
			# 1. Tuck wheels & protruding rims flush under the fender arches
			var side_sign: float = sign(child.position.x)
			if abs(child.position.x) > wheel_track_half_width:
				child.position.x = side_sign * wheel_track_half_width
			for mesh_child in child.get_children():
				if mesh_child is Node3D and abs(mesh_child.position.x) > 0.03:
					mesh_child.position.x *= 0.35 # Pull sticking-out rim caps inward
			
			child.suspension_stiffness = 26.0
			child.damping_compression = 0.60
			child.damping_relaxation = 0.70
			child.wheel_roll_influence = 0.22
			
			if child.position.z < 0.0:
				child.use_as_steering = true
				child.use_as_traction = true
				child.wheel_friction_slip = 2.38 if has_widebody else 2.20 # Widebody front bite + forgiving grip
			else:
				child.use_as_traction = true
				child.wheel_friction_slip = 1.52 # Progressive rear breakaway

func _physics_process(delta: float) -> void:
	_check_horn_input(delta)

	throttle_input = 0.0
	steer_input = 0.0
	handbrake = false

	if player_id == 1:
		# Player 1: WASD, Space, Gamepad 0
		if Input.is_key_pressed(KEY_R) or Input.is_joy_button_pressed(0, JOY_BUTTON_BACK):
			_reset_car()
			return

		if Input.is_key_pressed(KEY_W) or Input.is_joy_button_pressed(0, JOY_BUTTON_A) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.2:
			throttle_input += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_joy_button_pressed(0, JOY_BUTTON_B) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > 0.2:
			throttle_input -= 1.0

		if Input.is_key_pressed(KEY_A) or Input.get_joy_axis(0, JOY_AXIS_LEFT_X) < -0.2 or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
			steer_input += 1.0
		if Input.is_key_pressed(KEY_D) or Input.get_joy_axis(0, JOY_AXIS_LEFT_X) > 0.2 or Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
			steer_input -= 1.0

		handbrake = (
			Input.is_key_pressed(KEY_SPACE) or 
			Input.is_joy_button_pressed(0, JOY_BUTTON_X) or 
			Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER)
		)

	elif player_id == 2:
		# Player 2: Arrow Keys, Shift / KP_0 / Enter, Gamepad 1
		if Input.is_key_pressed(KEY_BACKSPACE) or Input.is_key_pressed(KEY_KP_PERIOD) or Input.is_joy_button_pressed(1, JOY_BUTTON_BACK):
			_reset_car()
			return

		if Input.is_key_pressed(KEY_UP) or Input.is_joy_button_pressed(1, JOY_BUTTON_A) or Input.get_joy_axis(1, JOY_AXIS_TRIGGER_RIGHT) > 0.2:
			throttle_input += 1.0
		if Input.is_key_pressed(KEY_DOWN) or Input.is_joy_button_pressed(1, JOY_BUTTON_B) or Input.get_joy_axis(1, JOY_AXIS_TRIGGER_LEFT) > 0.2:
			throttle_input -= 1.0

		if Input.is_key_pressed(KEY_LEFT) or Input.get_joy_axis(1, JOY_AXIS_LEFT_X) < -0.2 or Input.is_joy_button_pressed(1, JOY_BUTTON_DPAD_LEFT):
			steer_input += 1.0
		if Input.is_key_pressed(KEY_RIGHT) or Input.get_joy_axis(1, JOY_AXIS_LEFT_X) > 0.2 or Input.is_joy_button_pressed(1, JOY_BUTTON_DPAD_RIGHT):
			steer_input -= 1.0

		handbrake = (
			Input.is_key_pressed(KEY_SHIFT) or 
			Input.is_action_pressed("handbrake_p2") or 
			Input.is_key_pressed(KEY_KP_0) or 
			Input.is_joy_button_pressed(1, JOY_BUTTON_X) or 
			Input.is_joy_button_pressed(1, JOY_BUTTON_RIGHT_SHOULDER)
		)

	else:
		# Solo / Any Input
		if Input.is_key_pressed(KEY_R) or Input.is_action_just_pressed("reset_car"):
			_reset_car()
			return

		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or Input.is_action_pressed("throttle") or Input.is_action_pressed("ui_up"):
			throttle_input += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or Input.is_action_pressed("brake") or Input.is_action_pressed("ui_down"):
			throttle_input -= 1.0

		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) or Input.is_action_pressed("steer_left") or Input.is_action_pressed("ui_left"):
			steer_input += 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) or Input.is_action_pressed("steer_right") or Input.is_action_pressed("ui_right"):
			steer_input -= 1.0

		handbrake = (
			Input.is_key_pressed(KEY_SPACE) or 
			Input.is_action_pressed("handbrake") or 
			Input.is_action_pressed("ui_select")
		)

	var forward_dir: Vector3 = -global_transform.basis.z
	forward_dir.y = 0.0
	forward_dir = forward_dir.normalized()
	
	var right_dir: Vector3 = global_transform.basis.x
	right_dir.y = 0.0
	right_dir = right_dir.normalized()

	_check_nos_input(delta)

	var effective_max_speed_kmh: float = max_speed_kmh + (nos_speed_bonus_kmh if is_nos_active else 0.0)
	var max_speed_mps: float = effective_max_speed_kmh / 3.6
	var horiz_vel: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var horiz_speed: float = horiz_vel.length()
	if horiz_speed > max_speed_mps:
		var clamped_horiz = (horiz_vel / horiz_speed) * max_speed_mps
		linear_velocity.x = clamped_horiz.x
		linear_velocity.z = clamped_horiz.z
		horiz_vel = clamped_horiz
		horiz_speed = max_speed_mps

	current_speed_kmh = clampf(horiz_speed * 3.6, 0.0, effective_max_speed_kmh)

	_update_rev_limiter(delta, effective_max_speed_kmh)

	# Speed-sensitive steering with deeper high-speed catch angle
	var speed_factor: float = clampf(1.0 - (current_speed_kmh / 240.0), 0.65, 1.0)
	var target_steer: float = steer_input * max_steer_angle * speed_factor
	steering = move_toward(steering, target_steer, steer_speed * delta)

	# Cut engine power on ECU ignition cut or when pinned at top speed
	if _limiter_spark_cut or (throttle_input > 0.0 and current_speed_kmh >= effective_max_speed_kmh):
		engine_force = 0.0
	else:
		engine_force = throttle_input * max_engine_force
	
	# Lighter coasting drag so the car doesn't bog down between corners
	if abs(throttle_input) < 0.05:
		brake = 8.0
	elif throttle_input < 0.0 and current_speed_kmh > 10.0 and linear_velocity.dot(forward_dir) > 0.0:
		brake = 45.0
	else:
		brake = 0.0

	if not _limiter_spark_cut and abs(throttle_input) > 0.05 and current_speed_kmh < effective_max_speed_kmh:
		apply_central_force(forward_dir * throttle_input * mass * arcade_boost_accel)

	if not _limiter_spark_cut and is_nos_active and current_speed_kmh < effective_max_speed_kmh:
		apply_central_force(forward_dir * mass * nos_accel_boost)

	# Calculate drift angle and lateral slide speed
	horiz_vel = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var sideways_speed: float = horiz_vel.dot(right_dir)
	if horiz_vel.length() > 2.0:
		var norm_vel: Vector3 = horiz_vel.normalized()
		drift_angle_deg = rad_to_deg(forward_dir.angle_to(norm_vel))
		if drift_angle_deg > 90.0:
			drift_angle_deg = 180.0 - drift_angle_deg
		drift_side = signf(forward_dir.cross(norm_vel).y)
	else:
		drift_angle_deg = 0.0
		drift_side = 0.0

	var turning_at_speed: bool = abs(steer_input) > 0.2 and current_speed_kmh > 18.0
	var target_rear_slip: float = 1.52
	
	if handbrake:
		target_rear_slip = 0.80
	elif turning_at_speed or drift_angle_deg > 10.0:
		target_rear_slip = 1.00

	for child in get_children():
		if child is VehicleWheel3D and child.position.z >= 0.0:
			var slip_rate: float = 3.8 if target_rear_slip < child.wheel_friction_slip else 2.6
			child.wheel_friction_slip = move_toward(child.wheel_friction_slip, target_rear_slip, slip_rate * delta)

	# Controlled Yaw Assist & fluid lateral grip for forgiving slides
	var hb_torque: float = 4.05 if has_widebody else 3.8
	var steer_torque: float = 2.85 if has_widebody else 2.65
	var lat_damp: float = 1.22 if has_widebody else 1.12
	if current_speed_kmh > 18.0:
		if handbrake:
			apply_torque(Vector3(0.0, steer_input * mass * hb_torque, 0.0))
		elif abs(steer_input) > 0.15 and drift_angle_deg < 54.0:
			apply_torque(Vector3(0.0, steer_input * mass * steer_torque, 0.0))
		
		if drift_angle_deg > 10.0:
			if throttle_input > 0.1 and current_speed_kmh < effective_max_speed_kmh * 0.95:
				var slide_forward: Vector3 = (forward_dir * 0.65 + horiz_vel.normalized() * 0.35).normalized()
				apply_central_force(slide_forward * mass * 7.5)
			apply_central_force(-right_dir * sideways_speed * mass * lat_damp)

	is_drifting = current_speed_kmh > 18.0 and drift_angle_deg > 10.0
	is_high_angle = is_drifting and (drift_angle_deg >= 25.0)

	# Update rear tire smoke & raycasted skid marks whenever tires lose traction (slip_speed > 2.5) or handbrake pulled
	var forward_speed: float = forward_dir.dot(linear_velocity)
	_slip_speed = abs(sideways_speed)
	if handbrake:
		_slip_speed = maxf(_slip_speed, abs(forward_speed) * 0.75 + 4.0)
	elif is_drifting:
		_slip_speed = maxf(_slip_speed, (drift_angle_deg / 12.0) * (current_speed_kmh * 0.18))

	var should_emit_smoke: bool = _slip_speed > 2.5
	if should_emit_smoke:
		var smoke_ratio: float = clampf((_slip_speed - 2.5) / 9.0, 0.32, 1.0)
		if smoke_left != null:
			smoke_left.emitting = true
			smoke_left.amount_ratio = smoke_ratio
		if smoke_right != null:
			smoke_right.emitting = true
			smoke_right.amount_ratio = smoke_ratio
	else:
		if smoke_left != null and smoke_left.emitting:
			smoke_left.emitting = false
		if smoke_right != null and smoke_right.emitting:
			smoke_right.emitting = false

	_update_tire_skid_marks(should_emit_smoke or (handbrake and current_speed_kmh > 6.0))

	# Dynamic glowing brake lights (high-intensity red bloom when braking)
	var is_braking: bool = (brake > 5.0 or handbrake or (throttle_input < -0.1 and current_speed_kmh > 3.0))
	if _taillight_mat != null:
		var target_emission: float = 8.5 if is_braking else 2.5
		_taillight_mat.emission_energy_multiplier = lerpf(_taillight_mat.emission_energy_multiplier, target_emission, delta * 15.0)
	if brake_light_omni != null:
		var target_omni_energy: float = 4.2 if is_braking else 0.8
		brake_light_omni.light_energy = lerpf(brake_light_omni.light_energy, target_omni_energy, delta * 15.0)

	# Engine combustion RPM, gear shifts, limiter, overrun crackles, and turbo flutter audio
	_update_engine_audio(delta)
	_check_turbo_flutter(delta)
	_prev_throttle_input = throttle_input

	# Ensure horizontal speed remains strictly capped at effective_max_speed_kmh
	var final_horiz: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var final_speed: float = final_horiz.length()
	if final_speed > max_speed_mps:
		var clamped_final = (final_horiz / final_speed) * max_speed_mps
		linear_velocity.x = clamped_final.x
		linear_velocity.z = clamped_final.z
		final_speed = max_speed_mps
	current_speed_kmh = clampf(final_speed * 3.6, 0.0, effective_max_speed_kmh)

	if exhaust_flash != null and not is_nos_active and exhaust_flash.light_energy > 0.01:
		exhaust_flash.light_energy = lerpf(exhaust_flash.light_energy, 0.0, delta * 12.0)

	_update_stage_timer(delta)
	_update_scoring(delta)
	_emit_hud_info()

func _update_stage_timer(delta: float) -> void:
	if not is_stage_running and time_up_triggered:
		return
	stage_time_left -= delta
	if stage_time_left <= 0.0:
		stage_time_left = 0.0
		is_stage_running = false
		_bank_current_combo()
		if not time_up_triggered:
			_trigger_return_to_main_menu()

func _trigger_return_to_main_menu() -> void:
	if time_up_triggered:
		return
	stage_time_left = 0.0
	time_up_triggered = true
	_bank_current_combo()
	if not is_split_screen:
		var hud = get_node_or_null("DriftHUD")
		if hud == null and get_parent() != null:
			hud = get_parent().get_node_or_null("DriftHUD")
		if hud != null and hud.has_method("_check_and_save_high_score"):
			hud._check_and_save_high_score()
	if get_tree() != null:
		get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if get_tree() != null:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _update_scoring(delta: float) -> void:
	var vel_horizontal = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var speed_mps = vel_horizontal.length()
	
	if is_drifting and is_stage_running:
		# Reset straight driving timer during active drift
		straight_driving_timer = 0.0
		
		# Transition drift detection (switching left to right or vice-versa)
		var current_side_int = int(drift_side)
		if current_side_int != 0:
			if previous_drift_side != 0 and current_side_int != previous_drift_side:
				# Chained transition between left and right!
				combo_multiplier = clampi(combo_multiplier + 1, 1, 10)
				combo_increased.emit(combo_multiplier)
				_spawn_onomatopoeia("DRIFT!", _get_rear_tire_pos(), Color(1.0, 0.85, 0.1))
			elif previous_drift_side == 0:
				# Drift initiation popup
				_spawn_onomatopoeia("GOGOGO!", _get_rear_tire_pos(), Color(1.0, 0.95, 0.2))
				
			previous_drift_side = current_side_int
			
		# Accrue live unbanked drift points based on: Drift Angle * Speed * Combo Multiplier
		var frame_points = drift_angle_deg * speed_mps * float(combo_multiplier) * delta * score_rate_scale
		unbanked_score += frame_points
		
		# Spawn floating manga sound-effect text ('GOGOGO!', 'DRIFT!') above rear tires during high-angle slides
		if is_high_angle:
			var current_time = Time.get_ticks_msec() / 1000.0
			if current_time - _last_high_angle_popup_time > 0.42:
				_last_high_angle_popup_time = current_time
				_spawn_high_angle_sound_effect()
	else:
		# Straight driving: count up to 2.5 seconds before banking combos
		straight_driving_timer += delta
		if straight_driving_timer >= combo_bank_time:
			if unbanked_score > 0.0:
				_bank_current_combo()
			combo_multiplier = 1
			previous_drift_side = 0

func _bank_current_combo() -> void:
	if int(unbanked_score) > 0:
		total_banked_score += unbanked_score
		drift_banked.emit(unbanked_score)
		unbanked_score = 0.0
	else:
		unbanked_score = 0.0

func _on_body_entered(body: Node) -> void:
	# Cancel combos on wall collisions
	var hit_speed = linear_velocity.length()
	if hit_speed > 3.5:
		unbanked_score = 0.0
		combo_multiplier = 1
		previous_drift_side = 0
		straight_driving_timer = 0.0
		wall_hit.emit()
		_spawn_onomatopoeia("CRASH!", global_position + Vector3(0, 0.9, 0), Color(1.0, 0.2, 0.2))

func _spawn_high_angle_sound_effect() -> void:
	var sounds = ["GOGOGO!", "DRIFT!"]
	var selected_sound = sounds[randi() % sounds.size()]
	var color = Color(1.0, 0.92, 0.1) if selected_sound == "GOGOGO!" else Color(1.0, 0.45, 0.1)
	var spawn_pos = _get_rear_tire_pos()
	_spawn_onomatopoeia(selected_sound, spawn_pos, color)

func _spawn_onomatopoeia(text: String, spawn_pos: Vector3, color: Color = Color(1.0, 0.95, 0.3)) -> void:
	if onomatopoeia_scene == null:
		return
	var popup = onomatopoeia_scene.instantiate() as OnomatopoeiaPopup
	if popup == null:
		return
	get_tree().root.add_child(popup)
	popup.global_position = spawn_pos
	popup.setup(text, color)

func _get_rear_tire_pos() -> Vector3:
	var chosen_wheel = wheel_rl if (randi() % 2 == 0) else wheel_rr
	if chosen_wheel != null:
		return chosen_wheel.global_position + Vector3(randf_range(-0.15, 0.15), 0.75, randf_range(-0.15, 0.15))
	return global_position + Vector3(0, 0.75, 1.2)

func _reset_car() -> void:
	global_transform = spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	steering = 0.0
	engine_force = 0.0
	brake = 0.0
	unbanked_score = 0.0
	combo_multiplier = 1
	straight_driving_timer = 0.0
	is_nos_active = false
	_nos_active_timer = 0.0
	current_gear = 1
	engine_rpm = float(_engine_profile.get("idle_rpm", 950.0))
	is_rev_limiting = false
	_shift_cut_timer = 0.0
	_limiter_timer = 0.0
	_limiter_spark_cut = false
	_prev_limiter_spark_cut = false
	_limiter_pop_cooldown = 0.0
	_limiter_flame_timer = 0.0
	if exhaust_flame != null:
		exhaust_flame.emitting = false
	if exhaust_flash != null:
		exhaust_flash.light_energy = 0.0
	if smoke_left != null:
		smoke_left.emitting = false
	if smoke_right != null:
		smoke_right.emitting = false

func _setup_tire_smoke() -> void:
	if smoke_left == null:
		smoke_left = get_node_or_null("WheelRL/SmokeLeft")
	if smoke_right == null:
		smoke_right = get_node_or_null("WheelRR/SmokeRight")
	
	for child in get_children():
		if child is VehicleWheel3D and child.position.z >= 0.0:
			var is_left: bool = child.position.x < 0.0
			var smoke_name: String = "SmokeLeft" if is_left else "SmokeRight"
			var smoke_node = child.get_node_or_null(smoke_name) as GPUParticles3D
			if smoke_node == null:
				smoke_node = _create_smoke_particles(smoke_name)
				child.add_child(smoke_node)
				smoke_node.position = Vector3(0.0, -0.25, 0.2)
			if is_left:
				smoke_left = smoke_node
			else:
				smoke_right = smoke_node
	var web_smoke_amount: int = 24 if WebPerfUtils.is_web() else 32
	for s in [smoke_left, smoke_right]:
		if s != null:
			s.amount = web_smoke_amount

func _apply_speed_upgrade() -> void:
	var style := JdmCarVisuals.resolve_car_style(self)
	var car_upg := get_node_or_null("/root/CarUpgradeManager")
	var turbo_upg := get_node_or_null("/root/TurboUpgradeManager")
	if override_speed_tier >= 0:
		equipped_speed_tier = override_speed_tier
	elif car_upg != null and car_upg.has_method("get_equipped_speed_tier"):
		equipped_speed_tier = int(car_upg.call("get_equipped_speed_tier", style))
	else:
		equipped_speed_tier = 0
	if override_turbo_stage >= 0:
		equipped_turbo_stage = override_turbo_stage
	elif turbo_upg != null and turbo_upg.has_method("get_equipped_turbo_stage"):
		equipped_turbo_stage = int(turbo_upg.call("get_equipped_turbo_stage", style))
	else:
		equipped_turbo_stage = 0
	var base_speed_kmh: float = float(car_upg.call("get_max_speed_kmh", equipped_speed_tier, style)) if (car_upg != null and car_upg.has_method("get_max_speed_kmh")) else (60.0 + float(equipped_speed_tier) * 10.0)
	var turbo_boost_kmh: float = float(turbo_upg.call("get_speed_boost_kmh", equipped_turbo_stage, style)) if (turbo_upg != null and turbo_upg.has_method("get_speed_boost_kmh")) else (float(equipped_turbo_stage) * 10.0)
	max_speed_kmh = base_speed_kmh + turbo_boost_kmh

func _setup_turbo_flutter() -> void:
	var flutter_paths: Array[String] = [
		"res://assets/audio/turbo_flutter.wav",
		"res://assets/audio/turbo_flutter.mp3"
	]
	var stream: AudioStream = null
	for path in flutter_paths:
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			break

	turbo_flutter_player = AudioStreamPlayer3D.new()
	turbo_flutter_player.name = "TurboFlutterPlayer"
	turbo_flutter_player.position = Vector3(0.0, 0.55, -1.4) # Engine bay mount
	turbo_flutter_player.unit_size = 18.0
	turbo_flutter_player.max_distance = 90.0
	add_child(turbo_flutter_player)

	turbo_flutter_player.stream = stream if stream != null else _create_synthesized_turbo_flutter_sound()
	if is_split_screen:
		_turbo_flutter_2d = AudioStreamPlayer.new()
		_turbo_flutter_2d.name = "TurboFlutterPlayer2D"
		_turbo_flutter_2d.stream = turbo_flutter_player.stream
		add_child(_turbo_flutter_2d)

	_turbo_spool_player = AudioStreamPlayer.new()
	_turbo_spool_player.name = "TurboSpoolPlayer"
	_turbo_spool_player.stream = _create_synthesized_turbo_spool_sound()
	_turbo_spool_player.volume_db = -30.0
	add_child(_turbo_spool_player)

func _setup_engine_audio() -> void:
	var style: String = JdmCarVisuals.resolve_car_style(self)
	_engine_profile = JdmEngineAudio.get_engine_profile(style)
	engine_rpm = float(_engine_profile.get("idle_rpm", 950.0))
	current_gear = 1
	var engine_bus: StringName = JdmEngineAudio.ensure_engine_audio_bus()
	var streams: Dictionary = JdmEngineAudio.get_engine_streams(style)

	var split_db: float = -4.5 if is_split_screen else 0.0

	_engine_low_player = AudioStreamPlayer.new()
	_engine_low_player.name = "EngineLowPlayer"
	_engine_low_player.bus = engine_bus
	_engine_low_player.stream = streams["low"]
	_engine_low_player.pitch_scale = clampf(engine_rpm / float(_engine_profile["base_low_rpm"]), 0.34, 3.8)
	_engine_low_player.volume_db = -14.0 + split_db
	add_child(_engine_low_player)
	_engine_low_player.play()

	_engine_high_player = AudioStreamPlayer.new()
	_engine_high_player.name = "EngineMidHighPlayer"
	_engine_high_player.bus = engine_bus
	_engine_high_player.stream = streams["high"]
	_engine_high_player.pitch_scale = clampf(engine_rpm / float(_engine_profile["base_high_rpm"]), 0.25, 2.2)
	_engine_high_player.volume_db = -42.0
	add_child(_engine_high_player)
	_engine_high_player.play()

	_exhaust_crackle_player = AudioStreamPlayer.new()
	_exhaust_crackle_player.name = "ExhaustCracklePlayer"
	_exhaust_crackle_player.bus = engine_bus
	_exhaust_crackle_player.stream = JdmEngineAudio.get_exhaust_crackle_stream()
	_exhaust_crackle_player.volume_db = -12.0 + split_db
	add_child(_exhaust_crackle_player)

	_limiter_pop_player = AudioStreamPlayer.new()
	_limiter_pop_player.name = "LimiterPopPlayer"
	_limiter_pop_player.bus = engine_bus
	_limiter_pop_player.stream = JdmEngineAudio.get_limiter_pop_stream()
	_limiter_pop_player.volume_db = -10.5 + split_db
	add_child(_limiter_pop_player)

func _update_rev_limiter(delta: float, effective_cap_kmh: float) -> void:
	if _limiter_pop_cooldown > 0.0:
		_limiter_pop_cooldown = maxf(0.0, _limiter_pop_cooldown - delta)
	if _limiter_flame_timer > 0.0:
		_limiter_flame_timer = maxf(0.0, _limiter_flame_timer - delta)
		if _limiter_flame_timer <= 0.0 and exhaust_flame != null and not is_nos_active:
			exhaust_flame.emitting = false

	var redline_rpm: float = float(_engine_profile.get("redline_rpm", 8000.0))
	var at_speed_cap: bool = current_speed_kmh >= effective_cap_kmh * limiter_speed_ratio
	var at_redline_rpm: bool = engine_rpm >= redline_rpm - 60.0

	if throttle_input > 0.25 and _shift_cut_timer <= 0.0 and (at_speed_cap or at_redline_rpm):
		is_rev_limiting = true
		_limiter_timer += delta
		var period: float = 1.0 / clampf(rev_limiter_hz, 8.0, 25.0)
		var cut_window: float = period * clampf(limiter_duty_cut, 0.25, 0.75)
		_prev_limiter_spark_cut = _limiter_spark_cut
		_limiter_spark_cut = fposmod(_limiter_timer, period) < cut_window

		# Fire tight exhaust bang + brief flame flicker when spark re-engages
		if _prev_limiter_spark_cut and not _limiter_spark_cut:
			_trigger_limiter_pop()
	else:
		is_rev_limiting = false
		_limiter_timer = 0.0
		_prev_limiter_spark_cut = false
		_limiter_spark_cut = false

func _trigger_limiter_pop() -> void:
	if _limiter_pop_player != null and _limiter_pop_cooldown <= 0.0:
		_limiter_pop_cooldown = 0.045
		_limiter_pop_player.pitch_scale = randf_range(0.88, 1.18)
		_limiter_pop_player.volume_db = -10.0 + (-4.5 if is_split_screen else 0.0)
		_limiter_pop_player.play()
	if exhaust_flash != null:
		exhaust_flash.light_energy = maxf(exhaust_flash.light_energy, 3.2)
	if exhaust_flame != null and not is_nos_active:
		exhaust_flame.restart()
		exhaust_flame.emitting = true
		_limiter_flame_timer = 0.065

func _update_engine_audio(delta: float) -> void:
	if _engine_profile.is_empty():
		return

	if _shift_cut_timer > 0.0:
		_shift_cut_timer = maxf(0.0, _shift_cut_timer - delta)
	if _crackle_cooldown > 0.0:
		_crackle_cooldown = maxf(0.0, _crackle_cooldown - delta)

	var idle_rpm: float = float(_engine_profile["idle_rpm"])
	var shift_rpm: float = float(_engine_profile["shift_rpm"])
	var redline_rpm: float = float(_engine_profile["redline_rpm"])
	var limiter_drop: float = float(_engine_profile["limiter_drop_rpm"])
	var gear_fracs: Array = _engine_profile["gear_speed_fracs"]
	var effective_cap: float = maxf(40.0, max_speed_kmh + (nos_speed_bonus_kmh if is_nos_active else 0.0))

	# Map car speed onto current virtual gear band cleanly
	var gear_top_kmh: float = float(gear_fracs[current_gear - 1]) * effective_cap
	var prev_top_kmh: float = 0.0 if current_gear <= 1 else float(gear_fracs[current_gear - 2]) * effective_cap * 0.72
	var speed_ratio: float = clampf((current_speed_kmh - prev_top_kmh) / maxf(10.0, gear_top_kmh - prev_top_kmh), 0.0, 1.08)

	# Clutch-kick / wheelspin flare during drifting, handbrake holds, or standing revving
	var slip_flare: float = clampf((_slip_speed / 12.0) * 1900.0, 0.0, 2100.0)
	var free_rev: float = 0.0
	if current_speed_kmh < 8.0 and throttle_input > 0.2:
		free_rev = throttle_input * (redline_rpm * 0.62)
	elif handbrake and throttle_input > 0.2:
		free_rev = throttle_input * 1850.0
	var load_flare: float = (slip_flare + free_rev) * clampf(throttle_input + (0.45 if is_drifting else 0.0), 0.0, 1.0)
	var nos_rpm_push: float = 650.0 if is_nos_active else 0.0

	var target_rpm: float = clampf(
		lerpf(idle_rpm, shift_rpm * 0.96, speed_ratio) + load_flare + nos_rpm_push,
		idle_rpm,
		redline_rpm + 220.0
	)

	# Upshift with crisp brief ignition cut / RPM drop; downshift as road speed falls
	if _shift_cut_timer <= 0.0:
		if current_gear < gear_fracs.size() and current_speed_kmh >= gear_top_kmh * 0.94 and throttle_input > 0.2:
			current_gear += 1
			_shift_cut_timer = 0.14
			engine_rpm = maxf(idle_rpm, engine_rpm - 1450.0)
			if engine_rpm > redline_rpm * 0.60:
				_trigger_exhaust_crackle(-11.0, false)
		elif current_gear > 1 and current_speed_kmh < prev_top_kmh * 0.85:
			current_gear -= 1
			_shift_cut_timer = 0.08
			engine_rpm = minf(redline_rpm - 300.0, engine_rpm + 650.0)

	# Rev limiter cut bounce synced directly to _update_rev_limiter() at 18 Hz
	var rpm_rise_rate: float = 11.5 if throttle_input > 0.1 else 4.2
	if is_rev_limiting:
		if _limiter_spark_cut:
			target_rpm = redline_rpm - limiter_drop
			rpm_rise_rate = 38.0
		else:
			target_rpm = redline_rpm
			rpm_rise_rate = 44.0

	# High-RPM throttle lift-off / drift overrun crackles
	if (_prev_throttle_input > 0.55 and throttle_input <= 0.1 and engine_rpm > redline_rpm * 0.55) or (is_drifting and throttle_input < 0.2 and engine_rpm > redline_rpm * 0.60 and randf() < 0.05):
		_trigger_exhaust_crackle(-10.5, true)

	if _shift_cut_timer > 0.0:
		rpm_rise_rate = 14.0
		target_rpm = maxf(idle_rpm, target_rpm - 1100.0)
	engine_rpm = lerpf(engine_rpm, target_rpm, clampf(delta * rpm_rise_rate, 0.0, 1.0))

	# Dual-band RPM crossfade & pitch scaling routed through Engine overdrive bus
	var norm_rpm: float = clampf((engine_rpm - idle_rpm) / maxf(1.0, redline_rpm - idle_rpm), 0.0, 1.0)
	var base_low_rpm: float = float(_engine_profile["base_low_rpm"])
	var base_high_rpm: float = float(_engine_profile["base_high_rpm"])
	var throttle_presence: float = lerpf(0.70, 1.0, clampf(absf(throttle_input), 0.0, 1.0))
	var cut_dip_db: float = 0.0
	if is_rev_limiting and _limiter_spark_cut:
		cut_dip_db = -16.0
	elif _shift_cut_timer > 0.0:
		cut_dip_db = -8.5
	var split_db: float = -4.5 if is_split_screen else 0.0

	if _engine_low_player != null:
		_engine_low_player.pitch_scale = clampf(engine_rpm / base_low_rpm, 0.34, 3.8)
		var low_gain: float = (1.0 - smoothstep(0.45, 0.96, norm_rpm) * 0.45) * throttle_presence
		_engine_low_player.volume_db = clampf(linear_to_db(maxf(0.001, low_gain * 0.58)) + cut_dip_db + split_db, -42.0, -2.5)
		if not _engine_low_player.playing:
			_engine_low_player.play()

	if _engine_high_player != null:
		_engine_high_player.pitch_scale = clampf(engine_rpm / base_high_rpm, 0.25, 2.2)
		var high_mix: float = smoothstep(0.18, 0.85, norm_rpm) * throttle_presence
		_engine_high_player.volume_db = clampf(linear_to_db(maxf(0.001, high_mix * 0.65)) + cut_dip_db + split_db, -45.0, -2.0)
		if not _engine_high_player.playing:
			_engine_high_player.play()

func _trigger_exhaust_crackle(base_vol_db: float = -11.0, flash_exhaust: bool = false) -> void:
	if _exhaust_crackle_player == null or _crackle_cooldown > 0.0:
		return
	_crackle_cooldown = randf_range(0.38, 0.75)
	_exhaust_crackle_player.pitch_scale = randf_range(0.84, 1.22)
	_exhaust_crackle_player.volume_db = base_vol_db + (-4.0 if is_split_screen else 0.0)
	_exhaust_crackle_player.play()
	if flash_exhaust and exhaust_flash != null:
		exhaust_flash.light_energy = maxf(exhaust_flash.light_energy, 2.4)

func _check_turbo_flutter(delta: float) -> void:
	if _turbo_flutter_cooldown > 0.0:
		_turbo_flutter_cooldown = maxf(0.0, _turbo_flutter_cooldown - delta)

	# Audible turbo spool tied to RPM + boost when equipped or factory-turbocharged
	var has_turbo: bool = equipped_turbo_stage > 0 or bool(_engine_profile.get("has_factory_turbo", false))
	var redline: float = float(_engine_profile.get("redline_rpm", 8000.0))
	var rpm_ratio: float = clampf((engine_rpm - 2200.0) / maxf(1.0, redline - 2200.0), 0.0, 1.0)
	if _turbo_spool_player != null and _turbo_spool_player.stream != null:
		if has_turbo and throttle_input > 0.35 and rpm_ratio > 0.15 and _shift_cut_timer <= 0.0:
			var stage_db: float = float(equipped_turbo_stage) * 1.4 + float(_engine_profile.get("spool_gain_boost", 0.0))
			var split_db: float = -4.5 if is_split_screen else 0.0
			_turbo_spool_player.pitch_scale = lerpf(0.72, 1.42, rpm_ratio)
			_turbo_spool_player.volume_db = clampf(lerpf(-29.0, -17.5 + stage_db, rpm_ratio) + split_db, -40.0, -10.0)
			if not _turbo_spool_player.playing:
				_turbo_spool_player.play()
		elif _turbo_spool_player.playing:
			_turbo_spool_player.stop()

	if throttle_input > 0.8:
		_had_hard_throttle = true
		_hard_throttle_grace = 0.15
	elif _hard_throttle_grace > 0.0:
		_hard_throttle_grace = maxf(0.0, _hard_throttle_grace - delta)
		if _hard_throttle_grace <= 0.0 and throttle_input <= 0.75:
			_had_hard_throttle = false

	if (_had_hard_throttle or _prev_throttle_input > 0.8) and throttle_input <= 0.02:
		_had_hard_throttle = false
		_hard_throttle_grace = 0.0
		if has_turbo and _turbo_flutter_cooldown <= 0.0:
			_turbo_flutter_cooldown = 0.35
			var eff_stage: int = maxi(1, equipped_turbo_stage)
			var stage_pitch: float = (1.12 - float(eff_stage - 1) * 0.13) * randf_range(0.97, 1.03)
			var vol: float = -3.0 + float(eff_stage) * 1.2 + (-3.0 if is_split_screen else 0.0)
			if is_split_screen and _turbo_flutter_2d != null:
				_turbo_flutter_2d.pitch_scale = stage_pitch
				_turbo_flutter_2d.volume_db = vol
				_turbo_flutter_2d.play()
			elif turbo_flutter_player != null and turbo_flutter_player.stream != null:
				turbo_flutter_player.pitch_scale = stage_pitch
				turbo_flutter_player.volume_db = vol
				turbo_flutter_player.play()

func _create_synthesized_turbo_flutter_sound() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.56
	var num_samples: int = int(sample_rate * duration)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4286

	# 4-pulse compressor surge ("stut-stut-stut-stut") with turbo whistle + air chop
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var overall_decay: float = exp(-t * 3.8)
		var pulse_rate: float = 8.5 - t * 2.2
		var pulse_phase: float = fmod(t * pulse_rate, 1.0)
		var pulse_env: float = sin(pulse_phase * PI)
		pulse_env = pulse_env * pulse_env * exp(-pulse_phase * 2.4)

		var whistle_freq: float = lerpf(2450.0, 1450.0, t / duration)
		var whistle: float = sin(t * whistle_freq * TAU) * 0.35 + sin(t * whistle_freq * 0.5 * TAU) * 0.25
		var surge_air: float = rng.randf_range(-1.0, 1.0) * 0.45
		var s: float = (whistle + surge_air) * pulse_env * overall_decay * 0.9
		var sample_val: int = int(clampf(s, -1.0, 1.0) * 32767.0)
		byte_array.encode_s16(i * 2, sample_val)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_array
	return wav

func _create_synthesized_turbo_spool_sound() -> AudioStreamWAV:
	return JdmEngineAudio.get_turbo_spool_stream()

func _setup_nos_system() -> void:
	_nos_audio_player = AudioStreamPlayer.new()
	_nos_audio_player.name = "NosAudioPlayer"
	_nos_audio_player.stream = _create_synthesized_nos_sound()
	_nos_audio_player.volume_db = -3.5
	add_child(_nos_audio_player)

func _check_nos_input(delta: float) -> void:
	if is_nos_active:
		_nos_active_timer -= delta
		if exhaust_flame != null and not exhaust_flame.emitting:
			exhaust_flame.restart()
			exhaust_flame.emitting = true
		if exhaust_flash != null:
			exhaust_flash.light_energy = 6.2
		if _nos_active_timer <= 0.0:
			_nos_active_timer = 0.0
			is_nos_active = false
			_nos_cooldown_timer = nos_cooldown
			if exhaust_flame != null:
				exhaust_flame.emitting = false
	elif _nos_cooldown_timer > 0.0:
		_nos_cooldown_timer = maxf(0.0, _nos_cooldown_timer - delta)

	var pressed_nos: bool = false
	if player_id == 1:
		pressed_nos = Input.is_key_pressed(KEY_F) or Input.is_action_pressed("nos_p1") or Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER)
	elif player_id == 2:
		pressed_nos = Input.is_key_pressed(KEY_ENTER) or Input.is_action_pressed("nos_p2") or Input.is_joy_button_pressed(1, JOY_BUTTON_LEFT_SHOULDER)
	else:
		pressed_nos = Input.is_key_pressed(KEY_F) or Input.is_action_pressed("nos_p1")

	if pressed_nos and not is_nos_active and _nos_cooldown_timer <= 0.0:
		_activate_nos()

func _activate_nos() -> void:
	if is_nos_active or _nos_cooldown_timer > 0.0:
		return
	is_nos_active = true
	_nos_active_timer = nos_duration
	if exhaust_flame != null:
		exhaust_flame.restart()
		exhaust_flame.emitting = true
	if exhaust_flash != null:
		exhaust_flash.light_energy = 6.5
	if _nos_audio_player != null and _nos_audio_player.stream != null:
		_nos_audio_player.play()
	var cam := get_node_or_null("CameraPivot")
	if cam != null and cam.has_method("trigger_shake"):
		cam.trigger_shake(0.28)

func _create_synthesized_nos_sound() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.75
	var num_samples: int = int(sample_rate * duration)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7711
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var env: float = minf(t / 0.04, 1.0) * exp(-t * 2.4)
		var turbine: float = sin(t * lerpf(480.0, 1400.0, t / duration) * TAU) * 0.35
		var rush: float = rng.randf_range(-1.0, 1.0) * 0.65
		var s: float = (turbine + rush) * env * 0.9
		byte_array.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_array
	return wav

func _setup_visual_lighting() -> void:
	if taillight_mesh != null:
		var base_mat: Material = null
		if taillight_mesh.mesh and taillight_mesh.mesh.material is StandardMaterial3D:
			base_mat = taillight_mesh.mesh.material
		elif taillight_mesh.material_override is StandardMaterial3D:
			base_mat = taillight_mesh.material_override
		if base_mat is StandardMaterial3D:
			_taillight_mat = base_mat.duplicate() as StandardMaterial3D
			taillight_mesh.material_override = _taillight_mat

func _setup_enhanced_car_visuals() -> void:
	# Neon Underglow Light (disabled on WebGL to save per-frame point-light fill rate)
	if not WebPerfUtils.is_web():
		var underglow := OmniLight3D.new()
		underglow.name = "NeonUnderglow"
		underglow.light_color = Color(0.2, 0.6, 1.0) # Electric Cyan
		underglow.light_energy = 2.5
		underglow.omni_range = 3.5
		underglow.position = Vector3(0, -0.3, 0)
		add_child(underglow)

func _prewarm_effects() -> void:
	if _prewarmed or not is_inside_tree() or get_tree() == null:
		return
	_prewarmed = true

	# 1. Pre-warm SkidMarksPool shader/MultiMesh with 1 degenerate quad
	var pool := _ensure_skid_pool()
	var warmed_skid: bool = false
	if pool != null and pool.multimesh != null and _skid_active_count == 0:
		pool.multimesh.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0.0, -50.0, 0.0)))
		pool.multimesh.visible_instance_count = 1
		warmed_skid = true

	# 2. Pre-warm rear tire smoke GPUParticles3D pipelines at micro-scale
	var smoke_nodes: Array[GPUParticles3D] = []
	for s in [smoke_left, smoke_right]:
		if s != null and not s.emitting:
			s.scale = Vector3(0.0001, 0.0001, 0.0001)
			s.amount_ratio = 0.1
			s.emitting = true
			smoke_nodes.append(s)

	# 3. Pre-warm Onomatopoeia Label3D font atlas off-screen
	var warmup_popup: Node3D = null
	if onomatopoeia_scene != null:
		warmup_popup = onomatopoeia_scene.instantiate() as Node3D
		if warmup_popup != null:
			warmup_popup.visible = false
			add_child(warmup_popup)
			warmup_popup.global_position = Vector3(0.0, -500.0, 0.0)

	await get_tree().process_frame
	if is_inside_tree() and get_tree() != null:
		await get_tree().process_frame

	if warmup_popup != null and is_instance_valid(warmup_popup):
		warmup_popup.queue_free()

	for s in smoke_nodes:
		if is_instance_valid(s):
			s.scale = Vector3.ONE
			if _slip_speed <= 2.5:
				s.emitting = false
				s.amount_ratio = 1.0

	if warmed_skid and pool != null and is_instance_valid(pool) and pool.multimesh != null and _skid_active_count == 0:
		pool.multimesh.visible_instance_count = 0

func _ensure_skid_pool() -> MultiMeshInstance3D:
	if _skid_pool != null and is_instance_valid(_skid_pool):
		return _skid_pool
	var host: Node = get_parent()
	if host == null:
		return null

	var plane := PlaneMesh.new()
	plane.size = Vector2(0.28, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.03, 0.03, 0.035, 0.78)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plane.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = _skid_cap
	mm.visible_instance_count = 0
	mm.mesh = plane

	_skid_pool = MultiMeshInstance3D.new()
	_skid_pool.name = "SkidMarksPool_%d" % get_instance_id()
	_skid_pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skid_pool.multimesh = mm
	host.add_child(_skid_pool)
	return _skid_pool

func _update_tire_skid_marks(should_leave_marks: bool) -> void:
	if not should_leave_marks:
		_wheel_skid_state.clear()
		return

	var space_state := get_world_3d().direct_space_state if get_world_3d() != null else null
	if space_state == null:
		return

	for wheel in [wheel_rl, wheel_rr]:
		_process_wheel_skid(space_state, wheel)

func _process_wheel_skid(space_state: PhysicsDirectSpaceState3D, wheel: VehicleWheel3D) -> void:
	if wheel == null:
		return
	var wid: int = wheel.get_instance_id()
	var hit := _raycast_wheel_ground(space_state, wheel)
	if hit.is_empty():
		_wheel_skid_state.erase(wid)
		return

	var pos: Vector3 = hit["position"]
	if _wheel_skid_state.has(wid):
		var prev_pos: Vector3 = _wheel_skid_state[wid]
		var seg_len: float = prev_pos.distance_to(pos)
		if seg_len >= 0.35 and seg_len <= 4.0:
			_stamp_skid_segment(prev_pos, pos, hit["normal"])
			_wheel_skid_state[wid] = pos
		elif seg_len > 4.0:
			_wheel_skid_state[wid] = pos
	else:
		_wheel_skid_state[wid] = pos

func _raycast_wheel_ground(space_state: PhysicsDirectSpaceState3D, wheel: VehicleWheel3D) -> Dictionary:
	var from: Vector3 = wheel.global_position + Vector3.UP * 0.25
	var to: Vector3 = wheel.global_position - Vector3.UP * (wheel.wheel_radius + 0.55)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	return space_state.intersect_ray(query)

func _stamp_skid_segment(from_pos: Vector3, to_pos: Vector3, ground_normal: Vector3) -> void:
	var pool := _ensure_skid_pool()
	if pool == null or pool.multimesh == null:
		return
	var diff := to_pos - from_pos
	var seg_len := diff.length()
	if seg_len < 0.05:
		return
	var up := ground_normal.normalized()
	var dir := diff.slide(up)
	if dir.length_squared() < 0.0001:
		return
	dir = dir.normalized()
	var right := up.cross(dir).normalized()
	var mid := (from_pos + to_pos) * 0.5 + up * 0.028
	var basis := Basis(right, up, dir * (seg_len * 1.15))

	var mm := pool.multimesh
	mm.set_instance_transform(_skid_write_idx, Transform3D(basis, mid))
	_skid_write_idx = (_skid_write_idx + 1) % _skid_cap
	_skid_active_count = mini(_skid_active_count + 1, _skid_cap)
	mm.visible_instance_count = _skid_active_count

func _create_smoke_particles(p_name: String) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.name = p_name
	particles.emitting = false
	particles.amount = 24 if WebPerfUtils.is_web() else 32
	particles.lifetime = 1.25
	particles.explosiveness = 0.0
	particles.randomness = 0.45
	particles.local_coords = false
	particles.position = Vector3(0.0, -0.25, 0.2)
	
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 0.25
	mat.direction = Vector3(0.0, 0.25, 1.0)
	mat.spread = 42.0
	mat.initial_velocity_min = 1.8
	mat.initial_velocity_max = 4.2
	mat.gravity = Vector3(0.0, 0.85, 0.0)
	mat.damping_min = 2.0
	mat.damping_max = 3.5
	mat.angle_min = -180.0
	mat.angle_max = 180.0
	mat.scale_min = 0.85
	mat.scale_max = 1.45
	
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.35), 0.0, 3.8)
	curve.add_point(Vector2(0.35, 1.85), 1.2, 1.2)
	curve.add_point(Vector2(1.0, 3.4), 0.8, 0.0)
	var curve_tex := CurveTexture.new()
	curve_tex.curve = curve
	mat.scale_curve = curve_tex

	var color_grad := Gradient.new()
	color_grad.offsets = PackedFloat32Array([0.0, 0.15, 0.55, 1.0])
	color_grad.colors = PackedColorArray([
		Color(0.95, 0.96, 0.98, 0.88),
		Color(0.90, 0.92, 0.95, 0.72),
		Color(0.82, 0.84, 0.88, 0.35),
		Color(0.75, 0.78, 0.82, 0.0)
	])
	var color_tex := GradientTexture1D.new()
	color_tex.gradient = color_grad
	mat.color_ramp = color_tex
	
	particles.process_material = mat
	
	var quad := QuadMesh.new()
	quad.size = Vector2(1.5, 1.5)
	
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.roughness = 0.95
	smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke_mat.billboard_keep_scale = true
	smoke_mat.proximity_fade_enabled = true
	smoke_mat.proximity_fade_distance = 0.45

	var rad_grad := Gradient.new()
	rad_grad.offsets = PackedFloat32Array([0.0, 0.28, 0.65, 1.0])
	rad_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.82),
		Color(1.0, 1.0, 1.0, 0.22),
		Color(1.0, 1.0, 1.0, 0.0)
	])
	var rad_tex := GradientTexture2D.new()
	rad_tex.width = 128
	rad_tex.height = 128
	rad_tex.fill = GradientTexture2D.FILL_RADIAL
	rad_tex.fill_from = Vector2(0.5, 0.5)
	rad_tex.fill_to = Vector2(0.5, 0.0)
	rad_tex.gradient = rad_grad
	smoke_mat.albedo_texture = rad_tex

	quad.material = smoke_mat
	particles.draw_pass_1 = quad
	
	return particles

func _emit_hud_info() -> void:
	var vel_horizontal = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var effective_cap: float = max_speed_kmh + (nos_speed_bonus_kmh if is_nos_active else 0.0)
	var speed_kph = clampf(vel_horizontal.length() * 3.6, 0.0, effective_cap)
	
	var bank_ratio: float = 1.0
	if not is_drifting:
		bank_ratio = clampf(1.0 - (straight_driving_timer / combo_bank_time), 0.0, 1.0)
		
	var info = {
		"is_drifting": is_drifting,
		"is_high_angle": is_high_angle,
		"drift_angle": drift_angle_deg,
		"drift_side": drift_side,
		"speed_kph": speed_kph,
		"combo_multiplier": combo_multiplier,
		"unbanked_score": unbanked_score,
		"total_banked_score": total_banked_score,
		"bank_ratio": bank_ratio,
		"straight_driving_timer": straight_driving_timer,
		"stage_time_left": stage_time_left,
		"time_left": stage_time_left,
		"is_stage_running": is_stage_running,
		"nos_active": is_nos_active,
		"nos_time_left": _nos_active_timer,
		"nos_duration": nos_duration,
		"nos_cooldown_left": _nos_cooldown_timer,
		"nos_cooldown_total": nos_cooldown,
		"nos_ready": (not is_nos_active and _nos_cooldown_timer <= 0.0),
		"engine_rpm": engine_rpm,
		"gear": current_gear,
		"is_rev_limiting": is_rev_limiting,
		"player_id": player_id,
		"is_split_screen": is_split_screen
	}
	drift_updated.emit(info)

# Call _setup_car_horn() inside your car's _ready() function:
func _setup_car_horn() -> void:
	var horn_paths: Array[String] = [
		"res://assets/audio/car_horn.wav",
		"res://assets/audio/horn.mp3"
	]
	
	var stream: AudioStream = null
	for path in horn_paths:
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			break
			
	horn_audio = AudioStreamPlayer3D.new()
	horn_audio.name = "HornPlayer"
	horn_audio.position = Vector3(0.0, 0.6, -1.8)
	horn_audio.unit_size = 20.0
	horn_audio.max_distance = 100.0
	add_child(horn_audio)
	
	if stream:
		horn_audio.stream = stream
	else:
		# Fallback: Print note if custom horn file isn't added yet
		print("NOTE: Drop car_horn.wav into res://assets/audio/ for a custom horn sound.")
		horn_audio.stream = _create_synthesized_horn_sound()

	if is_split_screen:
		_horn_audio_2d = AudioStreamPlayer.new()
		_horn_audio_2d.name = "HornPlayer2D"
		_horn_audio_2d.stream = horn_audio.stream
		add_child(_horn_audio_2d)

# Call _check_horn_input(delta) inside your _physics_process(delta) function:
func _check_horn_input(delta: float) -> void:
	if horn_cooldown > 0.0:
		horn_cooldown -= delta
		return
		
	var honked: bool = false
	if (player_id == 1 or player_id == 0) and (Input.is_key_pressed(KEY_G) or Input.is_joy_button_pressed(0, JOY_BUTTON_Y) or (InputMap.has_action("horn_p1") and Input.is_action_pressed("horn_p1"))):
		honked = true
	elif (player_id == 2 or player_id == 0) and (Input.is_key_pressed(KEY_1) or Input.is_key_pressed(KEY_KP_1) or Input.is_joy_button_pressed(1, JOY_BUTTON_Y) or (InputMap.has_action("horn_p2") and Input.is_action_pressed("horn_p2"))):
		honked = true
		
	if honked:
		horn_cooldown = 0.35 # Prevent audio clipping / spamming
		var pitch: float = randf_range(0.95, 1.05)
		if is_split_screen and _horn_audio_2d != null:
			_horn_audio_2d.pitch_scale = pitch
			_horn_audio_2d.play()
		elif horn_audio and horn_audio.stream:
			horn_audio.pitch_scale = pitch # Slight pitch variation
			horn_audio.play()
		else:
			print("HONK! (P%d)" % player_id)

func _create_synthesized_horn_sound() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var num_samples := int(22050 * 0.3)
	var byte_array := PackedByteArray()
	byte_array.resize(num_samples * 2)
	for i in range(num_samples):
		var t := float(i) / 22050.0
		var env := 1.0
		if t < 0.02:
			env = t / 0.02
		elif t > 0.25:
			env = (0.3 - t) / 0.05
		var s := (sin(t * 415.0 * TAU) * 0.5 + sin(t * 520.0 * TAU) * 0.5) * env * 0.85
		var sample_val := int(clampf(s, -1.0, 1.0) * 32767.0)
		byte_array.encode_s16(i * 2, sample_val)
	wav.data = byte_array
	return wav
