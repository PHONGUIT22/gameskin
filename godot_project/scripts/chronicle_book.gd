extends CanvasLayer
class_name ChronicleBook

# ---------------------------------------------------------------------------
# Modular "Shepherd's Diary" (Chronicle Book)
# - Unlocks permanently once ANY story Ending (1..4) is cleared.
# - Page 1: First-person chronicle covering everything done & witnessed in Nights 1-4.
# - Page 2: Night 5 branching diagram + 4 Ending branches unlocked as discovered.
# ---------------------------------------------------------------------------

signal closed

var save_path: String = "user://winter_fold_chronicle.json"
var unlocked_endings: Array[int] = []
var recorded_clues: Array[String] = []

var ui_font: Font
var title_font: Font

var root_rect: ColorRect
var header_lbl: Label
var btn_page_nights: Button
var btn_page_branches: Button
var nights_view: HBoxContainer
var branches_view: VBoxContainer
var left_body: Label
var right_body: Label
var branch_tree_lbl: Label
var branch_detail_lbl: Label
var branch_btns: Array[Button] = []
var branch_status_lbls: Array[Label] = []

var active_page: int = 0 # 0 = Nights 1-4 Log, 1 = Night 5 Endings Branches
var selected_branch: int = 1


func setup(custom_save_path: String = "") -> void:
	layer = 22
	if custom_save_path != "":
		save_path = custom_save_path

	var loaded_font: Font = load("res://assets/fonts/SpecialElite.ttf")
	if loaded_font:
		ui_font = loaded_font
		title_font = loaded_font
	else:
		var fb := SystemFont.new()
		fb.font_names = PackedStringArray(["Verdana", "Tahoma", "Trebuchet MS", "Arial", "Sans-Serif"])
		fb.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		fb.hinting = TextServer.HINTING_LIGHT
		ui_font = fb
		title_font = fb

	load_progress()
	_build_ui()


func load_progress() -> void:
	unlocked_endings.clear()
	recorded_clues.clear()
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	if not f:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		for e in parsed.get("endings", []):
			var ei := int(e)
			if ei >= 1 and ei <= 4 and not unlocked_endings.has(ei):
				unlocked_endings.append(ei)
		unlocked_endings.sort()
		for c in parsed.get("clues", []):
			var cs := str(c)
			if cs != "" and not recorded_clues.has(cs):
				recorded_clues.append(cs)


func save_progress() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if not f:
		return
	var data := {
		"endings": unlocked_endings,
		"clues": recorded_clues,
	}
	f.store_string(JSON.stringify(data))
	f.close()


func is_unlocked() -> bool:
	return unlocked_endings.size() > 0


func has_ending(ending_id: int) -> bool:
	return unlocked_endings.has(ending_id)


func get_unlocked_count() -> int:
	return unlocked_endings.size()


func unlock_ending(ending_id: int, clues: Array = []) -> bool:
	var is_new := false
	if ending_id >= 1 and ending_id <= 4 and not unlocked_endings.has(ending_id):
		unlocked_endings.append(ending_id)
		unlocked_endings.sort()
		is_new = true
	for c in clues:
		var cs := str(c)
		if cs != "" and not recorded_clues.has(cs):
			recorded_clues.append(cs)
	if is_new:
		selected_branch = ending_id
	save_progress()
	_refresh_content()
	return is_new


func is_open() -> bool:
	return root_rect != null and root_rect.visible


func open_book(open_to_branches: bool = false) -> void:
	if not is_unlocked() or root_rect == null:
		return
	if open_to_branches:
		active_page = 1
	if unlocked_endings.size() > 0 and not has_ending(selected_branch):
		selected_branch = unlocked_endings[0]
	_refresh_content()
	root_rect.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_book() -> void:
	if root_rect and root_rect.visible:
		root_rect.visible = false
		closed.emit()


