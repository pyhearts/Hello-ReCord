extends Control

signal closed(id: String, level: int)

const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
const GRIDS = [4, 8, 12, 16, 24, 32, 48, 64]
const BAR = Store.TICKS_PER_BAR
var division := 8
var patterns: Array[Dictionary] = []
var scrolling := false
var destination := 0.0
var up_held := false
var down_held := false
var saved := false
var save_status := "Save"
var catalog: Array
var entry: Dictionary
var chart: Dictionary
var selected: int
var level: int
var dirty := false
var loading := false
var undo_stack: Array = []
var redo_stack: Array = []
var pending: Callable
enum Pick { NONE, NEW_SONG, AUDIO, COVER }
var picking := Pick.NONE
var pending_cover := ""
var analysis: Analysis
var detected_ms := -1
var align_import := false
var play_time := 0.0
var original_id := ""
var original_level := 0
@onready var timeline = $Timeline
@onready var player: AudioStreamPlayer = $AudioPlayer

func _ready():
	$Back.pressed.connect(request_close)
	$NewSong.pressed.connect(func(): _guard(_choose.bind(Pick.NEW_SONG)))
	$SongPicker.item_selected.connect(func(i):
		$SongPicker.select(selected if selected >= 0 else catalog.size())
		_guard(_load_song.bind(i)))
	$Save.pressed.connect(save)
	$Autosave.timeout.connect(_autosave)
	$Play.pressed.connect(toggle_play)
	$Undo.pressed.connect(undo)
	$Redo.pressed.connect(redo)
	timeline.edited.connect(edit_cell)
	timeline.seek_tick.connect(_seek_tick)
	player.finished.connect(func(): seek(_length()))
	for d in GRIDS:
		get_node("Grid"+str(d)).pressed.connect(set_grid.bind(d))
	$Audio.pressed.connect(_choose.bind(Pick.AUDIO))
	$Cover.pressed.connect(_choose.bind(Pick.COVER))
	$AutoOffset.pressed.connect(_apply_onset)
	$Offset.text_changed.connect(func(_text): align_import = false)
	$OpenFile.file_selected.connect(import_file)
	$OpenFile.canceled.connect(func():
		picking = Pick.NONE
		if dirty: $Autosave.start())
	var music_dir := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
	if not music_dir.is_empty() and DirAccess.dir_exists_absolute(music_dir):
		$OpenFile.current_dir = music_dir
	$Seek.value_changed.connect(seek)
	$Discard.confirmed.connect(func(): pending.call())
	for input in [$SongTitle,$Genre,$Bpm,$Offset]:
		input.text_changed.connect(_changed)
		input.text_submitted.connect(func(_text): get_viewport().gui_release_focus())
	for i in 4:
		get_node("Level"+str(i)).pressed.connect(set_level.bind(i))

func open(songs: Array, index: int, difficulty: int):
	catalog = songs
	level = difficulty
	original_level = difficulty
	original_id = "" if catalog.is_empty() else catalog[index].id
	show()
	if catalog.is_empty():
		_new_song()
	else:
		_load_song(index)

func _guard(action: Callable):
	_autosave()
	if not dirty:
		action.call()
	else:
		pending = action
		$Discard.popup_centered()

func request_close():
	_guard(_close)

func _close():
	$Autosave.stop()
	_stop_analysis()
	timeline.set_waveform({})
	player.stop()
	player.stream = null
	hide()
	closed.emit(original_id, original_level)

func _new_song():
	selected = -1
	entry = {"audio":"", "cover":""}
	chart = {"title":"", "genre":"CUSTOM", "bpm":120, "offset_ms":0, "charts":["","","",""]}
	player.stream = null
	$Artwork.texture = Store.DEFAULT_COVER
	_setup()

func _load_song(index):
	selected = index
	entry = catalog[index]
	chart = entry.chart.duplicate(true)
	player.stream = Store.load_audio(entry.audio)
	$Artwork.texture = Store.artwork(entry)
	_setup()

func _setup():
	loading = true
	pending_cover = ""
	$Autosave.stop()
	player.stop()
	play_time = 0.0
	_cancel_scroll()
	patterns.clear()
	for i in 4:
		patterns.append(Store.decode(chart, i))
	$SongPicker.clear()
	for song in catalog: $SongPicker.add_item(song.chart.title)
	if selected < 0: $SongPicker.add_item("New song")
	$SongPicker.select(selected if selected >= 0 else catalog.size())
	_cover_controls()
	$SongTitle.text = chart.title
	$Bpm.text = String.num(chart.bpm, 4)
	$Offset.text = str(int(chart.get("offset_ms",0)))
	play_time = minf(_offset(), _length())
	$Genre.text = chart.get("genre","CUSTOM")
	undo_stack.clear()
	redo_stack.clear()
	dirty = false
	saved = false
	save_status = "Save"
	$Save.tooltip_text = ""
	loading = false
	_sync_audio()
	_refresh()

