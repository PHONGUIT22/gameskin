extends Node3D

# ---------------------------------------------------------------------------
# WINTER FOLD (THE BLACK BELL) — Redesigned Main Game Controller
# Expanded 38m x 56m Valley, 4-Pen Barn + Tack Room, 4-Test Deduction,
# Skin-Swap Twist, Hold-to-Interact, Carry System, Lantern Oil, 5 Linked Nights
# ---------------------------------------------------------------------------

enum GameState { TITLE, PLAYING, JOURNAL, TRANSITION, CHASE, ENDING }
enum CarryItem { NONE, FIREWOOD, HAY, WATER_BUCKET, PLANKS }

var state: GameState = GameState.TITLE
var current_night: int = 1
var changeling_index: int = 0
var original_changeling_index: int = 0

# Cross-night persistent story flags
var fence_repaired: bool = false
var found_tack_note: bool = false
var found_hollow_fleece: bool = false
var has_rifle_key: bool = false
var rifle_case_unlocked: bool = false
var has_rifle: bool = false
var rifle_fired: bool = false
var skin_swapped_done: bool = false

# Per-night flags
var read_journal_tonight: bool = false
var inspected_west_fence: bool = false
var stove_lit: bool = false
var hay_filled: Dictionary = {}
var water_filled: bool = false
var window_latched: bool = true
var tack_door_open: bool = false
var bell_rung_tonight: bool = false
var barn_locked: bool = false
var cabin_barricaded: bool = false
var night_hook_triggered: bool = false
var stalker_strikes_tonight: int = 0
var in_prologue: bool = false

# Carry & Survival state
var carried_item: CarryItem = CarryItem.NONE
var lantern_on: bool = true
var lantern_oil: float = 100.0
var lantern_disabled_timer: float = 0.0
var is_zooming: bool = false

# Hold-to-Interact state
var is_holding_interact: bool = false
var hold_target: Object = null
var hold_elapsed: float = 0.0
var hold_duration: float = 0.0
var hold_sfx_cooldown: float = 0.0

# Core nodes
var audio: AudioManager
var hud: GameHUD
var world_env: WorldEnvironment
var player: CharacterBody3D
var camera: Camera3D
var raycast: RayCast3D
var lantern_spot: SpotLight3D
var lantern_omni: OmniLight3D
var lantern_viewmodel: Node3D
var rifle_viewmodel: Node3D
var muzzle_light: OmniLight3D
var stove_light: OmniLight3D
var stove_fill_light: OmniLight3D
var tack_draft_light: OmniLight3D
var snow_particles: GPUParticles3D
var sheep_list: Array[SheepAgent] = []

# Modular subsystems (Lore Props, Blackout/Jumpscares, ESC Settings, Chronicle Diary)
var lore_props: LorePropsManager
var micro_scares: MicroScaresManager
var settings_menu: SettingsMenu
var chronicle_book: ChronicleBook
var moon_light: DirectionalLight3D
var farm_lights: Array[OmniLight3D] = []
var map_root_node: Node3D = null

# Dynamic map props & doors
var door_l_node: Node3D = null
var door_r_node: Node3D = null
var door_l_open_pos: Vector3 = Vector3.ZERO
var door_l_open_rot: Vector3 = Vector3.ZERO
var door_r_open_pos: Vector3 = Vector3.ZERO
var door_r_open_rot: Vector3 = Vector3.ZERO
var door_close_blend: float = 0.0
var barn_door_blocker_shape: CollisionShape3D = null

var tack_door_node: Node3D = null
var tack_door_closed_pos: Vector3 = Vector3.ZERO
var tack_door_closed_rot: Vector3 = Vector3.ZERO
var tack_door_blend: float = 0.0
var tack_door_blocker_shape: CollisionShape3D = null

var tack_window_node: Node3D = null
var tack_window_closed_pos: Vector3 = Vector3.ZERO
var tack_window_closed_rot: Vector3 = Vector3.ZERO

var cabin_door_node: Node3D = null
var cabin_door_open_pos: Vector3 = Vector3.ZERO
var cabin_door_open_rot: Vector3 = Vector3.ZERO
var cabin_door_blend: float = 0.0
var cabin_door_blocker_shape: CollisionShape3D = null

var node_fence_intact: Node3D = null
var node_fence_broken: Node3D = null
var node_fence_repaired: Node3D = null
var node_footprints: Node3D = null
var node_hollow_fleece: Node3D = null
var node_tack_page: Node3D = null
var node_rifle_key: Node3D = null
var node_rifle_lid: Node3D = null
var node_rifle_lock: Node3D = null
var node_cabin_rifle: Node3D = null

# Player & Chase state
var yaw: float = 0.0
var pitch: float = 0.0
var bob_time: float = 0.0
var step_cooldown: float = 0.0
var rifle_recoil: float = 0.0
var flicker_time: float = 0.0
var current_target: Object = null
var monster_chaser: SheepAgent = null
var chase_caught: bool = false
var camera_shake: float = 0.0


func _ready() -> void:
	randomize()
	_build_psx_post_layer()
	audio = AudioManager.new()
	add_child(audio)

	hud = GameHUD.new()
	add_child(hud)
	hud.play_pressed.connect(_on_play_button_pressed)
	hud.prologue_continue_pressed.connect(_on_start_new_game)
	hud.retry_night_pressed.connect(_on_retry_current_night)
	hud.quit_pressed.connect(func(): get_tree().quit())

	_build_environment_and_lights()
	_build_map_and_colliders()
	_build_interactables()
	_build_player()
	_build_snow_particles()

	# Wire modular subsystems cleanly
	lore_props = LorePropsManager.new()
	add_child(lore_props)
	lore_props.setup(self, map_root_node, audio, hud)

	micro_scares = MicroScaresManager.new()
	add_child(micro_scares)
	micro_scares.setup(self, player, camera, audio, hud, world_env, moon_light, farm_lights, lantern_spot, lantern_omni)
	micro_scares.jumpscare_killed.connect(_on_blackout_jumpscare_death)
	micro_scares.blackout_started.connect(_refresh_todo)
	micro_scares.blackout_ended.connect(_refresh_todo)
	micro_scares.night4_trap_slammed.connect(func():
		barn_locked = true
		if barn_door_blocker_shape:
			barn_door_blocker_shape.disabled = false
		stove_lit = false
		_sync_stove_lights()
		_refresh_todo()
	)
	micro_scares.night4_escape_retreated.connect(func():
		stove_lit = true
		_sync_stove_lights()
		_refresh_todo()
	)

	settings_menu = SettingsMenu.new()
	add_child(settings_menu)
	settings_menu.setup(world_env)
	settings_menu.closed.connect(func():
		if state == GameState.PLAYING or state == GameState.CHASE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	)
	settings_menu.quit_requested.connect(func(): get_tree().quit())

	chronicle_book = ChronicleBook.new()
	add_child(chronicle_book)
	chronicle_book.setup()
	hud.set_chronicle_status(chronicle_book.is_unlocked(), chronicle_book.get_unlocked_count())
	hud.chronicle_pressed.connect(func():
		if chronicle_book:
			chronicle_book.open_book(state == GameState.ENDING)
	)
	chronicle_book.closed.connect(func():
		if state == GameState.PLAYING or state == GameState.CHASE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	)

	hud.show_title()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# PSX Post-Processing Shader Layer
# ---------------------------------------------------------------------------
func _build_psx_post_layer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/psx_post.gdshader")
	rect.material = mat
	layer.add_child(rect)


# ---------------------------------------------------------------------------
# World Environment, Fog, and Landmarks Lighting
# ---------------------------------------------------------------------------
func _build_environment_and_lights() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.010, 0.014, 0.024)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.075, 0.095, 0.135)
	env.ambient_light_energy = 0.34

	env.fog_enabled = true
	env.fog_light_color = Color(0.028, 0.038, 0.056)
	env.fog_light_energy = 0.72
	env.fog_density = 0.055
	env.fog_aerial_perspective = 0.18
	world_env.environment = env
	add_child(world_env)

	moon_light = DirectionalLight3D.new()
	moon_light.light_color = Color(0.55, 0.68, 0.92)
	moon_light.light_energy = 0.28
	moon_light.shadow_enabled = true
	moon_light.rotation_degrees = Vector3(-48, -28, 0)
	add_child(moon_light)

	# Central Barn Stove Lights (Godot Z = -10.5)
	stove_light = OmniLight3D.new()
	stove_light.position = Vector3(0.0, 1.05, -9.95)
	stove_light.light_color = Color(1.0, 0.45, 0.14)
	stove_light.light_energy = 0.25
	stove_light.omni_range = 14.5
	stove_light.shadow_enabled = true
	add_child(stove_light)

	stove_fill_light = OmniLight3D.new()
	stove_fill_light.position = Vector3(0.0, 3.0, -10.5)
	stove_fill_light.light_color = Color(0.95, 0.52, 0.22)
	stove_fill_light.light_energy = 0.16
	stove_fill_light.omni_range = 16.5
	add_child(stove_fill_light)

	# Cold moonlight spilling through open Tack Room window on Night 3
	tack_draft_light = OmniLight3D.new()
	tack_draft_light.position = Vector3(0.0, 2.0, -22.6)
	tack_draft_light.light_color = Color(0.45, 0.62, 0.92)
	tack_draft_light.light_energy = 0.0
	tack_draft_light.omni_range = 8.5
	add_child(tack_draft_light)

	# Cabin Desk Lantern Light
	farm_lights.append(_add_point_light(Vector3(2.05, 1.38, 23.48), Color(1.0, 0.64, 0.24), 1.8, 8.0))

	# Standalone Black Bell Post Light
	farm_lights.append(_add_point_light(Vector3(7.5, 2.45, 5.25), Color(1.0, 0.60, 0.24), 1.35, 9.5))

	# 6 Yard Guide Lantern Post Lights + Woodshed & Hay Shed interior warm lights
	var post_lights := [
		Vector3(-2.1, 2.15, 14.0),
		Vector3(2.1, 2.15, 8.5),
		Vector3(-2.1, 2.15, 2.5),
		Vector3(10.2, 2.15, 13.0),
		Vector3(-9.7, 2.15, 3.5),
		Vector3(-9.3, 2.15, -9.5),
	]
	for p in post_lights:
		farm_lights.append(_add_point_light(p, Color(1.0, 0.62, 0.26), 1.15, 9.0))
	# Warm interior lights inside Woodshed (13.5, 13.5) and Hay Shed (-13.5, -10.5) so props are clearly visible!
	farm_lights.append(_add_point_light(Vector3(13.4, 2.25, 13.5), Color(1.0, 0.68, 0.32), 1.85, 8.5))
	farm_lights.append(_add_point_light(Vector3(-13.4, 2.30, -10.5), Color(1.0, 0.65, 0.28), 1.65, 8.5))