func _make_lbl(txt: String, size: int, col: Color, bold: bool = false, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", title_font if bold else ui_font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l


func _make_btn(txt: String, size: int = 15) -> Button:
	var b := Button.new()
	b.text = txt
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", title_font)
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", Color(0.86, 0.84, 0.78))
	b.add_theme_color_override("font_hover_color", Color(0.92, 0.34, 0.28))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	return b


func _build_ui() -> void:
	root_rect = ColorRect.new()
	root_rect.color = Color(0.02, 0.02, 0.02, 0.99)
	root_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_rect.visible = false
	add_child(root_rect)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 62)
	margin.add_theme_constant_override("margin_right", 62)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 32)
	root_rect.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 16)
	margin.add_child(outer)

	header_lbl = _make_lbl("SHEPHERD'S DIARY", 30, Color(0.95, 0.88, 0.72), true, false)
	outer.add_child(header_lbl)

	# Navigation tabs row
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 28)
	outer.add_child(nav)

	btn_page_nights = _make_btn("[ I. NIGHTS 1-4 DIARY ]", 21)
	btn_page_nights.pressed.connect(func():
		active_page = 0
		_refresh_content()
	)
	nav.add_child(btn_page_nights)

	btn_page_branches = _make_btn("[ II. NIGHT 5: 4 ENDING BRANCHES ]", 21)
	btn_page_branches.pressed.connect(func():
		active_page = 1
		_refresh_content()
	)
	nav.add_child(btn_page_branches)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(spacer)

	var btn_close := _make_btn("[ CLOSE (B / ESC) ]", 19)
	btn_close.pressed.connect(func(): close_book())
	nav.add_child(btn_close)

	# Page 1: Nights 1-4 Dual-Column Open Book
	nights_view = HBoxContainer.new()
	nights_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nights_view.add_theme_constant_override("separation", 44)
	outer.add_child(nights_view)

	var sc_left := ScrollContainer.new()
	sc_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nights_view.add_child(sc_left)

	left_body = _make_lbl("", 20, Color(0.90, 0.88, 0.82), false, true)
	left_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_left.add_child(left_body)

	var sc_right := ScrollContainer.new()
	sc_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nights_view.add_child(sc_right)

	right_body = _make_lbl("", 20, Color(0.88, 0.84, 0.76), false, true)
	right_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_right.add_child(right_body)

	# Page 2: Night 5 Aligned 4-Branch Tree + Ending Detail
	branches_view = VBoxContainer.new()
	branches_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	branches_view.add_theme_constant_override("separation", 12)
	branches_view.visible = false
	outer.add_child(branches_view)

	branch_tree_lbl = _make_lbl("", 19, Color(0.86, 0.84, 0.78), false, true)
	branch_tree_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	branches_view.add_child(branch_tree_lbl)

	var stem_lbl := _make_lbl("|", 17, Color(0.65, 0.62, 0.54), false, false)
	stem_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	branches_view.add_child(stem_lbl)

	var br_row := HBoxContainer.new()
	br_row.add_theme_constant_override("separation", 0)
	branches_view.add_child(br_row)

	branch_btns.clear()
	branch_status_lbls.clear()
	for idx in range(1, 5):
		var col_box := VBoxContainer.new()
		col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_box.alignment = BoxContainer.ALIGNMENT_CENTER
		col_box.add_theme_constant_override("separation", 4)
		br_row.add_child(col_box)

		# Resolution-independent horizontal tree bar segments that meet outer stems cleanly
		var seg_row := HBoxContainer.new()
		seg_row.add_theme_constant_override("separation", 0)
		col_box.add_child(seg_row)
		for half_i in range(2):
			var seg := ColorRect.new()
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seg.custom_minimum_size = Vector2(0, 1)
			var show_seg := not ((idx == 1 and half_i == 0) or (idx == 4 and half_i == 1))
			seg.color = Color(0.65, 0.62, 0.54, 0.85 if show_seg else 0.0)
			seg_row.add_child(seg)

		var drop := _make_lbl("|", 17, Color(0.65, 0.62, 0.54), false, false)
		drop.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col_box.add_child(drop)

		var b := _make_btn("", 20)
		var captured_idx := idx
		b.pressed.connect(func():
			selected_branch = captured_idx
			_refresh_content()
		)
		col_box.add_child(b)
		branch_btns.append(b)

		var st := _make_lbl("", 16, Color(0.55, 0.55, 0.55), false, false)
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col_box.add_child(st)
		branch_status_lbls.append(st)

	var sc_br := ScrollContainer.new()
	sc_br.size_flags_vertical = Control.SIZE_EXPAND_FILL
	branches_view.add_child(sc_br)

	branch_detail_lbl = _make_lbl("", 21, Color(0.93, 0.90, 0.84), false, true)
	branch_detail_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_br.add_child(branch_detail_lbl)