func _cover_controls():
	$Audio.visible = selected < 0
	$Cover.offset_left = 167 if selected < 0 else 52
	$Cover.text = "Cover" if selected < 0 else "Change cover"

func _sync_audio(auto_align := false):
	$Filename.text = entry.audio.get_file() if player.stream else "OGG  /  MP3  /  WAV"
	$Seek.max_value = _length()
	$Seek.set_value_no_signal(0.0)
	$Duration.text = _clock(_length())
	$Play.disabled = not player.stream
	$Seek.editable = player.stream != null
	_stop_analysis()
	timeline.set_waveform({})
	detected_ms = -1
	$AutoOffset.disabled = true
	$AutoOffset.text = "Auto offset"
	$AutoOffset.tooltip_text = ""
	if not player.stream: return
	align_import = auto_align
	analysis = Analysis.new()
	if analysis.begin(player.stream) != OK:
		_stop_analysis()
		$AutoOffset.text = "Analysis unavailable"
		return
	$AutoOffset.text = "Analyzing…"

func _stop_analysis():
	align_import = false
	if analysis:
		analysis.stop()
		analysis = null

func _exit_tree():
	_stop_analysis()

func _finish_analysis():
	var data: Dictionary = analysis.thread.wait_to_finish()
	analysis = null
	timeline.set_waveform(data)
	detected_ms = data.onset
	$AutoOffset.disabled = detected_ms < 0
	$AutoOffset.text = "Auto offset" if detected_ms >= 0 else "No onset detected"
	if detected_ms >= 0:
		$AutoOffset.tooltip_text = "First sound: %d ms" % detected_ms
		if align_import: _apply_onset()
	align_import = false
	timeline.display(_cursor())

func _apply_onset():
	if detected_ms < 0: return
	var before: String = $Offset.text
	if before != str(detected_ms):
		undo_stack.append({"offset":true, "before":before, "after":str(detected_ms)})
		redo_stack.clear()
		$Offset.text = str(detected_ms)
		_changed("")
	if not player.playing: seek(_offset())

func _choose(kind: Pick):
	if picking != Pick.NONE: return
	picking = kind
	player.stop()
	_cancel_scroll()
	var dialog: FileDialog = $OpenFile
	dialog.current_file = ""
	if kind == Pick.COVER:
		dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Cover"])
		dialog.title = "Choose cover"
	else:
		dialog.filters = PackedStringArray(["*.mp3 ; MP3", "*.mp3,*.ogg,*.wav ; Audio"])
		dialog.title = "Choose audio"
	dialog.popup_file_dialog()

func import_file(path: String):
	var kind := picking
	picking = Pick.NONE
	if kind == Pick.NONE or (selected >= 0 and kind == Pick.AUDIO): return
	if kind != Pick.COVER:
		if path.get_extension().to_lower() not in Store.AUDIO: return fail("Choose an OGG, MP3 or WAV file.")
		var stream = Store.load_audio(path)
		if not stream: return fail("Cannot decode the selected audio.")
		# Keep the current chart intact until the chosen file actually decodes.
		if kind == Pick.NEW_SONG: _new_song()
		if $SongTitle.text.strip_edges().is_empty() or $SongTitle.text == entry.audio.get_file().get_basename():
			$SongTitle.text = path.get_file().get_basename().left(64)
		entry.audio = path
		player.stream = stream
		play_time = 0
		_cancel_scroll()
		_sync_audio(true)
	else:
		if path.get_extension().to_lower() not in ["png","jpg","jpeg","webp"]: return fail("Choose PNG, JPG or WebP.")
		var texture = Store.image(path)
		if not texture: return fail("Cannot open this cover.")
		if selected < 0:
			entry.cover = path
			entry.texture = texture
		else:
			pending_cover = path
		$Artwork.texture = texture
	_changed("")

func _changed(_value):
	if loading: return
	_cancel_scroll()
	dirty = true
	saved = false
	save_status = "Save *"
	$Save.tooltip_text = ""
	$Autosave.start()
	_refresh()