func _add_point_light(pos: Vector3, col: Color, energy: float, rng: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	add_child(l)
	return l


# ---------------------------------------------------------------------------
# Map GLB, Dynamic Nodes & Exact Colliders for Expanded 38m x 56m Valley
# ---------------------------------------------------------------------------
func _build_map_and_colliders() -> void:
	var map_res = load("res://assets/models/winter_fold_env.glb")
	if map_res:
		var map_inst: Node3D = map_res.instantiate()
		map_root_node = map_inst
		_apply_psx_filter_recursive(map_inst)
		add_child(map_inst)

		door_l_node = _find_node_by_name(map_inst, "Barn_DoorL")
		door_r_node = _find_node_by_name(map_inst, "Barn_DoorR")
		if door_l_node:
			door_l_open_pos = door_l_node.global_position
			door_l_open_rot = door_l_node.global_rotation
		if door_r_node:
			door_r_open_pos = door_r_node.global_position
			door_r_open_rot = door_r_node.global_rotation

		tack_door_node = _find_node_by_name(map_inst, "Tack_Door")
		if tack_door_node:
			tack_door_closed_pos = tack_door_node.global_position
			tack_door_closed_rot = tack_door_node.global_rotation

		tack_window_node = _find_node_by_name(map_inst, "Tack_Window_Shutter")
		if tack_window_node:
			tack_window_closed_pos = tack_window_node.global_position
			tack_window_closed_rot = tack_window_node.global_rotation

		cabin_door_node = _find_node_by_name(map_inst, "Cabin_Door")
		if cabin_door_node:
			cabin_door_open_pos = cabin_door_node.global_position
			cabin_door_open_rot = cabin_door_node.global_rotation

		node_fence_intact = _find_node_by_name(map_inst, "Fence_WestIntact")
		node_fence_broken = _find_node_by_name(map_inst, "Night2_BrokenFence")
		node_fence_repaired = _find_node_by_name(map_inst, "Night2_RepairedPlanks")
		node_footprints = _find_node_by_name(map_inst, "Night2_Footprints")
		node_hollow_fleece = _find_node_by_name(map_inst, "Night4_HollowFleece")
		node_tack_page = _find_node_by_name(map_inst, "Tack_LedgerPage")
		node_rifle_key = _find_node_by_name(map_inst, "Tack_RifleKey")
		node_rifle_lid = _find_node_by_name(map_inst, "Cabin_RifleCaseLid")
		node_rifle_lock = _find_node_by_name(map_inst, "Cabin_RifleCaseLock")
		node_cabin_rifle = _find_node_by_name(map_inst, "Cabin_HuntingRifle")

	# Floor collider
	_add_box_collider(Vector3(0, -0.5, 0), Vector3(110, 1.0, 110))

	# Outer Perimeter Fence (38m x 56m: X = +-19, Z = +-28)
	_add_box_collider(Vector3(-19.0, 1.8, 0.0), Vector3(0.5, 3.6, 56.6))
	_add_box_collider(Vector3(19.0, 1.8, 0.0), Vector3(0.5, 3.6, 56.6))
	_add_box_collider(Vector3(0.0, 1.8, 28.0), Vector3(38.6, 3.6, 0.5))
	_add_box_collider(Vector3(0.0, 1.8, -28.0), Vector3(38.6, 3.6, 0.5))

	# Shepherd's Cabin (X: -2.6..+2.6, Z: +19.2..+24.8)
	_add_box_collider(Vector3(-2.6, 1.6, 22.0), Vector3(0.32, 3.2, 5.6))
	_add_box_collider(Vector3(2.6, 1.6, 22.0), Vector3(0.32, 3.2, 5.6))
	_add_box_collider(Vector3(0.0, 1.6, 24.8), Vector3(5.4, 3.2, 0.32))
	_add_box_collider(Vector3(-1.65, 1.6, 19.2), Vector3(1.9, 3.2, 0.32))
	_add_box_collider(Vector3(1.65, 1.6, 19.2), Vector3(1.9, 3.2, 0.32))
	cabin_door_blocker_shape = _add_dynamic_blocker(Vector3(0.0, 1.4, 19.2), Vector3(1.45, 2.8, 0.32))

	# Expanded Sheep Barn (16m x 22m: X: -8..+8, Z: -24..-2)
	_add_box_collider(Vector3(-8.0, 2.3, -13.0), Vector3(0.4, 4.6, 22.2))
	_add_box_collider(Vector3(8.0, 2.3, -13.0), Vector3(0.4, 4.6, 22.2))
	_add_box_collider(Vector3(0.0, 2.3, -24.0), Vector3(16.2, 4.6, 0.4))
	_add_box_collider(Vector3(-4.75, 2.3, -2.0), Vector3(6.5, 4.6, 0.4))
	_add_box_collider(Vector3(4.75, 2.3, -2.0), Vector3(6.5, 4.6, 0.4))
	barn_door_blocker_shape = _add_dynamic_blocker(Vector3(0.0, 1.6, -2.0), Vector3(3.1, 3.2, 0.4))

	# Barn Interior Obstacles: Stove, Rear Hay Mound & Hay Stack, 4 Pen Dividers, Tack Room Wall
	_add_box_collider(Vector3(0.0, 0.8, -10.5), Vector3(1.2, 1.6, 1.2))
	_add_box_collider(Vector3(-1.6, 0.9, -15.6), Vector3(2.2, 1.8, 2.2))
	_add_box_collider(Vector3(1.8, 0.9, -16.2), Vector3(1.4, 1.8, 1.6))

	# 4 Wooden Pens/Stalls dividers & aisle rails
	_add_box_collider(Vector3(-5.6, 0.7, -10.5), Vector3(4.6, 1.4, 0.24))
	_add_box_collider(Vector3(5.6, 0.7, -10.5), Vector3(4.6, 1.4, 0.24))
	_add_box_collider(Vector3(-3.2, 0.7, -4.2), Vector3(0.24, 1.4, 2.8))
	_add_box_collider(Vector3(-3.2, 0.7, -15.5), Vector3(0.24, 1.4, 2.8))
	_add_box_collider(Vector3(3.2, 0.7, -4.2), Vector3(0.24, 1.4, 2.8))
	_add_box_collider(Vector3(3.2, 0.7, -15.5), Vector3(0.24, 1.4, 2.8))

	# Back Tack Room Wall (Z = -19.5) + Dynamic Tack Door Blocker
	_add_box_collider(Vector3(-4.5, 2.3, -19.5), Vector3(7.0, 4.6, 0.32))
	_add_box_collider(Vector3(4.5, 2.3, -19.5), Vector3(7.0, 4.6, 0.32))
	tack_door_blocker_shape = _add_dynamic_blocker(Vector3(0.0, 1.5, -19.5), Vector3(2.0, 3.0, 0.32))

	# Outbuildings: Woodshed (SE), Frozen Well (W), Hay Shed (NW), Black Bell Post (E-Center)
	_add_box_collider(Vector3(15.8, 1.4, 13.5), Vector3(0.3, 2.8, 4.3))
	_add_box_collider(Vector3(13.5, 1.4, 15.6), Vector3(4.7, 2.8, 0.3))
	_add_box_collider(Vector3(13.5, 1.4, 11.4), Vector3(4.7, 2.8, 0.3))

	_add_box_collider(Vector3(-13.0, 0.6, 3.5), Vector3(1.8, 1.2, 1.8))

	_add_box_collider(Vector3(-15.9, 1.5, -10.5), Vector3(0.3, 3.0, 5.3))
	_add_box_collider(Vector3(-13.5, 1.5, -7.9), Vector3(4.9, 3.0, 0.3))
	_add_box_collider(Vector3(-13.5, 1.5, -13.1), Vector3(4.9, 3.0, 0.3))

	_add_box_collider(Vector3(7.5, 1.5, 5.5), Vector3(0.55, 3.0, 0.55))


func _add_dynamic_blocker(pos: Vector3, sz: Vector3) -> CollisionShape3D:
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = sz
	cs.shape = box
	cs.disabled = true
	body.add_child(cs)
	add_child(body)
	return cs


func _find_node_by_name(root: Node, target: String) -> Node3D:
	if root.name == target and root is Node3D:
		return root
	for c in root.get_children():
		var found := _find_node_by_name(c, target)
		if found:
			return found
	return null


func _add_box_collider(pos: Vector3, sz: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = sz
	cs.shape = box
	body.add_child(cs)
	add_child(body)
	return body


func _apply_psx_filter_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh: Mesh = node.mesh
		if mesh:
			for s in range(mesh.get_surface_count()):
				var mat = node.get_active_material(s)
				if mat is StandardMaterial3D:
					var dup: StandardMaterial3D = mat.duplicate()
					dup.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
					dup.vertex_color_use_as_albedo = true
					if "Glass" in node.name:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
						dup.cull_mode = BaseMaterial3D.CULL_DISABLED
					elif "Footprint_" in node.name:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					node.set_surface_override_material(s, dup)
	for c in node.get_children():
		_apply_psx_filter_recursive(c)


# ---------------------------------------------------------------------------
# All Interconnected Interactables Across the 6 Zones
# ---------------------------------------------------------------------------
func _build_interactables() -> void:
	# Cabin
	_add_interactable("journal", "READ BRAM'S LEDGER", Vector3(1.05, 0.96, 23.35), Vector3(0.65, 0.45, 0.65), 0.0)
	_add_interactable("oil_can", "REFILL LANTERN OIL", Vector3(1.75, 0.78, 20.4), Vector3(0.75, 0.85, 0.75), 1.5)
	_add_interactable("rifle", "RIFLE CASE", Vector3(1.45, 1.02, 23.62), Vector3(1.45, 0.55, 0.70), 0.0)
	_add_interactable("bed", "GO TO BED", Vector3(-1.65, 0.65, 23.2), Vector3(1.35, 1.0, 2.25), 0.0)
	_add_interactable("cabin_door", "BARRICADE CABIN DOOR", Vector3(-0.35, 1.35, 19.35), Vector3(1.65, 2.2, 0.95), 0.0)

	# Outbuildings & Yard Landmarks
	_add_interactable("firewood", "CHOP FIREWOOD", Vector3(12.8, 0.60, 13.2), Vector3(1.35, 1.25, 1.35), 2.0)
	_add_interactable("planks", "TAKE TIMBER PLANKS (FOR FENCE)", Vector3(14.0, 0.72, 14.6), Vector3(2.2, 1.4, 1.4), 1.2)
	# Extra visible raised wooden rack of pale timber planks inside Woodshed so player spots them instantly!
	_build_visible_planks_stack(Vector3(14.0, 0.0, 14.6))
	_add_interactable("west_fence", "INSPECT / REPAIR WEST FENCE", Vector3(-18.3, 0.95, 2.0), Vector3(1.5, 1.7, 3.6), 2.6)
	_add_interactable("frozen_well", "BREAK ICE & DRAW WATER", Vector3(-13.0, 0.95, 3.5), Vector3(2.2, 1.6, 2.2), 2.4)
	_add_interactable("hay_source", "GATHER HAY BUNDLE", Vector3(-14.2, 0.75, -10.2), Vector3(2.1, 1.45, 2.3), 1.6)
	_add_interactable("hollow_fleece", "INSPECT HOLLOW FLEECE", Vector3(-12.6, 0.35, -11.8), Vector3(1.45, 0.9, 1.55), 0.0)
	_add_interactable("black_bell", "RING BLACK BELL", Vector3(7.5, 1.70, 5.75), Vector3(1.45, 2.1, 1.45), 0.9)

	# Barn Main & 4 Pens
	_add_interactable("barn_door", "BAR BARN DOORS", Vector3(-1.45, 1.45, -1.65), Vector3(1.65, 2.3, 1.15), 1.8)
	_add_interactable("barn_escape_door", "PRY BARN DOORS OPEN", Vector3(0.0, 1.45, -2.32), Vector3(3.1, 2.5, 0.65), 1.5)
	_add_interactable("stove", "LIGHT CENTRAL STOVE", Vector3(0.0, 0.85, -10.5), Vector3(1.65, 1.65, 1.65), 2.0)
	_add_interactable("hay_1", "FILL HAY TROUGH", Vector3(-6.8, 0.50, -6.2), Vector3(1.05, 1.0, 2.15), 1.4)
	_add_interactable("hay_2", "FILL HAY TROUGH", Vector3(-6.8, 0.50, -14.8), Vector3(1.05, 1.0, 2.15), 1.4)
	_add_interactable("hay_3", "FILL HAY TROUGH", Vector3(6.8, 0.50, -6.2), Vector3(1.05, 1.0, 2.15), 1.4)
	_add_interactable("hay_4", "FILL HAY TROUGH", Vector3(6.8, 0.50, -14.8), Vector3(1.05, 1.0, 2.15), 1.4)
	_add_interactable("water_trough", "POUR WATER INTO TROUGH", Vector3(4.8, 0.50, -3.4), Vector3(1.95, 1.0, 1.05), 1.6)

	# Back Tack Room
	_add_interactable("tack_window", "LATCH TACK ROOM WINDOW", Vector3(0.0, 1.85, -23.55), Vector3(2.3, 1.8, 1.05), 2.1)
	_add_interactable("tack_note", "READ TORN LEDGER PAGE", Vector3(-4.8, 0.98, -21.8), Vector3(1.05, 0.70, 0.95), 0.0)
	_add_interactable("rifle_key", "TAKE BRASS RIFLE KEY", Vector3(4.6, 0.98, -22.2), Vector3(1.05, 0.70, 0.95), 0.0)


func _add_interactable(itype: String, label: String, pos: Vector3, sz: Vector3, hold_sec: float) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 2
	body.collision_mask = 0
	body.set_meta("interact_type", itype)
	body.set_meta("interact_label", label)
	body.set_meta("hold_sec", hold_sec)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = sz
	cs.shape = box
	body.add_child(cs)
	add_child(body)


func _build_visible_planks_stack(base_pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = base_pos
	add_child(root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.58, 0.34)
	mat.roughness = 0.85
	for i in range(4):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.65, 0.09, 0.24)
		bm.material = mat
		mi.mesh = bm
		mi.position = Vector3(0.0, 0.52 + i * 0.10, (i % 2) * 0.08 - 0.04)
		mi.rotation.y = (i - 1.5) * 0.08
		root.add_child(mi)
	var crate := MeshInstance3D.new()
	var cbm := BoxMesh.new()
	cbm.size = Vector3(1.45, 0.44, 0.55)
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.28, 0.20, 0.14)
	cmat.roughness = 0.95
	cbm.material = cmat
	crate.mesh = cbm
	crate.position = Vector3(0.0, 0.24, 0.0)
	root.add_child(crate)


# ---------------------------------------------------------------------------
# First-Person Player, Storm Lantern, Focus Zoom & Hunting Rifle
# ---------------------------------------------------------------------------
func _build_player() -> void:
	player = CharacterBody3D.new()
	player.position = Vector3(0.0, 0.2, 21.8)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.65
	cs.shape = cap
	cs.position = Vector3(0.0, 0.85, 0.0)
	player.add_child(cs)
	add_child(player)

	camera = Camera3D.new()
	camera.position = Vector3(0.0, 1.56, 0.0)
	camera.fov = 72.0
	camera.near = 0.06
	camera.far = 120.0
	player.add_child(camera)

	raycast = RayCast3D.new()
	raycast.target_position = Vector3(0.0, 0.0, -3.6)
	raycast.collision_mask = 3
	camera.add_child(raycast)

	lantern_spot = SpotLight3D.new()
	lantern_spot.position = Vector3(-0.28, -0.22, -0.32)
	lantern_spot.light_color = Color(1.0, 0.72, 0.36)
	lantern_spot.light_energy = 4.6
	lantern_spot.spot_range = 17.5
	lantern_spot.spot_angle = 44.0
	lantern_spot.spot_attenuation = 1.2
	lantern_spot.shadow_enabled = true
	camera.add_child(lantern_spot)

	lantern_omni = OmniLight3D.new()
	lantern_omni.position = Vector3(-0.28, -0.22, -0.35)
	lantern_omni.light_color = Color(1.0, 0.65, 0.28)
	lantern_omni.light_energy = 1.25
	lantern_omni.omni_range = 6.0
	camera.add_child(lantern_omni)

	var lan_res = load("res://assets/models/storm_lantern.glb")
	if lan_res:
		lantern_viewmodel = lan_res.instantiate()
		_apply_psx_filter_recursive(lantern_viewmodel)
		lantern_viewmodel.position = Vector3(-0.35, -0.41, -0.50)
		lantern_viewmodel.scale = Vector3(0.62, 0.62, 0.62)
		camera.add_child(lantern_viewmodel)

	var rif_res = load("res://assets/models/hunting_rifle.glb")
	if rif_res:
		rifle_viewmodel = rif_res.instantiate()
		_apply_psx_filter_recursive(rifle_viewmodel)
		rifle_viewmodel.position = Vector3(0.24, -0.23, -0.42)
		rifle_viewmodel.rotation_degrees = Vector3(1.5, -3.5, 0.0)
		rifle_viewmodel.scale = Vector3(0.88, 0.88, 0.88)
		rifle_viewmodel.visible = false
		camera.add_child(rifle_viewmodel)

	muzzle_light = OmniLight3D.new()
	muzzle_light.position = Vector3(0.24, -0.16, -1.15)
	muzzle_light.light_color = Color(1.0, 0.78, 0.35)
	muzzle_light.light_energy = 0.0
	muzzle_light.omni_range = 12.0
	camera.add_child(muzzle_light)


func _build_snow_particles() -> void:
	snow_particles = GPUParticles3D.new()
	snow_particles.amount = 520
	snow_particles.lifetime = 4.2
	snow_particles.visibility_aabb = AABB(Vector3(-28, -2, -34), Vector3(56, 16, 68))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(24.0, 0.6, 30.0)
	pm.direction = Vector3(0.35, -1.0, 0.15)
	pm.spread = 14.0
	pm.initial_velocity_min = 2.4
	pm.initial_velocity_max = 3.9
	pm.gravity = Vector3(0, -1.5, 0)
	pm.scale_min = 0.42
	pm.scale_max = 0.92

	var snow_grad := Gradient.new()
	snow_grad.offsets = PackedFloat32Array([0.0, 0.15, 0.85, 1.0])
	snow_grad.colors = PackedColorArray([
		Color(0.88, 0.92, 0.98, 0.0),
		Color(0.88, 0.92, 0.98, 0.85),
		Color(0.84, 0.89, 0.95, 0.72),
		Color(0.82, 0.86, 0.92, 0.0),
	])
	var snow_gt := GradientTexture1D.new()
	snow_gt.gradient = snow_grad
	pm.color_ramp = snow_gt
	snow_particles.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.11, 0.11)
	var smat := StandardMaterial3D.new()
	var flake_tex = load("res://assets/textures/snow_flake.png")
	if flake_tex:
		smat.albedo_texture = flake_tex
	smat.albedo_color = Color(0.90, 0.93, 0.98, 0.90)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smat.vertex_color_use_as_albedo = true
	smat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = smat
	snow_particles.draw_pass_1 = quad
	snow_particles.position = Vector3(0.0, 9.5, 0.0)
	add_child(snow_particles)