func _refresh_content() -> void:
	if not root_rect:
		return
	var cnt := get_unlocked_count()
	header_lbl.text = "MY CHRONICLE AT WINTER FOLD   |   ENDINGS RECORDED: %d / 4" % cnt

	btn_page_nights.add_theme_color_override("font_color", Color(0.96, 0.84, 0.56) if active_page == 0 else Color(0.68, 0.68, 0.68))
	btn_page_branches.add_theme_color_override("font_color", Color(0.96, 0.84, 0.56) if active_page == 1 else Color(0.68, 0.68, 0.68))

	nights_view.visible = (active_page == 0)
	branches_view.visible = (active_page == 1)

	if active_page == 0:
		left_body.text = _get_nights_1_2_text()
		right_body.text = _get_nights_3_4_text()
	else:
		branch_tree_lbl.text = _get_branch_tree_text()
		for idx in range(4):
			var e_id := idx + 1
			var is_u := has_ending(e_id)
			var names: PackedStringArray = ["SURVIVOR", "GUILT", "NEXT VESSEL", "BARRICADED"]
			var tag: String = names[idx] if is_u else "???"
			branch_btns[idx].text = "[%d] %s" % [e_id, tag]
			var col := Color(0.94, 0.34, 0.28) if selected_branch == e_id else (Color(0.95, 0.86, 0.60) if is_u else Color(0.45, 0.45, 0.45))
			branch_btns[idx].add_theme_color_override("font_color", col)
			if idx < branch_status_lbls.size():
				branch_status_lbls[idx].text = "(UNLOCKED)" if is_u else "(LOCKED)"
				branch_status_lbls[idx].add_theme_color_override("font_color", Color(0.86, 0.78, 0.56) if is_u else Color(0.45, 0.45, 0.45))
		branch_detail_lbl.text = _get_branch_detail_text(selected_branch)


func _get_nights_1_2_text() -> String:
	var out: PackedStringArray = []
	out.append("=== PROLOGUE — THE CROOKED LETTER ===")
	out.append("Three months behind on rent, with pockets empty and winter closing in, I didn't ask questions when a crooked letter offered a free mountain farm:")
	out.append("\"Keep the stove burning until I return. Count them twice. There are seven. — Bram.\"")
	out.append("A warm cabin, stacked firewood, and seven sheep left unguarded on Oakhaven Pass. I thought I'd stumbled onto the luckiest break of my life—never stopping to wonder why a man would abandon his livelihood without taking a single coin.")

	out.append("\n=== NIGHT 1 — ARRIVAL ===")
	out.append("I climbed the snowbound pass into Oakhaven Fold. Bram's ledger on the cabin desk repeated the same blunt rules: keep the central stove fed, bring hay and water, bar the heavy barn doors every night, and count seven sheep.")
	out.append("That first evening felt ordinary apart from the wind. I chopped firewood in the Woodshed [SE], lit the cast-iron stove in the Barn, hauled two bundles of hay from the Hay Shed [NW], checked three ewes under my storm lantern, and bolted the doors before sleeping.")

	out.append("\n=== NIGHT 2 — TRACKS IN THE SNOW ===")
	out.append("Something changed before sunset. The cast-iron Black Bell in the East yard had tolled on its own in the night, and timber along the West fence was splintered inward.")
	out.append("Worse were the tracks: bare human footprints marching cleanly out of the broken fence through deep snow straight toward the Barn entrance — as if whatever climbed out of its boots didn't feel the frost.")
	out.append("I hauled spare planks from the Woodshed to mend the fence, shattered ice over the Frozen Well [W] to fill the water trough, and fed two hay troughs to see who refused to eat. Halfway through the chores inside the Barn, the stove died in an instant, the Back Tack Room door creaked open by itself, and a flat, hollow bleat answered from the dark.")
	return "\n".join(out)


func _get_nights_3_4_text() -> String:
	var out: PackedStringArray = []
	out.append("=== NIGHT 3 — SEVEN BECAME EIGHT ===")
	out.append("Cold wind poured straight through the Barn — the stove was dead again and the Tack Room shutters stood unlatched. Inside the back room I barred the window and found Bram's torn ledger page: 'I counted twice. 7 sheep became 8. Do not look at its feet.' Halfway down, his handwriting snapped violently into another hand.")
	out.append("Then EVERY lamp across the farm failed at once. In the pitch dark, an antlered silhouette stalked behind my back whenever the lantern flickered; only swinging my beam straight into it forced it back long enough to inspect the flock and relight the stove. Worse, the eighth sheep had learned to mimic frosty breath unless I cornered it with my zoomed beam. Even after barring all eight inside, three slow knocks echoed outside my cabin door.")

	out.append("\n=== NIGHT 4 — HOLLOW FLEECE ===")
	out.append("A tearing sound dragged me out to the Hay Shed [NW], where I found a hollow, blood-soaked sheepskin lying in the straw. The parasite had discarded its rotting host and slipped inside a NEW sheep in the herd.")
	out.append("I tolled the Black Bell [E], re-examined the stunned flock, and pushed into the Tack Room to grab Bram's Brass Rifle Key. Taking the key went quietly — until I stepped back into the Barn. The heavy double doors slammed shut on their own and every light went dead. With something lunging behind me, I held the door beam to pry open the exit and sprinted across the yard until it shrieked and vanished behind the pines at my cabin threshold.")

	out.append("\n--- CLUES NOTED IN FIELDWORK ---")
	var clue_lines := {
		"frozen_boot": "- West Fence Boot: Bram's left leather boot, abandoned right where bare tracks start.",
		"claw_marks": "- Barn Door Gouges: Human fingernails tore deep grooves down the INSIDE face.",
		"pegboard": "- Tack Room Pegboard: 7 brass ear-tags, plus a crooked 8th iron nail & frantic tallies.",
		"bullet_scar": "- Beam Bullet Scar: A spent casing beneath fresh splinters — Bram missed his first shot.",
		"pocket_watch": "- Hay Shed Watch: Bram's cracked pocket watch inside the fleece, stopped at 11:42 PM.",
	}
	var added_clue := false
	for cid in ["frozen_boot", "claw_marks", "pegboard", "bullet_scar", "pocket_watch"]:
		if recorded_clues.has(cid):
			out.append(clue_lines[cid])
			added_clue = true
	if not added_clue:
		out.append("(Inspect strange physical clues in Nights 2-4 to fill this margin note.)")
	return "\n".join(out)