func _length() -> float:
	return player.stream.get_length() if player.stream else 0.0

func _seconds() -> float:
	return 240.0 / (BAR * clampf($Bpm.text.to_float(), 1.0, 999.0))

func _offset() -> float:
	return maxf(0.0, $Offset.text.to_float() / 1000.0)

func _cursor() -> float:
	return (play_time - _offset()) / _seconds()

func set_level(index: int):
	_cancel_scroll()
	level = index
	_refresh()

func set_grid(d: int):
	_cancel_scroll()
	division = d
	_refresh()

func edit_cell(tick: int, lane: int, erase: bool):
	if lane < 0 or lane >= (6 if level == 3 else 4): return
	var before: Array = patterns[level].get(tick, [])
	if before.has(lane) != erase or tick < 0 or (tick >= timeline.limit and not erase): return
	var after := before.duplicate()
	if erase:
		after.erase(lane)
	else:
		after.append(lane)
		after.sort()
	undo_stack.append({"level":level, "tick":tick, "before":before, "after":after,
		"time":play_time, "division":division})
	if undo_stack.size() > 160: undo_stack.pop_front()
	redo_stack.clear()
	_set_lanes(tick, after)

func _set_lanes(tick: int, lanes: Array):
	if lanes.is_empty():
		patterns[level].erase(tick)
	else:
		patterns[level][tick] = lanes
	_changed("")

func undo():
	if undo_stack.is_empty(): return
	var op = undo_stack.pop_back()
	redo_stack.append(op)
	_restore(op, op.before)

func redo():
	if redo_stack.is_empty(): return
	var op = redo_stack.pop_back()
	undo_stack.append(op)
	_restore(op, op.after)

func _restore(op, value):
	player.stop()
	_cancel_scroll()
	if op.has("offset"):
		$Offset.text = value
		play_time = minf(_length(), _offset())
		_changed("")
		return
	level = op.level
	division = op.division
	play_time = op.time
	_set_lanes(op.tick, value)

func _refresh():
	$Undo.disabled = undo_stack.is_empty()
	$Redo.disabled = redo_stack.is_empty()
	$Save.text = save_status
	var total := 0
	for tick in patterns[level]:
		total += patterns[level][tick].size()
	$Total.text = str(total)
	for i in 4:
		get_node("Level"+str(i)).set_pressed_no_signal(i == level)
	for d in GRIDS:
		get_node("Grid"+str(d)).set_pressed_no_signal(d == division)
	timeline.configure(patterns[level], level == 3, division, _seconds(), _offset(), _length())
	timeline.display(_cursor())

func toggle_play():
	if not player.stream: return
	_cancel_scroll()
	if player.playing:
		play_time = player.get_playback_position()
		player.stop()
	else:
		if play_time >= _length()-0.01: play_time = 0
		player.play(play_time)
	timeline.display(_cursor())

func seek(seconds: float):
	_cancel_scroll()
	play_time = clampf(seconds, 0, _length())
	if player.playing:
		if play_time >= _length(): player.stop()
		else: player.play(play_time)
	timeline.display(_cursor())

func _seek_tick(tick: int):
	seek(_offset() + tick * _seconds())

func _cancel_scroll():
	scrolling = false
	up_held = false
	down_held = false

func _scroll(steps: float):
	if not player.stream or timeline.last_tick < 0: return
	if player.playing:
		play_time = player.get_playback_position()
		player.stop()
	if not scrolling:
		destination = _cursor()
	scrolling = true
	destination = clampf(destination + steps * timeline.stride, -_offset() / _seconds(), timeline.last_tick)

func _clock(seconds: float):
	var t := floori(seconds * 100)
	return "%d:%02d.%02d" % [t / 6000, (t / 100) % 60, t % 100]

func _process(delta):
	if not visible: return
	if analysis and not analysis.thread.is_alive(): _finish_analysis()
	if player.playing:
		play_time = minf(_length(), player.get_playback_position() + AudioServer.get_time_since_last_mix())
		timeline.display(_cursor())
	elif scrolling:
		var direction := int(up_held) - int(down_held)
		if direction:
			_scroll(direction * 10.0 * delta)
		var cursor := lerpf(_cursor(), destination, 1.0 - exp(-21.0 * delta))
		if absf(destination - cursor) < 0.001:
			cursor = destination
			scrolling = direction != 0
		play_time = _offset() + cursor * _seconds()
		timeline.display(cursor)
	$Play.text = "Pause" if player.playing else "Play"
	$Time.text = _clock(play_time)
	$Seek.set_value_no_signal(play_time)