# ---------------------------------------------------------------------------
# Flock Spawning (8 Sheep across 4 Pens, 1 Changeling, 2 Red Herrings)
# ---------------------------------------------------------------------------
func _get_pen_slots() -> Array:
	return [
		Vector3(-5.4, 0.08, -5.2),
		Vector3(-5.0, 0.08, -8.2),
		Vector3(-5.4, 0.08, -13.6),
		Vector3(-5.2, 0.08, -17.2),
		Vector3(5.3, 0.08, -5.4),
		Vector3(5.0, 0.08, -8.4),
		Vector3(5.4, 0.08, -13.8),
		Vector3(5.2, 0.08, -17.0),
	]


func _spawn_flock() -> void:
	for s in sheep_list:
		if is_instance_valid(s):
			s.queue_free()
	sheep_list.clear()

	changeling_index = randi() % 8
	original_changeling_index = changeling_index

	var slots := _get_pen_slots()
	slots.shuffle()

	for i in range(8):
		var s := SheepAgent.new()
		add_child(s)
		s.setup(i + 1, i == changeling_index, slots[i], randf_range(-PI, PI), audio)
		s.caught_standing_up.connect(_on_caught_changeling_standing)
		s.stalker_strike.connect(_on_stalker_strike)
		s.unseen_mimic_bleat.connect(func():
			if micro_scares:
				micro_scares.maybe_play_unseen_whisper(current_night)
		)
		sheep_list.append(s)

	_assign_red_herrings()


func _assign_red_herrings() -> void:
	var candidates: Array[int] = []
	for i in range(sheep_list.size()):
		sheep_list[i].set_red_herring(false, false, false)
		if i != changeling_index:
			candidates.append(i)
	candidates.shuffle()
	if candidates.size() >= 3:
		sheep_list[candidates[0]].set_red_herring(true, false, false)   # Injured harmless sheep
		sheep_list[candidates[1]].set_red_herring(false, true, false)   # Sick harmless sheep
		sheep_list[candidates[2]].set_red_herring(false, false, true)   # Aloof grumpy sheep (often ignores troughs!)


func _perform_night4_skin_swap() -> void:
	if skin_swapped_done:
		return
	skin_swapped_done = true
	var candidates: Array[int] = []
	for i in range(sheep_list.size()):
		if i != changeling_index:
			candidates.append(i)
	var new_idx: int = candidates[randi() % candidates.size()]
	sheep_list[changeling_index].set_changeling_state(false)
	changeling_index = new_idx
	sheep_list[changeling_index].set_changeling_state(true)
	_assign_red_herrings()


func _on_caught_changeling_standing() -> void:
	audio.play_sfx("horror_sting", -2.0)
	camera_shake = 0.24
	hud.show_subtitle("SOMETHING JUST DROPPED BACK ONTO FOUR LEGS IN THE DARK!", 4.5)


func _on_stalker_strike(attacker: SheepAgent) -> void:
	if state != GameState.PLAYING:
		return
	stalker_strikes_tonight += 1
	audio.play_sfx("monster_screech", 0.0, 1.05)
	audio.play_sfx("horror_sting", 0.0, 0.85)
	hud.trigger_blood_flash(0.85)
	camera_shake = 0.55
	_cancel_hold()

	if stalker_strikes_tonight == 1:
		# Warning strike: knocks lantern out for 4.5 seconds & retreats!
		lantern_on = false
		lantern_disabled_timer = 4.5
		_sync_lantern_nodes()
		attacker.retreat_after_strike()
		hud.show_subtitle("WARNING HIT (1/2): IT KNOCKED YOUR LANTERN OUT! ONE MORE AMBUSH TONIGHT WILL KILL YOU!", 5.5)
	else:
		# Second strike in the same night -> Killed! Retry current night!
		state = GameState.TRANSITION
		await get_tree().create_timer(0.65).timeout
		state = GameState.ENDING
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.show_ending(
			"DRAGGED INTO THE STRAW",
			"You turned your back once too often inside the dark barn.\nLong bony fingers closed around your throat before you could raise the lantern.\n\nWatch your back when working in the barn, and shine your light immediately if you hear footsteps behind you.",
			true
		)


# ---------------------------------------------------------------------------
# Game Flow: 5 Interconnected Nights
# ---------------------------------------------------------------------------
func _on_play_button_pressed() -> void:
	if state == GameState.TITLE:
		in_prologue = true
		state = GameState.TRANSITION
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hud.show_prologue()
	else:
		_on_start_new_game()


func _on_start_new_game() -> void:
	in_prologue = false
	current_night = 1
	fence_repaired = false
	found_tack_note = false
	found_hollow_fleece = false
	has_rifle_key = false
	rifle_case_unlocked = false
	has_rifle = false
	rifle_fired = false
	skin_swapped_done = false
	lantern_oil = 100.0
	if rifle_viewmodel:
		rifle_viewmodel.visible = false
	if lore_props:
		lore_props.reset_all()
	_spawn_flock()
	_begin_night(1)


func _on_retry_current_night() -> void:
	# Retry current night cleanly preserving prior-night story discoveries
	if current_night == 3:
		found_tack_note = false
	if current_night == 4:
		has_rifle_key = false
	if current_night == 5:
		rifle_fired = false
		has_rifle = false
		if rifle_viewmodel:
			rifle_viewmodel.visible = false
	_begin_night(current_night)