func _get_branch_tree_text() -> String:
	return "NIGHT 5 — THE NEW MOON (TOTAL BLACKOUT)  ->  Unlock Rifle  ->  Ring BLACK BELL in dark yard"


func _get_branch_detail_text(branch_id: int) -> String:
	if not has_ending(branch_id):
		return (
			"=== BRANCH %d — ??? (UNRECORDED FATE) ===\n\n" % branch_id +
			"The pages after Midnight of the New Moon remain torn out for this path.\n" +
			"Reach Ending %d on Night 5 to inscribe what became of you inside this diary." % branch_id
		)
	match branch_id:
		1:
			return (
				"=== BRANCH 1 — SURVIVOR (TRUE ENDING) ===\n\n" +
				"Every lamp across the valley was dead under the New Moon, so I took Bram's rifle — one cartridge left — and walked straight through the blizzard to pull the Black Bell rope myself.\n\n" +
				"Under cold moonlight breaking the snow, seven real ewes crowded toward the stove while the eighth froze dead still, round human pupils unblinking and no frost rising from its nostrils.\n" +
				"I steadied the barrel and pulled the trigger. Its stolen wool split apart with an inhuman shriek as the tall antlered corpse crashed lifeless onto the straw. At dawn I drenched Bram's barn in kerosene and walked down the pass alive — until my fingers brushed something small and cold in my coat pocket: a brass ear-tag stamped '#08'."
			)
		2:
			return (
				"=== BRANCH 2 — GUILT (BAD ENDING) ===\n\n" +
				"After ringing the Black Bell in the blackout, paranoia clouded my eyes under the lantern glare. My single rifle shot struck true — only to pierce the chest of an innocent ewe with horizontal pupils.\n\n" +
				"Behind me, something laughed in a cracking human throat and tore off its fleece. I sprinted through the snow for the Cabin door, lungs burning, but the blizzard slowed my boots a heartbeat too long.\n" +
				"Searchers later found my boots upright in the drift... and two bare human footprints heading uphill toward the pines."
			)
		3:
			return (
				"=== BRANCH 3 — THE NEXT VESSEL (BAD ENDING) ===\n\n" +
				"Under the New Moon blackout, my nerve broke. Whether I barred the Barn doors without firing or crawled straight into the Cabin bunk without unmasking the eighth sheep, I chose to close my eyes.\n\n" +
				"Past midnight, the wooden latch on my own Cabin door lifted softly. From the dark corner came a voice almost like mine: 'So cold... lend me your skin...'\n" +
				"The next spring, a cramped letter reached the village below, signed in Bram's stolen hand: 'Count them twice. Keep the stove warm. Seven sheep.'"
			)
		4:
			return (
				"=== BRANCH 4 — BARRICADED (SECRET ENDING) ===\n\n" +
				"I wasted Bram's last round on an innocent sheep in the dark Barn. As the real Changeling burst out of its skin behind me, I bolted through the doorway and ran blindly across twenty yards of wind.\n\n" +
				"By sheer panic I cleared the Cabin porch with claws scraping the wood at my heels, slammed the door shut, and jammed the wooden bench underneath the latch.\n" +
				"It battered the timbers for hours, then whispered outside the shuttered window in MY OWN VOICE: 'Open the door... it's cold out here...' When daylight finally bled through the cracks, seven trails led into the pines — and bare footprints waited right outside my door."
			)
		_:
			return ""
