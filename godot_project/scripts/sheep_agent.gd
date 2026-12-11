extends Node3D
class_name SheepAgent

signal caught_standing_up
signal stalker_strike(attacker: SheepAgent)
signal unseen_mimic_bleat

var sheep_id: int = 1
var is_changeling: bool = false
var is_injured: bool = false   # Red herring #1: harmless leg scrape & slight limp
var is_sick: bool = false      # Red herring #2: harmless winter cold & raspy bleat
var is_aloof: bool = false     # Red herring #3: picky older ewe that often ignores troughs!
var inspected_tonight: bool = false
var is_dead: bool = false

# Night 5 True Form chase / death
var is_chasing_player: bool = false
var is_dying_true_form: bool = false
var death_anim_time: float = 0.0
var death_thud_played: bool = false
var chase_time: float = 0.0

var home_pos: Vector3 = Vector3.ZERO
var home_rot_y: float = 0.0

# Wandering, Feeding & Bell response
var walk_target: Vector3 = Vector3.ZERO
var wait_timer: float = 1.5
var walk_speed: float = 0.85
var walk_phase: float = 0.0
var is_moving: bool = false
var smoothed_dir: Vector3 = Vector3.ZERO
var stuck_timer: float = 0.0
var stuck_check_pos: Vector3 = Vector3.ZERO

var feeding_target: Vector3 = Vector3.ZERO
var feeding_timer: float = 0.0
var is_eating_now: bool = false
var bell_react_timer: float = 0.0
var bell_stare_pos: Vector3 = Vector3.ZERO

# Models & Particles
var visual_root: Node3D
var normal_model: Node3D
var changeling_model: Node3D
var true_form_model: Node3D
var injury_patch: MeshInstance3D
var breath_particles: GPUParticles3D
var collider_body: StaticBody3D

var normal_legs: Array[Node3D] = []
var changeling_legs: Array[Node3D] = []

var bleat_timer: float = 4.0
var sway_phase: float = 0.0
var is_standing_upright: bool = false
var upright_blend: float = 0.0
var caught_cooldown: float = 0.0
var strike_cooldown: float = 0.0
var eye_shy_timer: float = 0.0
var breath_falter_timer: float = 0.0
var breath_inspect_accum: float = 0.0
var stalk_step_cd: float = 0.0
var current_night: int = 1
var audio_ref: AudioManager = null

# Shared preloaded scenes so Night 4 Skin-Swap is instant
static var _res_normal: PackedScene = null
static var _res_changeling: PackedScene = null
static var _res_true_form: PackedScene = null


func setup(id: int, changeling: bool, spawn_pos: Vector3, rot_y: float, audio: AudioManager) -> void:
	sheep_id = id
	is_changeling = changeling
	home_pos = spawn_pos
	home_rot_y = rot_y
	walk_target = spawn_pos
	audio_ref = audio
	position = spawn_pos
	rotation.y = rot_y
	sway_phase = randf() * TAU
	bleat_timer = randf_range(4.0, 11.0)
	wait_timer = randf_range(0.8, 3.4)
	walk_speed = randf_range(0.72, 1.04)

	if _res_normal == null:
		_res_normal = load("res://assets/models/sheep_normal.glb")
	if _res_changeling == null:
		_res_changeling = load("res://assets/models/sheep_changeling.glb")
	if _res_true_form == null:
		_res_true_form = load("res://assets/models/changeling_true.glb")

	visual_root = Node3D.new()
	add_child(visual_root)

	if _res_normal:
		normal_model = _res_normal.instantiate()
		_apply_psx_filter(normal_model)
		_collect_legs(normal_model, normal_legs)
		visual_root.add_child(normal_model)

	if _res_changeling:
		changeling_model = _res_changeling.instantiate()
		_apply_psx_filter(changeling_model)
		_collect_legs(changeling_model, changeling_legs)
		changeling_model.visible = false
		visual_root.add_child(changeling_model)

	if _res_true_form:
		true_form_model = _res_true_form.instantiate()
		_apply_psx_filter(true_form_model)
		true_form_model.visible = false
		visual_root.add_child(true_form_model)

	# Harmless Red Herring mud/scrape patch (only shown if is_injured)
	injury_patch = MeshInstance3D.new()
	var patch_mesh := BoxMesh.new()
	patch_mesh.size = Vector3(0.14, 0.18, 0.16)
	var patch_mat := StandardMaterial3D.new()
	patch_mat.albedo_color = Color(0.28, 0.08, 0.06)
	patch_mat.roughness = 0.95
	patch_mesh.material = patch_mat
	injury_patch.mesh = patch_mesh
	injury_patch.position = Vector3(-0.20, 0.42, -0.36)
	injury_patch.visible = false
	visual_root.add_child(injury_patch)

	# Cold winter breath vapor particles at snout (Real sheep breathe; Changeling does NOT!)
	_build_breath_particles()

	# Interaction + rifle hit collider
	collider_body = StaticBody3D.new()
	collider_body.set_meta("interact_type", "sheep")
	collider_body.set_meta("sheep_ref", self)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.92, 1.25, 1.48)
	shape.shape = box
	shape.position = Vector3(0.0, 0.62, -0.10)
	collider_body.add_child(shape)
	add_child(collider_body)

	_sync_model_visibility()


