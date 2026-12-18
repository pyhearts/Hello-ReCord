extends RefCounted

const Tempo = preload("res://core/tempo_map.gd")
const AUDIO = ["ogg", "mp3", "wav"]
const COVERS = ["png", "jpg", "jpeg", "webp", "svg"]
const DEFAULT_COVER = preload("res://ui/record.svg")
const DEFAULT_TINT = Color("618651")
const SYMBOLS = "0123AB"
const TICKS_PER_BAR = 192
const DEFAULT_DIVISIONS = [8, 8, 8, 8]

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

static func cover_tint(texture: Texture2D) -> String:
	if not texture or texture == DEFAULT_COVER: return ""
	var pixels := texture.get_image()
	if not pixels or pixels.is_empty(): return ""
	if pixels.is_compressed() and pixels.decompress() != OK: return ""
	pixels.resize(64, 64, Image.INTERPOLATE_NEAREST)
	# Group similar hues together, with separate brightness bins for neutral covers.
	var weights := PackedFloat32Array()
	var sums := PackedVector3Array()
	weights.resize(28)
	sums.resize(28)
	var best := 0
	for y in 64:
		for x in 64:
			var c := pixels.get_pixel(x, y)
			if c.a < 0.25: continue
			var chroma := c.s * c.v
			var bucket := roundi(c.h * 24.0) % 24 if chroma > 0.08 else 24 + mini(3, int(c.v * 4))
			var weight := c.a * (0.08 + chroma)
			weights[bucket] += weight
			sums[bucket] += Vector3(c.r, c.g, c.b) * weight
			if weights[bucket] > weights[best]: best = bucket
	if weights[best] == 0: return ""
	var rgb := sums[best] / weights[best]
	var tint := Color(rgb.x, rgb.y, rgb.z)
	# Keep a visible glow on dark covers and limit glare on pale ones.
	tint.v = clampf(tint.v, 0.35, 0.85)
	return tint.to_html(false)

static func _fill_tint(entry: Dictionary, chart: Dictionary) -> bool:
	if chart.get("tint") == null: chart.erase("tint")
	if not chart.get("tint", "").strip_edges().is_empty() or entry.get("cover", "").is_empty():
		return false
	var hex := cover_tint(artwork(entry))
	if hex.is_empty(): return false
	chart.tint = hex
	chart.auto_tint = hex
	return true

# Versioned filenames keep the previous cover valid until the chart is committed.
static func _cover_dir(dir: String, id: String) -> String:
	if not OS.has_feature("editor") and dir.begins_with("res://"):
		return "user://edits".path_join(id)
	return dir

static func cover_path(dir: String, id: String, chart: Dictionary) -> String:
	var name = chart.get("cover_file", "")
	if name is String and name == name.get_file() and name.begins_with("cover_") and name.get_extension() in COVERS:
		var path := _cover_dir(dir, id).path_join(name)
		if FileAccess.file_exists(path) or ResourceLoader.exists(path): return path
	return asset(dir, "cover", COVERS)

static func pattern(chart: Dictionary, level: int) -> String:
	return chart.charts[level].replace(" ", "")

static func count(chart: Dictionary, level: int) -> int:
	return pattern(chart, level).replace("-", "").replace("[", "").replace("]", "").length()

# Only playable timing and lanes determine the revision. Formatting, artwork,
# empty trailing bars and the choice of storage grid do not change a score.
static func revision(chart: Dictionary, level: int) -> String:
	var events := []
	var notes := decode(chart, level)
	var tails := holds(chart, level)
	for tick in notes:
		for lane in notes[tick]:
			events.append([tick, lane, tails.get(Vector2i(tick,lane), tick)])
	var basis := [float(chart.bpm), float(chart.get("offset_ms",0)), events]
	if chart.has("timing_us") and not chart.timing_us[level].is_empty():
		basis.append(chart.timing_us[level])
	if not chart.get("bpm_changes",[]).is_empty():
		for change in chart.bpm_changes: basis.append([int(change.tick),float(change.bpm)])
	return JSON.stringify(basis).sha256_text()

static func has_fx(chart: Dictionary, index: int) -> bool:
	return index == 3 and ("A" in chart.charts[index] or "B" in chart.charts[index])

static func rating(chart: Dictionary,level: int) -> int:
	var levels = chart.get("chart_levels",[])
	if not levels is Array or levels.size() != 4 or typeof(levels[level]) not in [TYPE_INT,TYPE_FLOAT]: return 0
	return clampi(int(levels[level]),0,99)

static func divisions(chart: Dictionary, level: int) -> int:
	return int(chart.get("divisions", DEFAULT_DIVISIONS)[level])

static func decode(chart: Dictionary, level: int) -> Dictionary:
	var notes := {}
	if not _read_pattern(chart, level, notes):
		return {}
	return notes

