extends Node
class_name MicroScaresManager

# ---------------------------------------------------------------------------
# Modular Psychological Horror Events, Night 3 Total Blackout,
# Cabin Door Knocks, Mimic Whispers & Lethal Jumpscare Death!
# ---------------------------------------------------------------------------

signal blackout_started
signal blackout_ended
signal jumpscare_killed(title: String, body: String)
signal night4_trap_slammed
signal night4_escape_retreated

var player: CharacterBody3D
var camera: Camera3D
var audio: AudioManager
var hud: GameHUD
var world_env: WorldEnvironment
var moon_light: DirectionalLight3D
var farm_lights: Array[OmniLight3D] = []
var lantern_spot: SpotLight3D
var lantern_omni: OmniLight3D

# Saved baseline lighting to cleanly restore after Blackout
var _base_ambient_energy: float = 0.34
var _base_moon_energy: float = 0.28
var _base_fog_density: float = 0.052
var _base_farm_energies: Array[float] = []

# Blackout & Lethal Stalker state
var blackout_active: bool = false
var blackout_triggered_tonight: bool = false
var blackout_completed_tonight: bool = false
var cabin_knock_done_tonight: bool = false
var whisper_cooldown: float = 12.0

# Night 4 Trapped Barn Escape state
var n4_escape_active: bool = false
var n4_escape_triggered: bool = false
var n4_door_pried: bool = false
var n4_escape_completed: bool = false
var n4_escape_timer: float = 0.0
var n4_emerge_delay: float = 0.0
var n4_next_warn_sec: int = 20

# Night 5 Total Blackout state
var night5_blackout_active: bool = false
var night5_bell_done: bool = false

var stalker_node: Node3D = null
var jumpscare_light: OmniLight3D = null
var stalker_active: bool = false
var stalker_retreat_timer: float = 0.0
var stalker_banish_progress: float = 0.0
var stalker_dark_grace: float = 0.0
var stalker_telegraph_cd: float = 0.0
var jumpscare_running: bool = false
var flicker_clock: float = 0.0

const WHISPERS := [
	"...seven... no, eight...",
	"...Bram... where did the boots go...",
	"...so cold... lend me your wool...",
	"...don't look behind you...",
	"...did you latch the door...?",
]


func setup(parent_root: Node3D, player_ref: CharacterBody3D, camera_ref: Camera3D,
		audio_mgr: AudioManager, hud_ref: GameHUD, env_ref: WorldEnvironment,
		moon_ref: DirectionalLight3D, lights_arr: Array[OmniLight3D],
		lan_spot: SpotLight3D, lan_omni: OmniLight3D) -> void:
	player = player_ref
	camera = camera_ref
	audio = audio_mgr
	hud = hud_ref
	world_env = env_ref
	moon_light = moon_ref
	farm_lights = lights_arr
	lantern_spot = lan_spot
	lantern_omni = lan_omni

	_base_ambient_energy = world_env.environment.ambient_light_energy
	_base_moon_energy = moon_light.light_energy if moon_light else 0.28
	_base_farm_energies.clear()
	for l in farm_lights:
		_base_farm_energies.append(l.light_energy)

	# Dedicated True-Form Stalker for Blackout Ambushes & Jumpscare
	var true_res = load("res://assets/models/changeling_true.glb")
	if true_res:
		stalker_node = true_res.instantiate()
		_apply_psx_filter(stalker_node)
		stalker_node.visible = false
		stalker_node.position = Vector3(0, -50, 0)
		parent_root.add_child(stalker_node)

	# Harsh cold-crimson strobe light attached to camera solely for Jumpscare frame!
	jumpscare_light = OmniLight3D.new()
	jumpscare_light.position = Vector3(0.0, 0.0, -0.35)
	jumpscare_light.light_color = Color(1.0, 0.35, 0.28)
	jumpscare_light.light_energy = 0.0
	jumpscare_light.omni_range = 4.5
	camera.add_child(jumpscare_light)


