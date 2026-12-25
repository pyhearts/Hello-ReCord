extends RefCounted

const SHORT := {
	"Backspace": "Bksp", "PageUp": "PgUp", "PageDown": "PgDn",
	"CapsLock": "Caps", "NumLock": "Num", "ScrollLock": "ScrLk",
	"Insert": "Ins", "Delete": "Del", "Print": "PrtSc", "Escape": "Esc",
	"VolumeDown": "Vol−", "VolumeUp": "Vol+", "VolumeMute": "Mute",
	"MediaPrevious": "Prev", "MediaNext": "Next", "MediaPlay": "Play",
	"MediaStop": "Stop", "MediaRecord": "Rec", "On-screen keyboard": "OSK",
	"LaunchMail": "Mail", "LaunchMedia": "Media", "HomePage": "Web",
	"Favorites": "Fav", "Forward": "Fwd", "Refresh": "Rfrsh", "StandBy": "Sleep",
}

static func full(code: int) -> String:
	if code >= 33 and code <= 126: return String.chr(code).to_upper()
	return OS.get_keycode_string(code)

static func compact(code: int) -> String:
	if code == KEY_KP_ENTER: return "KP ↵"
	var name := full(code)
	if name.begins_with("Launch") and name.length() == 7: return "App" + name.right(1)
	return SHORT.get(name, name.trim_prefix("JIS "))

static func width(control: Control, text: String, font_size: int) -> float:
	var font := control.get_theme_font("font")
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x

static func fit(control: Control, text: String, preferred: int, padding := 4) -> int:
	var size := preferred
	for line in text.split("\n"):
		while size > 10 and width(control, line, size) > control.size.x - padding:
			size -= 1
	control.add_theme_font_size_override("font_size", size)
	return size