# Long notes keep a normal head in charts. Tails use absolute ticks so changing
# the storage grid or mixing triplets and straight notes never rounds them.
static func holds(chart: Dictionary, level: int) -> Dictionary:
	var result := {}
	if chart.has("holds"):
		for item in chart.holds[level]:
			result[Vector2i(item[0], item[1])] = int(item[2])
	return result

# Optional [tick, lane, signed microseconds] rows. The same shift applies
# to both edges of a hold. Old charts retain their original revision keys.
static func shifts(chart: Dictionary, level: int) -> Dictionary:
	var out := {}
	if chart.has("timing_us"):
		for row in chart.timing_us[level]:
			out[Vector2i(row[0],row[1])] = int(row[2])
	return out

static func encode_shifts(chart: Dictionary, level: int, values: Dictionary):
	if not chart.has("timing_us"):
		if values.is_empty(): return
		chart.timing_us = [[],[],[],[]]
	var keys := values.keys()
	keys.sort()
	var rows := []
	for key in keys:
		if values[key] != 0: rows.append([key.x,key.y,values[key]])
	chart.timing_us[level] = rows
	if chart.timing_us.all(func(group): return group.is_empty()): chart.erase("timing_us")

static func shift_ok(tempo: Tempo, head: int, tail: int, us: int, length := INF) -> bool:
	# Keep adjacent grid cells ordered, including across a tempo change.
	var shift := us / 1e6
	for tick in [head,tail]:
		var adjusted := tempo.seconds(tick) + shift
		if adjusted < 0 or adjusted >= length: return false
		if adjusted <= tempo.seconds(tick - 0.5) or adjusted >= tempo.seconds(tick + 0.5): return false
	return true

static func valid_shifts(chart: Dictionary, level: int, notes: Dictionary, length := INF) -> bool:
	if not chart.has("timing_us"): return true
	if not chart.timing_us is Array or chart.timing_us.size()!=4 or not chart.timing_us[level] is Array: return false
	var tempo := Tempo.new(chart.bpm,chart.get("offset_ms",0)/1000.0,chart.get("bpm_changes",[]))
	var tails := holds(chart,level)
	var seen := {}
	for row in chart.timing_us[level]:
		if not row is Array or row.size()!=3: return false
		for value in row:
			if typeof(value) not in [TYPE_INT,TYPE_FLOAT] or absf(value)>2147483647 or int(value)!=value: return false
		var key := Vector2i(row[0],row[1])
		if seen.has(key) or not key.y in notes.get(key.x,[]): return false
		if not shift_ok(tempo,key.x,tails.get(key,key.x),row[2],length): return false
		seen[key] = true
	return true

static func encode_holds(chart: Dictionary, level: int, tails: Dictionary):
	if not chart.has("holds"):
		if tails.is_empty(): return
		chart.holds = [[], [], [], []]
	var items := []
	for key in tails:
		items.append([key.x, key.y, tails[key]])
	items.sort_custom(func(a,b): return a[0] < b[0] if a[0] != b[0] else a[1] < b[1])
	chart.holds[level] = items
	if chart.holds.all(func(group): return group.is_empty()):
		chart.erase("holds")

static func _valid_holds(items, notes: Dictionary) -> bool:
	if not items is Array: return false
	if items.is_empty(): return true
	var tails := {}
	for item in items:
		if not item is Array or item.size() != 3: return false
		for value in item:
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value < 0 or value > 2147483647 or int(value) != value:
				return false
		var key := Vector2i(item[0], item[1])
		if tails.has(key) or item[2] <= key.x or key.y not in notes.get(key.x, []): return false
		tails[key] = int(item[2])
	# _read_pattern inserts rows in chronological order.
	var occupied := [-1,-1,-1,-1,-1,-1]
	for tick in notes:
		for lane in notes[tick]:
			if tick <= occupied[lane]: return false
			occupied[lane] = tails.get(Vector2i(tick,lane), tick)
	return true

# A single symbol or a bracketed chord consumes one step. Each tick owns its lanes.
static func _read_pattern(chart: Dictionary, level: int, notes: Dictionary) -> bool:
	var line := pattern(chart, level)
	var stride := TICKS_PER_BAR / divisions(chart, level)
	var tick := 0
	var in_chord := false
	var lanes := []
	for symbol in line:
		match symbol:
			"[":
				if in_chord: return false
				in_chord = true
				continue
			"]":
				if not in_chord or lanes.size() < 2: return false
				in_chord = false
				lanes.sort()
				notes[tick] = lanes
				lanes = []
			"-":
				if in_chord: return false
			_:
				var lane := SYMBOLS.find(symbol)
				if lane < 0 or (lane >= 4 and level != 3): return false
				if in_chord:
					if lane in lanes: return false
					lanes.append(lane)
					continue
				notes[tick] = [lane]
		tick += stride
	return not in_chord