func _build_breath_particles() -> void:
	breath_particles = GPUParticles3D.new()
	breath_particles.position = Vector3(0.0, 0.88, -1.08)
	breath_particles.amount = 8
	breath_particles.lifetime = 1.35
	breath_particles.explosiveness = 0.65
	breath_particles.visibility_aabb = AABB(Vector3(-1.5, -1.0, -2.0), Vector3(3.0, 2.5, 3.0))

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 0.28, -1.0)
	pm.spread = 20.0
	pm.initial_velocity_min = 0.22
	pm.initial_velocity_max = 0.42
	pm.gravity = Vector3(0.0, 0.16, 0.0)
	pm.scale_min = 0.55
	pm.scale_max = 1.15

	# Smooth alpha fade in -> billow -> dissipate completely (no abrupt popping!)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.68, 1.0])
	grad.colors = PackedColorArray([
		Color(0.84, 0.90, 0.96, 0.0),
		Color(0.86, 0.92, 0.98, 0.42),
		Color(0.84, 0.90, 0.96, 0.20),
		Color(0.82, 0.88, 0.95, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	pm.color_ramp = grad_tex
	breath_particles.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.16, 0.16)
	var smat := StandardMaterial3D.new()
	var puff_tex = load("res://assets/textures/breath_puff.png")
	if puff_tex:
		smat.albedo_texture = puff_tex
	smat.albedo_color = Color(0.90, 0.94, 0.98, 0.85)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smat.vertex_color_use_as_albedo = true
	smat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = smat
	breath_particles.draw_pass_1 = quad
	visual_root.add_child(breath_particles)


func set_red_herring(injured: bool, sick: bool, aloof: bool = false) -> void:
	is_injured = injured and not is_changeling
	is_sick = sick and not is_changeling
	is_aloof = aloof and not is_changeling
	if injury_patch:
		injury_patch.visible = is_injured


func set_changeling_state(flag: bool) -> void:
	is_changeling = flag
	if is_changeling:
		is_injured = false
		is_sick = false
		is_aloof = false
		if injury_patch:
			injury_patch.visible = false
	_sync_model_visibility()


func _sync_model_visibility() -> void:
	if is_dying_true_form or is_chasing_player:
		if normal_model:
			normal_model.visible = false
		if changeling_model:
			changeling_model.visible = false
		if true_form_model:
			true_form_model.visible = true
		if breath_particles:
			breath_particles.emitting = false
		return

	# Subtle Changeling round human pupils appear from Night 3 onward (harder early nights + Night 4 swap!)
	var show_ch := is_changeling and current_night >= 3
	if normal_model:
		normal_model.visible = not show_ch
	if changeling_model:
		changeling_model.visible = show_ch
	if true_form_model:
		true_form_model.visible = false
	if breath_particles:
		breath_particles.emitting = (not is_dead)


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


func _collect_legs(node: Node, out: Array[Node3D]) -> void:
	if node is Node3D and ("LegU" in node.name or "LegL" in node.name):
		out.append(node)
	for c in node.get_children():
		_collect_legs(c, out)


func configure_for_night(night: int, new_spawn: Vector3 = Vector3.INF) -> void:
	current_night = night
	inspected_tonight = false
	is_dead = false
	is_chasing_player = false
	is_dying_true_form = false
	death_anim_time = 0.0
	death_thud_played = false
	chase_time = 0.0
	is_standing_upright = false
	upright_blend = 0.0
	caught_cooldown = 0.0
	strike_cooldown = 0.0
	stalk_step_cd = 0.0
	eye_shy_timer = 0.0
	feeding_timer = 0.0
	is_eating_now = false
	bell_react_timer = 0.0
	wait_timer = randf_range(0.6, 2.8)
	smoothed_dir = Vector3.ZERO
	stuck_timer = 0.0

	if new_spawn != Vector3.INF:
		home_pos = new_spawn
	position = home_pos
	stuck_check_pos = position
	rotation.y = randf_range(-PI, PI)
	walk_target = _pick_barn_waypoint()

	if visual_root:
		visual_root.rotation = Vector3.ZERO
		visual_root.position = Vector3.ZERO
		visual_root.scale = Vector3.ONE
	_sync_model_visibility()


func notify_trough_filled(trough_pos: Vector3) -> void:
	if is_dead or is_chasing_player:
		return
	var d := global_position.distance_to(trough_pos)
	if is_changeling:
		# Changeling walks cautiously near or drifts away without eating
		if d < 5.5 and randf() < 0.70:
			walk_target = _pick_barn_waypoint(trough_pos, 5.5)
			wait_timer = 0.0
			feeding_timer = 0.0
		return
	if is_aloof and randf() < 0.65:
		return  # Red herring #3: grumpy real sheep often ignores freshly filled troughs!
	# Real sheep are drawn to freshly filled hay/water!
	if d < 12.5:
		feeding_target = trough_pos + Vector3(randf_range(-0.9, 0.9), 0.0, randf_range(-0.9, 0.9))
		feeding_target.x = clampf(feeding_target.x, -6.9, 6.9)
		feeding_target.z = clampf(feeding_target.z, -18.5, -3.1)
		feeding_timer = randf_range(12.0, 19.0)
		wait_timer = 0.0


func notify_bell_rung(bell_world_pos: Vector3) -> void:
	if is_dead or is_chasing_player:
		return
	bell_react_timer = 18.0 if current_night == 5 else 13.0
	bell_stare_pos = bell_world_pos
	feeding_timer = 0.0
	is_eating_now = false
	if is_changeling:
		# Stunned by the Black Bell: freezes still & stops faking breath!
		is_standing_upright = false
		walk_target = position
		breath_falter_timer = 16.0 if current_night == 5 else 7.0
	else:
		# Real sheep bleat & huddle loosely toward the warm central stove
		if randf() < 0.72:
			bleat_timer = randf_range(0.15, 1.4)
		var ang := randf() * TAU
		var rad := randf_range(2.2, 4.4)
		walk_target = Vector3(
			clampf(cos(ang) * rad, -6.5, 6.5),
			0.08,
			clampf(-10.5 + sin(ang) * rad, -17.8, -3.8)
		)
		wait_timer = 0.0


func retreat_after_strike() -> void:
	is_standing_upright = false
	upright_blend = 0.0
	strike_cooldown = 20.0
	# Slip back into one of the front/mid barn pens away from the Tack Room doorway
	var front_x := -5.2 if randf() < 0.5 else 5.2
	position = Vector3(front_x, 0.08, randf_range(-8.4, -5.2))
	walk_target = _pick_barn_waypoint()


func _pick_barn_waypoint(avoid_pos: Vector3 = Vector3(999, 0, 999), avoid_radius: float = 2.0) -> Vector3:
	# 4 pens + center aisle inside expanded 16m x 22m barn (X: -7.2..7.2, Z: -18.6..-3.0)
	for _attempt in range(18):
		var px: float = randf_range(-6.6, 6.6)
		var pz: float = randf_range(-18.4, -3.2)
		var cand := Vector3(px, 0.08, pz)
		# Keep clear of central stove at (0, -10.5)
		if Vector2(px, pz + 10.5).length() < 1.95:
			continue
		# Keep clear of rear hay mound (-1.6, -15.6) & hay stack (1.8, -16.2)
		if Vector2(px + 1.6, pz + 15.6).length() < 1.85:
			continue
		if Vector2(px - 1.8, pz + 16.2).length() < 1.65:
			continue
		# Keep clear of pen mid divider walls (Z ~ -10.5, |X| > 2.9)
		if absf(pz + 10.5) < 0.95 and absf(px) > 2.9:
			continue
		# Keep clear of aisle rail posts (|X| ~ 3.2)
		if absf(absf(px) - 3.2) < 0.75 and ((pz > -6.0 and pz < -2.6) or (pz > -17.2 and pz < -13.8)):
			continue
		if cand.distance_to(avoid_pos) < avoid_radius:
			continue
		return cand
	return home_pos


func _face_direction(dir: Vector3, delta: float, turn_speed: float = 3.2) -> void:
	if dir.length_squared() < 0.0001:
		return
	var target_yaw: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))