func _secret_skip_to_night(target_night: int) -> void:
	in_prologue = false
	_spawn_flock()
	fence_repaired = (target_night >= 3)
	found_tack_note = (target_night >= 4)
	found_hollow_fleece = (target_night >= 5)
	has_rifle_key = (target_night >= 5)
	rifle_case_unlocked = false
	has_rifle = false
	rifle_fired = false
	skin_swapped_done = (target_night >= 5)
	lantern_oil = 100.0
	if rifle_viewmodel:
		rifle_viewmodel.visible = false
	if lore_props:
		lore_props.reset_all()
	_begin_night(target_night)


func _begin_night(night: int) -> void:
	current_night = night
	state = GameState.TRANSITION
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	_cancel_hold()
	carried_item = CarryItem.NONE
	read_journal_tonight = false
	inspected_west_fence = false
	hay_filled.clear()
	water_filled = false
	bell_rung_tonight = false
	barn_locked = false
	cabin_barricaded = false
	night_hook_triggered = false
	stalker_strikes_tonight = 0
	lantern_disabled_timer = 0.0
	lantern_on = true
	lantern_oil = maxf(lantern_oil, 75.0)
	monster_chaser = null
	chase_caught = false
	camera_shake = 0.0
	is_zooming = false
	camera.fov = 72.0

	# Night 4: Perform secret Skin-Swap before night begins (discovered via Hollow Fleece!)
	if night == 4 and not skin_swapped_done:
		_perform_night4_skin_swap()

	# Barn & Cabin doors open at night start
	door_close_blend = 0.0
	_update_barn_doors_visual(0.0)
	if barn_door_blocker_shape:
		barn_door_blocker_shape.disabled = true

	cabin_door_blend = 0.0
	_update_cabin_door_visual(0.0)
	if cabin_door_blocker_shape:
		cabin_door_blocker_shape.disabled = true

	# Tack Room Door & Window linked to Night 2 -> Night 3 events
	tack_door_open = (night >= 3)
	tack_door_blend = 1.0 if tack_door_open else 0.0
	_update_tack_door_visual(tack_door_blend)
	if tack_door_blocker_shape:
		tack_door_blocker_shape.disabled = tack_door_open

	window_latched = (night != 3)
	_update_tack_window_visual()

	# Stove starts cold on Night 1 (arrival), Night 3 (draft), and Night 5 (TOTAL BLACKOUT!)
	stove_lit = (night == 2 or night == 4)
	_sync_stove_lights()

	# Sync all story-linked world props & modular subsystems
	_sync_night_props()
	if lore_props:
		lore_props.begin_night(night)
	if micro_scares:
		micro_scares.reset_for_night(night)
		if night == 5:
			micro_scares.start_night5_blackout()

	# Shuffle & spawn flock across all 4 pens each night (so player can't rely on fixed positions!)
	var slots := _get_pen_slots()
	slots.shuffle()
	for i in range(sheep_list.size()):
		sheep_list[i].configure_for_night(night, slots[i])

	var is_blizzard := (night == 5)
	audio.set_blizzard_intensity(is_blizzard)
	world_env.environment.fog_density = 0.088 if is_blizzard else (0.066 if night >= 3 else 0.052)
	snow_particles.amount = 900 if is_blizzard else 460
	_sync_lantern_nodes()

	# Spawn player inside Shepherd's Cabin facing North out toward the snowy yard
	player.position = Vector3(0.0, 0.2, 21.8)
	yaw = 0.0
	pitch = 0.0
	player.rotation.y = yaw
	camera.rotation = Vector3(pitch, 0.0, 0.0)

	var titles := {
		1: "NIGHT 1 — ARRIVAL",
		2: "NIGHT 2 — TRACKS IN THE SNOW",
		3: "NIGHT 3 — SEVEN BECAME EIGHT",
		4: "NIGHT 4 — HOLLOW FLEECE",
		5: "NIGHT 5 — NEW MOON",
	}
	var intros := {
		1: "The valley pass is snowed under. Learn the fold:\nWoodshed (East), Hay Shed (NW), Well (West), and the Barn across the yard.",
		2: "The Black Bell rang by itself last night and timber cracked along the west fence.\nFollow the bare footprints, mend the fence, and feed the flock.",
		3: "The stove went out and the Back Tack Room door swung open.\nLatch the drafty window, search Bram's workbench, and study their breath & eyes.",
		4: "Something tore through the Hay Shed in the dark.\nCheck the Hay Shed, ring the Black Bell, examine 3 sheep, then grab Bram's rifle key in the Tack Room.",
		5: "THE NEW MOON HAS RISEN — ALL LIGHTS FAILED.\nUnlock Bram's rifle case, ring the BLACK BELL in the pitch-dark yard, then unmask & shoot the Changeling!",
	}
	hud.show_night_card(titles[night], intros[night])
	audio.play_sfx("bell_toll", -7.0, 0.92 if night < 5 else 0.76)

	await get_tree().create_timer(3.2).timeout
	state = GameState.PLAYING
	hud.show_gameplay()
	_refresh_todo()
	_refresh_status()
	hud.show_subtitle("Hold [RMB] to zoom & inspect eyes. Press [TAB] anytime for Bram's Ledger.", 4.5)


func _sync_night_props() -> void:
	if node_fence_intact:
		node_fence_intact.visible = (current_night == 1)
	if node_fence_broken:
		node_fence_broken.visible = (current_night >= 2 and not fence_repaired)
	if node_fence_repaired:
		node_fence_repaired.visible = (current_night >= 2 and fence_repaired)
	if node_footprints:
		node_footprints.visible = (current_night >= 2)
	if node_hollow_fleece:
		node_hollow_fleece.visible = (current_night >= 4)
	if node_tack_page:
		node_tack_page.visible = (current_night >= 3 and not found_tack_note)
	if node_rifle_key:
		node_rifle_key.visible = (current_night >= 4 and not has_rifle_key)
	if node_rifle_lid:
		node_rifle_lid.visible = not rifle_case_unlocked
	if node_rifle_lock:
		node_rifle_lock.visible = not rifle_case_unlocked
	if node_cabin_rifle:
		node_cabin_rifle.visible = not has_rifle


func _sync_stove_lights() -> void:
	stove_light.light_color = Color(1.0, 0.45, 0.14)
	stove_light.light_energy = 3.2 if stove_lit else 0.22
	stove_fill_light.light_energy = 1.15 if stove_lit else 0.14
	audio.set_stove_fire_lit(stove_lit)


func _sync_lantern_nodes() -> void:
	var active := lantern_on and lantern_oil > 0.0 and lantern_disabled_timer <= 0.0
	lantern_spot.visible = active
	lantern_omni.visible = active
	if lantern_viewmodel:
		lantern_viewmodel.visible = active


func _count_inspected() -> int:
	var c := 0
	for s in sheep_list:
		if s.inspected_tonight:
			c += 1
	return c


func _night_objectives_done() -> bool:
	match current_night:
		1:
			return read_journal_tonight and stove_lit and hay_filled.size() >= 2 and _count_inspected() >= 3
		2:
			return fence_repaired and water_filled and hay_filled.size() >= 2 and _count_inspected() >= 3
		3:
			var no_blackout := (micro_scares == null or not micro_scares.blackout_active)
			return no_blackout and window_latched and found_tack_note and stove_lit and _count_inspected() >= 4
		4:
			var n4_done := (micro_scares == null or micro_scares.n4_escape_completed)
			return n4_done and found_hollow_fleece and bell_rung_tonight and has_rifle_key and _count_inspected() >= 3
		5:
			return has_rifle and bell_rung_tonight
		_:
			return true


func _refresh_todo() -> void:
	var title := "NIGHT %d" % current_night
	var lines: PackedStringArray = []

	match current_night:
		1:
			title = "NIGHT 1 — ARRIVAL"
			lines.append("  %s Read Bram's ledger [TAB or desk]" % ("[x]" if read_journal_tonight else "-"))
			if stove_lit:
				lines.append("  [x] Light central stove in Sheep Barn [N]")
			elif carried_item == CarryItem.FIREWOOD:
				lines.append("  > Carry FIREWOOD -> light stove inside Barn [N]")
			else:
				lines.append("  - Chop firewood at Woodshed [SE] -> light Barn stove")
			var h1 := mini(hay_filled.size(), 2)
			if h1 >= 2:
				lines.append("  [x] Fill 2 hay troughs in Barn (2/2)")
			elif carried_item == CarryItem.HAY:
				lines.append("  > Carry HAY -> fill a Barn wall trough (%d/2)" % h1)
			else:
				lines.append("  - Grab hay at Hay Shed [NW] -> Barn troughs (%d/2)" % h1)
			var c1 := mini(_count_inspected(), 3)
			lines.append("  %s Examine 3 sheep in Barn [E / RMB zoom] (%d/3)" % ["[x]" if c1 >= 3 else "-", c1])
			lines.append("  %s Bar Barn doors [outside], then sleep in Cabin [S]" % ("[x]" if barn_locked else "-"))
		2:
			title = "NIGHT 2 — TRACKS IN THE SNOW"
			if fence_repaired:
				lines.append("  [x] Mend broken West Fence [W]")
			elif carried_item == CarryItem.PLANKS:
				lines.append("  > Carry PLANKS -> mend broken West Fence [W]")
			elif inspected_west_fence:
				lines.append("  - Grab PLANKS (ground stack) at Woodshed [SE]")
			else:
				lines.append("  - Follow footprints to broken West Fence [W]")
			if water_filled:
				lines.append("  [x] Pour water into Barn trough")
			elif carried_item == CarryItem.WATER_BUCKET:
				lines.append("  > Carry WATER -> pour in front-right Barn trough [N]")
			else:
				lines.append("  - Draw water at Frozen Well [W] -> Barn trough")
			var h2 := mini(hay_filled.size(), 2)
			if h2 >= 2:
				lines.append("  [x] Fill 2 hay troughs & watch who eats (2/2)")
			elif carried_item == CarryItem.HAY:
				lines.append("  > Carry HAY -> fill a Barn trough (%d/2)" % h2)
			else:
				lines.append("  - Grab hay at Hay Shed [NW] -> Barn troughs (%d/2)" % h2)
			var c2 := mini(_count_inspected(), 3)
			lines.append("  %s Examine 3 sheep in Barn (%d/3)" % ["[x]" if c2 >= 3 else "-", c2])
			lines.append("  %s Bar Barn doors, then sleep in Cabin [S]" % ("[x]" if barn_locked else "-"))
		3:
			title = "NIGHT 3 — SEVEN BECAME EIGHT"
			if micro_scares and micro_scares.blackout_active:
				lines.append("  ! BLACKOUT: Keep lantern ON [F] & find clues + relight stove!")
			lines.append("  %s Enter Back Tack Room [rear of Barn] & latch window" % ("[x]" if window_latched else "-"))
			lines.append("  %s Read torn page on Tack Room workbench" % ("[x]" if found_tack_note else "-"))
			if stove_lit:
				lines.append("  [x] Relight cold Barn stove")
			elif carried_item == CarryItem.FIREWOOD:
				lines.append("  > Carry FIREWOOD -> relight Barn stove [N]")
			else:
				lines.append("  - Chop firewood at Woodshed [SE] -> relight stove")
			var c3 := mini(_count_inspected(), 4)
			lines.append("  %s Study 4 sheep eyes [RMB] & frost breath (%d/4)" % ["[x]" if c3 >= 4 else "-", c3])
			lines.append("  %s Bar Barn doors, then sleep in Cabin [S]" % ("[x]" if barn_locked else "-"))
		4:
			title = "NIGHT 4 — HOLLOW FLEECE"
			if micro_scares and micro_scares.n4_escape_active:
				if not micro_scares.n4_door_pried:
					lines.append("  ! LIGHTS OUT! HOLD [E] AT BARN DOORS TO PRY THEM OPEN!")
				else:
					lines.append("  > DOORS OPEN! SPRINT [SHIFT] BACK TO THE CABIN NOW!")
			lines.append("  %s Check Hay Shed [NW] for what tore inside" % ("[x]" if found_hollow_fleece else "-"))
			lines.append("  %s Ring Black Bell [E yard] & watch Barn flock" % ("[x]" if bell_rung_tonight else "-"))
			var c4 := mini(_count_inspected(), 3)
			lines.append("  %s Re-examine 3 sheep in Barn (%d/3)" % ["[x]" if c4 >= 3 else "-", c4])
			lines.append("  %s Take Brass Rifle Key in Back Tack Room [rear Barn]" % ("[x]" if has_rifle_key else "-"))
			if micro_scares and micro_scares.n4_escape_completed:
				lines.append("  [x] Escaped Barn ambush -> monster retreated")
				lines.append("  %s Go to Bed in Cabin [S]" % ("-" if _night_objectives_done() else "(Finish checks first)"))
			else:
				lines.append("  %s Escape Barn & sleep in Cabin [S]" % ("[x]" if barn_locked else "-"))
		5:
			title = "NIGHT 5 — NEW MOON (BLACKOUT)"
			if has_rifle:
				lines.append("  [x] Hunting Rifle equipped (1 round)")
			elif rifle_case_unlocked:
				lines.append("  - Take Hunting Rifle from open Cabin desk case")
			else:
				lines.append("  - Unlock Rifle Case on Cabin desk [E] with Brass Key")
			lines.append("  %s Ring BLACK BELL [E yard] in blackout to unmask Changeling" % ("[x]" if bell_rung_tonight else "!"))
			if bell_rung_tonight:
				lines.append("  > Enter Barn: check frozen sheep & eyes [RMB] -> Shoot [LMB]!")
			else:
				lines.append("  - Enter Barn & shoot the Changeling [LMB] (after Bell!)")
			lines.append("  - (Or bar Barn & sleep without shooting)")

	hud.update_todo_lines(title, lines)


