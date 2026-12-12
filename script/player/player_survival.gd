extends RefCounted
class_name PlayerSurvival
## Modular player survival simulation: Health, Split Hunger (Food + Water),
## Reactive Temperature (night, rain, cold lake immersion, shelter, campfire), and Stamina.

const SPAWN_SAFE_POS := Vector3(-16.8, 7.92, -20.0) # Campfire safe spawn point
const STAMINA_MAX := 100.0
const STAMINA_DRAIN_RATE := 8.0 # 2x slower stamina drain for prolonged athletic endurance
const STAMINA_REGEN_IDLE := 18.0
const STAMINA_REGEN_WALK := 11.5
const STAMINA_EXHAUST_THRESHOLD := 22.0

var last_death_cause: String = "Exhaustion"
var last_death_tip: String = "Monitor health, hunger, thirst, and temperature."
var is_dead: bool = false
const SURVIVAL_TICK_INTERVAL := 0.2

var health: float = 100.0
var food: float = 100.0
var water: float = 100.0
var stamina: float = 100.0
var temperature: float = 55.0 # 0..100 (<=12 Freezing, 12..30 Cold, 30..70 Comfy, 70..85 Warm, >=85 Burning)
var temp_override: float = -1.0

var is_sprint_exhausted: bool = false
var is_sheltered: bool = false
var is_warm_by_fire: bool = false
var is_freezing: bool = false
var is_burning: bool = false
var water_submersion: float = 0.0

var dmg_flash: float = 0.0
var freeze_fx: float = 0.0
var burn_fx: float = 0.0
var shake_impulse: float = 0.0
var status_banner_msg: String = ""
var status_banner_timer: float = 0.0

var _warm_sources: Array[Node] = []
var _warm_scan_accum: float = 1.0
var _survival_accum: float = 0.0
var _fire_warm_raw: float = 0.0
var _fire_burn_raw: float = 0.0
var _dmg_pulse_accum: float = 0.0


func get_hunger() -> float:
	return clampf(food * 0.5 + water * 0.5, 0.0, 100.0)


func get_temperature_label() -> String:
	if is_burning or temperature >= 85.0:
		return "Burning"
	if is_freezing or temperature <= 12.0:
		return "Freezing"
	if temperature < 30.0:
		return "Cold"
	if temperature < 70.0:
		return "Comfy"
	return "Warm"


func reset_vitals() -> void:
	health = 100.0
	food = 100.0
	water = 100.0
	stamina = STAMINA_MAX
	is_sprint_exhausted = false
	temp_override = -1.0
	temperature = 55.0
	is_freezing = false
	is_burning = false
	is_warm_by_fire = false
	water_submersion = 0.0
	_fire_warm_raw = 0.0
	_fire_burn_raw = 0.0
	dmg_flash = 0.0
	freeze_fx = 0.0
	burn_fx = 0.0
	shake_impulse = 0.0
	_dmg_pulse_accum = 0.0
	status_banner_msg = ""
	status_banner_timer = 0.0


func apply_damage(amount: float, reason: String = "") -> bool:
	if amount <= 0.0:
		return false
	health = maxf(0.0, health - amount)
	dmg_flash = maxf(dmg_flash, clampf(0.42 + amount * 0.032, 0.45, 0.96))
	shake_impulse = maxf(shake_impulse, clampf(0.28 + amount * 0.025, 0.30, 0.95))
	if not reason.is_empty():
		status_banner_msg = reason
		status_banner_timer = 2.6
	if health <= 0.0:
		prepare_respawn()
		return true
	return false


func prepare_respawn() -> void:
	health = 75.0
	food = maxf(food, 60.0)
	water = maxf(water, 60.0)
	stamina = STAMINA_MAX
	is_sprint_exhausted = false
	temp_override = -1.0
	temperature = 52.0
	_fire_burn_raw = 0.0
	burn_fx = 0.0
	freeze_fx = 0.0
	dmg_flash = 0.75
	shake_impulse = maxf(shake_impulse, 0.85)
	is_dead = false
	status_banner_msg = "Woke up by the campfire"
	status_banner_timer = 4.0


func heal(amount: float) -> void:
	health = clampf(health + amount, 0.0, 100.0)


func add_food(amount: float) -> void:
	food = clampf(food + amount, 0.0, 100.0)


func add_water(amount: float) -> void:
	water = clampf(water + amount, 0.0, 100.0)


func drink_from_water(amount: float = 35.0) -> void:
	add_water(amount)
	status_banner_msg = "Sipped cool lake water (+%d)" % int(round(amount))
	status_banner_timer = 2.4


func set_temperature_manual(val: float) -> void:
	if val < 0.0:
		temp_override = -1.0
	else:
		temp_override = clampf(val, 0.0, 100.0)
		temperature = temp_override


func set_stamina(val: float) -> void:
	stamina = clampf(val, 0.0, STAMINA_MAX)
	if stamina >= STAMINA_EXHAUST_THRESHOLD:
		is_sprint_exhausted = false


