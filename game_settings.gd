class_name GameSettings
extends RefCounted
## Настройки игры (меню Settings): полноэкранный режим, VSync, общая громкость.
## Хранятся в user://settings.cfg, применяются при старте (главное меню) и при изменении.

const PATH := "user://settings.cfg"

static var fullscreen: bool = false
static var vsync: bool = true
static var volume: int = 80          # 0..100 %
static var _loaded: bool = false


static func load_and_apply() -> void:
	if not _loaded:
		_loaded = true
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			fullscreen = cfg.get_value("video", "fullscreen", fullscreen)
			vsync = cfg.get_value("video", "vsync", vsync)
			volume = clampi(cfg.get_value("audio", "volume", volume), 0, 100)
	apply()


static func apply() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen
		else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	var bus := AudioServer.get_bus_index(&"Master")
	AudioServer.set_bus_mute(bus, volume <= 0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(0.001, volume / 100.0)))


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("audio", "volume", volume)
	cfg.save(PATH)
