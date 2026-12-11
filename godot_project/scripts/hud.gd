extends CanvasLayer
class_name GameHUD

signal play_pressed
signal prologue_continue_pressed
signal retry_night_pressed
signal chronicle_pressed
signal quit_pressed

var ui_font: Font
var title_font: Font

var title_root: ColorRect
var prologue_root: ColorRect
var todo_label: Label
var night_label: Label
var compass_label: Label
var oil_label: Label
var carry_label: Label
var prompt_label: Label
var chevron_label: Label
var hold_bar_bg: ColorRect
var hold_bar_fill: ColorRect
var subtitle_label: Label
var controls_hint: Label
var hud_root: Control

# Journal / Field Ledger Overlay
var journal_root: ColorRect
var journal_text: Label
var guide_text: Label

# Night Fade / Ending / Retry Screen
var fade_rect: ColorRect
var fade_title: Label
var fade_body: Label
var end_buttons: HBoxContainer
var btn_retry_night: Button
var btn_play_again: Button
var btn_title_chronicle: Button
var btn_end_chronicle: Button
var blood_flash: ColorRect

var subtitle_timer: float = 0.0


func _ready() -> void:
	layer = 10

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

	_build_hud()
	_build_journal()
	_build_fade_and_endings()
	_build_prologue()
	_build_blood_flash()
	_build_title_screen()


func _style_raw_label(lbl: Label, size: int, col: Color = Color(0.95, 0.95, 0.95), is_bold: bool = false, outline: int = 1) -> void:
	lbl.add_theme_font_override("font", title_font if is_bold else ui_font)
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	var thin_outline := mini(outline, 1)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.80))
	lbl.add_theme_constant_override("outline_size", thin_outline)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)


func _build_blood_flash() -> void:
	blood_flash = ColorRect.new()
	blood_flash.color = Color(0.55, 0.02, 0.02, 0.0)
	blood_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	blood_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(blood_flash)


func trigger_blood_flash(alpha: float = 0.72) -> void:
	if blood_flash:
		blood_flash.color.a = alpha


func _make_bare_button(text: String, size: int) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.add_theme_font_override("font", title_font)
	btn.add_theme_font_size_override("font_size", size)
	btn.add_theme_color_override("font_color", Color(0.90, 0.90, 0.90))
	btn.add_theme_color_override("font_hover_color", Color(0.88, 0.28, 0.24))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	btn.focus_mode = Control.FOCUS_NONE
	return btn


func _build_title_screen() -> void:
	title_root = ColorRect.new()
	title_root.color = Color(0.0, 0.0, 0.0, 1.0)
	title_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(title_root)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 18)
	title_root.add_child(vbox)

	var title := Label.new()
	title.text = "W I N T E R   F O L D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_raw_label(title, 58, Color(0.95, 0.94, 0.90), false, 0)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "THE BLACK BELL"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_raw_label(sub, 24, Color(0.62, 0.62, 0.62), false, 0)
	vbox.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 32)
	vbox.add_child(spacer)

	var btn_play := _make_bare_button("[ PLAY ]", 28)
	btn_play.pressed.connect(func(): play_pressed.emit())
	vbox.add_child(btn_play)

	btn_title_chronicle = _make_bare_button("[ MY DIARY — LOCKED (CLEAR 1 ENDING) ]", 22)
	btn_title_chronicle.disabled = true
	btn_title_chronicle.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.45))
	btn_title_chronicle.pressed.connect(func(): chronicle_pressed.emit())
	vbox.add_child(btn_title_chronicle)

	var btn_quit := _make_bare_button("[ QUIT ]", 24)
	btn_quit.pressed.connect(func(): quit_pressed.emit())
	vbox.add_child(btn_quit)