func step_stamina(delta: float, is_sprinting: bool, is_moving: bool, allow_input_release: bool = true) -> void:
	if is_sprinting:
		stamina = maxf(0.0, stamina - STAMINA_DRAIN_RATE * delta)
		if stamina <= 0.0:
			is_sprint_exhausted = true
			if allow_input_release and Input.is_action_pressed("sprint") and not Input.is_key_pressed(KEY_SHIFT):
				Input.action_release("sprint")
	else:
		var hunger_k := 0.72 if get_hunger() < 20.0 else 1.0
		var regen := (STAMINA_REGEN_WALK if is_moving else STAMINA_REGEN_IDLE) * hunger_k
		stamina = minf(STAMINA_MAX, stamina + regen * delta)
		if is_sprint_exhausted and stamina >= STAMINA_EXHAUST_THRESHOLD:
			is_sprint_exhausted = false


func step_frame(
	delta: float,
	world_pos: Vector3,
	tree: SceneTree,
	weather_manager: Node,
	time_manager: Node,
	is_moving: bool,
	is_sprinting: bool,
	submersion: float
) -> Dictionary:
	water_submersion = clampf(submersion, 0.0, 1.5)
	if dmg_flash > 0.0:
		dmg_flash = maxf(0.0, dmg_flash - delta * 1.45)
	if status_banner_timer > 0.0:
		status_banner_timer = maxf(0.0, status_banner_timer - delta)
		if status_banner_timer <= 0.0:
			status_banner_msg = ""

	var respawned := false
	_survival_accum += delta
	if _survival_accum >= SURVIVAL_TICK_INTERVAL:
		var sdt := _survival_accum
		_survival_accum = 0.0
		respawned = _tick_simulation(sdt, world_pos, tree, weather_manager, time_manager, is_moving, is_sprinting)

	var freeze_target: float = clampf((24.0 - temperature) / 18.0, 0.0, 1.0)
	freeze_target = freeze_target * freeze_target * (3.0 - 2.0 * freeze_target)
	freeze_fx = move_toward(freeze_fx, freeze_target, delta * 2.2)

	var burn_temp_k := clampf((temperature - 76.0) / 16.0, 0.0, 1.0)
	var burn_target: float = maxf(_fire_burn_raw, burn_temp_k)
	burn_fx = move_toward(burn_fx, burn_target, delta * (5.2 if burn_target > burn_fx else 2.4))

	var low_hp_pulse := 0.0
	if health < 28.0:
		var low_k := (28.0 - health) / 28.0
		var beat := 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.008)
		low_hp_pulse = low_k * 0.44 * beat

	var dmg_out := clampf(maxf(dmg_flash, low_hp_pulse), 0.0, 1.0)
	var out_shake := shake_impulse
	shake_impulse = 0.0
	return {
		"respawned": respawned,
		"dmg_out": dmg_out,
		"freeze_fx": freeze_fx,
		"burn_fx": burn_fx,
		"shake_impulse": out_shake,
	}


func _refresh_warm_sources(tree: SceneTree) -> void:
	if tree == null:
		return
	_warm_sources.clear()
	for node in tree.get_nodes_in_group("warm_source"):
		if is_instance_valid(node):
			_warm_sources.append(node)