func _apply_psx_filter(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh: Mesh = node.mesh
		if mesh:
			for s in range(mesh.get_surface_count()):
				var mat = node.get_active_material(s)
				if mat is StandardMaterial3D:
					var dup: StandardMaterial3D = mat.duplicate()
					dup.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
					dup.vertex_color_use_as_albedo = true
					node.set_surface_override_material(s, dup)
	for c in node.get_children():
		_apply_psx_filter(c)


func reset_for_night(night: int) -> void:
	blackout_active = false
	blackout_triggered_tonight = false
	blackout_completed_tonight = false
	cabin_knock_done_tonight = false
	n4_escape_active = false
	n4_escape_triggered = false
	n4_door_pried = false
	n4_escape_completed = false
	n4_escape_timer = 0.0
	n4_emerge_delay = 0.0
	n4_next_warn_sec = 20
	night5_blackout_active = false
	night5_bell_done = false
	jumpscare_running = false
	stalker_active = false
	stalker_retreat_timer = 0.0
	stalker_banish_progress = 0.0
	stalker_dark_grace = 0.0
	stalker_telegraph_cd = 0.0
	whisper_cooldown = 10.0

	if jumpscare_light:
		jumpscare_light.light_energy = 0.0
	if stalker_node:
		stalker_node.visible = false
		stalker_node.position = Vector3(0, -50, 0)

	# Restore full lighting baseline for start of each night
	restore_farm_lights(1.0, night)


func _apply_pitch_blackout(ambient_e: float, moon_e: float, fog_d: float) -> void:
	if world_env and world_env.environment:
		world_env.environment.ambient_light_energy = ambient_e
		world_env.environment.fog_density = fog_d
	if moon_light:
		moon_light.light_energy = moon_e
	for l in farm_lights:
		l.light_energy = 0.0


func restore_farm_lights(mult: float, night: int) -> void:
	if world_env and world_env.environment:
		world_env.environment.ambient_light_energy = _base_ambient_energy * mult
		var is_bliz := (night == 5)
		world_env.environment.fog_density = 0.088 if is_bliz else (0.066 if night >= 3 else 0.052)
	if moon_light:
		moon_light.light_energy = _base_moon_energy * mult
	for i in range(farm_lights.size()):
		if i < _base_farm_energies.size():
			farm_lights[i].light_energy = _base_farm_energies[i] * mult


func start_blackout() -> void:
	if blackout_active:
		return
	blackout_active = true
	blackout_triggered_tonight = true
	stalker_active = true
	stalker_retreat_timer = 2.2
	stalker_banish_progress = 0.0
	stalker_dark_grace = 0.0
	stalker_telegraph_cd = 0.5

	_apply_pitch_blackout(0.016, 0.010, 0.088)

	audio.play_sfx("power_down", 1.0)
	audio.play_sfx("horror_sting", -2.0, 0.86)
	hud.show_subtitle("BLACKOUT!! EVERY LAMP JUST DIED — RELIGHT STOVE & FIND CLUES! KEEP LANTERN [F] ON & SHINE AT BREATHING BEHIND YOU!", 7.5)
	blackout_started.emit()


func is_n4_door_locked() -> bool:
	return n4_escape_active and not n4_door_pried


func start_night4_escape() -> void:
	if n4_escape_active or n4_escape_triggered:
		return
	n4_escape_active = true
	n4_escape_triggered = true
	n4_door_pried = false
	n4_escape_timer = 26.0
	n4_emerge_delay = 1.9
	n4_next_warn_sec = 20
	stalker_telegraph_cd = 0.7

	_apply_pitch_blackout(0.014, 0.008, 0.095)
	if stalker_node:
		stalker_node.position = Vector3(0.0, 0.05, -22.2)
		stalker_node.visible = true

	audio.play_sfx("door_slam", 1.5, 0.75)
	audio.play_sfx("power_down", 1.0, 0.92)
	audio.play_sfx("horror_sting", 0.0, 0.84)
	hud.show_subtitle("THE BARN DOORS SLAMMED SHUT & LIGHTS DIED!! HOLD [E] AT THE DOORS TO PRY THEM OPEN & RUN TO THE CABIN!", 7.0)
	night4_trap_slammed.emit()


func on_n4_door_pried() -> void:
	if not n4_escape_active or n4_door_pried:
		return
	n4_door_pried = true
	n4_escape_timer = maxf(n4_escape_timer, 12.5)
	n4_emerge_delay = maxf(n4_emerge_delay, 0.75)
	audio.play_sfx("door_creak", -1.0, 0.82)
	audio.play_sfx("door_slam", 0.5, 0.90)
	audio.play_sfx("horror_sting", -1.5, 1.08)
	hud.show_subtitle("DOORS PRIED OPEN! SPRINT [SHIFT] SOUTH TO THE CABIN BEFORE IT CATCHES YOU!", 5.5)


func _finish_night4_escape_retreat() -> void:
	n4_escape_active = false
	n4_escape_completed = true
	if stalker_node:
		stalker_node.visible = false
		stalker_node.position = Vector3(0, -50, 0)
	restore_farm_lights(0.65, 4)
	audio.play_sfx("monster_screech", -5.0, 0.85)
	audio.play_sfx("bell_toll", -6.0, 0.92)
	hud.show_subtitle("You made it inside the Cabin — the monster shrieked and retreated back into the pines!", 6.0)
	night4_escape_retreated.emit()


func start_night5_blackout() -> void:
	night5_blackout_active = true
	night5_bell_done = false
	_apply_pitch_blackout(0.018, 0.012, 0.088)


func on_night5_bell_rung() -> void:
	if not night5_blackout_active:
		return
	night5_bell_done = true
	# Keep ALL electric yard/cabin farm lamps dead, allow eerie cold moonlight to outline silhouettes!
	if world_env and world_env.environment:
		world_env.environment.ambient_light_energy = 0.14
	if moon_light:
		moon_light.light_energy = 0.24
	for l in farm_lights:
		l.light_energy = 0.0
	hud.show_subtitle("THE BLACK BELL TOLLED THROUGH THE BLACKOUT! Get into the Barn & inspect the flock before shooting!", 6.5)


func end_blackout(night: int) -> void:
	if not blackout_active:
		return
	blackout_active = false
	blackout_completed_tonight = true
	stalker_active = false
	if stalker_node:
		stalker_node.visible = false
		stalker_node.position = Vector3(0, -50, 0)
	# Partial dim eerie moonlight returns so player still feels dread walking back to Cabin
	restore_farm_lights(0.45, night)
	audio.play_sfx("bell_toll", -6.0, 0.88)
	hud.show_subtitle("The stove fire caught — faint moonlight breaks back through the pines. Bar the barn and get to your cabin!", 6.0)
	blackout_ended.emit()


func get_lantern_range_override(is_zooming: bool) -> float:
	if blackout_active:
		return 13.5 if is_zooming else 10.2
	if n4_escape_active:
		return 14.5 if is_zooming else 11.5
	if night5_blackout_active:
		return 18.5 if is_zooming else 14.5
	return 17.5


func get_lantern_energy_multiplier() -> float:
	if not blackout_active and not n4_escape_active:
		return 1.0
	# Nervous blackout flicker on player's storm lantern
	var f := 0.72 + 0.22 * sin(flicker_clock * 19.0)
	if sin(flicker_clock * 31.0) > 0.92:
		f *= 0.45
	return f


func tick(delta: float, night: int, is_playing: bool, player_pos: Vector3, player_fwd: Vector3,
		lantern_on: bool, stove_lit: bool, barn_locked: bool, found_tack_note: bool,
		clues_tonight: int, inspected_sheep: int, has_rifle_key: bool = false) -> float:
	# Returns extra camera shake delta to apply in main.gd
	flicker_clock += delta
	if not is_playing or jumpscare_running:
		return 0.0

	var extra_shake: float = 0.0

	# --- 1. NIGHT 3 TOTAL BLACKOUT TRIGGER & RESOLUTION ---
	if night == 3 and not blackout_triggered_tonight:
		# Trigger right when player grabs the Torn Page in Tack Room OR investigates inside the Barn!
		var trigger_now := found_tack_note or (player_pos.z < -7.5 and player_pos.z > -19.0 and inspected_sheep >= 1)
		if trigger_now:
			start_blackout()
			extra_shake = 0.32

	if blackout_active:
		# Check resolution: stove relit + at least 2 dark clues/examinations completed!
		var dark_progress := clues_tonight + (1 if found_tack_note else 0) + mini(inspected_sheep, 2)
		if stove_lit and dark_progress >= 3 and (barn_locked or player_pos.z > -18.5):
			end_blackout(night)
		else:
			extra_shake = maxf(extra_shake, _update_blackout_stalker(delta, player_pos, player_fwd, lantern_on, barn_locked))

	# --- 1B. NIGHT 4 TRAPPED BARN ESCAPE TRIGGER & CHASE ---
	if night == 4 and has_rifle_key and not n4_escape_triggered:
		if player_pos.z > -18.8 and player_pos.z < -2.6:
			start_night4_escape()
			extra_shake = maxf(extra_shake, 0.48)

	if n4_escape_active:
		extra_shake = maxf(extra_shake, _update_night4_escape(delta, player_pos, player_fwd, lantern_on))

	# --- 2. CABIN DOOR 3 KNOCKS (Night 3 & Night 4 outside cabin once barn done & not mid-chase) ---
	if (night == 3 or night == 4) and barn_locked and not n4_escape_active and not cabin_knock_done_tonight:
		if player_pos.z > 13.5 and player_pos.z < 19.0:
			cabin_knock_done_tonight = true
			audio.play_3d("door_knock", Vector3(0.0, 1.4, 19.2), 1.5, 0.92)
			extra_shake = maxf(extra_shake, 0.16)
			hud.show_subtitle("Three slow knocks echo from outside your cabin door... Didn't you just bar all 8 sheep inside the barn?", 6.5)

	# --- 3. STOLEN-VOICE WHISPER COUNTDOWN ---
	if whisper_cooldown > 0.0:
		whisper_cooldown -= delta

	return extra_shake


func maybe_play_unseen_whisper(night: int) -> void:
	if night < 2 or whisper_cooldown > 0.0 or jumpscare_running or blackout_active or n4_escape_active:
		return
	if randf() < 0.38:
		whisper_cooldown = 18.0
		hud.show_subtitle(WHISPERS[randi() % WHISPERS.size()], 2.4)


func _walls_block_between(pos_a: Vector3, pos_b: Vector3, barn_locked: bool) -> bool:
	# Back Tack Room solid partition wall at Z = -19.5 (doorway open at |x| <= 0.72)
	if (pos_a.z < -19.5) != (pos_b.z < -19.5):
		var dz: float = pos_b.z - pos_a.z
		if absf(dz) > 0.001:
			var t: float = clampf((-19.5 - pos_a.z) / dz, 0.0, 1.0)
			var cross_x: float = lerpf(pos_a.x, pos_b.x, t)
			if absf(cross_x) > 0.72 or (absf(pos_a.x) > 1.35 and absf(pos_b.x) > 0.25):
				return true
	# Barn Front Wall / Doors at Z = -2.0 (solid if barn_locked or |x| > 1.25)
	if (pos_a.z < -2.0) != (pos_b.z < -2.0):
		if barn_locked:
			return true
		var dz2: float = pos_b.z - pos_a.z
		if absf(dz2) > 0.001:
			var t2: float = clampf((-2.0 - pos_a.z) / dz2, 0.0, 1.0)
			var cross_x2: float = lerpf(pos_a.x, pos_b.x, t2)
			if absf(cross_x2) > 1.25:
				return true
	return false


func _update_blackout_stalker(delta: float, player_pos: Vector3, player_fwd: Vector3, lantern_on: bool, barn_locked: bool = false) -> float:
	if stalker_node == null:
		return 0.0

	if stalker_retreat_timer > 0.0:
		stalker_retreat_timer -= delta
		stalker_node.visible = false
		if stalker_retreat_timer <= 0.0:
			_spawn_stalker_in_shadow(player_pos, player_fwd)
		return 0.0

	if not stalker_node.visible:
		_spawn_stalker_in_shadow(player_pos, player_fwd)
		return 0.0

	var spos: Vector3 = stalker_node.global_position
	var to_stalker: Vector3 = spos - player_pos
	to_stalker.y = 0.0
	var dist := to_stalker.length()
	var dir_to_stalker := to_stalker / maxf(dist, 0.01)
	var look_dot := Vector2(player_fwd.x, player_fwd.z).normalized().dot(Vector2(dir_to_stalker.x, dir_to_stalker.z))
	var wall_blocked := _walls_block_between(player_pos, spos, barn_locked)

	# Note: changeling_true.glb forward is -Z in Godot -> atan2(-dx, -dz)
	stalker_node.rotation.y = atan2(-(player_pos.x - spos.x), -(player_pos.z - spos.z))

	# Counterplay: Shine active lantern directly onto it inside the bright beam hotspot (< 4.8m) so you clearly see it!
	var shining_at_it := not wall_blocked and lantern_on and look_dot > 0.78 and dist < 4.8
	if shining_at_it:
		stalker_banish_progress += delta
		# Shudder right in the lantern beam so player clearly sees the tall horned silhouette!
		stalker_node.position.x += randf_range(-0.045, 0.045)
		stalker_node.position.y = 0.05 + randf_range(0.0, 0.05)
		if stalker_banish_progress >= 0.55:
			stalker_banish_progress = 0.0
			stalker_retreat_timer = randf_range(5.5, 7.5)
			stalker_node.visible = false
			stalker_node.position = Vector3(0, -50, 0)
			audio.play_sfx("horror_sting", -6.0, 1.18)
			hud.show_subtitle("Your lantern caught it in the dark — it shrieked and recoiled into the shadows!", 3.5)
			return 0.14
		return 0.06
	else:
		stalker_banish_progress = maxf(0.0, stalker_banish_progress - delta * 1.5)

	# Funnel cleanly through doorways around Z = -19.5 (Tack Room) & Z = -2.0 (Barn doors)
	var nav_target: Vector3 = player_pos
	if (spos.z < -19.5) != (player_pos.z < -19.5):
		nav_target = Vector3(0.0, 0.05, -20.3 if spos.z >= -19.5 else -18.7)
	elif (spos.z < -2.0) != (player_pos.z < -2.0) and (wall_blocked or absf(spos.x) > 0.95):
		nav_target = Vector3(0.0, 0.05, -1.5 if spos.z < -2.0 else -2.5)

	# Stride swiftly down the aisle or behind walls; creep cautiously inside visible range
	var creep_spd := 2.95 if not lantern_on else (2.85 if (wall_blocked or dist > 6.5) else (1.55 if look_dot > 0.45 else 2.15))
	var to_nav: Vector3 = nav_target - spos
	to_nav.y = 0.0
	var nav_dist := to_nav.length()
	if nav_dist > 0.05:
		var move_dir := to_nav / nav_dist
		var next_x := clampf(stalker_node.position.x + move_dir.x * creep_spd * delta, -17.8, 17.8)
		var next_z := clampf(stalker_node.position.z + move_dir.z * creep_spd * delta, -23.2, 23.0)
		# Prevent walking straight through solid Z = -19.5 Tack Room partition wall
		if ((stalker_node.position.z >= -19.5 and next_z < -19.5) or (stalker_node.position.z < -19.5 and next_z >= -19.5)) and absf(next_x) > 0.80:
			next_z = -19.35 if stalker_node.position.z >= -19.5 else -19.65
		# Prevent walking straight through Barn Front Wall (or closed Barn doors) at Z = -2.0
		if ((stalker_node.position.z >= -2.0 and next_z < -2.0) or (stalker_node.position.z < -2.0 and next_z >= -2.0)) and (barn_locked or absf(next_x) > 1.15):
			next_z = -1.85 if stalker_node.position.z >= -2.0 else -2.15
		stalker_node.position.x = next_x
		stalker_node.position.z = next_z
	stalker_node.position.y = 0.05 + absf(sin(flicker_clock * 9.0)) * 0.06

	# Telegraph breathing / steps as it closes in
	stalker_telegraph_cd -= delta
	if dist < 11.5 and stalker_telegraph_cd <= 0.0:
		stalker_telegraph_cd = clampf(dist * 0.28, 1.15, 2.8)
		audio.play_3d("stalker_breath", stalker_node.global_position + Vector3(0, 1.5, 0), -1.5, randf_range(0.92, 1.06))
		if dist < 6.8:
			hud.show_subtitle("Something is breathing right behind you in the dark! Turn and shine your lantern [F]!", 2.5)

	# Check lethal ambush conditions (NEVER kill through solid walls!)
	if not wall_blocked and not lantern_on and dist < 3.2:
		stalker_dark_grace += delta
		if stalker_dark_grace > 1.25:
			_trigger_jumpscare_death()
			return 0.85
	else:
		stalker_dark_grace = maxf(0.0, stalker_dark_grace - delta)

	if not wall_blocked and dist < 1.65:
		_trigger_jumpscare_death()
		return 0.85

	return clampf((7.5 - dist) * 0.025, 0.0, 0.18)


func _spawn_stalker_in_shadow(player_pos: Vector3, player_fwd: Vector3) -> void:
	if stalker_node == null:
		return
	var sx := 0.0
	var sz := -10.5
	if player_pos.z < -18.2:
		# Player is inside (or entering) the small Back Tack Room -> spawn right down the central Barn aisle so it steps visibly into doorway!
		sx = randf_range(-1.8, 1.8)
		sz = clampf(player_pos.z + randf_range(8.0, 10.5), -16.2, -9.0)
	elif player_pos.z < -2.0:
		# Inside main Barn (never clamp into tiny Tack Room Z < -18.5!)
		var back_dir := Vector2(-player_fwd.x, -player_fwd.z).normalized()
		if back_dir.length_squared() < 0.01:
			back_dir = Vector2(0, 1)
		var ang := randf_range(-0.55, 0.55)
		var rot_dir := Vector2(
			back_dir.x * cos(ang) - back_dir.y * sin(ang),
			back_dir.x * sin(ang) + back_dir.y * cos(ang)
		)
		var dist := randf_range(10.0, 13.0)
		sx = clampf(player_pos.x + rot_dir.x * dist, -6.8, 6.8)
		sz = clampf(player_pos.z + rot_dir.y * dist, -18.2, -3.4)
		# If clamping near a Barn wall pulled spawn < 8.0m away, push it to the opposite open end of Barn!
		if Vector2(sx - player_pos.x, sz - player_pos.z).length() < 8.0:
			sz = -4.2 if player_pos.z < -11.0 else -17.5
			sx = clampf(-player_pos.x * 0.6, -5.5, 5.5)
	else:
		# Outdoors in yard
		var back_dir_y := Vector2(-player_fwd.x, -player_fwd.z).normalized()
		if back_dir_y.length_squared() < 0.01:
			back_dir_y = Vector2(0, 1)
		var ang_y := randf_range(-0.65, 0.65)
		var rot_y := Vector2(
			back_dir_y.x * cos(ang_y) - back_dir_y.y * sin(ang_y),
			back_dir_y.x * sin(ang_y) + back_dir_y.y * cos(ang_y)
		)
		var dist_y := randf_range(10.5, 13.5)
		sx = clampf(player_pos.x + rot_y.x * dist_y, -16.5, 16.5)
		sz = clampf(player_pos.z + rot_y.y * dist_y, -1.0, 17.5)
		if Vector2(sx - player_pos.x, sz - player_pos.z).length() < 8.5:
			sx = clampf(player_pos.x + (11.0 if player_pos.x < 0.0 else -11.0), -16.0, 16.0)
			sz = clampf(player_pos.z + (-10.0 if player_pos.z > 8.5 else 10.0), 0.0, 17.0)

	stalker_node.position = Vector3(sx, 0.05, sz)
	stalker_node.visible = true
	stalker_telegraph_cd = 0.15


func _update_night4_escape(delta: float, player_pos: Vector3, player_fwd: Vector3, lantern_on: bool) -> float:
	if not n4_escape_active:
		return 0.0

	# Safe! Reached inside Shepherd's Cabin after forcing Barn doors -> creature retreats!
	if n4_door_pried and player_pos.z >= 19.0 and absf(player_pos.x) < 2.8:
		_finish_night4_escape_retreat()
		return 0.12

	n4_escape_timer -= delta
	if n4_escape_timer <= 0.0:
		_trigger_jumpscare_death(
			"TRAPPED IN THE NIGHT",
			"You ran out of time before reaching safety behind the Cabin threshold.\nIn the pitch black, tall antlers blocked out what little starlight remained.\n\nHold [E] at the shut Barn doors to pry them open immediately and sprint [SHIFT] straight back to the Cabin!"
		)
		return 0.85

	if n4_escape_timer <= float(n4_next_warn_sec):
		var prompt_msg := "HURRY! RUN TO THE CABIN NOW (%ds)!" % maxi(1, int(ceil(n4_escape_timer))) if n4_door_pried else "PRY OPEN BARN DOORS [E] & RUN (%ds)!" % maxi(1, int(ceil(n4_escape_timer)))
		hud.show_subtitle(prompt_msg, 2.2)
		n4_next_warn_sec -= 6

	if stalker_node == null:
		return 0.05

	if n4_emerge_delay > 0.0:
		n4_emerge_delay -= delta
		return 0.08

	# Funnel out of Tack Room doorway (0, -19.2) or Barn doorway (0, -2.0) when chasing player!
	var target_p := player_pos
	if stalker_node.position.z < -19.5 and player_pos.z > -19.0 and absf(stalker_node.position.x) > 0.85:
		target_p = Vector3(0.0, 0.05, -18.8)
	elif stalker_node.position.z < -2.3 and player_pos.z > -1.4 and absf(stalker_node.position.x) > 1.2:
		target_p = Vector3(0.0, 0.05, -1.6)

	var to_target: Vector3 = target_p - stalker_node.global_position
	to_target.y = 0.0
	var move_dist := to_target.length()
	var player_dist: float = Vector2(player_pos.x - stalker_node.global_position.x, player_pos.z - stalker_node.global_position.z).length()
	var dir_to_player := (Vector3(player_pos.x - stalker_node.global_position.x, 0.0, player_pos.z - stalker_node.global_position.z)).normalized()
	var look_dot := Vector2(player_fwd.x, player_fwd.z).normalized().dot(Vector2(-dir_to_player.x, -dir_to_player.z))

	stalker_node.rotation.y = atan2(-dir_to_player.x, -dir_to_player.z)

	var spd := 3.62 if n4_door_pried else 2.15
	if not n4_door_pried and lantern_on and look_dot > 0.62 and player_dist < 8.5:
		spd = 0.85  # Direct lantern beam briefly slows it inside Barn so you can pry the doors!
	if move_dist > 0.05:
		var mdir := to_target / move_dist
		var max_z := 18.2 if n4_door_pried else -2.6
		stalker_node.position.x = clampf(stalker_node.position.x + mdir.x * spd * delta, -17.5, 17.5)
		stalker_node.position.z = clampf(stalker_node.position.z + mdir.z * spd * delta, -23.0, max_z)
		stalker_node.position.y = 0.05 + absf(sin(flicker_clock * 13.0)) * 0.10

	stalker_telegraph_cd -= delta
	if stalker_telegraph_cd <= 0.0:
		stalker_telegraph_cd = 1.05 if n4_door_pried else 1.45
		audio.play_3d("step_wood" if player_pos.z < -2.0 else "step_snow", stalker_node.global_position, -3.5, 0.72)
		if player_dist < 7.5:
			audio.play_3d("stalker_breath", stalker_node.global_position + Vector3(0, 1.5, 0), -2.0, randf_range(0.90, 1.05))

	if player_dist < 1.65:
		_trigger_jumpscare_death(
			"DRAGGED BACK INTO THE BARN",
			"It closed the distance before you made it back across the snowy yard.\nKeep moving — pry open the Barn doors with [E] (your lantern slows it briefly), then sprint [SHIFT] straight for your Cabin!"
		)
		return 0.85

	return clampf((8.5 - player_dist) * 0.032, 0.03, 0.28)


func _trigger_jumpscare_death(custom_title: String = "", custom_body: String = "") -> void:
	if jumpscare_running:
		return
	jumpscare_running = true
	blackout_active = false
	n4_escape_active = false
	stalker_active = false

	# Snap Skinwalker 0.85m straight into the player's face & light up its fangs/eyes!
	var fwd := -camera.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0, 0, -1)
	fwd = fwd.normalized()

	var face_pos: Vector3
	if stalker_node:
		stalker_node.visible = true
		stalker_node.position = Vector3(player.global_position.x + fwd.x * 0.92, 0.05, player.global_position.z + fwd.z * 0.92)
		stalker_node.rotation.y = atan2(-(player.global_position.x - stalker_node.position.x), -(player.global_position.z - stalker_node.position.z))
		face_pos = stalker_node.position + Vector3(0.0, 2.28, 0.0)
	else:
		face_pos = camera.global_position + fwd * 0.9

	camera.fov = 50.0
	camera.look_at(face_pos, Vector3.UP)
	if jumpscare_light:
		jumpscare_light.light_energy = 7.5
	hud.trigger_blood_flash(0.95)
	audio.play_sfx("monster_screech", 3.0, 1.15)
	audio.play_sfx("horror_sting", 1.5, 0.82)

	var out_title := custom_title if custom_title != "" else "TAKEN IN THE DARK"
	var out_body := custom_body if custom_body != "" else "The valley lamps failed, and you let the shadow close in behind your back.\nBefore you could swing the lantern around, tall antlered arms dragged you down into the pitch black.\n\nKeep your lantern lit [F] during the blackout, and turn to shine the beam if you hear breathing behind you!"
	jumpscare_killed.emit(out_title, out_body)