func _build_hud() -> void:
	hud_root = Control.new()
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.visible = false
	add_child(hud_root)

	# 1. Top-left bare white TO-DO list (NO rectangular box!)
	var top_left := VBoxContainer.new()
	top_left.position = Vector2(26, 20)
	top_left.add_theme_constant_override("separation", 6)
	hud_root.add_child(top_left)

	night_label = Label.new()
	night_label.text = "NIGHT 1"
	_style_raw_label(night_label, 25, Color(0.97, 0.97, 0.97), true, 1)
	top_left.add_child(night_label)

	todo_label = Label.new()
	todo_label.text = "TO-DO:"
	_style_raw_label(todo_label, 20, Color(0.93, 0.93, 0.93), false, 1)
	top_left.add_child(todo_label)

	# 2. Top-center bare compass + area name (NO rectangular box!)
	compass_label = Label.new()
	compass_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	compass_label.offset_top = 20
	compass_label.offset_bottom = 54
	compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	compass_label.text = "N  -  SHEPHERD'S CABIN"
	_style_raw_label(compass_label, 20, Color(0.88, 0.88, 0.88, 0.90), true, 1)
	hud_root.add_child(compass_label)

	# 3. Top-right bare Lantern & Carry text (NO rectangular box!)
	var top_right := VBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -540
	top_right.offset_top = 20
	top_right.offset_right = -26
	top_right.offset_bottom = 120
	top_right.custom_minimum_size = Vector2(514, 0)
	top_right.add_theme_constant_override("separation", 6)
	hud_root.add_child(top_right)

	oil_label = Label.new()
	oil_label.size_flags_horizontal = Control.SIZE_FILL
	oil_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	oil_label.text = "LANTERN [ON]: 100%"
	_style_raw_label(oil_label, 20, Color(0.95, 0.85, 0.62), true, 1)
	top_right.add_child(oil_label)

	carry_label = Label.new()
	carry_label.size_flags_horizontal = Control.SIZE_FILL
	carry_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	carry_label.text = ""
	_style_raw_label(carry_label, 20, Color(0.88, 0.95, 0.85), false, 1)
	top_right.add_child(carry_label)

	# 4. Center bare interaction label + 'v' / '.' reticle (NO rectangular box!)
	var center_box := VBoxContainer.new()
	center_box.set_anchors_preset(Control.PRESET_CENTER)
	center_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 4)
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(center_box)

	prompt_label = Label.new()
	prompt_label.text = ""
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_raw_label(prompt_label, 23, Color(0.97, 0.97, 0.97), true, 1)
	center_box.add_child(prompt_label)

	chevron_label = Label.new()
	chevron_label.text = "."
	chevron_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_raw_label(chevron_label, 22, Color(0.92, 0.92, 0.92, 0.82), true, 1)
	center_box.add_child(chevron_label)

	var bar_holder := CenterContainer.new()
	bar_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_box.add_child(bar_holder)

	hold_bar_bg = ColorRect.new()
	hold_bar_bg.custom_minimum_size = Vector2(180, 8)
	hold_bar_bg.color = Color(0.05, 0.05, 0.05, 0.85)
	hold_bar_bg.visible = false
	bar_holder.add_child(hold_bar_bg)

	hold_bar_fill = ColorRect.new()
	hold_bar_fill.position = Vector2(2, 2)
	hold_bar_fill.size = Vector2(0, 4)
	hold_bar_fill.color = Color(0.95, 0.95, 0.95, 1.0)
	hold_bar_bg.add_child(hold_bar_fill)

	# 5. Bottom-center stark bare subtitle (NO box!)
	subtitle_label = Label.new()
	subtitle_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	subtitle_label.offset_left = 70
	subtitle_label.offset_right = -70
	subtitle_label.offset_top = -114
	subtitle_label.offset_bottom = -40
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_style_raw_label(subtitle_label, 22, Color(0.96, 0.95, 0.92), false, 1)
	hud_root.add_child(subtitle_label)

	# 6. Bottom-right bare key reminder
	controls_hint = Label.new()
	controls_hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	controls_hint.offset_left = -1040
	controls_hint.offset_top = -38
	controls_hint.offset_right = -24
	controls_hint.offset_bottom = -10
	controls_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	controls_hint.text = "[E] USE/HOLD   [Q] DROP   [RMB] ZOOM   [F] LANTERN   [TAB] LEDGER"
	_style_raw_label(controls_hint, 17, Color(0.75, 0.75, 0.75, 0.90), false, 1)
	hud_root.add_child(controls_hint)


