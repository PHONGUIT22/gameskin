extends Node
class_name LorePropsManager

# ---------------------------------------------------------------------------
# Modular Environmental Storytelling & Inspectable World Clues
# Keeps lore discovery cleanly isolated from main.gd.
# ---------------------------------------------------------------------------

var audio: AudioManager
var hud: GameHUD

var node_frozen_boot: Node3D = null
var node_claw_marks: Node3D = null
var node_pegboard: Node3D = null
var node_bullet_scar: Node3D = null
var node_pocket_watch: Node3D = null

var discovered: Dictionary = {}
var clues_found_tonight: int = 0


func setup(parent_root: Node3D, map_root: Node3D, audio_mgr: AudioManager, hud_ref: GameHUD) -> void:
	audio = audio_mgr
	hud = hud_ref

	if map_root:
		node_frozen_boot = _find_node(map_root, "Night2_FrozenBoot")
		node_claw_marks = _find_node(map_root, "Door_ClawMarks")
		node_pegboard = _find_node(map_root, "Tack_Pegboard")
		node_bullet_scar = _find_node(map_root, "Tack_BulletScar")
		node_pocket_watch = _find_node(map_root, "Night4_PocketWatch")

	# Register dedicated lore interactables (collision_layer = 2)
	_add_lore_trigger(parent_root, "frozen_boot", Vector3(-18.2, 0.35, 1.35), Vector3(1.15, 0.90, 1.15))
	_add_lore_trigger(parent_root, "claw_marks", Vector3(-1.35, 1.35, -1.35), Vector3(1.15, 1.65, 1.15))
	_add_lore_trigger(parent_root, "pegboard", Vector3(-6.0, 1.72, -23.55), Vector3(1.55, 1.15, 0.90))
	_add_lore_trigger(parent_root, "bullet_scar", Vector3(3.2, 2.05, -23.55), Vector3(1.15, 1.15, 0.95))
	_add_lore_trigger(parent_root, "pocket_watch", Vector3(-12.35, 0.35, -12.05), Vector3(1.05, 0.90, 1.05))


func _find_node(root: Node, target: String) -> Node3D:
	if root.name == target and root is Node3D:
		return root
	for c in root.get_children():
		var found := _find_node(c, target)
		if found:
			return found
	return null


func _add_lore_trigger(parent_root: Node3D, lore_id: String, pos: Vector3, sz: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 2
	body.collision_mask = 0
	body.set_meta("interact_type", "lore_prop")
	body.set_meta("lore_id", lore_id)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = sz
	cs.shape = box
	body.add_child(cs)
	parent_root.add_child(body)


func reset_all() -> void:
	discovered.clear()
	clues_found_tonight = 0


func begin_night(night: int) -> void:
	clues_found_tonight = 0
	sync_for_night(night)


func sync_for_night(night: int) -> void:
	if node_frozen_boot:
		node_frozen_boot.visible = (night >= 2)
	if node_claw_marks:
		node_claw_marks.visible = (night >= 2)
	if node_pegboard:
		node_pegboard.visible = (night >= 3)
	if node_bullet_scar:
		node_bullet_scar.visible = (night >= 3)
	if node_pocket_watch:
		node_pocket_watch.visible = (night >= 4)


func is_lore_active(lore_id: String, night: int) -> bool:
	match lore_id:
		"frozen_boot", "claw_marks":
			return night >= 2
		"pegboard", "bullet_scar":
			return night >= 3
		"pocket_watch":
			return night >= 4
		_:
			return false


func get_prompt_label(lore_id: String) -> String:
	match lore_id:
		"frozen_boot":
			return "EXAMINE FROZEN BOOT"
		"claw_marks":
			return "EXAMINE SCRATCHES ON DOOR"
		"pegboard":
			return "EXAMINE EAR-TAG PEGBOARD"
		"bullet_scar":
			return "EXAMINE BULLET HOLE IN BEAM"
		"pocket_watch":
			return "EXAMINE POCKET WATCH IN WOOL"
		_:
			return "EXAMINE CLUE"


func inspect(lore_id: String) -> bool:
	var is_new := not discovered.has(lore_id)
	discovered[lore_id] = true
	if is_new:
		clues_found_tonight += 1
		audio.play_sfx("horror_sting", -5.0, 0.94)

	var line := ""
	match lore_id:
		"frozen_boot":
			line = "Bram's left leather boot, laced tight and frozen solid... yet the footprints walking into the barn are bare human feet."
		"claw_marks":
			line = "Deep, torn fingernail gouges raked down the INSIDE of the barn door. Someone was trapped in here trying to claw out."
		"pegboard":
			line = "Seven numbered brass ear-tags hang neatly. Beside them, an 8th iron nail was hammered crookedly — with 'IIII III' scratched frantically underneath."
		"bullet_scar":
			line = "A fresh rifle slug splintered the Tack Room timber. One spent brass casing lies beneath it. Bram only had two shells... and missed."
		"pocket_watch":
			line = "Tangled inside the bloody hollow fleece: Bram's cracked brass pocket watch, stopped at 11:42 PM. He never went down the mountain."
	if hud and line != "":
		hud.show_subtitle(line, 6.5)
	return is_new


func get_discovered_count() -> int:
	return discovered.size()


func get_evidence_summary() -> String:
	if discovered.is_empty():
		return "\n\n[RECOVERED PHYSICAL EVIDENCE]\n(None yet — inspect strange details around the Barn, Fence, and Hay Shed.)"
	var out: PackedStringArray = ["\n\n[RECOVERED PHYSICAL EVIDENCE]"]
	if discovered.has("frozen_boot"):
		out.append("- FROZEN BOOT (West Fence): Bram's boot left behind where bare human tracks begin.")
	if discovered.has("claw_marks"):
		out.append("- BARN DOOR GOUGES: Fingernail claw marks on the INSIDE face of the heavy door.")
	if discovered.has("pegboard"):
		out.append("- TACK ROOM PEGBOARD: 7 brass tags + a crooked 8th nail & trembling tally scratches.")
	if discovered.has("bullet_scar"):
		out.append("- RIFLE SLUG SCAR: Bram already fired one shot into the Tack Room wall and missed.")
	if discovered.has("pocket_watch"):
		out.append("- CRACKED WATCH (Hay Shed): Bram's watch inside the shed skin, stopped at 11:42 PM.")
	return "\n".join(out)