func _refresh_status() -> void:
	var carry_str := ""
	var can_drop := false
	match carried_item:
		CarryItem.FIREWOOD:
			carry_str = "FIREWOOD BUNDLE"
			can_drop = true
		CarryItem.HAY:
			carry_str = "HAY BUNDLE"
			can_drop = true
		CarryItem.WATER_BUCKET:
			carry_str = "WATER BUCKET"
			can_drop = true
		CarryItem.PLANKS:
			carry_str = "TIMBER PLANKS"
			can_drop = true
		CarryItem.NONE:
			if has_rifle and not rifle_fired:
				carry_str = "HUNTING RIFLE (1 ROUND)"
			elif has_rifle_key and not rifle_case_unlocked:
				carry_str = "BRASS RIFLE KEY"
	hud.update_status(lantern_oil, carry_str, lantern_on and lantern_disabled_timer <= 0.0, can_drop)


func _is_on_wooden_floor(p: Vector3) -> bool:
	if p.z < -1.9 and p.z > -24.1 and absf(p.x) < 8.1:
		return true  # Sheep Barn & Tack Room
	if p.z > 19.1 and p.z < 24.9 and absf(p.x) < 2.7:
		return true  # Shepherd's Cabin
	if p.x > 11.1 and p.x < 15.9 and p.z > 11.3 and p.z < 15.7:
		return true  # Woodshed
	if p.x < -11.0 and p.x > -16.0 and p.z < -7.8 and p.z > -13.2:
		return true  # Hay Shed
	return false


func _update_compass_hud() -> void:
	# Facing direction: yaw=0 looks North (-Z), yaw=-PI/2 looks East (+X), yaw=PI looks South (+Z), yaw=+PI/2 looks West (-X)
	var fwd := -player.global_transform.basis.z
	var ang := atan2(fwd.x, -fwd.z)  # 0=N, +PI/2=E, PI=S, -PI/2=W
	var deg := fposmod(rad_to_deg(ang) + 360.0, 360.0)
	var dirs := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx := int(floor((deg + 22.5) / 45.0)) % 8
	var p := player.global_position
	var area := "SNOWY YARD"
	if p.z > 19.0 and absf(p.x) < 3.2:
		area = "SHEPHERD'S CABIN"
	elif p.z < -19.5 and absf(p.x) < 8.2:
		area = "BACK TACK ROOM"
	elif p.z < -2.0 and absf(p.x) < 8.2:
		area = "SHEEP BARN"
	elif p.x > 10.2 and p.x < 16.5 and p.z > 10.5 and p.z < 16.5:
		area = "WOODSHED"
	elif p.x < -10.2 and p.x > -16.8 and p.z < -7.2 and p.z > -13.8:
		area = "HAY SHED"
	elif p.x < -10.0 and p.x > -15.8 and p.z > 0.8 and p.z < 6.2:
		area = "FROZEN WELL"
	elif p.x < -15.5 and absf(p.z - 2.0) < 4.5:
		area = "WEST FENCE"
	elif Vector2(p.x - 7.5, p.z - 5.5).length() < 4.2:
		area = "BLACK BELL POST"
	hud.update_compass(dirs[idx], area)


# ---------------------------------------------------------------------------
# Animated Doors & Window Helpers
# ---------------------------------------------------------------------------
func _update_barn_doors_visual(blend: float) -> void:
	if door_l_node:
		var closed_pos_l := Vector3(-0.74, 1.54, -2.0)
		door_l_node.global_position = door_l_open_pos.lerp(closed_pos_l, blend)
		door_l_node.global_rotation = Vector3(
			lerp_angle(door_l_open_rot.x, 0.0, blend),
			lerp_angle(door_l_open_rot.y, 0.0, blend),
			lerp_angle(door_l_open_rot.z, 0.0, blend)
		)
	if door_r_node:
		var closed_pos_r := Vector3(0.74, 1.54, -2.0)
		door_r_node.global_position = door_r_open_pos.lerp(closed_pos_r, blend)
		door_r_node.global_rotation = Vector3(
			lerp_angle(door_r_open_rot.x, 0.0, blend),
			lerp_angle(door_r_open_rot.y, 0.0, blend),
			lerp_angle(door_r_open_rot.z, 0.0, blend)
		)


func _update_tack_door_visual(blend: float) -> void:
	if tack_door_node:
		var open_pos := tack_door_closed_pos + Vector3(-1.05, 0.0, -0.82)
		tack_door_node.global_position = tack_door_closed_pos.lerp(open_pos, blend)
		tack_door_node.global_rotation = Vector3(
			tack_door_closed_rot.x,
			lerp_angle(tack_door_closed_rot.y, deg_to_rad(-68.0), blend),
			tack_door_closed_rot.z
		)


func _update_tack_window_visual() -> void:
	if tack_window_node:
		if window_latched:
			tack_window_node.global_position = tack_window_closed_pos
			tack_window_node.global_rotation = tack_window_closed_rot
		else:
			tack_window_node.global_position = tack_window_closed_pos + Vector3(0.0, 0.28, 0.42)
			tack_window_node.global_rotation = tack_window_closed_rot + Vector3(deg_to_rad(52.0), 0.0, 0.0)
	if tack_draft_light:
		tack_draft_light.light_energy = 0.0 if window_latched else 1.15


func _update_cabin_door_visual(blend: float) -> void:
	if cabin_door_node:
		var closed_pos := Vector3(0.0, 1.24, 19.20)
		cabin_door_node.global_position = cabin_door_open_pos.lerp(closed_pos, blend)
		cabin_door_node.global_rotation = Vector3(
			lerp_angle(cabin_door_open_rot.x, 0.0, blend),
			lerp_angle(cabin_door_open_rot.y, 0.0, blend),
			lerp_angle(cabin_door_open_rot.z, 0.0, blend)
		)


# ---------------------------------------------------------------------------
# Input & Physics Loop
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F11:
			var mode := DisplayServer.window_get_mode()
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if mode == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)
			if settings_menu:
				settings_menu.sync_fullscreen_label()
			return
		if settings_menu and settings_menu.is_open():
			if event.keycode == KEY_ESCAPE:
				settings_menu.close_menu()
			return
		if chronicle_book and chronicle_book.is_open():
			if event.keycode == KEY_ESCAPE or event.keycode == KEY_B:
				chronicle_book.close_book()
			return
		if (state == GameState.PLAYING or state == GameState.TITLE or state == GameState.ENDING) and event.keycode == KEY_B:
			if chronicle_book and chronicle_book.is_unlocked():
				_cancel_hold()
				chronicle_book.open_book(state == GameState.ENDING)
			elif state == GameState.PLAYING:
				hud.show_subtitle("Your Diary Book unlocks after reaching any Ending on Night 5.", 3.5)
			return
		# Secret test codes: press [1..5] anytime (Title / Prologue / Playing / Ending) to jump directly to Night 1..5!
		if state == GameState.TITLE or state == GameState.PLAYING or state == GameState.ENDING or in_prologue:
			var shortcut_night := 0
			match event.keycode:
				KEY_1, KEY_KP_1: shortcut_night = 1
				KEY_2, KEY_KP_2: shortcut_night = 2
				KEY_3, KEY_KP_3: shortcut_night = 3
				KEY_4, KEY_KP_4: shortcut_night = 4
				KEY_5, KEY_KP_5: shortcut_night = 5
			if shortcut_night > 0:
				_secret_skip_to_night(shortcut_night)
				return
		if in_prologue and (event.keycode == KEY_SPACE or event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_E):
			_on_start_new_game()
			return
	if (settings_menu and settings_menu.is_open()) or (chronicle_book and chronicle_book.is_open()):
		return
	if state == GameState.PLAYING or state == GameState.CHASE:
		if event is InputEventMouseMotion:
			var sens: float = (0.0014 if is_zooming else 0.0024) * (settings_menu.mouse_sensitivity_mult if settings_menu else 1.0)
			if is_holding_interact:
				sens *= 0.42
			yaw -= event.relative.x * sens
			pitch = clampf(pitch - event.relative.y * sens, deg_to_rad(-82), deg_to_rad(82))
			player.rotation.y = yaw
			camera.rotation.x = pitch
		elif event.is_action_pressed("lantern"):
			if lantern_disabled_timer > 0.0:
				hud.show_subtitle("Your lantern flame was knocked out — wait a moment to relight it!", 2.5)
			elif lantern_oil <= 0.0:
				hud.show_subtitle("Lantern oil is empty! Refill at the red oil can inside your cabin.", 3.5)
			else:
				lantern_on = not lantern_on
				_sync_lantern_nodes()
				_refresh_status()
		elif state == GameState.PLAYING and event.is_action_pressed("journal"):
			_cancel_hold()
			read_journal_tonight = true
			_refresh_todo()
			state = GameState.JOURNAL
			hud.set_journal_visible(true, current_night, _get_journal_flags())
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event.is_action_pressed("interact"):
			_begin_interact_or_hold()
		elif event.is_action_released("interact"):
			_cancel_hold()
		elif state == GameState.PLAYING and event.is_action_pressed("shoot") and has_rifle and not rifle_fired and carried_item == CarryItem.NONE:
			_cancel_hold()
			if current_night == 5 and not bell_rung_tonight:
				audio.play_sfx("chop_wood", -12.0, 2.0)
				hud.show_subtitle("It's pitch black! Ring the BLACK BELL [E yard] first to unmask the Changeling!", 4.5)
			else:
				_fire_rifle()
		elif state == GameState.PLAYING and event is InputEventKey and event.pressed and event.keycode == KEY_Q:
			if carried_item != CarryItem.NONE:
				_cancel_hold()
				carried_item = CarryItem.NONE
				audio.play_sfx("hay_rustle", -9.0, 0.9)
				hud.show_subtitle("Dropped what you were carrying.", 2.2)
				_refresh_todo()
				_refresh_status()
		elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_cancel_hold()
			if settings_menu:
				settings_menu.open_menu()
			else:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif state == GameState.JOURNAL:
		if event.is_action_pressed("journal") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
			state = GameState.PLAYING
			hud.set_journal_visible(false, current_night, _get_journal_flags())
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _get_journal_flags() -> Dictionary:
	return {
		"found_tack_note": found_tack_note,
		"found_hollow_fleece": found_hollow_fleece,
		"fence_repaired": fence_repaired,
		"evidence_text": lore_props.get_evidence_summary() if lore_props else "",
	}


