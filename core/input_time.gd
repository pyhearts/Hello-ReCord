extends RefCounted

# Match only lane events already accepted by Godot. Unsupported key layouts,
# synthetic inputs and systems without GameInput retain normal Godot input.
const VK := {
	KEY_ALT: 0x12, KEY_SHIFT: 0x10, KEY_ENTER: 0x0d, KEY_BACKSPACE: 8,
	KEY_LEFT: 0x25, KEY_UP: 0x26, KEY_RIGHT: 0x27, KEY_DOWN: 0x28,
	KEY_SEMICOLON: 0xba, KEY_EQUAL: 0xbb, KEY_COMMA: 0xbc, KEY_MINUS: 0xbd,
	KEY_PERIOD: 0xbe, KEY_SLASH: 0xbf, KEY_QUOTELEFT: 0xc0, KEY_BRACKETLEFT: 0xdb,
	KEY_BACKSLASH: 0xdc, KEY_BRACKETRIGHT: 0xdd, KEY_APOSTROPHE: 0xde
}
var enabled := false
var epoch_us := 0
var matched := 0
var fallback := 0

static func available() -> bool:
	if not ClassDB.class_exists(&"ReCordTiming") and OS.has_feature("windows") and OS.has_feature("x86_64"):
		# Direct launches may precede the editor's first extension scan.
		if FileAccess.file_exists("res://native/hrc_timing.dll"):
			GDExtensionManager.load_extension("res://native/hrc_timing.gdextension")
	return ClassDB.class_exists(&"ReCordTiming")

static func device_key() -> String:
	var output := AudioServer.output_device
	if output == "Default" and AudioServer.get_driver_name() == "WASAPI" and available():
		output = str(ClassDB.class_call_static(&"ReCordTiming", &"query", -1))
	return "%s_%d_%s" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate(), output.sha256_text().left(16)]

func reset():
	matched = 0
	fallback = 0
	enabled = available() and DisplayServer.get_name().to_lower() == "windows"
	if not enabled: return
	# The first call can load the runtime. Use the shortest round trip to
	# align the two microsecond epochs without rounding either to a float.
	var shortest := 0x7fffffffffffffff
	for i in 8:
		var start := Time.get_ticks_usec()
		var native: int = ClassDB.class_call_static(&"ReCordTiming", &"query", 0)
		var elapsed := Time.get_ticks_usec() - start
		if native <= 0:
			enabled = false
			return
		if elapsed < shortest:
			shortest = elapsed
			epoch_us = start + (elapsed >> 1) - native

func event_us(event: InputEventKey, received_us: int) -> int:
	var key := event.keycode if event.keycode else event.physical_keycode
	var vk: int = VK.get(key, 0)
	if key == KEY_SPACE or (key >= KEY_0 and key <= KEY_9) or (key >= KEY_A and key <= KEY_Z):
		vk = key
	if enabled and vk != 0:
		var stamp: int = ClassDB.class_call_static(&"ReCordTiming", &"query", vk if event.pressed else vk + 256)
		var tick := stamp + epoch_us
		if stamp > 0 and tick >= received_us - 120000 and tick <= received_us + 100:
			matched += 1
			return mini(tick, received_us)
	fallback += 1
	return received_us