# Choose the coarsest lossless grid that still includes the original eighths.
static func encode(chart: Dictionary, level: int, notes: Dictionary):
	var stride := TICKS_PER_BAR / 8
	var last := -1
	for tick in notes:
		last = maxi(last, tick)
		var remainder: int = tick
		while remainder:
			var next := stride % remainder
			stride = remainder
			remainder = next
	var resolution := TICKS_PER_BAR / stride
	var bars := PackedStringArray()
	for start in range(0, last + 1, TICKS_PER_BAR):
		var bar := ""
		for tick in range(start, start + TICKS_PER_BAR, stride):
			if not notes.has(tick):
				bar += "-"
				continue
			var group := ""
			for lane in notes[tick]:
				group += SYMBOLS[lane]
			bar += "[" + group + "]" if group.length() > 1 else group
		bars.append(bar)
	chart.charts[level] = " ".join(bars)
	if resolution != 8 or chart.has("divisions"):
		if not chart.has("divisions"):
			chart.divisions = DEFAULT_DIVISIONS.duplicate()
		chart.divisions[level] = resolution

static func valid(chart) -> bool:
	if not chart is Dictionary or not chart.get("title") is String or chart.title.strip_edges().is_empty(): return false
	if typeof(chart.get("bpm")) not in [TYPE_INT,TYPE_FLOAT] or chart.bpm < 1 or chart.bpm > 999: return false
	if not Tempo.valid(chart.get("bpm_changes",[])): return false
	for key in ["artist","charter","tags","description","chart_status"]:
		if not chart.get(key,"") is String: return false
	if typeof(chart.get("preview_ms",0)) not in [TYPE_INT,TYPE_FLOAT] or chart.get("preview_ms",0)<0: return false
	if not chart.get("charts") is Array or chart.charts.size() != 4: return false
	if typeof(chart.get("offset_ms",0)) not in [TYPE_FLOAT,TYPE_INT] or chart.get("offset_ms",0) < 0: return false
	if chart.get("tint") != null and not chart.tint is String: return false
	if not chart.get("genre","") is String: return false
	if typeof(chart.get("order",0)) not in [TYPE_INT,TYPE_FLOAT]: return false
	var grids = chart.get("divisions", DEFAULT_DIVISIONS)
	if not grids is Array or grids.size() != 4: return false
	if chart.has("holds") and (not chart.holds is Array or chart.holds.size() != 4): return false
	for i in 4:
		var d = grids[i]
		if typeof(d) not in [TYPE_INT, TYPE_FLOAT] or d < 1 or d > TICKS_PER_BAR or int(d) != d or TICKS_PER_BAR % int(d) != 0: return false
		if not chart.charts[i] is String: return false
		var notes := {}
		if not _read_pattern(chart, i, notes): return false
		if chart.has("holds") and not _valid_holds(chart.holds[i], notes): return false
		if not valid_shifts(chart,i,notes): return false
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
		var entry := {"id":id,"dir":dir,"audio":audio,"cover":cover_path(dir,id,chart),
			"chart":chart,"hash":raw.sha256_text()}
		if _fill_tint(entry, chart):
			var persisted := save(entry, chart)
			if persisted.has("error"):
				push_warning("Could not save cover tint for " + id + ": " + persisted.error)
			else:
				entry.hash = persisted.hash
		result.append(entry)
	result.sort_custom(func(a,b):
		var first = a.chart.get("order",1000000)
		var second = b.chart.get("order",1000000)
		return first < second if first != second else a.id.naturalnocasecmp_to(b.id) < 0)
	return result

static func save(entry: Dictionary, chart: Dictionary, replacement: String = "") -> Dictionary:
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
	if not replacement.is_empty():
		var folder := _cover_dir(dir, id)
		var checksum := FileAccess.get_sha256(replacement)
		if checksum.is_empty() or DirAccess.make_dir_recursive_absolute(folder) != OK:
			return {"error":"Cannot access the new cover."}
		var name := "cover_" + checksum.left(16) + "." + replacement.get_extension().to_lower()
		var dest := folder.path_join(name)
		if not FileAccess.file_exists(dest) or FileAccess.get_sha256(dest) != checksum:
			if DirAccess.copy_absolute(replacement, dest) != OK or FileAccess.get_sha256(dest) != checksum:
				return {"error":"Cannot copy the new cover."}
		chart.cover_file = name
		if chart.has("auto_tint") and chart.get("tint") == chart.auto_tint:
			chart.erase("tint")
		chart.erase("auto_tint")
		_fill_tint({"cover":dest}, chart)
	else:
		_fill_tint(entry, chart)
	var raw := JSON.stringify(chart, "  ", false) + "\n"
	var digest := raw.sha256_text()
	if not fresh and digest == entry.hash:
		return {"id":id, "dir":dir, "hash":digest}
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return {"error":"Cannot write the chart. Check folder permissions."}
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
	return {"id":id, "dir":dir, "hash":digest}