func _animate_walk_legs(active: bool, speed_mult: float = 1.0) -> void:
	var legs := changeling_legs if (is_changeling and current_night >= 3) else normal_legs
	for i in range(legs.size()):
		var leg: Node3D = legs[i]
		if active:
			var side_sign: float = 1.0 if (i % 2 == 0) else -1.0
			var limp: float = 0.45 if (is_injured and i == 0) else 1.0
			leg.rotation.x = sin(walk_phase * speed_mult) * 0.28 * side_sign * limp
		else:
			leg.rotation.x = lerpf(leg.rotation.x, 0.0, 0.15)


func update_ai(delta: float, player_pos: Vector3, player_forward: Vector3,
		changeling_pos: Vector3, all_sheep: Array[SheepAgent], lantern_on: bool,
		is_zooming: bool = false, player_busy: bool = false, stove_lit: bool = false) -> void:

	# --- TRUE FORM DEATH ANIMATION (Ending 1: Full-size corpse collapses flat to the floor!) ---
	if is_dying_true_form:
		death_anim_time += delta
		if visual_root:
			visual_root.scale = Vector3.ONE
			if death_anim_time < 0.72:
				var stag := clampf(death_anim_time / 0.25, 0.0, 1.0)
				visual_root.rotation.x = lerpf(0.0, deg_to_rad(11.0), stag) + sin(death_anim_time * 30.0) * 0.10
				visual_root.rotation.z = sin(death_anim_time * 34.0) * 0.13
			elif death_anim_time < 1.80:
				var t: float = clampf((death_anim_time - 0.72) / 1.08, 0.0, 1.0)
				var fall: float = t * t
				visual_root.rotation.x = lerpf(deg_to_rad(11.0), deg_to_rad(-87.0), fall)
				visual_root.rotation.z = lerpf(0.0, deg_to_rad(14.0), t)
				visual_root.position.y = lerpf(0.0, 0.20, fall)
			else:
				if not death_thud_played:
					death_thud_played = true
					if audio_ref:
						audio_ref.play_3d("door_slam", global_position, -2.0, 0.56)
				var post := death_anim_time - 1.80
				var bounce := sin(post * 18.0) * exp(-post * 10.0) * 0.035 if post < 0.45 else 0.0
				visual_root.rotation.x = deg_to_rad(-87.0) + bounce
				visual_root.rotation.z = deg_to_rad(14.0)
				visual_root.position.y = 0.20 + absf(bounce) * 0.6
		return

	# --- TRUE FORM CHASE ACROSS BARN & SNOWY YARD (Ending 2 / Ending 4) ---
	if is_chasing_player:
		chase_time += delta
		var target_p := player_pos
		# Funnel cleanly out of barn doorway (0, -2.0) if monster is inside & player fled outside!
		if position.z < -2.3 and player_pos.z > -1.2 and absf(position.x) > 1.3:
			target_p = Vector3(0.0, 0.08, -1.6)
		var to_p: Vector3 = target_p - global_position
		to_p.y = 0.0
		var dist: float = to_p.length()
		if dist > 0.05:
			var dir: Vector3 = to_p / dist
			_face_direction(dir, delta, 11.0)
			# Slightly faster than sprint (4.75 vs 4.55) so player CAN barely reach Cabin if they react fast!
			var chase_speed: float = 4.78
			position.x = clampf(position.x + dir.x * chase_speed * delta, -18.2, 18.2)
			position.z = clampf(position.z + dir.z * chase_speed * delta, -23.0, 20.5)
		if visual_root:
			visual_root.position.y = absf(sin(chase_time * 14.5)) * 0.15
			visual_root.rotation.z = sin(chase_time * 14.5) * 0.10
			visual_root.rotation.x = deg_to_rad(-11.0)
		return

	if is_dead:
		return

	if caught_cooldown > 0.0:
		caught_cooldown -= delta
	if strike_cooldown > 0.0:
		strike_cooldown -= delta
	if bell_react_timer > 0.0:
		bell_react_timer -= delta

	sway_phase += delta * (3.2 if is_sick else (2.1 if is_changeling else 1.5))
	is_moving = false
	is_eating_now = false

	var in_barn: bool = player_pos.z < -2.2 and player_pos.z > -23.8 and absf(player_pos.x) < 7.8
	var player_in_tack: bool = player_pos.z < -19.55
	var in_doorway_corridor: bool = absf(player_pos.x) <= 1.05 and absf(global_position.x) <= 1.05
	var through_tack_wall: bool = player_in_tack and (not in_doorway_corridor)
	var to_me: Vector3 = (global_position - player_pos).normalized()
	var looking_at_me: bool = (not through_tack_wall) and player_forward.dot(to_me) > 0.34
	var dist_player: float = global_position.distance_to(player_pos)

	# --- DECEPTIVE COLD BREATH SYSTEM (No longer a 2-second instant giveaway!) ---
	if breath_falter_timer > 0.0:
		breath_falter_timer -= delta
	if is_changeling:
		if is_zooming and lantern_on and looking_at_me and dist_player < 3.6:
			breath_inspect_accum += delta
			if breath_inspect_accum > 1.35:
				# Under sustained zoomed lantern scrutiny, it forgets to fake breath!
				breath_falter_timer = 4.2
				breath_inspect_accum = 0.0
		else:
			breath_inspect_accum = maxf(0.0, breath_inspect_accum - delta * 0.8)
		if breath_particles:
			# Fakes cold breath normally! Only stops when faltering, upright, or stunned by Bell
			breath_particles.emitting = (breath_falter_timer <= 0.0) and (upright_blend < 0.2) and (not is_dead)
	else:
		# Real sheep standing right near the warm lit stove also stop showing frost vapor!
		var near_warm_stove := stove_lit and Vector2(position.x, position.z + 10.5).length() < 3.1
		if breath_particles:
			breath_particles.emitting = (not near_warm_stove) and (not is_dead)

	# --- BLACK BELL REACTION (Key Deduction Signal!) ---
	if bell_react_timer > 0.0 and is_changeling:
		# Changeling freezes dead still and stares silently toward the bell / player!
		var stare_target := player_pos if in_barn else Vector3(0.0, 0.08, -2.0)
		var look_d: Vector3 = stare_target - global_position
		look_d.y = 0.0
		_face_direction(look_d, delta, 2.4)
		_animate_walk_legs(false)
		if visual_root:
			visual_root.position.y = lerpf(visual_root.position.y, 0.0, delta * 8.0)
			visual_root.rotation.x = lerpf(visual_root.rotation.x, 0.0, delta * 6.0)
			visual_root.rotation.z = 0.0
		return

	# --- CHANGELING STALKING THREAT (Night 5 dark-barn predator; Night 4 uses Locked-Barn Escape on exit!) ---
	if is_changeling and current_night >= 5:
		var can_stalk: bool = in_barn and (not looking_at_me or not lantern_on) and strike_cooldown <= 0.0
		if can_stalk and (through_tack_wall or dist_player > 1.75):
			is_standing_upright = true
			# Never hug or strike through the solid Z = -19.5 Tack Room partition wall: funnel to doorway!
			var stalk_target: Vector3 = Vector3(clampf(player_pos.x, -0.65, 0.65), 0.08, -18.65) if player_in_tack else player_pos
			var creep: Vector3 = stalk_target - global_position
			creep.y = 0.0
			var stop_dist: float = 0.30 if player_in_tack else 1.50
			if creep.length() > stop_dist:
				var cdir: Vector3 = creep.normalized()
				_face_direction(cdir, delta, 4.0)
				# Moves slightly faster when player is distracted holding E!
				var base_spd: float = 1.65 if current_night == 4 else 1.85
				if player_busy:
					base_spd *= 1.32
				var next_pos: Vector3 = position + cdir * base_spd * delta
				if Vector2(next_pos.x, next_pos.z + 10.5).length() > 1.55:
					position.x = clampf(next_pos.x, -7.1, 7.1)
					position.z = clampf(next_pos.z, -18.65, -2.8)
				is_moving = true
				stalk_step_cd -= delta
				if upright_blend > 0.25 and stalk_step_cd <= 0.0:
					stalk_step_cd = 0.44 if player_busy else 0.54
					if audio_ref:
						audio_ref.play_3d("step_wood", global_position + Vector3(0.0, 0.2, 0.0), -6.5, randf_range(0.68, 0.80))
			else:
				var look_p: Vector3 = player_pos - global_position
				look_p.y = 0.0
				_face_direction(look_p, delta, 4.0)
		elif can_stalk and (not through_tack_wall) and dist_player <= 1.85 and upright_blend > 0.45:
			# Close enough behind player with clear sightline -> STRIKE!
			strike_cooldown = 20.0
			stalker_strike.emit(self)
			return
		elif looking_at_me and lantern_on:
			if upright_blend > 0.38 and caught_cooldown <= 0.0 and dist_player < 11.5:
				caught_cooldown = 9.0
				caught_standing_up.emit()
			is_standing_upright = false
		if not in_barn:
			is_standing_upright = false

		var target_blend: float = 1.0 if is_standing_upright else 0.0
		var blend_speed: float = 2.2 if is_standing_upright else 14.0
		upright_blend = move_toward(upright_blend, target_blend, delta * blend_speed)
		if visual_root:
			visual_root.rotation.x = lerpf(0.0, deg_to_rad(-56.0), upright_blend)
			visual_root.position.y = lerpf(0.0, 0.46, upright_blend)

		if not is_standing_upright and upright_blend < 0.05:
			_do_wander_step(delta, changeling_pos, all_sheep, false, player_pos, lantern_on, is_zooming)
	else:
		# Subtle avoidance: real sheep only drift gently away if Changeling gets VERY close (< 1.55m)!
		var avoid_ch: bool = (not is_changeling and current_night >= 2)
		_do_wander_step(delta, changeling_pos, all_sheep, avoid_ch, player_pos, lantern_on, is_zooming)

	# --- WALK / EAT / SHIVER VISUAL ANIMATION ---
	if is_moving and upright_blend < 0.1:
		walk_phase += delta * (8.5 if is_injured else 10.2)
		if visual_root:
			visual_root.position.y = absf(sin(walk_phase)) * (0.075 if is_injured else 0.05)
			visual_root.rotation.z = sin(walk_phase) * (0.08 if is_injured else 0.04)
			visual_root.rotation.x = lerpf(visual_root.rotation.x, 0.0, delta * 6.0)
		_animate_walk_legs(true)
	elif is_eating_now and upright_blend < 0.1:
		# Real sheep dipping head into the hay/water trough!
		if visual_root:
			visual_root.rotation.x = lerpf(visual_root.rotation.x, deg_to_rad(24.0) + sin(sway_phase * 2.5) * 0.07, delta * 5.0)
			visual_root.position.y = lerpf(visual_root.position.y, -0.04, delta * 5.0)
			visual_root.rotation.z = sin(sway_phase) * 0.02
		_animate_walk_legs(false)
	elif upright_blend < 0.1:
		if visual_root:
			visual_root.position.y = lerpf(visual_root.position.y, 0.0, delta * 8.0)
			visual_root.rotation.x = lerpf(visual_root.rotation.x, 0.0, delta * 6.0)
			var shiver := 0.045 if is_sick else 0.018
			visual_root.rotation.z = sin(sway_phase * (2.6 if is_sick else 1.0)) * shiver
		_animate_walk_legs(false)

	# --- AMBIENT 3D BLEATS (Changeling only mimics when UNSEEN or far!) ---
	bleat_timer -= delta
	if bleat_timer <= 0.0:
		bleat_timer = randf_range(6.5, 14.5)
		if dist_player < 17.0:
			play_bleat(looking_at_me and dist_player < 6.5)