func _build_journal() -> void:
	journal_root = ColorRect.new()
	journal_root.color = Color(0.02, 0.02, 0.02, 0.95)
	journal_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	journal_root.visible = false
	add_child(journal_root)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 72)
	margin.add_theme_constant_override("margin_right", 72)
	margin.add_theme_constant_override("margin_top", 46)
	margin.add_theme_constant_override("margin_bottom", 44)
	journal_root.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 18)
	margin.add_child(outer)

	var hdr := Label.new()
	hdr.text = "BRAM'S LEDGER — OAKHAVEN WINTER FOLD"
	_style_raw_label(hdr, 30, Color(0.94, 0.90, 0.82), true, 0)
	outer.add_child(hdr)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 44)
	outer.add_child(cols)

	var sc_j := ScrollContainer.new()
	sc_j.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_j.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc_j.size_flags_stretch_ratio = 1.25
	cols.add_child(sc_j)

	journal_text = Label.new()
	journal_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	journal_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_style_raw_label(journal_text, 20, Color(0.88, 0.86, 0.82), false, 0)
	sc_j.add_child(journal_text)

	var sc_g := ScrollContainer.new()
	sc_g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc_g.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc_g.size_flags_stretch_ratio = 0.95
	cols.add_child(sc_g)

	guide_text = Label.new()
	guide_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_style_raw_label(guide_text, 20, Color(0.82, 0.80, 0.74), false, 0)
	sc_g.add_child(guide_text)

	var foot := Label.new()
	foot.text = "[ PRESS TAB OR ESC TO CLOSE ]"
	_style_raw_label(foot, 18, Color(0.62, 0.62, 0.62), false, 0)
	outer.add_child(foot)


func _build_fade_and_endings() -> void:
	fade_rect = ColorRect.new()
	fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.visible = false
	add_child(fade_rect)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 22)
	fade_rect.add_child(vbox)

	fade_title = Label.new()
	fade_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_raw_label(fade_title, 46, Color(0.95, 0.95, 0.95), true, 0)
	vbox.add_child(fade_title)

	fade_body = Label.new()
	fade_body.custom_minimum_size = Vector2(920, 0)
	fade_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fade_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	_style_raw_label(fade_body, 23, Color(0.86, 0.86, 0.84), false, 0)
	vbox.add_child(fade_body)

	end_buttons = HBoxContainer.new()
	end_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	end_buttons.add_theme_constant_override("separation", 36)
	end_buttons.visible = false
	vbox.add_child(end_buttons)

	btn_retry_night = _make_bare_button("[ RETRY NIGHT ]", 24)
	btn_retry_night.pressed.connect(func(): retry_night_pressed.emit())
	btn_retry_night.visible = false
	end_buttons.add_child(btn_retry_night)

	btn_end_chronicle = _make_bare_button("[ MY DIARY ]", 24)
	btn_end_chronicle.pressed.connect(func(): chronicle_pressed.emit())
	btn_end_chronicle.visible = false
	end_buttons.add_child(btn_end_chronicle)

	btn_play_again = _make_bare_button("[ PLAY AGAIN ]", 24)
	btn_play_again.pressed.connect(func(): play_pressed.emit())
	end_buttons.add_child(btn_play_again)

	var btn_quit := _make_bare_button("[ QUIT ]", 24)
	btn_quit.pressed.connect(func(): quit_pressed.emit())
	end_buttons.add_child(btn_quit)


func _process(delta: float) -> void:
	if subtitle_timer > 0.0:
		subtitle_timer -= delta
		if subtitle_timer <= 0.0:
			subtitle_label.text = ""
	if blood_flash and blood_flash.color.a > 0.0:
		blood_flash.color.a = move_toward(blood_flash.color.a, 0.0, delta * 1.4)


func show_title() -> void:
	title_root.visible = true
	if prologue_root:
		prologue_root.visible = false
	hud_root.visible = false
	journal_root.visible = false
	fade_rect.visible = false


func _build_prologue() -> void:
	prologue_root = ColorRect.new()
	prologue_root.color = Color(0.0, 0.0, 0.0, 1.0)
	prologue_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	prologue_root.visible = false
	add_child(prologue_root)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 22)
	prologue_root.add_child(vbox)

	var p1 := Label.new()
	p1.custom_minimum_size = Vector2(920, 0)
	p1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p1.autowrap_mode = TextServer.AUTOWRAP_WORD
	p1.text = "Three months behind on rent, with pockets empty and winter closing in, I didn't ask questions when a crooked letter offered a free mountain farm."
	_style_raw_label(p1, 23, Color(0.86, 0.86, 0.84), false, 0)
	vbox.add_child(p1)

	var q := Label.new()
	q.custom_minimum_size = Vector2(920, 0)
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	q.autowrap_mode = TextServer.AUTOWRAP_WORD
	q.text = "\"Keep the stove burning until I return. Count them twice. There are seven. — Bram.\""
	_style_raw_label(q, 26, Color(0.95, 0.86, 0.62), true, 0)
	vbox.add_child(q)

	var p2 := Label.new()
	p2.custom_minimum_size = Vector2(920, 0)
	p2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p2.autowrap_mode = TextServer.AUTOWRAP_WORD
	p2.text = "A warm cabin, stacked firewood, and seven sheep left unguarded on Oakhaven Pass. I thought I'd stumbled onto the luckiest break of my life—never stopping to wonder why a man would abandon his livelihood without taking a single coin."
	_style_raw_label(p2, 23, Color(0.86, 0.86, 0.84), false, 0)
	vbox.add_child(p2)

	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 16)
	vbox.add_child(sp)

	var btn_cont := _make_bare_button("[ CONTINUE  (SPACE / CLICK) ]", 24)
	btn_cont.pressed.connect(func(): prologue_continue_pressed.emit())
	vbox.add_child(btn_cont)


