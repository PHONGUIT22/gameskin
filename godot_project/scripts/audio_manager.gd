extends Node
class_name AudioManager

var streams: Dictionary = {}
var wind_player: AudioStreamPlayer
var roomtone_player: AudioStreamPlayer
var fire_player: AudioStreamPlayer3D
var menu_player: AudioStreamPlayer

var _target_wind_db: float = -14.0
var _target_roomtone_db: float = -80.0
var _menu_music_active: bool = false

const SOUND_FILES := {
	"wind_loop": "res://assets/audio/wind_loop.wav",
	"fire_loop": "res://assets/audio/fire_loop.wav",
	"barn_roomtone": "res://assets/audio/barn_roomtone.wav",
	"step_snow": "res://assets/audio/step_snow.wav",
	"step_wood": "res://assets/audio/step_wood.wav",
	"sheep_baa_normal": "res://assets/audio/sheep_baa_normal.wav",
	"sheep_baa_mimic": "res://assets/audio/sheep_baa_mimic.wav",
	"wolf_howl": "res://assets/audio/wolf_howl.wav",
	"bell_toll": "res://assets/audio/bell_toll.wav",
	"ice_break": "res://assets/audio/ice_break.wav",
	"hay_rustle": "res://assets/audio/hay_rustle.wav",
	"chop_wood": "res://assets/audio/chop_wood.wav",
	"rifle_shot": "res://assets/audio/rifle_shot.wav",
	"monster_screech": "res://assets/audio/monster_screech.wav",
	"door_creak": "res://assets/audio/door_creak.wav",
	"door_knock": "res://assets/audio/door_knock.wav",
	"power_down": "res://assets/audio/power_down.wav",
	"horror_sting": "res://assets/audio/horror_sting.wav",
	"door_slam": "res://assets/audio/door_slam.wav",
	"stalker_breath": "res://assets/audio/stalker_breath.wav",
	"menu_theme": "res://assets/audio/menu_theme.wav",
}


func _ready() -> void:
	for key in SOUND_FILES:
		var path: String = SOUND_FILES[key]
		if ResourceLoader.exists(path):
			var s = load(path)
			if s is AudioStreamWAV and (key.ends_with("_loop") or key == "barn_roomtone" or key == "menu_theme"):
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD
				s.loop_end = int(s.get_length() * s.mix_rate)
			streams[key] = s

	wind_player = AudioStreamPlayer.new()
	wind_player.volume_db = -14.0
	add_child(wind_player)
	if streams.has("wind_loop"):
		wind_player.stream = streams["wind_loop"]
		wind_player.play()

	roomtone_player = AudioStreamPlayer.new()
	roomtone_player.volume_db = -80.0
	add_child(roomtone_player)
	if streams.has("barn_roomtone"):
		roomtone_player.stream = streams["barn_roomtone"]
		roomtone_player.play()

	fire_player = AudioStreamPlayer3D.new()
	fire_player.position = Vector3(0.0, 0.8, -10.5)
	fire_player.max_distance = 22.0
	fire_player.volume_db = -80.0
	add_child(fire_player)
	if streams.has("fire_loop"):
		fire_player.stream = streams["fire_loop"]
		fire_player.play()

	menu_player = AudioStreamPlayer.new()
	menu_player.volume_db = -80.0
	add_child(menu_player)
	if streams.has("menu_theme"):
		menu_player.stream = streams["menu_theme"]


func set_menu_music_active(active: bool) -> void:
	if _menu_music_active == active:
		return
	_menu_music_active = active
	if active and menu_player and menu_player.stream and not menu_player.playing:
		menu_player.volume_db = -32.0
		menu_player.play(0.0)


func _process(delta: float) -> void:
	if menu_player:
		var target_menu_db := -12.0 if _menu_music_active else -80.0
		var fade_spd := 22.0 if _menu_music_active else 65.0
		menu_player.volume_db = move_toward(menu_player.volume_db, target_menu_db, delta * fade_spd)
		if not _menu_music_active and menu_player.playing and menu_player.volume_db <= -78.0:
			menu_player.stop()
	if _menu_music_active:
		if wind_player:
			wind_player.volume_db = move_toward(wind_player.volume_db, -28.0, delta * 32.0)
		if roomtone_player:
			roomtone_player.volume_db = move_toward(roomtone_player.volume_db, -80.0, delta * 50.0)


func set_stove_fire_lit(lit: bool) -> void:
	if fire_player:
		fire_player.volume_db = -6.0 if lit else -80.0


func set_blizzard_intensity(heavy: bool) -> void:
	_target_wind_db = -6.0 if heavy else -14.0


func update_environment_acoustics(delta: float, in_barn: bool, in_cabin: bool, heavy_blizzard: bool) -> void:
	var base_wind := -6.0 if heavy_blizzard else -14.0
	if in_barn:
		_target_wind_db = base_wind - 10.0
		_target_roomtone_db = -12.5
	elif in_cabin:
		_target_wind_db = base_wind - 8.0
		_target_roomtone_db = -26.0
	else:
		_target_wind_db = base_wind
		_target_roomtone_db = -80.0

	if wind_player:
		wind_player.volume_db = move_toward(wind_player.volume_db, _target_wind_db, delta * 26.0)
	if roomtone_player:
		roomtone_player.volume_db = move_toward(roomtone_player.volume_db, _target_roomtone_db, delta * 45.0)


func play_sfx(key: String, vol_db: float = -4.0, pitch: float = 1.0) -> void:
	if not streams.has(key):
		return
	var p := AudioStreamPlayer.new()
	p.stream = streams[key]
	p.volume_db = vol_db
	p.pitch_scale = pitch
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func play_3d(key: String, world_pos: Vector3, vol_db: float = -3.0, pitch: float = 1.0) -> void:
	if not streams.has(key):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[key]
	p.position = world_pos
	p.volume_db = vol_db
	p.pitch_scale = pitch
	p.max_distance = 28.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