func _do_wander_step(delta: float, changeling_pos: Vector3, all_sheep: Array[SheepAgent],
		avoid_changeling: bool, player_pos: Vector3, lantern_on: bool, is_zooming: bool) -> void:
	# If player shines zoomed lantern directly in Changeling's eyes, it tries to angle its head away & eventually retreats!
	if is_changeling and lantern_on and is_zooming and global_position.distance_to(player_pos) < 3.6:
		eye_shy_timer += delta
		var away_dir := (global_position - player_pos)
		away_dir.y = 0.0
		if away_dir.length_squared() > 0.01:
			_face_direction(away_dir.rotated(Vector3.UP, 0.45), delta, 1.9)
		if eye_shy_timer > 2.2:
			eye_shy_timer = 0.0
			walk_target = _pick_barn_waypoint(player_pos, 4.5)
			wait_timer = 0.0
	else:
		eye_shy_timer = maxf(0.0, eye_shy_timer - delta * 1.5)

	# Priority 1: Real sheep eating from freshly filled trough!
	if feeding_timer > 0.0 and not is_changeling:
		feeding_timer -= delta
		var to_feed := feeding_target - position
		to_feed.y = 0.0
		if to_feed.length() < 0.75:
			is_eating_now = true
			return
		walk_target = feeding_target

	# Subtle personal-space drift if Changeling gets right next to a normal sheep (< 1.55m)
	if avoid_changeling and global_position.distance_to(changeling_pos) < 1.55:
		walk_target = _pick_barn_waypoint(changeling_pos, 3.2)
		wait_timer = 0.0

	var to_target: Vector3 = walk_target - position
	to_target.y = 0.0
	if to_target.length() < 0.40:
		wait_timer -= delta
		if wait_timer <= 0.0:
			wait_timer = randf_range(2.6, 6.5)
			walk_target = _pick_barn_waypoint(changeling_pos if avoid_changeling else Vector3(999, 0, 999), 2.2)
		return

	var move_dir: Vector3 = to_target.normalized()

	# Smooth separation from other sheep + stove + hay stacks + pen partitions (no binary step-jitter!)
	var sep := Vector3.ZERO
	for other in all_sheep:
		if other == self or other.is_dead:
			continue
		var diff: Vector3 = position - other.position
		diff.y = 0.0
		var d: float = diff.length()
		if d > 0.01 and d < 1.35:
			sep += (diff / d) * ((1.35 - d) / 1.35) * 1.45

	# Stove obstacle at (0, -10.5)
	var stove_diff := Vector3(position.x, 0.0, position.z + 10.5)
	var sd: float = stove_diff.length()
	if sd > 0.01 and sd < 1.85:
		sep += (stove_diff / sd) * ((1.85 - sd) / 1.85) * 2.4

	# Rear Hay Mound (-1.6, -15.6) & Hay Stack (1.8, -16.2)
	var hm_diff := Vector3(position.x + 1.6, 0.0, position.z + 15.6)
	var hmd: float = hm_diff.length()
	if hmd > 0.01 and hmd < 1.85:
		sep += (hm_diff / hmd) * ((1.85 - hmd) / 1.85) * 2.2

	var hs_diff := Vector3(position.x - 1.8, 0.0, position.z + 16.2)
	var hsd: float = hs_diff.length()
	if hsd > 0.01 and hsd < 1.65:
		sep += (hs_diff / hsd) * ((1.65 - hsd) / 1.65) * 2.2

	# Pen mid divider walls (Z = -10.5, |X| > 3.0): smooth proportional push + slide toward center aisle (X=0)!
	var z_mid_dist: float = absf(position.z + 10.5)
	if absf(position.x) > 2.95 and z_mid_dist < 1.05:
		var strength: float = (1.05 - z_mid_dist) / 1.05
		var push_z: float = 1.0 if (position.z + 10.5) >= 0.0 else -1.0
		sep.z += push_z * strength * 2.6
		sep.x += (-signf(position.x)) * strength * 1.4  # slide cleanly toward aisle opening!

	# Aisle pen rails (|X| = 3.2, Z in [-5.6..-2.8] or [-16.9..-14.1]): smooth push + slide toward pen opening!
	var in_front_rail: bool = (position.z > -5.85 and position.z < -2.65)
	var in_back_rail: bool = (position.z > -17.15 and position.z < -13.85)
	if in_front_rail or in_back_rail:
		var x_rail_dist: float = absf(absf(position.x) - 3.2)
		if x_rail_dist < 0.85:
			var r_str: float = (0.85 - x_rail_dist) / 0.85
			var side: float = 1.0 if position.x >= 0.0 else -1.0
			var out_sign: float = 1.0 if absf(position.x) > 3.2 else -1.0
			sep.x += side * out_sign * r_str * 2.5
			# Slide toward the wide pen opening (Z=-7.5 for front rail, Z=-12.5 for back rail)
			sep.z += (-1.0 if in_front_rail else 1.0) * r_str * 1.2

	# Smooth outer barn wall cushion so sheep never grind against clamped boundaries
	if position.x < -6.35:
		sep.x += ((-6.35 - position.x) / 0.65) * 1.8
	elif position.x > 6.35:
		sep.x -= ((position.x - 6.35) / 0.65) * 1.8
	if position.z < -18.05:
		sep.z += ((-18.05 - position.z) / 0.65) * 1.8
	elif position.z > -3.65:
		sep.z -= ((position.z - (-3.65)) / 0.65) * 1.8

	var desired_dir: Vector3 = move_dir + sep
	desired_dir.y = 0.0
	if desired_dir.length_squared() < 0.001:
		desired_dir = move_dir
	else:
		desired_dir = desired_dir.normalized()

	# Smooth heading interpolation eliminates rapid 180-degree jitter!
	if smoothed_dir.length_squared() < 0.01:
		smoothed_dir = desired_dir
	else:
		smoothed_dir = smoothed_dir.lerp(desired_dir, clampf(delta * 4.5, 0.0, 1.0)).normalized()

	_face_direction(smoothed_dir, delta, 3.0)
	var spd: float = walk_speed * (0.76 if is_injured else 1.0)
	var prev_pos := position
	position.x = clampf(position.x + smoothed_dir.x * spd * delta, -6.95, 6.95)
	position.z = clampf(position.z + smoothed_dir.z * spd * delta, -18.65, -3.05)

	# Only animate walking if the sheep actually made real forward progress!
	var step_moved: float = Vector2(position.x - prev_pos.x, position.z - prev_pos.z).length()
	is_moving = step_moved > (spd * delta * 0.25)

	# Stuck detector: if a sheep doesn't move 0.22m in 1.1s, smoothly re-route via the open center aisle!
	stuck_timer += delta
	if stuck_timer >= 1.1:
		var net_dist: float = Vector2(position.x - stuck_check_pos.x, position.z - stuck_check_pos.z).length()
		stuck_check_pos = position
		stuck_timer = 0.0
		if net_dist < 0.22:
			feeding_timer = 0.0
			wait_timer = randf_range(0.8, 1.8)
			# Pick an easy open center-aisle waypoint so it walks smoothly out of any corner/pen
			walk_target = Vector3(randf_range(-2.1, 2.1), 0.08, randf_range(-13.2, -6.2))
			if Vector2(walk_target.x, walk_target.z + 10.5).length() < 1.95:
				walk_target = Vector3(1.8 if position.x >= 0.0 else -1.8, 0.08, -7.2)


