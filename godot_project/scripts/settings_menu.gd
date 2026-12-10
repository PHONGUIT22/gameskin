extends CanvasLayer
class_name SettingsMenu

# ---------------------------------------------------------------------------
# Standalone ESC Settings / Pause Overlay (Sensitivity, Volume, Brightness)
# ---------------------------------------------------------------------------

signal closed
signal quit_requested

var ui_font: SystemFont
var title_font: SystemFont
var world_env: WorldEnvironment

var root_rect: ColorRect
var sens_label: Label
var vol_label: Label
var bright_label: Label
var fs_btn: Button

var mouse_sensitivity_mult: float = 1.0
var master_volume_db: float = 0.0
var brightness_mult: float = 1.0


func setup(env_ref: WorldEnvironment) -> void:
	layer = 20
	world_env = env_ref
	if world_env and world_env.environment:
		world_env.environment.adjustment_enabled = true
		world_env.environment.adjustment_brightness = brightness_mult

	ui_font = SystemFont.new()
	ui_font.font_names = PackedStringArray(["Verdana", "Tahoma", "Sans-Serif"])
	ui_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

	title_font = SystemFont.new()
	title_font.font_names = PackedStringArray(["Verdana", "Tahoma", "Sans-Serif"])
	title_font.font_weight = 700
	title_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

	_build_ui()


func _make_btn(txt: String, size: int = 16) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override("font", title_font)
	btn.add_theme_font_size_override("font_size", size)
	btn.add_theme_color_override("font_color", Color(0.90, 0.90, 0.90))
	btn.add_theme_color_override("font_hover_color", Color(0.92, 0.34, 0.28))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	return btn


func _make_lbl(txt: String, size: int = 16, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", title_font if bold else ui_font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(0.94, 0.94, 0.94))
	return l


func _build_ui() -> void:
	root_rect = ColorRect.new()
	root_rect.color = Color(0.0, 0.0, 0.0, 0.84)
	root_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_rect.visible = false
	add_child(root_rect)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	root_rect.add_child(vbox)

	var hdr := _make_lbl("PAUSED — SETTINGS", 26, true)
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hdr)

	var sp1 := Control.new()
	sp1.custom_minimum_size = Vector2(0, 10)
	vbox.add_child(sp1)

	# 1. Mouse Sensitivity
	var row_sens := HBoxContainer.new()
	row_sens.alignment = BoxContainer.ALIGNMENT_CENTER
	row_sens.add_theme_constant_override("separation", 18)
	vbox.add_child(row_sens)
	var b_s_dn := _make_btn("[ - ]", 16)
	b_s_dn.pressed.connect(func(): _change_sens(-0.2))
	row_sens.add_child(b_s_dn)
	sens_label = _make_lbl("MOUSE SENSITIVITY: 1.0x", 16)
	sens_label.custom_minimum_size = Vector2(280, 0)
	sens_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row_sens.add_child(sens_label)
	var b_s_up := _make_btn("[ + ]", 16)
	b_s_up.pressed.connect(func(): _change_sens(0.2))
	row_sens.add_child(b_s_up)

	# 2. Master Volume
	var row_vol := HBoxContainer.new()
	row_vol.alignment = BoxContainer.ALIGNMENT_CENTER
	row_vol.add_theme_constant_override("separation", 18)
	vbox.add_child(row_vol)
	var b_v_dn := _make_btn("[ - ]", 16)
	b_v_dn.pressed.connect(func(): _change_vol(-3.0))
	row_vol.add_child(b_v_dn)
	vol_label = _make_lbl("MASTER VOLUME: 100%", 16)
	vol_label.custom_minimum_size = Vector2(280, 0)
	vol_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row_vol.add_child(vol_label)
	var b_v_up := _make_btn("[ + ]", 16)
	b_v_up.pressed.connect(func(): _change_vol(3.0))
	row_vol.add_child(b_v_up)

	# 3. Brightness
	var row_br := HBoxContainer.new()
	row_br.alignment = BoxContainer.ALIGNMENT_CENTER
	row_br.add_theme_constant_override("separation", 18)
	vbox.add_child(row_br)
	var b_b_dn := _make_btn("[ - ]", 16)
	b_b_dn.pressed.connect(func(): _change_bright(-0.10))
	row_br.add_child(b_b_dn)
	bright_label = _make_lbl("BRIGHTNESS: 100%", 16)
	bright_label.custom_minimum_size = Vector2(280, 0)
	bright_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row_br.add_child(bright_label)
	var b_b_up := _make_btn("[ + ]", 16)
	b_b_up.pressed.connect(func(): _change_bright(0.10))
	row_br.add_child(b_b_up)

	# 4. Fullscreen toggle
	fs_btn = _make_btn("FULLSCREEN: OFF  [F11]", 16)
	fs_btn.pressed.connect(_toggle_fullscreen)
	vbox.add_child(fs_btn)

	var sp2 := Control.new()
	sp2.custom_minimum_size = Vector2(0, 14)
	vbox.add_child(sp2)

	var btn_resume := _make_btn("[ RESUME GAME ]", 20)
	btn_resume.pressed.connect(func(): close_menu())
	vbox.add_child(btn_resume)

	var btn_quit := _make_btn("[ QUIT GAME ]", 16)
	btn_quit.pressed.connect(func(): quit_requested.emit())
	vbox.add_child(btn_quit)


func _change_sens(delta_v: float) -> void:
	mouse_sensitivity_mult = clampf(snapped(mouse_sensitivity_mult + delta_v, 0.1), 0.4, 2.4)
	sens_label.text = "MOUSE SENSITIVITY: %.1fx" % mouse_sensitivity_mult


func _change_vol(delta_db: float) -> void:
	master_volume_db = clampf(master_volume_db + delta_db, -24.0, 6.0)
	AudioServer.set_bus_volume_db(0, master_volume_db)
	var pct := int(round(((master_volume_db + 24.0) / 24.0) * 100.0))
	vol_label.text = "MASTER VOLUME: %d%%" % clampi(pct, 0, 130)


func _change_bright(delta_v: float) -> void:
	brightness_mult = clampf(snapped(brightness_mult + delta_v, 0.05), 0.65, 1.55)
	if world_env and world_env.environment:
		world_env.environment.adjustment_enabled = true
		world_env.environment.adjustment_brightness = brightness_mult
	bright_label.text = "BRIGHTNESS: %d%%" % int(round(brightness_mult * 100.0))


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	var to_fs := (mode != DisplayServer.WINDOW_MODE_FULLSCREEN)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if to_fs else DisplayServer.WINDOW_MODE_WINDOWED)
	sync_fullscreen_label()


func sync_fullscreen_label() -> void:
	if fs_btn:
		var is_fs := (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
		fs_btn.text = "FULLSCREEN: %s  [F11]" % ("ON" if is_fs else "OFF")


func is_open() -> bool:
	return root_rect != null and root_rect.visible


func open_menu() -> void:
	if root_rect:
		sync_fullscreen_label()
		root_rect.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_menu() -> void:
	if root_rect:
		root_rect.visible = false
		closed.emit()