func _tick_simulation(
	sdt: float,
	world_pos: Vector3,
	tree: SceneTree,
	weather_manager: Node,
	time_manager: Node,
	is_moving: bool,
	is_sprinting: bool
) -> bool:
	_warm_scan_accum += sdt
	if _warm_scan_accum >= 1.0 or _warm_sources.is_empty():
		_warm_scan_accum = 0.0
		_refresh_warm_sources(tree)

	var night_f := 0.0
	var rain := 0.0
	var wind := 0.25
	if weather_manager != null:
		night_f = float(weather_manager.get("night_factor"))
		rain = float(weather_manager.get("rain_intensity"))
		wind = float(weather_manager.get("wind_strength"))
	elif time_manager != null and "current_night_factor" in time_manager:
		night_f = float(time_manager.get("current_night_factor"))

	is_sheltered = absf(world_pos.x + 22.0) < 4.35 and absf(world_pos.z + 23.0) < 6.5 and world_pos.y > 8.3

	var max_warm := 0.0
	var max_burn := 0.0
	for src in _warm_sources:
		if is_instance_valid(src) and src.has_method("get_warmth_at"):
			var res: Vector2 = src.call("get_warmth_at", world_pos)
			if res.x > max_warm:
				max_warm = res.x
			if res.y > max_burn:
				max_burn = res.y

	_fire_warm_raw = max_warm
	_fire_burn_raw = max_burn

	# Split Hunger (50% Food + 50% Water)
	var sprint_cost := 0.10 if is_sprinting else 0.0
	var heat_thirst := 0.28 if (temperature > 76.0 or max_burn > 0.05) else 0.0
	food = maxf(0.0, food - (0.20 + sprint_cost) * sdt)
	water = maxf(0.0, water - (0.28 + sprint_cost * 1.4 + heat_thirst) * sdt)

	# Reactive Temperature (daylight warmth, night frost, storm windchill, cold water chill, hearth warmth)
	if temp_override >= 0.0:
		temperature = temp_override
	else:
		var ambient_t := 58.0 - night_f * 50.0
		var rain_chill := rain * (26.0 + minf(wind, 2.0) * 3.5)
		if is_sheltered:
			rain_chill *= 0.22
		var water_chill := clampf(water_submersion, 0.0, 1.0) * (16.0 + night_f * 10.0)
		var shelter_t := 6.0 if is_sheltered else 0.0
		var move_t := 4.5 if is_sprinting else (1.8 if is_moving else 0.0)
		var target_t := clampf(ambient_t - rain_chill - water_chill + shelter_t + move_t, 0.0, 75.0)
		if max_warm > 0.0:
			target_t = maxf(target_t, lerpf(target_t, 72.0, max_warm))
		if max_burn > 0.04:
			target_t = lerpf(88.0, 100.0, clampf(max_burn * 1.35, 0.0, 1.0))

		var rate := 3.6
		if max_burn > 0.04:
			rate = 55.0
		elif max_warm > 0.35 and target_t > temperature:
			rate = 8.5
		elif water_chill > 4.0 and target_t < temperature:
			rate = 6.8
		temperature = move_toward(temperature, target_t, rate * sdt)

	is_freezing = temperature <= 12.0
	is_burning = (temperature >= 85.0) or (_fire_burn_raw > 0.06)
	is_warm_by_fire = (_fire_warm_raw > 0.25) and not is_burning

	var tick_dmg := 0.0
	if is_freezing:
		tick_dmg += lerpf(1.2, 3.0, clampf((12.0 - temperature) / 12.0, 0.0, 1.0)) * sdt
	if is_burning:
		var fire_k := maxf(_fire_burn_raw, clampf((temperature - 85.0) / 15.0, 0.0, 1.0))
		tick_dmg += lerpf(3.5, 9.0, fire_k) * sdt
	if food <= 0.0:
		tick_dmg += 0.85 * sdt
	if water <= 0.0:
		tick_dmg += 0.95 * sdt

	if tick_dmg > 0.0:
		health = maxf(0.0, health - tick_dmg)
		_dmg_pulse_accum += sdt
		var pulse_period := 0.45 if is_burning else 1.4
		if _dmg_pulse_accum >= pulse_period:
			_dmg_pulse_accum = 0.0
			dmg_flash = maxf(dmg_flash, 0.58 if is_burning else 0.34)
			shake_impulse = maxf(shake_impulse, 0.38 if is_burning else 0.22)
		if health <= 0.0:
			if is_freezing:
				last_death_cause = "Hypothermia (Freezing Cold)"
				last_death_tip = "Campfires provide warmth during cold nights. Carry sticks to keep them lit."
			elif is_burning:
				last_death_cause = "Severe Burns"
				last_death_tip = "Avoid standing inside active flames or hot campfire embers."
			elif water <= 0.0:
				last_death_cause = "Severe Dehydration"
				last_death_tip = "Fill your bucket with fresh lake water before your thirst bar empties."
			elif food <= 0.0:
				last_death_cause = "Starvation"
				last_death_tip = "Harvest fruits from trees with the pole or roast them on the campfire."
			else:
				last_death_cause = "Critical Damage"
				last_death_tip = "Keep your vitals above 40% and watch out for wilderness hazards."
			is_dead = true
			return true
	else:
		_dmg_pulse_accum = 0.0
		if food >= 60.0 and water >= 60.0 and temperature >= 24.0 and temperature <= 82.0 and health < 100.0:
			health = minf(100.0, health + 1.6 * sdt)

	return false


func get_snapshot(can_drink_water: bool = false, is_swimming: bool = false, is_crouching: bool = false) -> Dictionary:
	var hint := status_banner_msg
	if hint.is_empty():
		if is_burning:
			hint = "Burning! Step back from fire"
		elif is_freezing:
			hint = "Freezing! Find a warm fire"
		elif temperature < 30.0:
			hint = "Cold — warm up by the house campfire"
		elif food < 18.0 and water < 18.0:
			hint = "Hungry & Thirsty"
		elif food < 18.0:
			hint = "Hungry"
		elif water < 18.0:
			hint = "Thirsty — find a lake"
		elif is_warm_by_fire and (temperature < 64.0 or is_sheltered):
			hint = "Cozy warmth by campfire"
		elif is_swimming:
			hint = "Swimming · Space to rise or hop onto shore"

	return {
		"health": health,
		"food": food,
		"water": water,
		"hunger": get_hunger(),
		"stamina": stamina,
		"temperature": temperature,
		"temp_label": get_temperature_label(),
		"is_exhausted": is_sprint_exhausted,
		"is_freezing": is_freezing,
		"is_burning": is_burning,
		"is_warm": is_warm_by_fire,
		"is_sheltered": is_sheltered,
		"can_drink_water": can_drink_water,
		"is_swimming": is_swimming,
		"is_crouching": is_crouching,
		"dmg_fx": dmg_flash,
		"freeze_fx": freeze_fx,
		"burn_fx": burn_fx,
		"hint": hint,
		"is_dead": is_dead,
		"last_death_cause": last_death_cause,
		"last_death_tip": last_death_tip,
	}