func play_bleat(player_watching_close: bool = false) -> void:
	if not audio_ref:
		return
	# Changeling ONLY uses its eerie mimic voice when player isn't staring right at it!
	if is_changeling and current_night >= 2 and not player_watching_close and randf() < 0.72:
		audio_ref.play_3d("sheep_baa_mimic", global_position + Vector3(0, 0.8, 0), -2.0, randf_range(0.94, 1.04))
		unseen_mimic_bleat.emit()
	elif is_sick:
		# Red herring: lower, slightly raspy real sheep bleat
		audio_ref.play_3d("sheep_baa_normal", global_position + Vector3(0, 0.8, 0), -5.0, randf_range(0.80, 0.88))
	else:
		audio_ref.play_3d("sheep_baa_normal", global_position + Vector3(0, 0.8, 0), -5.0, randf_range(0.92, 1.12))


func get_inspect_observation(lantern_on: bool, is_zooming: bool) -> String:
	inspected_tonight = true
	play_bleat(true)

	# Never spoil the answer directly! Return atmospheric sensory clues & let player verify with eyes/breath/feeding/bell.
	if not lantern_on:
		return "Too dark to examine closely. Shine your lantern [F] and hold [RMB] to inspect its face."

	if is_injured:
		return "Frozen mud and a shallow scrape along its front leg. It flinches warmly when touched."
	if is_sick:
		return "Shivering hard with a raspy cough. Warm damp vapor rises from its nostrils."

	if not is_changeling:
		if is_zooming:
			return "You lean in close with the lantern. Study its pupils and watch its breath in the cold air."
		var normal_lines := [
			"Thick wool smelling of damp straw and smoke.",
			"It shifts uneasily toward the warmth of the stove.",
			"Warm fleece beneath the frost. Hold [RMB] to study its eyes closely.",
		]
		return normal_lines[randi() % normal_lines.size()]
	else:
		if is_zooming:
			return "It holds completely still under your lantern light... barely blinking. Watch its eyes and breath."
		var subtle_lines := [
			"The fleece feels strangely dry and cold under your palm...",
			"It doesn't flinch when you lean in. Hold [RMB] to study its eyes up close.",
			"Faint scent of wet pine needles and ash in the wool.",
		]
		return subtle_lines[randi() % subtle_lines.size()]


func trigger_true_form_death() -> void:
	is_dead = true
	is_dying_true_form = true
	death_anim_time = 0.0
	death_thud_played = false
	_sync_model_visibility()
	if visual_root:
		visual_root.rotation = Vector3.ZERO
		visual_root.position = Vector3.ZERO
		visual_root.scale = Vector3.ONE


func start_monster_chase() -> void:
	is_chasing_player = true
	chase_time = 0.0
	is_standing_upright = false
	upright_blend = 0.0
	_sync_model_visibility()
	if visual_root:
		visual_root.rotation = Vector3.ZERO
		visual_root.position = Vector3.ZERO


func trigger_innocent_death() -> void:
	is_dead = true
	if breath_particles:
		breath_particles.emitting = false
	if visual_root:
		visual_root.rotation.z = deg_to_rad(90.0)
		visual_root.position.y = 0.25