func show_prologue() -> void:
	title_root.visible = false
	hud_root.visible = false
	journal_root.visible = false
	fade_rect.visible = false
	if prologue_root:
		prologue_root.visible = true


func show_gameplay() -> void:
	title_root.visible = false
	if prologue_root:
		prologue_root.visible = false
	hud_root.visible = true
	fade_rect.visible = false
	end_buttons.visible = false
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_todo_lines(night_title: String, lines: PackedStringArray) -> void:
	night_label.text = night_title
	var out: PackedStringArray = ["TO-DO:"]
	for line in lines:
		out.append(line.strip_edges())
	todo_label.text = "\n".join(out)


func update_status(oil_pct: float, carried_label: String, lantern_on: bool, can_drop: bool = false) -> void:
	var pct_i := clampi(int(round(oil_pct)), 0, 100)
	var state_str := "ON" if lantern_on else "OFF"
	oil_label.text = "LANTERN [%s]: %d%%" % [state_str, pct_i]
	if pct_i <= 18:
		oil_label.add_theme_color_override("font_color", Color(0.95, 0.30, 0.25))
	else:
		oil_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.62))

	if carried_label != "":
		carry_label.text = "CARRYING: %s%s" % [carried_label, "  [Q: DROP]" if can_drop else ""]
	else:
		carry_label.text = ""


func update_compass(dir_text: String, area_name: String) -> void:
	if compass_label:
		compass_label.text = "%s  -  %s" % [dir_text, area_name]


func set_prompt(text: String) -> void:
	prompt_label.text = text
	chevron_label.text = "v" if text != "" else "."


func set_hold_progress(ratio: float) -> void:
	if ratio <= 0.001:
		hold_bar_bg.visible = false
		hold_bar_fill.size.x = 0.0
	else:
		hold_bar_bg.visible = true
		hold_bar_fill.size.x = clampf(ratio, 0.0, 1.0) * 176.0


func show_subtitle(text: String, duration: float = 4.5) -> void:
	subtitle_label.text = text
	subtitle_timer = duration


func set_journal_visible(vis: bool, night: int, flags: Dictionary) -> void:
	journal_root.visible = vis
	if vis:
		journal_text.text = _get_journal_text(night, flags)
		guide_text.text = _get_guide_text(night, flags)


func _get_journal_text(night: int, flags: Dictionary) -> String:
	var entries: PackedStringArray = []
	entries.append("ENTRY 1 — BRAM'S INSTRUCTIONS\nKeep the central stove lit with firewood from the Woodshed, bring hay from the Hay Shed and water from the Well, and bar the barn doors before sleep.\nRefill your storm lantern from the red oil can by the cabin door. Count them every night.")
	if night >= 2:
		entries.append("\nENTRY 2 — TORN CLIPPING (10 YEARS AGO)\n'LOCAL SHEPHERD ERIK MISSING IN OAKHAVEN BLIZZARD. Searchers found broken west fencing, bare human footprints leading straight into the barn, and a single hollow sheepskin.'\n(Margin note: 'The Black Bell isn't for the flock. We ring it so the Cold One stays fed on the mountain.')")
	if night >= 3 and flags.get("found_tack_note", false):
		entries.append("\nENTRY 3 — TORN PAGE FROM THE TACK ROOM\n'I counted them twice. There were 7 sheep in this fold. This morning there are 8. None gave birth.\n7 sheep. Eight sheep. EIGHT. Keep the stove warm. Eight sheep. Do not look at its feet.'\n(The handwriting breaks violently halfway down the page — almost as if someone else finished writing it.)")
	elif night >= 3:
		entries.append("\nENTRY 3 — (The Tack Room door at the back of the barn swung open last night...)")
	if night >= 4 and flags.get("found_hollow_fleece", false):
		entries.append("\nENTRY 4 — HOLLOW FLEECE IN THE HAY SHED\n'It wore Bram's skin until the wool rotted, then shed it in the Hay Shed and stole a NEW sheep from the herd! Do NOT trust whichever one you suspected before tonight.\nBram never reached town — whoever wrote Entry 1 to summon you up this pass was wearing his coat.'")
	elif night >= 4:
		entries.append("\nENTRY 4 — (Something tore through the Hay Shed outside the barn last night...)")
	if night >= 5:
		entries.append("\nENTRY 5 — NEW MOON (TOTAL BLACKOUT)\n'Every lamp in the valley died tonight. Take the rifle from my desk, go into the dark yard and ring the BLACK BELL yourself, then check the frozen Changeling before you fire ONE bullet.'")
	var ev: String = flags.get("evidence_text", "")
	if ev != "":
		entries.append(ev)
	return "\n".join(entries)


