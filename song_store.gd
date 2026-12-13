extends RefCounted

const AUDIO = ["ogg", "mp3", "wav"]
const COVERS = ["png", "jpg", "jpeg", "webp", "svg"]
const DEFAULT_COVER = preload("res://ui/record.svg")
const SYMBOLS = "0123AB"

static func asset(dir: String, stem: String, extensions: Array) -> String:
	for ext in extensions:
		var path := dir.path_join(stem + "." + ext)
		if FileAccess.file_exists(path) or ResourceLoader.exists(path):
			return path
	return ""

static func load_audio(path: String) -> AudioStream:
	var stream: AudioStream
	if path.begins_with("res://") and ResourceLoader.exists(path, "AudioStream"):
		stream = load(path) as AudioStream
	else:
		match path.get_extension().to_lower():
			"ogg": stream = AudioStreamOggVorbis.load_from_file(path)
			"mp3": stream = AudioStreamMP3.load_from_file(path)
			"wav": stream = AudioStreamWAV.load_from_file(path)
	if stream == null or stream.get_length() <= 0:
		return null
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	else:
		stream.loop = false
	return stream

static func image(path: String) -> Texture2D:
	if path.is_empty(): return DEFAULT_COVER
	if path.begins_with("res://") and ResourceLoader.exists(path, "Texture2D"):
		return load(path) as Texture2D
	var bitmap := Image.load_from_file(path)
	if bitmap == null or bitmap.is_empty(): return null
	if bitmap.get_width() > 768 or bitmap.get_height() > 768:
		bitmap.resize(768,768,Image.INTERPOLATE_LANCZOS)
	bitmap.generate_mipmaps()
	return ImageTexture.create_from_image(bitmap)

static func artwork(entry: Dictionary) -> Texture2D:
	if not entry.has("texture"):
		entry.texture = image(entry.cover)
		if not entry.texture: entry.texture = DEFAULT_COVER
	return entry.texture

static func pattern(chart: Dictionary, level: int) -> String:
	return chart.charts[level].replace(" ", "")

static func count(chart: Dictionary, level: int) -> int:
	return pattern(chart, level).replace("-", "").length()

static func valid(chart) -> bool:
	if not chart is Dictionary or not chart.get("title") is String or chart.title.strip_edges().is_empty(): return false
	if typeof(chart.get("bpm")) not in [TYPE_INT,TYPE_FLOAT] or chart.bpm < 1 or chart.bpm > 999: return false
	if not chart.get("charts") is Array or chart.charts.size() != 4: return false
	if typeof(chart.get("offset_ms",0)) not in [TYPE_FLOAT,TYPE_INT] or chart.get("offset_ms",0) < 0: return false
	if not chart.get("tint","") is String or not chart.get("genre","") is String: return false
	if typeof(chart.get("order",0)) not in [TYPE_INT,TYPE_FLOAT]: return false
	for i in 4:
		if not chart.charts[i] is String: return false
		var allowed := "-0123 AB" if i == 3 else "-0123 "
		for c in chart.charts[i]:
			if not allowed.contains(c): return false
	return true

static func folders() -> PackedStringArray:
	var paths := PackedStringArray()
	for root in ["res://songs", "user://songs"]:
		if not DirAccess.dir_exists_absolute(root): continue
		for folder in DirAccess.get_directories_at(root):
			if folder.begins_with("."): continue
			var dir: String = root.path_join(folder)
			if FileAccess.file_exists(dir.path_join("chart.json")) and not asset(dir,"song",AUDIO).is_empty():
				paths.append(dir)
	return paths

static func scan() -> Array:
	var result := []
	for dir in folders():
		var root := dir.get_base_dir()
		var folder := dir.get_file()
		var file := dir.path_join("chart.json")
		var override_path := "user://edits/".path_join(folder + ".json")
		if root == "res://songs" and not OS.has_feature("editor") and FileAccess.file_exists(override_path):
			file = override_path
		if not FileAccess.file_exists(file): continue
		var raw := FileAccess.get_file_as_string(file)
		var chart = JSON.parse_string(raw)
		var audio := asset(dir, "song", AUDIO)
		if not valid(chart) or audio.is_empty():
			push_warning("Skipping incomplete song: " + dir)
			continue
		var id := folder if root == "res://songs" else "user_" + folder
		result.append({"id":id,"dir":dir,"audio":audio,"cover":asset(dir,"cover",COVERS),
			"chart":chart,"hash":raw.sha256_text()})
	result.sort_custom(func(a,b):
		var first = a.chart.get("order",1000000)
		var second = b.chart.get("order",1000000)
		return first < second if first != second else a.id.naturalnocasecmp_to(b.id) < 0)
	return result

static func save(entry: Dictionary, chart: Dictionary) -> Dictionary:
	if not valid(chart): return {"error":"Check the title, BPM and chart data."}
	var fresh := not entry.has("dir")
	var dir: String = entry.get("dir","")
	var id: String = entry.get("id","")
	if fresh:
		var root := "res://songs" if OS.has_feature("editor") else "user://songs"
		var name: String = chart.title.validate_filename().strip_edges().replace(" ", "_").left(48)
		var folder := "track_" + name + "_" + str(int(Time.get_unix_time_from_system()))
		dir = root.path_join(folder)
		var suffix := 1
		while DirAccess.dir_exists_absolute(dir):
			dir = root.path_join(folder+"_"+str(suffix))
			suffix += 1
		id = ("" if root.begins_with("res:") else "user_") + dir.get_file()
		if DirAccess.make_dir_recursive_absolute(dir) != OK: return {"error":"Cannot create song folder."}
		for kind in ["audio", "cover"]:
			var source: String = entry.get(kind,"")
			if source.is_empty(): continue
			var stem := "song" if kind == "audio" else "cover"
			var dest := dir.path_join(stem+"."+source.get_extension().to_lower())
			if DirAccess.copy_absolute(source, dest) != OK:
				return {"error":"Cannot copy "+kind+". Check the source file."}
	var path := dir.path_join("chart.json")
	if not OS.has_feature("editor") and dir.begins_with("res://"):
		DirAccess.make_dir_recursive_absolute("user://edits")
		path = "user://edits/".path_join(id + ".json")
	if not fresh:
		var previous := path if FileAccess.file_exists(path) else dir.path_join("chart.json")
		if FileAccess.get_file_as_string(previous).sha256_text() != entry.hash:
			return {"error":"Chart changed on disk. Reopen the editor before saving."}
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return {"error":"Cannot write the chart. Check folder permissions."}
	var raw := JSON.stringify(chart, "  ", false) + "\n"
	file.store_string(raw)
	file.close()
	if FileAccess.get_file_as_string(temp) != raw:
		return {"error":"Chart write failed. Check free space."}
	if FileAccess.file_exists(path):
		DirAccess.make_dir_recursive_absolute("user://backups")
		if DirAccess.copy_absolute(path, "user://backups/".path_join(id+".json")) != OK:
			return {"error":"Could not back up the previous chart."}
	if DirAccess.rename_absolute(temp, path) != OK:
		return {"error":"Cannot replace chart.json. Check folder permissions."}
	return {"id":id}