func _process(_delta: float) -> void:
	if audio:
		var book_open: bool = chronicle_book != null and chronicle_book.is_open()
		var bgm_on: bool = (state == GameState.TITLE or state == GameState.ENDING or in_prologue or book_open)
		audio.set_menu_music_active(bgm_on)


func _physics_process(delta: float) -> void:
	# Smooth door animations
	var target_barn_blend: float = 1.0 if barn_locked else 0.0
	if absf(door_close_blend - target_barn_blend) > 0.001:
		door_close_blend = move_toward(door_close_blend, target_barn_blend, delta * 3.8)
		_update_barn_doors_visual(door_close_blend)

	var target_tack_blend: float = 1.0 if tack_door_open else 0.0
	if absf(tack_door_blend - target_tack_blend) > 0.001:
		tack_door_blend = move_toward(tack_door_blend, target_tack_blend, delta * 2.2)
		_update_tack_door_visual(tack_door_blend)

	var target_cabin_blend: float = 1.0 if cabin_barricaded else 0.0
	if absf(cabin_door_blend - target_cabin_blend) > 0.001:
		cabin_door_blend = move_toward(cabin_door_blend, target_cabin_blend, delta * 6.5)
		_update_cabin_door_visual(cabin_door_blend)

	if state != GameState.PLAYING and state != GameState.CHASE:
		if state == GameState.TRANSITION:
			if camera_shake > 0.0:
				camera_shake = move_toward(camera_shake, 0.0, delta * 0.85)
				camera.position = Vector3(0.0, 1.56, 0.0) + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * camera_shake * 0.16
			for s in sheep_list:
				if s.is_dying_true_form:
					s.update_ai(delta, player.global_position, -camera.global_transform.basis.z, s.global_position, sheep_list, lantern_on)
		return
	if (settings_menu and settings_menu.is_open()) or (chronicle_book and chronicle_book.is_open()):
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# Focus Zoom (RMB) — lowers FOV & pushes lantern forward so player can clearly study sheep pupils!
	is_zooming = Input.is_action_pressed("zoom") and not is_holding_interact
	var target_fov: float = 36.0 if is_zooming else 72.0
	camera.fov = lerpf(camera.fov, target_fov, delta * 9.0)
	if lantern_viewmodel:
		var lan_target := Vector3(-0.22, -0.30, -0.60) if is_zooming else Vector3(-0.35, -0.41, -0.50)
		lantern_viewmodel.position = lantern_viewmodel.position.lerp(lan_target, delta * 9.0)
	lantern_spot.spot_angle = lerpf(lantern_spot.spot_angle, 28.0 if is_zooming else 44.0, delta * 9.0)

	# Lantern Oil drain & post-strike disabled recovery
	if lantern_disabled_timer > 0.0:
		lantern_disabled_timer = maxf(0.0, lantern_disabled_timer - delta)
		if lantern_disabled_timer <= 0.0 and lantern_oil > 0.0:
			lantern_on = true
			_sync_lantern_nodes()
			hud.show_subtitle("You relit the storm lantern!", 2.5)
	elif lantern_on and state == GameState.PLAYING:
		# ~4.5 minutes of continuous lantern use before needing cabin oil refill
		lantern_oil = maxf(0.0, lantern_oil - delta * 0.37)
		if lantern_oil <= 0.0:
			lantern_on = false
			_sync_lantern_nodes()
			hud.show_subtitle("Your lantern sputtered out! Refill at the oil can inside your cabin.", 4.5)
	_refresh_status()
	_update_compass_hud()

	# WASD movement (slightly slower when carrying heavy bundle or zooming; slowed while holding E)
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (player.transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var sprinting := Input.is_action_pressed("sprint") and not is_zooming and not is_holding_interact
	var speed := 4.55 if sprinting else 3.05
	if carried_item != CarryItem.NONE:
		speed *= 0.85
	if is_zooming:
		speed *= 0.62
	if is_holding_interact:
		speed *= 0.25

	player.velocity.x = dir.x * speed
	player.velocity.z = dir.z * speed
	if not player.is_on_floor():
		player.velocity.y -= 18.0 * delta
	else:
		player.velocity.y = 0.0
	player.move_and_slide()

	# Head bobbing, footsteps & camera shake
	var shake_off := Vector3.ZERO
	if camera_shake > 0.0:
		camera_shake = move_toward(camera_shake, 0.0, delta * 0.85)
		shake_off = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * camera_shake * 0.14

	if dir.length() > 0.1:
		bob_time += delta * (10.5 if sprinting else 7.2)
		camera.position = Vector3(0.0, 1.56 + sin(bob_time) * 0.042, 0.0) + shake_off
		step_cooldown -= delta
		if step_cooldown <= 0.0:
			step_cooldown = 0.34 if sprinting else 0.49
			var step_sfx := "step_wood" if _is_on_wooden_floor(player.global_position) else "step_snow"
			audio.play_sfx(step_sfx, -11.5, randf_range(0.88, 1.12))
	else:
		camera.position = Vector3(0.0, lerpf(camera.position.y, 1.56, delta * 8.0), 0.0) + shake_off

	var pos := player.global_position
	var in_barn := (pos.z < -2.0 and pos.z > -24.1 and absf(pos.x) < 8.1)
	var in_cabin := (pos.z > 19.2 and pos.z < 24.9 and absf(pos.x) < 2.7)
	audio.update_environment_acoustics(delta, in_barn, in_cabin, current_night == 5)

	# Rifle recoil & muzzle flash
	if rifle_recoil > 0.0:
		rifle_recoil = move_toward(rifle_recoil, 0.0, delta * 4.2)
		if rifle_viewmodel:
			rifle_viewmodel.position.z = -0.42 + rifle_recoil * 0.15
			rifle_viewmodel.rotation_degrees.x = 1.5 + rifle_recoil * 16.0
	if muzzle_light.light_energy > 0.0:
		muzzle_light.light_energy = move_toward(muzzle_light.light_energy, 0.0, delta * 45.0)

	# Flickering stove fire (and low oil lantern sputter!)
	flicker_time += delta
	if stove_lit:
		var fl := 1.0 + sin(flicker_time * 11.0) * 0.12 + sin(flicker_time * 23.0) * 0.06
		if current_night == 5 and sin(flicker_time * 7.3) > 0.84:
			fl *= 0.22
		stove_light.light_energy = 3.3 * fl
		stove_fill_light.light_energy = 1.15 * fl

	if lantern_on and lantern_oil < 16.0 and lantern_oil > 0.0:
		var sp := 1.0 if sin(flicker_time * 28.0) > -0.45 else 0.25
		lantern_spot.light_energy = 4.6 * sp
	else:
		lantern_spot.light_energy = 5.4 if is_zooming else 4.6

	if micro_scares:
		lantern_spot.spot_range = lerpf(lantern_spot.spot_range, micro_scares.get_lantern_range_override(is_zooming), delta * 8.0)
		lantern_spot.light_energy *= micro_scares.get_lantern_energy_multiplier()

	# Update Hold-to-Interact progress
	_update_interact_prompt()
	if is_holding_interact:
		_process_hold_interact(delta)

	# Update 8 Live Wandering Sheep / Monster Chaser
	var changeling_pos := Vector3(0, 0, -99)
	for s in sheep_list:
		if s.is_changeling:
			changeling_pos = s.global_position
			break
	var player_fwd := -camera.global_transform.basis.z
	var lan_active := lantern_on and lantern_oil > 0.0 and lantern_disabled_timer <= 0.0
	for s in sheep_list:
		s.update_ai(delta, player.global_position, player_fwd, changeling_pos, sheep_list, lan_active, is_zooming, is_holding_interact, stove_lit)

	if micro_scares and state == GameState.PLAYING:
		var clues_cnt := lore_props.clues_found_tonight if lore_props else 0
		var sk := micro_scares.tick(delta, current_night, true, player.global_position, player_fwd, lan_active, stove_lit, barn_locked, found_tack_note, clues_cnt, _count_inspected(), has_rifle_key)
		camera_shake = maxf(camera_shake, sk)

	# --- NIGHT 5 WRONG-SHOT MONSTER CHASE CHECK ---
	if state == GameState.CHASE and monster_chaser and not chase_caught:
		var d_chase: float = monster_chaser.global_position.distance_to(player.global_position)
		camera_shake = maxf(camera_shake, clampf((8.0 - d_chase) * 0.075, 0.04, 0.45))
		if d_chase < 1.55:
			_on_monster_caught_player()
		return


# ---------------------------------------------------------------------------
# Contextual Prompts & Hold-to-Interact System
# ---------------------------------------------------------------------------
func _update_interact_prompt() -> void:
	current_target = null
	if raycast.is_colliding():
		var col := raycast.get_collider()
		if col and col.has_meta("interact_type"):
			var itype: String = col.get_meta("interact_type")
			# Filter out context-hidden interactables so player never gets confusing prompts
			if itype == "hollow_fleece" and current_night < 4:
				hud.set_prompt("")
				return
			if itype == "tack_note" and (current_night < 3 or found_tack_note):
				hud.set_prompt("")
				return
			if itype == "rifle_key" and (current_night < 4 or has_rifle_key):
				hud.set_prompt("")
				return
			if itype == "tack_window" and window_latched:
				hud.set_prompt("")
				return
			if itype == "cabin_door" and state != GameState.CHASE:
				hud.set_prompt("")
				return
			if itype == "barn_escape_door" and not (micro_scares and micro_scares.is_n4_door_locked()):
				hud.set_prompt("")
				return
			if itype == "barn_door" and micro_scares and micro_scares.n4_escape_active:
				hud.set_prompt("")
				return
			if itype == "lore_prop":
				var lid: String = col.get_meta("lore_id")
				if lore_props and lore_props.is_lore_active(lid, current_night):
					current_target = col
					hud.set_prompt("%s [E]" % lore_props.get_prompt_label(lid))
				else:
					hud.set_prompt("")
				return

			current_target = col
			if itype == "sheep":
				var s: SheepAgent = col.get_meta("sheep_ref")
				if s.is_dead:
					hud.set_prompt("")
				else:
					var extra := ""
					if has_rifle and not rifle_fired and carried_item == CarryItem.NONE:
						extra = "  [RING BLACK BELL FIRST]" if (current_night == 5 and not bell_rung_tonight) else "  [LMB: SHOOT]"
					hud.set_prompt("EXAMINE SHEEP [E]%s" % extra)
				return

			var hold_sec: float = _get_effective_hold_sec(itype)
			var label := _get_dynamic_prompt_label(itype, col.get_meta("interact_label"))
			if hold_sec > 0.0:
				hud.set_prompt("HOLD [E]: %s" % label)
			else:
				hud.set_prompt("%s [E]" % label)
			return
	hud.set_prompt("")


func _get_dynamic_prompt_label(itype: String, default_label: String) -> String:
	match itype:
		"west_fence":
			if current_night == 1:
				return "CHECK WEST FENCE"
			if fence_repaired:
				return "REPAIRED WEST FENCE"
			if carried_item == CarryItem.PLANKS:
				return "REPAIR WEST FENCE WITH PLANKS"
			return "INSPECT BROKEN FENCE & FOOTPRINTS"
		"stove":
			if stove_lit:
				return "CHECK STOVE"
			return "LIGHT STOVE WITH FIREWOOD" if carried_item == CarryItem.FIREWOOD else "COLD STOVE (NEEDS FIREWOOD)"
		"rifle":
			if current_night < 5:
				return "LOCKED RIFLE CASE"
			if not rifle_case_unlocked:
				return "UNLOCK RIFLE CASE WITH KEY" if has_rifle_key else "LOCKED RIFLE CASE (NEEDS KEY)"
			return "TAKE HUNTING RIFLE" if not has_rifle else "EMPTY RIFLE CASE"
		"cabin_door":
			return "SLAM & BARRICADE CABIN DOOR!"
		_:
			return default_label


func _get_effective_hold_sec(itype: String) -> float:
	match itype:
		"firewood":
			return 2.0 if (not stove_lit and carried_item != CarryItem.FIREWOOD) else 0.0
		"planks":
			return 1.2 if (current_night >= 2 and not fence_repaired and carried_item != CarryItem.PLANKS) else 0.0
		"west_fence":
			return 2.4 if (current_night >= 2 and not fence_repaired and carried_item == CarryItem.PLANKS) else 0.0
		"frozen_well":
			return 2.2 if (not water_filled and carried_item != CarryItem.WATER_BUCKET) else 0.0
		"hay_source":
			return 1.5 if (hay_filled.size() < 4 and carried_item != CarryItem.HAY) else 0.0
		"stove":
			return 1.9 if (not stove_lit and carried_item == CarryItem.FIREWOOD) else 0.0
		"hay_1", "hay_2", "hay_3", "hay_4":
			return 1.3 if (carried_item == CarryItem.HAY and not hay_filled.has(itype)) else 0.0
		"water_trough":
			return 1.5 if (carried_item == CarryItem.WATER_BUCKET and not water_filled) else 0.0
		"oil_can":
			return 1.3 if lantern_oil < 99.0 else 0.0
		"black_bell":
			return 0.8
		"barn_door":
			return 1.7 if (not barn_locked and player.global_position.z > -1.7 and _night_objectives_done()) else 0.0
		"barn_escape_door":
			return 1.5 if (micro_scares and micro_scares.is_n4_door_locked()) else 0.0
		"tack_window":
			return 2.0 if not window_latched else 0.0
		_:
			return 0.0


func _begin_interact_or_hold() -> void:
	if current_target == null:
		return
	var itype: String = current_target.get_meta("interact_type")

	# During Night 5 Chase, only barricading the Cabin Door is interactive!
	if state == GameState.CHASE:
		if itype == "cabin_door":
			_trigger_ending_4_barricaded()
		return

	var hold_sec := _get_effective_hold_sec(itype)
	if hold_sec <= 0.0:
		_complete_interact(current_target)
		return

	is_holding_interact = true
	hold_target = current_target
	hold_duration = hold_sec
	hold_elapsed = 0.0
	hold_sfx_cooldown = 0.0
	hud.set_hold_progress(0.01)


func _process_hold_interact(delta: float) -> void:
	if not Input.is_action_pressed("interact") or current_target != hold_target or hold_target == null:
		_cancel_hold()
		return
	hold_elapsed += delta
	hud.set_hold_progress(hold_elapsed / maxf(hold_duration, 0.01))

	# Periodic loud chore audio while working (masks sneaking footsteps behind you!)
	hold_sfx_cooldown -= delta
	if hold_sfx_cooldown <= 0.0:
		hold_sfx_cooldown = 0.85
		var itype: String = hold_target.get_meta("interact_type")
		match itype:
			"firewood", "west_fence":
				audio.play_sfx("chop_wood", -5.0, randf_range(0.92, 1.08))
			"frozen_well":
				audio.play_sfx("ice_break", -5.0, randf_range(0.9, 1.1))
			"hay_source", "hay_1", "hay_2", "hay_3", "hay_4":
				audio.play_sfx("hay_rustle", -5.0)
			"barn_door", "barn_escape_door", "tack_window":
				audio.play_sfx("door_creak", -6.0)

	if hold_elapsed >= hold_duration:
		var completed := hold_target
		_cancel_hold()
		_complete_interact(completed)


func _cancel_hold() -> void:
	is_holding_interact = false
	hold_target = null
	hold_elapsed = 0.0
	hold_duration = 0.0
	if hud:
		hud.set_hold_progress(0.0)


func _complete_interact(target: Object) -> void:
	if target == null:
		return
	var itype: String = target.get_meta("interact_type")

	match itype:
		"oil_can":
			lantern_oil = 100.0
			audio.play_sfx("hay_rustle", -8.0, 1.35)
			hud.show_subtitle("Topped off your storm lantern with fresh kerosene (100%).", 3.5)
			_refresh_status()
		"firewood":
			if stove_lit:
				hud.show_subtitle("The barn stove is already burning warm. You don't need firewood right now.", 3.5)
			else:
				carried_item = CarryItem.FIREWOOD
				audio.play_sfx("chop_wood", -3.0)
				hud.show_subtitle("Split a bundle of firewood. Carry it to the barn's central stove [N].")
				_refresh_todo()
				_refresh_status()
		"planks":
			if current_night < 2 or fence_repaired:
				hud.show_subtitle("Spare timber planks stacked in the woodshed.")
			else:
				carried_item = CarryItem.PLANKS
				audio.play_sfx("chop_wood", -6.0, 1.15)
				hud.show_subtitle("Picked up timber planks. Carry them to mend the broken West Fence [W].")
				_refresh_todo()
				_refresh_status()
		"west_fence":
			if current_night == 1:
				hud.show_subtitle("Sturdy perimeter fence facing the dark pines.")
			elif fence_repaired:
				hud.show_subtitle("The West Fence is nailed shut, though bare human footprints still stain the snow.")
			elif carried_item == CarryItem.PLANKS:
				carried_item = CarryItem.NONE
				fence_repaired = true
				inspected_west_fence = true
				_sync_night_props()
				audio.play_sfx("chop_wood", -2.0, 0.88)
				hud.show_subtitle("You nailed fresh planks across the broken West Fence.", 4.5)
				_refresh_todo()
				_refresh_status()
			else:
				inspected_west_fence = true
				hud.show_subtitle("Splintered rails... and bare human footprints leading toward the barn! Grab PLANKS from the Woodshed [SE].", 6.0)
				_refresh_todo()
		"frozen_well":
			if water_filled:
				hud.show_subtitle("The barn water trough is already full tonight.")
			else:
				carried_item = CarryItem.WATER_BUCKET
				audio.play_sfx("ice_break", -2.0)
				hud.show_subtitle("Shattered the well ice and drew a bucket of water. Pour it into the front-right Barn trough [N].")
				_refresh_todo()
				_refresh_status()
		"hay_source":
			if hay_filled.size() >= 4:
				hud.show_subtitle("All hay troughs inside the barn are already full.")
			else:
				carried_item = CarryItem.HAY
				audio.play_sfx("hay_rustle", -3.0)
				hud.show_subtitle("Gathered a bundle of hay. Carry it into any empty Barn wall trough [N].")
				_refresh_todo()
				_refresh_status()
		"hollow_fleece":
			if not found_hollow_fleece:
				found_hollow_fleece = true
				audio.play_sfx("horror_sting", -2.0)
				camera_shake = 0.22
				hud.show_subtitle("A HOLLOW, SHED SHEEPSKIN... IT CHANGED HOSTS LAST NIGHT! Do NOT trust whichever sheep you suspected before!", 7.0)
				_refresh_todo()
			else:
				hud.show_subtitle("An empty, blood-stained sheepskin torn open along the spine. Check Bram's Ledger [TAB].", 5.0)
		"stove":
			if stove_lit:
				if carried_item == CarryItem.FIREWOOD:
					carried_item = CarryItem.NONE
					audio.play_sfx("hay_rustle", -5.0, 0.78)
					hud.show_subtitle("Tossed the extra firewood into the stove. The embers roar brighter.")
					_refresh_todo()
					_refresh_status()
				else:
					hud.show_subtitle("The central cast-iron stove is burning warm.")
			elif carried_item == CarryItem.FIREWOOD:
				carried_item = CarryItem.NONE
				stove_lit = true
				_sync_stove_lights()
				audio.play_sfx("hay_rustle", -4.0, 0.72)
				hud.show_subtitle("You lit the central stove. Warm orange embers fill the barn aisle.")
				_refresh_todo()
				_refresh_status()
			else:
				hud.show_subtitle("The stove is ice cold. Chop firewood at the Woodshed [SE].")
		"hay_1", "hay_2", "hay_3", "hay_4":
			if hay_filled.has(itype):
				hud.show_subtitle("This trough is already full of fresh hay.")
			elif carried_item == CarryItem.HAY:
				carried_item = CarryItem.NONE
				hay_filled[itype] = true
				audio.play_sfx("hay_rustle", -3.0)
				var tpos: Vector3 = (target as Node3D).global_position
				for s in sheep_list:
					s.notify_trough_filled(tpos)
				hud.show_subtitle("Filled hay trough (%d filled). Watch which sheep come over to eat..." % hay_filled.size(), 5.0)
				_refresh_todo()
				_refresh_status()
			else:
				hud.show_subtitle("The trough is empty. Fetch a hay bundle from the Hay Shed (NW yard).")
		"water_trough":
			if water_filled:
				hud.show_subtitle("The water trough is full and clear of ice.")
			elif carried_item == CarryItem.WATER_BUCKET:
				carried_item = CarryItem.NONE
				water_filled = true
				audio.play_sfx("ice_break", -4.0, 1.25)
				var wpos: Vector3 = (target as Node3D).global_position
				for s in sheep_list:
					s.notify_trough_filled(wpos)
				hud.show_subtitle("Poured fresh water into the trough. Real sheep gather to drink.", 4.5)
				_refresh_todo()
				_refresh_status()
			else:
				hud.show_subtitle("The trough is frozen dry. Draw water from the Frozen Well (West yard).")
		"black_bell":
			bell_rung_tonight = true
			audio.play_sfx("bell_toll", -1.0)
			var bpos: Vector3 = (target as Node3D).global_position
			for s in sheep_list:
				s.notify_bell_rung(bpos)
			if current_night == 5 and micro_scares:
				micro_scares.on_night5_bell_rung()
			else:
				hud.show_subtitle("The Black Bell tolls across the valley! Hurry inside to watch how the flock reacts...", 5.5)
			_refresh_todo()
		"tack_window":
			if not window_latched:
				window_latched = true
				_update_tack_window_visual()
				audio.play_sfx("door_slam", -3.0)
				hud.show_subtitle("You slammed and latched the Tack Room window against the freezing wind.", 4.5)
				_refresh_todo()
		"tack_note":
			if not found_tack_note:
				found_tack_note = true
				_sync_night_props()
				audio.play_sfx("hay_rustle", -5.0, 1.25)
				hud.show_subtitle("Found Bram's torn page: '7 became 8... Watch their BREATH in the cold and their EYES under the lantern.' [TAB]", 6.5)
				_refresh_todo()
		"rifle_key":
			if not has_rifle_key:
				has_rifle_key = true
				_sync_night_props()
				audio.play_sfx("chop_wood", -8.0, 1.8)
				hud.show_subtitle("Picked up Bram's Brass Rifle Key! It unlocks the rifle case on the cabin desk.", 5.5)
				_refresh_todo()
				_refresh_status()
		"sheep":
			var s: SheepAgent = target.get_meta("sheep_ref")
			if not s.is_dead:
				var lan_active := lantern_on and lantern_oil > 0.0 and lantern_disabled_timer <= 0.0
				var obs := s.get_inspect_observation(lan_active, is_zooming)
				hud.show_subtitle(obs, 5.0)
				_refresh_todo()
				_check_mid_night_events()
		"lore_prop":
			if lore_props:
				lore_props.inspect(target.get_meta("lore_id"))
				_refresh_todo()
		"barn_escape_door":
			if micro_scares and micro_scares.is_n4_door_locked():
				barn_locked = false
				if barn_door_blocker_shape:
					barn_door_blocker_shape.disabled = true
				micro_scares.on_n4_door_pried()
				_refresh_todo()
		"barn_door":
			if barn_locked:
				hud.show_subtitle("The barn doors are barred shut. Return to bed in your cabin.")
			elif player.global_position.z < -1.7:
				hud.show_subtitle("Step OUTSIDE the barn into the snow before barring the doors!")
			elif _night_objectives_done():
				barn_locked = true
				if barn_door_blocker_shape:
					barn_door_blocker_shape.disabled = false
				audio.play_sfx("door_creak", -5.0)
				audio.play_sfx("door_slam", -2.0)
				hud.show_subtitle("You barred the heavy barn doors shut. Return across the yard to your cabin.", 4.5)
				_refresh_todo()
				_trigger_post_lock_hooks()
			else:
				hud.show_subtitle("Finish tonight's tasks on your TO-DO list before barring the barn.")
		"journal":
			read_journal_tonight = true
			_refresh_todo()
			state = GameState.JOURNAL
			hud.set_journal_visible(true, current_night, _get_journal_flags())
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		"rifle":
			if current_night < 5:
				hud.show_subtitle("Bram's locked wooden rifle case. You don't have the brass key yet.", 4.0)
			elif not rifle_case_unlocked:
				if has_rifle_key:
					rifle_case_unlocked = true
					_sync_night_props()
					audio.play_sfx("door_creak", -4.0, 1.3)
					hud.show_subtitle("Unlocked Bram's rifle case with the brass key! Press [E] again to take the rifle.", 5.0)
					_refresh_status()
				else:
					hud.show_subtitle("Locked tight. Find Bram's brass key in the barn's Back Tack Room.", 4.5)
			elif not has_rifle:
				has_rifle = true
				_sync_night_props()
				if rifle_viewmodel:
					rifle_viewmodel.visible = true
				audio.play_sfx("chop_wood", -8.0, 1.4)
				hud.show_subtitle("Took the hunting rifle. ONE round. Be certain of the Changeling, then press [LMB].", 6.0)
				_refresh_todo()
				_refresh_status()
			else:
				hud.show_subtitle("The rifle case is empty. Only one shot left in the chamber.")
		"bed":
			if current_night < 5:
				var ready_to_sleep := barn_locked or (current_night == 4 and micro_scares != null and micro_scares.n4_escape_completed and _night_objectives_done())
				if ready_to_sleep:
					_begin_night(current_night + 1)
				else:
					hud.show_subtitle("Finish tonight's tasks and bar the barn doors first.")
			else:
				if barn_locked or not rifle_fired:
					_trigger_ending_3()


# ---------------------------------------------------------------------------
# Interconnected Story Hooks Between Nights (Night N -> Night N+1)
# ---------------------------------------------------------------------------
func _check_mid_night_events() -> void:
	if night_hook_triggered:
		return

	# Night 2 Mid-Night Hook: Stove suddenly dies + Back Tack Room door swings open + mimic bleat from shadows!
	if current_night == 2 and _count_inspected() >= 2 and (water_filled or hay_filled.size() >= 1):
		night_hook_triggered = true
		stove_lit = false
		_sync_stove_lights()
		tack_door_open = true
		if tack_door_blocker_shape:
			tack_door_blocker_shape.disabled = true
		audio.play_sfx("horror_sting", -3.0)
		audio.play_sfx("door_creak", -2.0, 0.70)
		audio.play_3d("sheep_baa_mimic", Vector3(0.0, 1.0, -19.0), -1.0, 0.92)
		camera_shake = 0.22
		hud.show_subtitle("The stove just died — and the Back Tack Room door creaked open in the dark!", 6.5)


func _trigger_post_lock_hooks() -> void:
	# Night 1 -> Night 2 Hook: Black Bell tolls by itself + wood cracks at West Fence!
	if current_night == 1 and not night_hook_triggered:
		night_hook_triggered = true
		await get_tree().create_timer(1.2).timeout
		if state != GameState.PLAYING:
			return
		audio.play_sfx("bell_toll", -3.0, 0.84)
		audio.play_sfx("wolf_howl", -5.0)
		audio.play_3d("chop_wood", Vector3(-18.0, 1.0, 2.0), -2.0, 0.70)
		camera_shake = 0.14
		hud.show_subtitle("The Black Bell just tolled on its own... and timber cracked along the West Fence!", 6.5)

	# Night 3 -> Night 4 Hook: Ripping/tearing sound from Hay Shed outside!
	elif current_night == 3 and not night_hook_triggered:
		night_hook_triggered = true
		await get_tree().create_timer(1.1).timeout
		if state != GameState.PLAYING:
			return
		audio.play_3d("hay_rustle", Vector3(-13.5, 1.0, -10.5), 0.0, 0.65)
		audio.play_3d("sheep_baa_mimic", Vector3(-13.5, 1.0, -10.5), -2.0, 0.80)
		audio.play_sfx("horror_sting", -4.0)
		hud.show_subtitle("Something is tearing through the Hay Shed in the dark...", 6.0)


# ---------------------------------------------------------------------------
# Night 5 Rifle Shot, Full-Yard Monster Chase & 4 Endings
# ---------------------------------------------------------------------------
func _fire_rifle() -> void:
	rifle_fired = true
	rifle_recoil = 1.0
	muzzle_light.light_energy = 11.5
	audio.play_sfx("rifle_shot", -1.0)
	camera_shake = 0.24

	var space := get_world_3d().direct_space_state
	var from := camera.global_position
	var to := from + (-camera.global_transform.basis.z * 24.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := space.intersect_ray(query)

	if hit.size() > 0:
		var col = hit["collider"]
		if col and col.has_meta("sheep_ref"):
			var target_sheep: SheepAgent = col.get_meta("sheep_ref")
			if target_sheep.is_changeling:
				_trigger_ending_1(target_sheep)
				return
			else:
				_trigger_wrong_shot_monster_attack(target_sheep)
				return

	hud.show_subtitle("YOU MISSED! The chamber is empty...", 2.5)
	_trigger_wrong_shot_monster_attack(null)


func _unlock_chronicle_ending(ending_id: int) -> void:
	if chronicle_book:
		var clues: Array = lore_props.discovered.keys() if lore_props else []
		chronicle_book.unlock_ending(ending_id, clues)
		hud.set_chronicle_status(chronicle_book.is_unlocked(), chronicle_book.get_unlocked_count())


func _trigger_ending_1(changeling: SheepAgent) -> void:
	state = GameState.TRANSITION
	changeling.trigger_true_form_death()
	audio.play_sfx("monster_screech", -1.0)
	camera_shake = 0.35
	hud.show_subtitle("THE WOOL TEARS OPEN — THE CHANGELING SHRIEKS AND CRASHES DEAD TO THE FLOOR!", 4.2)
	await get_tree().create_timer(3.8).timeout
	state = GameState.ENDING
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_unlock_chronicle_ending(1)
	hud.show_ending(
		"ENDING 1 — SURVIVOR (TRUE ENDING)",
		"Your single shot tore straight through the stolen fleece.\nWith an inhuman shriek, the tall antlered creature collapsed lifeless across the barn straw.\n\nAt dawn you poured kerosene across Bram's barn and walked down the mountain alive.\nHalfway down the pass, your hand brushed something cold inside your coat pocket:\na small brass ear-tag engraved '#08'.",
		false
	)


func _trigger_wrong_shot_monster_attack(innocent: SheepAgent) -> void:
	if innocent:
		innocent.trigger_innocent_death()
		audio.play_sfx("sheep_baa_normal", -2.0, 0.72)
		hud.show_subtitle("NO! Its pupils were horizontal... YOU SHOT AN INNOCENT SHEEP!", 3.2)

	# Ensure barn doors are open so player actually has a fighting chance to sprint 21m back to the Cabin!
	barn_locked = false
	if barn_door_blocker_shape:
		barn_door_blocker_shape.disabled = true

	await get_tree().create_timer(1.1).timeout

	var real_ch: SheepAgent = sheep_list[changeling_index]
	real_ch.start_monster_chase()
	monster_chaser = real_ch
	state = GameState.CHASE

	stove_light.light_color = Color(1.0, 0.14, 0.08)
	stove_light.light_energy = 4.8
	audio.play_sfx("monster_screech", 0.0)
	audio.play_sfx("horror_sting", -1.0)
	camera_shake = 0.35
	hud.show_subtitle("THE REAL CHANGELING IS SHEDDING ITS SKIN — RUN FOR THE CABIN AND BARRICADE THE DOOR!!", 5.5)


func _on_monster_caught_player() -> void:
	chase_caught = true
	state = GameState.TRANSITION
	audio.play_sfx("monster_screech", 2.0, 1.12)
	audio.play_sfx("horror_sting", 0.0, 0.85)
	hud.trigger_blood_flash(0.85)

	var face_pos: Vector3 = monster_chaser.global_position + Vector3(0.0, 2.25, 0.0)
	camera.look_at(face_pos, Vector3.UP)
	var in_front: Vector3 = player.global_position + (-camera.global_transform.basis.z * 1.15)
	monster_chaser.global_position = Vector3(in_front.x, 0.08, in_front.z)
	monster_chaser.look_at(Vector3(player.global_position.x, 0.08, player.global_position.z), Vector3.UP)
	camera_shake = 0.65

	await get_tree().create_timer(1.15).timeout
	state = GameState.ENDING
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_unlock_chronicle_ending(2)
	hud.show_ending(
		"ENDING 2 — GUILT (BAD ENDING)",
		"Your last cartridge was wasted on an innocent sheep.\nIt didn't kill you quickly — it waited until your leather boots froze off in the snow,\nleaving two bare human tracks leading back into the dark pines.",
		true
	)


func _trigger_ending_3() -> void:
	state = GameState.TRANSITION
	hud.show_night_card("", "The cabin door slowly creaks open in the dark...")
	audio.play_sfx("door_creak", -2.0, 0.7)
	await get_tree().create_timer(2.6).timeout
	audio.play_sfx("sheep_baa_mimic", -2.0, 0.82)
	state = GameState.ENDING
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_unlock_chronicle_ending(3)
	hud.show_ending(
		"ENDING 3 — THE NEXT VESSEL (BAD ENDING)",
		"\"So cold... lend me your skin...\"\n\nNext spring, a crooked letter arrived in the village below:\n'Keep the stove burning until I return. Count them twice. There are seven. — Bram.'\nWhen the new shepherd climbed the pass, eight sheep stood waiting.",
		true
	)


func _trigger_ending_4_barricaded() -> void:
	# Must be inside cabin (z > 19.3) to slam & barricade behind you!
	if player.global_position.z < 19.25:
		hud.show_subtitle("GET INSIDE THE CABIN FIRST BEFORE BARRICADING THE DOOR!", 2.5)
		return
	cabin_barricaded = true
	if cabin_door_blocker_shape:
		cabin_door_blocker_shape.disabled = false
	state = GameState.TRANSITION
	audio.play_sfx("door_slam", 1.0, 0.88)
	camera_shake = 0.40
	hud.show_subtitle("YOU SLAMMED THE CABIN DOOR SHUT AND WEDGED THE BENCH AGAINST IT!", 3.5)
	await get_tree().create_timer(1.4).timeout
	audio.play_sfx("door_slam", 1.5, 0.62)
	audio.play_sfx("monster_screech", 0.0, 0.90)
	camera_shake = 0.50
	await get_tree().create_timer(2.2).timeout
	state = GameState.ENDING
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_unlock_chronicle_ending(4)
	hud.show_ending(
		"ENDING 4 — BARRICADED (SECRET ENDING)",
		"Heavy claws slammed against the cabin planks seconds after you dropped the bolt.\nAll night long, a voice identical to YOUR OWN whispered outside the shuttered window:\n'Open the door... it's cold out here... let me wear it...'\n\nAt dawn, only seven frozen tracks led into the pines — and a bare pair waited by the door.",
		true
	)


func _on_blackout_jumpscare_death(title: String, body: String) -> void:
	state = GameState.TRANSITION
	camera_shake = 0.90
	_cancel_hold()
	await get_tree().create_timer(1.25).timeout
	state = GameState.ENDING
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_ending(title, body, true)