func _notification(what):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_scroll()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		_autosave()

func fail(message: String):
	$Error.dialog_text = message
	$Error.popup_centered()

func _autosave():
	if not visible or not dirty or picking != Pick.NONE or $Discard.visible or $Error.visible: return
	# Keep the audio and cover pickers available while a new song is being set up.
	if selected < 0 and patterns.all(func(p): return p.is_empty()): return
	save(true)

func _save_error(message: String, automatic: bool):
	save_status = "Save !"
	$Save.text = save_status
	$Save.tooltip_text = message
	if not automatic: fail(message)

func save(automatic := false):
	$Autosave.stop()
	if not player.stream: return _save_error("Choose an audio file first.", automatic)
	if $SongTitle.text.strip_edges().is_empty(): return _save_error("Enter a song title.", automatic)
	if not $Bpm.text.is_valid_float() or not ($Bpm.text.to_float()>=1 and $Bpm.text.to_float()<=999):
		return _save_error("BPM must be between 1 and 999.", automatic)
	if not $Offset.text.is_valid_int() or $Offset.text.to_int()<0 or _offset()>=_length():
		return _save_error("Enter an offset in milliseconds within the audio duration.", automatic)
	var output := chart.duplicate(true)
	output.title = $SongTitle.text.strip_edges()
	output.genre = $Genre.text.strip_edges()
	output.bpm = $Bpm.text.to_float()
	output.offset_ms = $Offset.text.to_int()
	var limit := ceili((_length() - _offset()) / _seconds() - 0.000001)
	for i in 4:
		for tick in patterns[i]:
			if tick >= limit:
				if not automatic:
					player.stop()
					_cancel_scroll()
					play_time = _offset() + tick * _seconds()
					set_level(i)
				return _save_error("Some notes fall beyond the audio. Adjust BPM or offset, or remove red notes.", automatic)
		if patterns[i] != Store.decode(chart, i):
			Store.encode(output, i, patterns[i])
	var result := Store.save(entry,output,pending_cover)
	if result.has("error"): return _save_error(result.error, automatic)
	# Commit in place so playback, selection, scroll position and undo survive a save.
	if selected < 0:
		entry.id = result.id
		entry.dir = result.dir
		entry.audio = Store.asset(entry.dir, "song", Store.AUDIO)
		entry.cover = Store.asset(entry.dir, "cover", Store.COVERS)
		selected = catalog.size()
		catalog.append(entry)
		_cover_controls()
		$Filename.text = entry.audio.get_file()
	if not pending_cover.is_empty():
		entry.cover = Store.cover_path(entry.dir, entry.id, output)
		entry.texture = $Artwork.texture
		pending_cover = ""
	entry.hash = result.hash
	entry.chart = output
	chart = output
	original_id = result.id
	original_level = level
	$SongPicker.set_item_text(selected, chart.title)
	dirty = false
	saved = true
	save_status = "Autosaved" if automatic else "Saved"
	$Save.tooltip_text = ""
	$Save.text = save_status

func _input(event):
	if not visible: return
	if event is InputEventKey and not event.pressed:
		if event.keycode == KEY_UP: up_held = false
		if event.keycode == KEY_DOWN: down_held = false
		return
	if picking != Pick.NONE or $OpenFile.visible or $Discard.visible or $Error.visible or $SongPicker.get_popup().visible: return
	var focus = get_viewport().gui_get_focus_owner()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and focus is LineEdit and not focus.get_global_rect().has_point(event.position):
			focus.release_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var amount: float = event.factor if event.factor > 0 else 1.0
			_scroll(amount * (1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1))
			get_viewport().set_input_as_handled()
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.ctrl_pressed and event.keycode == KEY_S: save()
	elif event.keycode == KEY_ESCAPE:
		if focus is LineEdit: focus.release_focus()
		else: request_close()
	elif focus is LineEdit: return
	elif event.ctrl_pressed and event.keycode == KEY_Z: undo()
	elif event.ctrl_pressed and event.keycode == KEY_Y: redo()
	elif event.keycode == KEY_SPACE: toggle_play()
	elif event.keycode in [KEY_UP, KEY_DOWN]:
		if event.keycode == KEY_UP: up_held = true
		else: down_held = true
		_scroll(1 if up_held else -1)
	else: return
	get_viewport().set_input_as_handled()