func _get_guide_text(night: int, flags: Dictionary) -> String:
	var lines: PackedStringArray = []
	lines.append("=== FIELD OBSERVATION GUIDE ===")
	lines.append("\nDo NOT trust a single flaw.\nReal sheep suffer frostbite, scrapes, winter coughs, or ignore hay when aloof.")
	lines.append("\nCombine ALL 4 tests:")
	lines.append("\n1. EYES [RMB Zoom + Lantern]:\n   Real sheep: HORIZONTAL rectangular pupils.\n   Changeling: ROUND human pupils (tries to angle head away from direct light).")
	if night >= 2:
		lines.append("\n2. FEEDING & WATER:\n   Most real sheep gather to eat & drink.\n   The Changeling never dips its head to eat.")
	if night >= 3 or flags.get("found_tack_note", false):
		lines.append("\n3. COLD BREATH (CAREFUL!):\n   The Changeling FAKES shallow breathing, and warm stoves hide normal sheep's breath too!\n   Corner a suspect away from the stove & stare with [RMB] Zoom — or ring the Bell — to catch its breath faltering.")
	if night >= 4:
		lines.append("\n4. THE BLACK BELL:\n   Ring the bell in the yard. Real sheep huddle toward the stove.\n   The Changeling freezes dead still, stops breathing, and stares toward the door.")
	lines.append("\n[SURVIVAL NOTE]\nIf the farm lights go out, KEEP YOUR LANTERN ON [F] and shine it directly at anything breathing behind you!")
	return "\n".join(lines)


func show_night_card(title: String, body: String) -> void:
	if title_root:
		title_root.visible = false
	if prologue_root:
		prologue_root.visible = false
	fade_rect.visible = true
	fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	fade_title.text = title
	fade_body.text = body
	end_buttons.visible = false


func set_chronicle_status(unlocked: bool, count: int) -> void:
	if btn_title_chronicle:
		btn_title_chronicle.disabled = not unlocked
		if unlocked:
			btn_title_chronicle.text = "[ MY DIARY (%d/4 ENDINGS) ]" % count
			btn_title_chronicle.add_theme_color_override("font_color", Color(0.95, 0.86, 0.62))
		else:
			btn_title_chronicle.text = "[ MY DIARY — LOCKED (CLEAR 1 ENDING) ]"
			btn_title_chronicle.add_theme_color_override("font_color", Color(0.45, 0.45, 0.45))
	if btn_end_chronicle:
		btn_end_chronicle.visible = unlocked
		btn_end_chronicle.text = "[ MY DIARY (%d/4) ]" % count
		btn_end_chronicle.add_theme_color_override("font_color", Color(0.95, 0.86, 0.62))
	if controls_hint:
		var base := "[E] USE/HOLD   [Q] DROP   [RMB] ZOOM   [F] LANTERN   [TAB] LEDGER"
		controls_hint.text = (base + "   [B] DIARY") if unlocked else base


func show_ending(title: String, body: String, allow_retry_night: bool = false) -> void:
	if title_root:
		title_root.visible = false
	if prologue_root:
		prologue_root.visible = false
	hud_root.visible = false
	journal_root.visible = false
	fade_rect.visible = true
	fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	fade_title.text = title
	fade_body.text = body
	btn_retry_night.visible = allow_retry_night
	end_buttons.visible = true
