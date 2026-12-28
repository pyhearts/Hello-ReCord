extends Control

signal playtest(snapshot: Dictionary, difficulty: int, first: float, last: float)
signal closed(id: String, level: int)

const Tempo = preload("res://core/tempo_map.gd")
const MusicFX = preload("res://core/music_fx.gd")
const KeyNames = preload("res://ui/key_names.gd")
var tempo := Tempo.new(120,0)
var metadata := {}
var staged_changes := []
var staged_bpm := ""
var sections := []
var source_stream: AudioStream
var parts: Array[AudioStreamWAV] = []
var estimate := {}
var recording := false
var pressed_at := {}
var take := {}
var take_shifts := {}
var visible_take := {}
var take_level := 0
var take_time := 0.0
var record_offset_ms := 0.0
var output_ms := 0.0
var audio_clock := preload("res://core/audio_clock.gd").new()
var tap_sweep := false
var fx_preview := preload("res://ui/editor_music_fx.gd").new()
var fx_seed := 0
var audition_start := 0.0
var input_time := preload("res://core/input_time.gd").new()
const META := ["artist","charter","tags","description","chart_status","preview_ms"]
const FIELDS := ["Artist","Charter","Tags","Description","Status","Preview"]
@onready var sheet = $StudioPanel/Sheet
const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
const GRIDS = [4, 8, 12, 16, 24, 32, 48, 64]
const BAR = Store.TICKS_PER_BAR
const EDIT_KEYS = [KEY_S, KEY_D, KEY_L, KEY_SEMICOLON, KEY_J, KEY_K]
var edit_keys := EDIT_KEYS.duplicate()
var game_keys := [KEY_S,KEY_D,KEY_L,KEY_SEMICOLON,KEY_SPACE,KEY_ALT]
var use_game_keys := false
var transport_key := KEY_SPACE
var pending_alt := false
const WAVE_LEVELS := [65,35,0,100]
const WaveView = preload("res://ui/chart_timeline.gd").WaveView
const WAVE_COLORS := [Color("8ae1cf"),Color("65d4ff"),Color("c7a7ff"),Color("ffa669"),Color("d0fa72")]
var wave_view := WaveView.SPLIT
var wave_index := 0
const ONSET_MODES := ["All", "Strong", "Off"]
var onset_mode := 0
const RATES = [1.0, 0.75, 0.5]
var division := 8
var endings: Array[Dictionary] = []
var shifts: Array[Dictionary] = []
var scrub_fade: Tween
var repeat_delay := 0.0
var loop_a := -1.0
var loop_b := -1.0
var rate_index := 0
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
var field_values := {}
var editing_field := ""
var draft := ConfigFile.new()
var draft_path := ""
var restore_path := ""
var auto_quit := true
var last_cue_tick := -1
# Copies belong to the editor session, independent of the loaded song and level.
var clipboard := {}
var clipboard_shifts := {}
var select_all_time := -10000
var prior_selection := {}
var ratings := ["","","",""]
var grids := [8,8,8,8]
var notice := ""
var notice_time := 0.0
enum Pick { NONE, NEW_SONG, AUDIO, COVER }
var picking := Pick.NONE
var pending_cover := ""
var analysis: Analysis
var level_fade: Tween
var detected_ms := -1.0
var align_import := false
var play_time := 0.0
var original_id := ""
var original_level := 0
@onready var audition: AudioStreamPlayer = $Audition
@onready var timeline = $Timeline
@onready var player: AudioStreamPlayer = $AudioPlayer
@onready var editor_level := player.volume_db

func _ready():
	$Solo.disabled = true
	$Solo.toggled.connect(_toggle_solo)
	$Pitch.toggled.connect(func(enabled):
		timeline.get_node("Window/PitchRoll").visible = enabled
		_update_tools())
	for button in $WaveViews.get_children():
		button.pressed.connect(_select_wave.bind(button.get_index()))
	$KeyMode.pressed.connect(func():
		_record(false)
		use_game_keys=not use_game_keys
		_update_tools())
	$Wave.pressed.connect(func():
		wave_index=(wave_index+1)%WAVE_LEVELS.size()
		_update_tools())
	$Onsets.pressed.connect(func():
		if not WAVE_LEVELS[wave_index]:
			wave_index = 0
			onset_mode = 0
		else:
			onset_mode = (onset_mode+1) % ONSET_MODES.size()
		_update_tools())
	$ZoomOut.pressed.connect(_zoom.bind(-0.25))
	$ZoomReset.pressed.connect(_zoom.bind(0.0))
	$ZoomIn.pressed.connect(_zoom.bind(0.25))
	$PreviousNote.pressed.connect(_jump_note.bind(-1))
	$NextNote.pressed.connect(_jump_note.bind(1))
	$Undo.tooltip_text="Undo   /   Ctrl+Z"
	$Redo.tooltip_text="Redo   /   Ctrl+Y"
	$Test.tooltip_text="Test from cursor or loop start   /   F5"
	$Save.tooltip_text="Save   /   Ctrl+S"
	_update_tools()
	$Density.jump.connect(func(time): seek(time))
	$Studio.pressed.connect(_open_studio)
	$Record.toggled.connect(_record)
	sheet.get_node("Cancel").pressed.connect(func(): $StudioPanel.hide())
	sheet.get_node("Apply").pressed.connect(_apply_studio)
	sheet.get_node("Mark").pressed.connect(func(): sheet.get_node("Preview").text = str(roundi(play_time*1000)))
	sheet.get_node("Add").pressed.connect(_add_tempo)
	sheet.get_node("Remove").pressed.connect(_remove_tempo)
	sheet.get_node("Changes").item_selected.connect(_edit_change)
	sheet.get_node("Sections").item_selected.connect(_pick_section)
	sheet.get_node("Seek").pressed.connect(_seek_issue)
	sheet.get_node("Issues").item_activated.connect(func(_i): _seek_issue())
	sheet.get_node("Onsets").item_activated.connect(_choose_onset)
	$Back.pressed.connect(request_close)
	$Test.pressed.connect(_test)
	$Generate.pressed.connect(_open_generator)
	$AutoChart.test_requested.connect(_test_generated)
	$AutoChart.apply_requested.connect(_apply_generated)
	$AutoChart.dismissed.connect(func():
		if dirty: $Autosave.start())
	$BeatAudio.stream = _tone(1050)
	$HitAudio.stream = _tone(1760)
	$Help.toggled.connect(_show_shortcuts)
	$Shortcuts/Sheet/More.pressed.connect($Shortcuts/Sheet/Extra.show)
	$Shortcuts/Sheet/Extra/Back.pressed.connect($Shortcuts/Sheet/Extra.hide)
	$Lv.text_changed.connect(func(value):
		if editing_field == "Lv" and not undo_stack.is_empty() and undo_stack.back().get("rating",-1) == level:
			undo_stack.back().after = value
		else:
			undo_stack.append({"rating":level,"before":ratings[level],"after":value})
		editing_field = "Lv"
		redo_stack.clear()
		ratings[level] = value
		_changed(value))
	$Lv.focus_exited.connect(func(): editing_field = "")
	$Lv.text_submitted.connect(func(_text): get_viewport().gui_release_focus())
	$Shortcuts.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			$Help.button_pressed = false)
	$NewSong.pressed.connect(func(): _guard(_choose.bind(Pick.NEW_SONG)))
	$SongPicker.item_selected.connect(func(i):
		$SongPicker.select(selected if selected >= 0 else catalog.size())
		_guard(_load_song.bind(i)))
	$Save.pressed.connect(save)
	$Autosave.timeout.connect(_autosave)
	$Play.pressed.connect(toggle_play)
	$Undo.pressed.connect(undo)
	$Redo.pressed.connect(redo)
	$Repeat.pressed.connect(_repeat_selection)
	$Mirror.pressed.connect(_move_selection.bind(0,0,true))
	$Free.toggled.connect(func(enabled): timeline.free_mode = enabled)
	timeline.placed.connect(_place_free)
	timeline.edited.connect(edit_cell)
	timeline.settle_scroll.connect(_finish_scroll)
	timeline.edit_rejected.connect(_notice)
	timeline.move_selection.connect(_move_selection)
	timeline.preview_move.connect(_move_selection.bind(false, true))
	timeline.seek_tick.connect(_seek_tick)
	timeline.seek_onset.connect(func(seconds):
		seek(seconds)
		if not player.playing: _audition(seconds))
	player.finished.connect(_on_finished)
	$Scrub.toggled.connect(func(enabled):
		if not enabled: _stop_audition())
	$Rate.pressed.connect(_change_rate)
	$MarkA.pressed.connect(_mark.bind(true))
	$MarkB.pressed.connect(_mark.bind(false))
	$Loop.pressed.connect(_toggle_loop)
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
	$Discard.confirmed.connect(func():
		dirty = false
		_clear_draft()
		pending.call())
	$DraftTimer.timeout.connect(_write_draft)
	$Recover.confirmed.connect(_recover)
	$Recover.add_button("Discard draft",true,"discard")
	$Recover.custom_action.connect(func(action):
		if action == "discard" and not restore_path.is_empty():
			DirAccess.remove_absolute(restore_path)
			restore_path = ""
			$Recover.hide())
	$Recover.canceled.connect(func():
		if not restore_path.is_empty(): _archive_draft(restore_path)
		restore_path = "")
	for input in [$SongTitle,$Genre,$Bpm,$Offset]:
		input.text_changed.connect(_field_changed.bind(input))
		input.focus_exited.connect(func(): editing_field = "")
		input.text_submitted.connect(func(_text): get_viewport().gui_release_focus())
	for i in 4:
		get_node("Level"+str(i)).pressed.connect(set_level.bind(i))

func _select_wave(view: int):
	if not WAVE_LEVELS[wave_index]:
		wave_index = 0
	elif wave_view == view:
		view = WaveView.SPLIT
	wave_view = view
	if $Solo.button_pressed:
		if view in [WaveView.SPLIT,WaveView.MIX]: $Solo.button_pressed = false
		else: _toggle_solo(true)
	_update_tools()

func _toggle_solo(enabled: bool):
	if not source_stream or parts.size()!=3: return
	if enabled and wave_view in [WaveView.MIX,WaveView.SPLIT]:
		wave_view = WaveView.MELODY
		_update_tools()
	var playing := player.playing
	_stop_audition()
	player.stream = parts[wave_view-1] if enabled else source_stream
	audition.stream = player.stream
	if playing: _start_player()

func original_audio() -> AudioStream:
	var stream := player.stream
	if stream is AudioStreamWAV and stream in parts:
		return source_stream
	return stream

func _update_tools():
	edit_keys = game_keys.duplicate() if use_game_keys else EDIT_KEYS.duplicate()
	transport_key=KEY_SPACE
	for code in [KEY_SPACE,KEY_ENTER,KEY_KP_ENTER,KEY_F9,KEY_F10,KEY_F11,KEY_F12]:
		if code not in edit_keys:
			transport_key=code
			break
	var transport := KeyNames.compact(transport_key)
	var names := PackedStringArray()
	for i in 6:
		var code: int=edit_keys[i]
		var label := KeyNames.compact(code)
		names.append(label)
		var head: Label=timeline.get_node("Head"+str(i))
		head.text=("FX " if i>=4 else "")+label
		KeyNames.fit(head, head.text, 12 if head.text.length()>6 else 15)
	var keys: Label = $Shortcuts/Sheet/EditKeys
	var actions: Label = $Shortcuts/Sheet/EditActions
	var taps := "  ".join(names.slice(0,4))
	var tap_actions := "Tap notes"
	if KeyNames.width(keys, taps, 14) > keys.size.x - 4:
		taps = "  ".join(names.slice(0,2)) + "\n" + "  ".join(names.slice(2,4))
		tap_actions = "Tap lanes 1–2\nTap lanes 3–4"
	keys.text = "Click\nDrag\nAlt + click\nRight click\n" + taps + "\n" + names[4] + "  " + names[5]
	actions.text = "Add / remove\nDraw / resize hold\nFree placement\nDelete note\n" + tap_actions + "\nFX notes  ·  SC"
	keys.clip_text = true
	actions.add_theme_font_size_override("font_size", KeyNames.fit(keys, keys.text, 14))
	$Shortcuts/Sheet/PlaybackKeys.text=transport+"\n↑  ↓  /  Wheel\n←  →\n[   ]\nR\nShift + R"
	$StudioPanel/Sheet/RecHelp.text="Use "+"  ".join(names)+"\nHold to draw. Stop REC to group edits."
	KeyNames.fit($StudioPanel/Sheet/RecHelp, $StudioPanel/Sheet/RecHelp.text, 13)
	$Play.tooltip_text="Play / pause   •   "+transport
	$KeyMode.text="Keys   /   Game" if use_game_keys else "Keys   /   Editor"
	$KeyMode.modulate=Color("d0fa72") if use_game_keys else Color.WHITE
	$Wave.text="Wave   %d%%" % WAVE_LEVELS[wave_index] if WAVE_LEVELS[wave_index] else "Wave   Off"
	var mode := onset_mode if WAVE_LEVELS[wave_index] else 2
	$Onsets.text = "Onsets  " + ONSET_MODES[mode]
	$Onsets.modulate = [Color("68dcff"),Color("ffca70"),Color.WHITE][mode]
	for button in $WaveViews.get_children():
		var index: int = button.get_index()
		button.set_pressed_no_signal(index == wave_view and WAVE_LEVELS[wave_index] > 0)
		button.modulate = WAVE_COLORS[index] if WAVE_LEVELS[wave_index] else Color("a8afaf")
	timeline.set_wave_style(WAVE_LEVELS[wave_index]/100.0,mode,wave_view)
	$ZoomReset.text="%d%%" % roundi(timeline.zoom*100)
	$ZoomOut.disabled=timeline.zoom<=1.0
	$ZoomIn.disabled=timeline.zoom>=3.0

func _zoom(step: float):
	if scrolling: _cancel_scroll()
	timeline.zoom=clampf(timeline.zoom+step,1.0,3.0) if step else 1.0
	_update_tools()
	_refresh()

func _jump_note(direction: int):
	_settle()
	var at := _cursor()
	var nearest := -1
	for tick in patterns[level]:
		if (tick-at)*direction<=0.0001: continue
		if nearest<0 or (nearest-tick)*direction>0: nearest=tick
	if nearest<0: _notice("No more notes")
	else: _seek_tick(nearest)

func open(songs: Array, index: int, difficulty: int):
	_update_tools()
	auto_quit = get_tree().auto_accept_quit
	get_tree().auto_accept_quit = false
	catalog = songs
	level = difficulty
	original_level = difficulty
	original_id = "" if catalog.is_empty() else catalog[index].id
	show()
	if catalog.is_empty():
		_new_song()
		_offer_recovery(draft_path)
	else:
		_load_song(index)
	if not $Recover.visible and selected >= 0: _offer_recovery("user://new_chart.draft")

func _tone(hz: float) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 44100
	var bytes := PackedByteArray()
	bytes.resize(3528)
	for i in 1764:
		var t := i / 44100.0
		bytes.encode_s16(i * 2,roundi(26000.0 * sin(TAU * t * hz) * exp(-120.0 * t)))
	stream.data = bytes
	return stream

func _cues():
	var tick := floori(_cursor() + 0.000001)
	if tick < last_cue_tick or tick - last_cue_tick > BAR: last_cue_tick = tick - 1
	for current in range(maxi(0,last_cue_tick + 1),tick + 1):
		if $Click.button_pressed and current % (BAR / 4) == 0:
			$BeatAudio.pitch_scale = 1.5 if current % BAR == 0 else 1.0
			$BeatAudio.play()
		if $Hits.button_pressed and patterns[level].has(current):
			$HitAudio.play()
	last_cue_tick = tick

func _open_generator():
	if not player.stream: return fail("Choose an audio file first.")
	if not $Bpm.text.is_valid_float() or not ($Bpm.text.to_float() >= 1 and $Bpm.text.to_float() <= 999) or not $Offset.text.is_valid_float() or not (_offset() >= 0 and _offset() < _length()):
		return fail("Check BPM and offset before generating notes.")
	_record(false)
	_settle()
	_stop_player()
	timeline.cancel_drag()
	get_viewport().gui_release_focus()
	$Autosave.stop()
	for lane in 6:
		var path := "Head" + str(lane)
		var label: Label = $AutoChart/Sheet/Timeline.get_node(path)
		label.text = timeline.get_node(path).text
		label.add_theme_font_size_override("font_size",timeline.get_node(path).get_theme_font_size("font_size"))
	var count := 0
	for row in patterns[level].values(): count += row.size()
	$AutoChart.open(original_audio(),tempo,level,$SongTitle.text,count,entry.audio)

func _test_generated(notes: Dictionary, tails: Dictionary, start: float):
	_play_snapshot(notes,tails,{},start,_length(),$AutoChart.video_scroll if $AutoChart.video_mode else null)

func _set_scroll(target: Dictionary, points: Array):
	if not target.has("scroll_changes"): target.scroll_changes = [[],[],[],[]]
	target.scroll_changes[level] = points.duplicate(true)
	if target.scroll_changes.all(func(items): return items.is_empty()):
		target.erase("scroll_changes")

func _apply_generated(notes: Dictionary):
	if notes.is_empty(): return
	var before := {}
	for tick in patterns[level]:
		for lane in patterns[level][tick]:
			before[Vector2i(tick,lane)] = timeline.tail_at(tick,lane)
	var error := _batch_error(before,notes,{})
	if not error.is_empty(): return fail(error)
	_batch(before,notes,{},$AutoChart.video_scroll if $AutoChart.video_mode else null)
	timeline.clear_selection()
	$AutoChart.dismiss()
	_notice("%d notes applied" % notes.size())

func _test():
	_record(false)
	if not player.stream or patterns[level].is_empty(): return fail("Add notes before testing.")
	if not $Bpm.text.is_valid_float() or $Bpm.text.to_float() < 1 or $Bpm.text.to_float() > 999 or not $Offset.text.is_valid_float() or $Offset.text.to_float() < 0 or _offset() >= _length():
		return fail("Check BPM and offset before testing.")
	_settle()
	timeline.cancel_drag()
	_stop_player()
	$Autosave.stop()
	if dirty: _write_draft()
	var first := loop_a if $Loop.button_pressed else play_time
	var last := loop_b if $Loop.button_pressed else _length()
	_play_snapshot(patterns[level],endings[level],shifts[level],first,last)

func _play_snapshot(notes: Dictionary, tails: Dictionary, timing: Dictionary, first: float, last: float, scroll = null):
	var snapshot := chart.duplicate(true)
	if scroll != null: _set_scroll(snapshot,scroll)
	_put_metadata(snapshot)
	snapshot.title = $SongTitle.text
	snapshot.bpm = $Bpm.text.to_float()
	snapshot.offset_ms = $Offset.text.to_float()
	if not Tempo.valid(snapshot.get("bpm_changes",[]),snapshot.bpm):
		return fail("Check section offsets and BPM before testing.")
	Store.encode(snapshot,level,notes,tails,timing)
	if not Store.valid_shifts(snapshot,level,notes,_length()):
		return fail("Check note timing after the tempo or offset change.")
	playtest.emit(snapshot,level,first,last)

func resume_editing():
	if $AutoChart.visible: return
	if dirty: $Autosave.start()
	timeline.display(_cursor())

func request_quit():
	if $AutoChart.visible: $AutoChart.dismiss()
	if $StudioPanel.visible and not _apply_studio(): return
	if picking != Pick.NONE or $Discard.visible or $Recover.visible or $Error.visible: return
	_guard(get_tree().quit)

func _show_shortcuts(enabled: bool):
	_record(false)
	if enabled:
		get_viewport().gui_release_focus()
		timeline.cancel_drag()
		_settle()
	$Shortcuts/Sheet/Extra.hide()
	$Shortcuts.visible = enabled

func _guard(action: Callable):
	_record(false)
	_autosave()
	if not dirty:
		action.call()
	else:
		pending = action
		_write_draft()
		var reason: String = $Save.tooltip_text
		if reason.is_empty(): reason = "This song has not been saved yet."
		$Discard.dialog_text = reason + "\nDiscard unsaved changes? Cancel to keep editing."
		$Discard.popup_centered()

func request_close():
	_guard(_close)

func _close():
	$AutoChart.reset()
	get_tree().auto_accept_quit = auto_quit
	$DraftTimer.stop()
	$Help.button_pressed = false
	$Autosave.stop()
	_stop_analysis()
	timeline.set_waveform({})
	timeline.cancel_drag()
	_cancel_scroll()
	audition.stream = null
	_stop_player()
	player.stream = null
	source_stream = null
	parts.clear()
	hide()
	closed.emit(original_id, level if selected >= 0 else original_level)

func _new_song():
	selected = -1
	entry = {"audio":"", "cover":""}
	chart = {"title":"", "genre":"CUSTOM", "bpm":120, "offset_ms":0, "chart_version":Store.CHART_VERSION, "charts":[[],[],[],[]]}
	player.stream = null
	$Artwork.texture = Store.DEFAULT_COVER
	_setup()

func _load_song(index):
	selected = index
	entry = catalog[index]
	original_id = entry.id
	original_level = level
	chart = entry.chart.duplicate(true)
	player.stream = Store.load_audio(entry.audio)
	$Artwork.texture = Store.artwork(entry)
	_setup()
	_offer_recovery(draft_path)

func _setup():
	_read_metadata(chart)
	$StudioPanel.hide()
	_record(false)
	loading = true
	$DraftTimer.stop()
	draft_path = _draft_name()
	pending_cover = ""
	$Autosave.stop()
	_stop_player()
	play_time = 0.0
	_cancel_scroll()
	timeline.cancel_drag()
	timeline.selection.clear()
	endings.clear()
	shifts.clear()
	patterns.clear()
	for i in 4:
		var d := Store.divisions(chart,i)
		grids[i] = d if d in GRIDS else 64
		var rating := Store.rating(chart,i)
		ratings[i] = str(rating) if rating > 0 else ""
		patterns.append(Store.decode(chart, i))
		endings.append(Store.holds(chart, i))
		shifts.append(Store.shifts(chart,i))
	$SongPicker.clear()
	for song in catalog: $SongPicker.add_item(song.chart.title)
	if selected < 0: $SongPicker.add_item("New song")
	$SongPicker.select(selected if selected >= 0 else catalog.size())
	_cover_controls()
	$SongTitle.text = chart.title
	$Bpm.text = String.num(chart.bpm, 4)
	$Offset.text = str(chart.get("offset_ms",0))
	play_time = minf(_offset(), _length())
	$Genre.text = chart.get("genre","CUSTOM")
	_sync_fields()
	_select_grid()
	undo_stack.clear()
	redo_stack.clear()
	dirty = false
	saved = false
	save_status = "Save"
	$Save.tooltip_text = ""
	loading = false
	_sync_audio()
	_refresh()

func _select_grid():
	division = grids[level]
	$Lv.text = ratings[level]

func _sync_fields():
	editing_field = ""
	for input in [$SongTitle,$Genre,$Bpm,$Offset]:
		field_values[str(input.name)] = input.text

func _field_changed(value: String, input: LineEdit):
	if loading: return
	var field := str(input.name)
	if editing_field == field and not undo_stack.is_empty() and undo_stack.back().get("field") == field:
		undo_stack.back().after = value
	else:
		undo_stack.append({"field":field,"before":field_values[field],"after":value})
		if undo_stack.size() > 160: undo_stack.pop_front()
	editing_field = field
	field_values[field] = value
	redo_stack.clear()
	_changed(value)

func _draft_name() -> String:
	if selected < 0: return "user://new_chart.draft"
	return "user://chart_" + str(entry.id).sha256_text() + ".draft"

func _clear_draft():
	$DraftTimer.stop()
	if FileAccess.file_exists(draft_path): DirAccess.remove_absolute(draft_path)

func _write_draft():
	if not dirty or not player.stream: return
	var file := ConfigFile.new()
	var snapshot := chart.duplicate(true)
	Store.encode_all(snapshot,patterns,endings,shifts,grids)
	_put_metadata(snapshot)
	file.set_value("edit","chart",snapshot)
	file.set_value("edit","ratings",ratings)
	file.set_value("edit","grids",grids)
	file.set_value("edit","fields",[$SongTitle.text,$Genre.text,$Bpm.text,$Offset.text])
	file.set_value("edit","audio",entry.audio)
	file.set_value("edit","cover",entry.cover if selected < 0 else pending_cover)
	file.set_value("edit","hash",entry.get("hash",""))
	file.set_value("edit","level",level)
	file.set_value("edit","time",play_time)
	if file.save(draft_path + ".tmp") == OK and DirAccess.rename_absolute(draft_path + ".tmp",draft_path) == OK: return
	$Save.tooltip_text += " Could not write a recovery copy."

func _archive_draft(path: String):
	var backup := path + "." + str(int(Time.get_unix_time_from_system())) + ".bak"
	if DirAccess.rename_absolute(path,backup) != OK:
		push_warning("Could not archive draft at " + path)

func _offer_recovery(path: String):
	if not FileAccess.file_exists(path): return
	draft = ConfigFile.new()
	if draft.load(path) != OK or not draft.has_section_key("edit","chart"): return
	var is_new := path == "user://new_chart.draft"
	if not is_new and draft.get_value("edit","hash") != entry.hash:
		# A newer chart must not be overwritten with a stale recovery file.
		_archive_draft(path)
		$Save.tooltip_text = "A recovery copy exists for an older chart revision."
		return
	restore_path = path
	$Recover.dialog_text = "Restore unsaved changes to " + str(draft.get_value("edit","fields")[0]) + "?"
	$Recover.popup_centered()

func _recover():
	if restore_path == "user://new_chart.draft":
		var path: String = draft.get_value("edit","audio")
		var stream := Store.load_audio(path)
		if not stream: return fail("The original audio is unavailable. The recovery copy was kept.")
		_new_song()
		entry.audio = path
		entry.cover = draft.get_value("edit","cover")
		player.stream = stream
		_sync_audio()
		$Artwork.texture = Store.artwork(entry)
	else:
		pending_cover = draft.get_value("edit","cover")
		if not pending_cover.is_empty(): $Artwork.texture = Store.image(pending_cover)
	var snapshot: Dictionary = draft.get_value("edit","chart")
	if snapshot.has("scroll_changes"): chart.scroll_changes = snapshot.scroll_changes.duplicate(true)
	else: chart.erase("scroll_changes")
	_read_metadata(snapshot)
	for i in 4:
		patterns[i] = Store.decode(snapshot,i)
		endings[i] = Store.holds(snapshot,i)
		shifts[i] = Store.shifts(snapshot,i)
	var fields: Array = draft.get_value("edit","fields")
	$SongTitle.text = fields[0]
	$Genre.text = fields[1]
	$Bpm.text = fields[2]
	$Offset.text = fields[3]
	_sync_fields()
	level = draft.get_value("edit","level")
	ratings = draft.get_value("edit","ratings",ratings)
	grids = draft.get_value("edit","grids",grids)
	_select_grid()
	play_time = draft.get_value("edit","time")
	restore_path = ""
	_changed("")

func _cover_controls():
	$Audio.visible = selected < 0
	$Cover.offset_left = 167 if selected < 0 else 52
	$Cover.text = "Cover" if selected < 0 else "Change cover"

func _sync_audio(auto_align := false):
	fx_seed = MusicFX.song_seed(entry.audio) if tap_sweep and player.stream else 0
	source_stream = original_audio()
	if player.stream != source_stream: player.stream = source_stream
	parts.clear()
	$Solo.set_pressed_no_signal(false)
	$Solo.disabled = true
	$AutoChart.reset()
	$Generate.disabled = not player.stream
	audition.stream = player.stream
	_clear_loop()
	$Filename.text = entry.audio.get_file() if player.stream else "OGG  /  MP3  /  WAV"
	$Seek.max_value = _length()
	$Seek.set_value_no_signal(0.0)
	$Duration.text = _clock(_length())
	$Play.disabled = not player.stream
	$Test.disabled = not player.stream
	$Seek.editable = player.stream != null
	_stop_analysis()
	timeline.set_waveform({})
	detected_ms = -1
	estimate = {}
	sections.clear()
	$AutoOffset.disabled = true
	$AutoOffset.text = "Auto offset"
	$AutoOffset.tooltip_text = ""
	if not player.stream: return
	var gain := Analysis.cached_gain(entry.audio, player.stream)
	player.volume_db = editor_level + (-6.0 if is_nan(gain) else gain)
	align_import = auto_align
	analysis = Analysis.new()
	analysis.estimate = true
	analysis.bpm_hint = clampf($Bpm.text.to_float(),1,999)
	if analysis.begin(player.stream) != OK:
		player.volume_db = editor_level
		_stop_analysis()
		$AutoOffset.text = "Analysis unavailable"
		return
	$AutoOffset.text = "Analyzing…"

func _stop_analysis():
	if level_fade: level_fade.kill()
	align_import = false
	if analysis:
		analysis.stop()
		analysis = null

func _exit_tree():
	fx_preview.stop()
	if visible and is_node_ready():
		if dirty: _write_draft()
		get_tree().auto_accept_quit = auto_quit
	_stop_analysis()

func _finish_analysis():
	var data: Dictionary = analysis.thread.wait_to_finish()
	analysis = null
	Analysis.save_gain(entry.audio, player.stream, data.gain_db)
	if player.playing:
		level_fade = create_tween()
		level_fade.tween_property(player, "volume_db", editor_level + data.gain_db, 0.45)
	else:
		player.volume_db = editor_level + data.gain_db
	timeline.set_waveform(data)
	for i in data.tracks.size():
		var part := AudioStreamWAV.new()
		part.format = AudioStreamWAV.FORMAT_16_BITS
		part.mix_rate = 4000 if i==1 else 8000
		part.data = data.tracks[i]
		parts.append(part)
	$Solo.disabled = parts.size()!=3
	detected_ms = data.onset
	estimate = data.estimate
	sections = data.sections
	if $StudioPanel.visible: _show_estimate()
	$AutoOffset.disabled = detected_ms < 0
	$AutoOffset.text = "Auto offset" if detected_ms >= 0 else "No onset detected"
	if detected_ms >= 0:
		$AutoOffset.tooltip_text = "First sound: %.3f ms" % detected_ms
		if align_import: _apply_onset()
	align_import = false
	if $AutoChart.visible: $AutoChart.update_tempo(tempo)
	timeline.display(_cursor())

func _apply_onset():
	if detected_ms < 0: return
	var before: String = $Offset.text
	if before != str(detected_ms):
		undo_stack.append({"offset":true, "before":before, "after":str(detected_ms)})
		redo_stack.clear()
		$Offset.text = str(detected_ms)
		_sync_fields()
		_changed("")
	if not player.playing: seek(_offset())

func _choose(kind: Pick):
	_record(false)
	if picking != Pick.NONE: return
	picking = kind
	_stop_player()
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
	_sync_fields()
	_changed("")

func _changed(_value, note_edit := false):
	if loading: return
	last_cue_tick = floori(_cursor())
	if not note_edit: _cancel_scroll()
	dirty = true
	saved = false
	save_status = "Save *"
	$Save.tooltip_text = ""
	$Autosave.start()
	$DraftTimer.start()
	_refresh()

func _length() -> float:
	var stream := original_audio()
	return stream.get_length() if stream else 0.0

func _seconds() -> float:
	return 240.0 / (BAR * clampf($Bpm.text.to_float(), 1.0, 999.0))

func _offset() -> float:
	return maxf(0.0, $Offset.text.to_float() / 1000.0)

func _cursor() -> float:
	return tempo.tick_at(play_time)

func set_level(index: int):
	_record(false)
	timeline.cancel_drag()
	timeline.selection.clear()
	_cancel_scroll()
	level = index
	original_level = level
	_select_grid()
	_refresh()

func set_grid(d: int):
	_record(false)
	timeline.cancel_drag()
	_cancel_scroll()
	division = d
	grids[level] = d
	_refresh()

func edit_cell(tick: int, lane: int, tail: int):
	if lane < 0 or lane >= (6 if level == 3 else 4): return
	if tick < 0 or tail >= timeline.limit: return _notice("Outside audio")
	var before: int = timeline.tail_at(tick, lane) if lane in patterns[level].get(tick, []) else -1
	if before == tail: return
	if tail != -1 and not timeline.can_place(tick, lane, tail): return _notice("Notes overlap")
	timeline.selection.clear()
	undo_stack.append({"level":level, "tick":tick, "lane":lane, "before":before, "after":tail,
		"shift":shifts[level].get(Vector2i(tick,lane),0),
		"time":play_time, "division":division})
	if undo_stack.size() > 160: undo_stack.pop_front()
	redo_stack.clear()
	_set_note(tick, lane, tail)

func _set_note(tick: int, lane: int, tail: int, refresh := true):
	var group: Array = patterns[level].get(tick, [])
	if tail < 0:
		group.erase(lane)
	elif lane not in group:
		group.append(lane)
		group.sort()
	if group.is_empty(): patterns[level].erase(tick)
	else: patterns[level][tick] = group
	var key := Vector2i(tick, lane)
	if tail < 0: shifts[level].erase(key)
	if tail > tick: endings[level][key] = tail
	else: endings[level].erase(key)
	if refresh: _changed("", true)

func _notice(text: String):
	notice = text
	notice_time = 1.6

func _selection_shifts(group: Dictionary) -> Dictionary:
	var result := {}
	for key in group:
		if shifts[level].has(key): result[key] = shifts[level][key]
	return result

func _nudge(us: int):
	if timeline.selection.is_empty(): return _notice("Select notes first")
	var changes := {}
	for key in timeline.selection:
		var shifted: int = shifts[level].get(key,0) + us if us else 0
		if not Store.shift_ok(tempo,key.x,timeline.selection[key],shifted,_length()):
			return _notice("Timing limit reached at half a tick")
		if shifted: changes[key] = shifted
	_batch(timeline.selection,timeline.selection,changes)

func _fine_shift(tick: int, tail: int, raw: float) -> int:
	var us := roundi((tempo.seconds(raw)-tempo.seconds(tick))*1e6)
	# One fine shift applies to both ends of a hold, even across tempo changes.
	for at in [tick,tail]:
		var center := tempo.seconds(at)
		var low := maxi(ceili(-center*1e6),floori((tempo.seconds(at-0.5)-center)*1e6)+1)
		var high := ceili((minf(_length(),tempo.seconds(at+0.5))-center)*1e6)-1
		us = clampi(us,low,high)
	return us

func _place_free(tick: int, lane: int, tail: int, raw: float):
	var key := Vector2i(tick,lane)
	var us := _fine_shift(tick,tail,raw)
	_batch({},{key:tail},{key:us} if us else {})
	timeline.clear_selection()

func _repeat_selection():
	var group: Dictionary = timeline.selection
	if group.is_empty(): return _notice("Select notes first")
	var first := 2147483647
	var end := 0
	for key in group:
		first = mini(first,key.x)
		end = maxi(end,group[key])
	# Infer the subdivision from the selected heads, independent of zoom.
	var unit := 0
	for key in group:
		var gap: int = key.x-first
		while gap:
			var remainder := unit%gap
			unit = gap
			gap = remainder
	if not unit: unit = timeline.stride
	var span := ((end-first)/unit+1)*unit
	var added := {}
	var timing := {}
	for key in group:
		var target := Vector2i(key.x+span,key.y)
		added[target] = group[key]+span
		if shifts[level].has(key): timing[target] = shifts[level][key]
	_batch({},added,timing)
	if timeline.selection==added and first+span>_cursor()+timeline.baseline/timeline.scale_y:
		seek(tempo.seconds(first+span))

func _copy():
	if timeline.selection.is_empty(): return _notice("Select notes first")
	clipboard = timeline.selection.duplicate()
	clipboard_shifts = _selection_shifts(clipboard)
	_notice("%d copied" % clipboard.size())

func _paste():
	if clipboard.is_empty(): return _notice("Clipboard empty")
	var keys := clipboard.keys()
	if level != 3:
		keys = keys.filter(func(key): return key.y < 4)
	if keys.is_empty(): return _notice("FX requires SC")
	_settle()
	var start := 2147483647
	for key in keys: start = mini(start,key.x)
	var delta := roundi(_cursor() / timeline.stride) * int(timeline.stride) - start
	var added := {}
	var moved := {}
	for key in keys:
		var target := Vector2i(key.x + delta,key.y)
		added[target] = clipboard[key] + delta
		if clipboard_shifts.has(key): moved[target] = clipboard_shifts[key]
	if keys.size() < clipboard.size():
		_notice("%d FX skipped (SC only)" % (clipboard.size() - keys.size()))
	_batch({},added,moved)

func _move_selection(ticks: int, columns: int, mirror := false, preview := false):
	if timeline.selection.is_empty(): return _notice("Select notes first")
	var added := {}
	var moved := {}
	for key in timeline.selection:
		var col: int = timeline.ORDER.find(key.y)
		col = 5-col if mirror else col+columns
		if col < 0 or col >= 6:
			if not preview: return _notice("Outside lanes")
			continue
		var target := Vector2i(key.x+ticks,timeline.ORDER[col])
		added[target] = timeline.selection[key]+ticks
		if shifts[level].has(key): moved[target] = shifts[level][key]
	if preview:
		var valid: bool = added.size() == timeline.selection.size() and _batch_error(timeline.selection,added,moved).is_empty()
		timeline.show_move_preview(added,moved,valid)
	else:
		_batch(timeline.selection,added,moved)

# Validate the entire operation before touching any notes, including hold bodies.
func _batch_error(removed: Dictionary, added: Dictionary, moved: Dictionary) -> String:
	for key in moved:
		if not Store.shift_ok(tempo,key.x,added[key],moved[key],_length()):
			return "Reset fine timing before moving this note"
	# Only inspect the destination ranges while dragging, even for long charts.
	var intervals := [[],[],[],[],[],[]]
	for key in added:
		if key.y >= 4 and level != 3: return "FX requires SC"
		if key.x < 0 or added[key] >= timeline.limit: return "Outside audio"
		if timeline.overlaps(key.x,key.y,added[key],removed): return "Notes overlap"
		intervals[key.y].append(Vector2i(key.x,added[key]))
	for group in intervals:
		group.sort()
		for i in range(1,group.size()):
			if group[i-1].y >= group[i].x: return "Notes overlap"
	return ""

func _batch(removed: Dictionary, added: Dictionary, moved := {}, scroll = null):
	var prior := _selection_shifts(removed)
	var change_scroll: bool = scroll != null and scroll != Store.scroll_changes(chart,level)
	if removed == added and prior == moved and not change_scroll: return
	var error := _batch_error(removed,added,moved)
	if not error.is_empty(): return _notice(error)
	var op := {"batch":true,"before":removed.duplicate(),"after":added.duplicate(),
			"prior":prior,"moved":moved,
			"level":level,"time":play_time,"division":division}
	if change_scroll:
		op.old_scroll = Store.scroll_changes(chart,level).duplicate(true)
		op.new_scroll = scroll.duplicate(true)
	undo_stack.append(op)
	if undo_stack.size() > 160: undo_stack.pop_front()
	redo_stack.clear()
	_apply_batch(op,op.after)

func _apply_batch(op: Dictionary,value: Dictionary):
	if op.has("new_scroll"):
		_set_scroll(chart,op.old_scroll if is_same(value,op.before) else op.new_scroll)
	for key in op.before: _set_note(key.x,key.y,-1,false)
	for key in op.after: _set_note(key.x,key.y,-1,false)
	for key in value: _set_note(key.x,key.y,value[key],false)
	shifts[level].merge(op.prior if is_same(value,op.before) else op.moved,true)
	timeline.selection = value.duplicate()
	_changed("")

func _key_note(lane: int):
	if not player.stream or timeline.selecting or timeline.moving: return
	_finish_scroll()
	var cursor := _cursor()
	var exact := roundi(cursor)
	if timeline.free_mode:
		if lane in patterns[level].get(exact,[]):
			edit_cell(exact,lane,-1)
		elif timeline.can_place(exact,lane,exact):
			_place_free(exact,lane,exact,cursor)
		else:
			_notice("Outside audio or overlap")
		return
	var tick := roundi(cursor / timeline.stride) * int(timeline.stride)
	# Jump-to-note can land on a finer subdivision than the current grid.
	if absf(cursor - exact) < 0.0001 and lane in patterns[level].get(exact, []):
		tick = exact
	if timeline.drag_lane == lane and timeline.anchor_tick == tick: return
	edit_cell(tick, lane, -1 if lane in patterns[level].get(tick, []) else tick)

func undo():
	_record(false)
	if undo_stack.is_empty(): return
	var op = undo_stack.pop_back()
	redo_stack.append(op)
	_restore(op, op.before)

func redo():
	_record(false)
	if redo_stack.is_empty(): return
	var op = redo_stack.pop_back()
	undo_stack.append(op)
	_restore(op, op.after)

func _restore(op, value):
	timeline.cancel_drag()
	_stop_player()
	_cancel_scroll()
	if op.has("metadata"):
		metadata = value.duplicate(true)
		if op.has("base"):
			$Bpm.text = op.base if is_same(value,op.before) else op.next_base
			_sync_fields()
		_changed("")
		return
	if op.has("rating"):
		editing_field = ""
		ratings[op.rating] = value
		set_level(op.rating)
		_changed("")
		return
	if op.has("field") or op.has("offset"):
		get_node(op.get("field","Offset")).text = value
		_sync_fields()
		if op.has("offset"): play_time = minf(_length(), _offset())
		_changed("")
		return
	level = op.level
	division = op.division
	grids[level] = division
	$Lv.text = ratings[level]
	play_time = op.time
	if op.has("batch"): _apply_batch(op,value)
	else:
		timeline.selection.clear()
		if value >= 0 and op.shift: shifts[level][Vector2i(op.tick,op.lane)] = op.shift
		_set_note(op.tick, op.lane, value)

func _refresh():
	$Undo.disabled = undo_stack.is_empty()
	$Redo.disabled = redo_stack.is_empty()
	$Save.text = save_status
	var total := 0
	for tick in patterns[level]:
		total += patterns[level][tick].size()
	$Total.text = "%d   /   %d LN" % [total, endings[level].size()]
	for i in 4:
		get_node("Level"+str(i)).set_pressed_no_signal(i == level)
	for d in GRIDS:
		get_node("Grid"+str(d)).set_pressed_no_signal(d == division)
	tempo = Tempo.new(clampf($Bpm.text.to_float(),1,999),_offset(),metadata.get("bpm_changes",[]))
	fx_preview.prepare(tap_sweep and level == 3,fx_seed,patterns[level],endings[level],shifts[level],tempo)
	if player.playing: fx_preview.begin(play_time)
	timeline.tempo = tempo
	timeline.shifts = shifts[level]
	$Density.analyze(patterns[level],endings[level],tempo,_length())
	$Studio.text = "Song tools    /    %d flags" % $Density.issues.size()
	$Studio.tooltip_text = $Density.summary
	timeline.configure(patterns[level], endings[level], level == 3, division, _seconds(), _offset(), _length())
	timeline.display(_cursor())

func _stop_audition():
	if scrub_fade: scrub_fade.kill()
	audition.stop()
	if not player.playing: fx_preview.stop()

func _audition(at: float):
	_stop_audition()
	if not $Scrub.button_pressed or not audition.stream or at < 0 or at >= _length(): return
	var duration := clampf((tempo.seconds(_cursor()+timeline.stride)-play_time) / player.pitch_scale, 0.09, 0.25)
	audition.pitch_scale = player.pitch_scale
	audition.volume_db = player.volume_db
	audition_start = at
	fx_preview.begin(at)
	audition.play(at)
	scrub_fade = create_tween()
	scrub_fade.tween_interval(duration - 0.03)
	scrub_fade.tween_property(audition, "volume_db", -55.0, 0.03)
	scrub_fade.tween_callback(_stop_audition)

func _change_rate():
	_stop_audition()
	rate_index = (rate_index + 1) % RATES.size()
	player.pitch_scale = RATES[rate_index]
	if player.playing: _start_player()
	var bus := AudioServer.get_bus_index("Editor")
	if bus >= 0 and AudioServer.get_bus_effect_count(bus):
		var shift := AudioServer.get_bus_effect(bus,0) as AudioEffectPitchShift
		if shift:
			shift.pitch_scale = 1.0 / player.pitch_scale
			AudioServer.set_bus_effect_enabled(bus,0,rate_index != 0)
	$Rate.text = "%.2f×" % player.pitch_scale

func _clear_loop():
	loop_a = -1.0
	loop_b = -1.0
	$Loop.set_pressed_no_signal(false)
	_update_marks()

func _update_marks():
	for start in [true, false]:
		var button: Button = $MarkA if start else $MarkB
		var flag: Label = $Seek/FlagA if start else $Seek/FlagB
		var point := loop_a if start else loop_b
		button.disabled = not player.stream
		button.set_pressed_no_signal(point >= 0)
		button.tooltip_text = "[   Set loop start" if start else "]   Set loop end"
		flag.visible = point >= 0
		if flag.visible:
			button.tooltip_text += "    " + _clock(point)
			flag.position.x = ($Seek.size.x - 16.0) * point / _length()
			flag.get_node("Stamp").text = button.text + "  " + _clock(point)
			flag.get_node("Stamp").position.x = clampf(-25,-flag.position.x,$Seek.size.x - flag.position.x - 66)
	$Loop.disabled = loop_a < 0 or loop_b < 0

func _mark(start: bool):
	if not player.stream: return
	if scrolling: _settle()
	if start:
		loop_a = play_time
		if loop_b <= loop_a + 0.05: loop_b = -1.0
	elif play_time > maxf(loop_a, 0.0) + 0.05:
		if loop_a < 0: loop_a = 0.0
		loop_b = play_time
	_update_marks()
	$Loop.set_pressed_no_signal(not $Loop.disabled)
	if player.playing and $Loop.button_pressed: seek(loop_a)

func _toggle_loop():
	if Input.is_key_pressed(KEY_SHIFT):
		_clear_loop()
	elif $Loop.button_pressed and player.playing:
		seek(loop_a)

func _start_player():
	fx_preview.begin(play_time)
	audio_clock.begin(play_time, output_ms, player.pitch_scale)
	player.play(play_time)

func _stop_player():
	player.stop()
	fx_preview.stop()

func _on_finished():
	_record(false)
	if not visible or player.playing: return
	fx_preview.stop()
	if $Loop.button_pressed:
		play_time = loop_a
		_start_player()
	else:
		seek(_length())

func toggle_play():
	if player.playing: _record(false)
	if not player.stream: return
	timeline.cancel_drag()
	_settle()
	if player.playing:
		_stop_player()
	else:
		if $Loop.button_pressed and (play_time < loop_a or play_time >= loop_b):
			play_time = loop_a
		elif play_time >= _length()-0.001:
			play_time = 0
		last_cue_tick = ceili(_cursor() - 0.000001) - 1
		_start_player()
	timeline.display(_cursor())

func seek(seconds: float):
	_record(false)
	_cancel_scroll()
	play_time = clampf(seconds, 0, _length())
	last_cue_tick = ceili(_cursor() - 0.000001) - 1
	if player.playing:
		if play_time >= _length(): _stop_player()
		else: _start_player()
	timeline.display(_cursor())

func _seek_tick(tick: int):
	seek(tempo.seconds(tick))
	if not player.playing: _audition(play_time)

func _cancel_scroll():
	_stop_audition()
	scrolling = false
	up_held = false
	down_held = false

func _finish_scroll():
	if scrolling:
		scrolling = false
		play_time = tempo.seconds(destination)
		timeline.display(destination)

func _settle():
	_finish_scroll()
	_cancel_scroll()

func _scroll(steps: float, by_bar := false):
	_record(false)
	if not player.stream or timeline.last_tick < 0: return
	if player.playing: _stop_player()
	var from := destination if scrolling else _cursor()
	var stride: int = timeline.stride
	var target := from + steps * (BAR if by_bar else stride)
	# Pressing an arrow between two lines always lands on the next line.
	if not by_bar and absf(steps) == 1.0:
		target = (floorf(from / stride + 0.00001) + 1 if steps > 0 else ceilf(from / stride - 0.00001) - 1) * stride
	destination = clampf(target, tempo.tick_at(0), timeline.last_tick)
	if is_equal_approx(from, destination): return
	scrolling = true
	if timeline.drag_lane >= 0: timeline.drag_scrolled = true
	_audition(tempo.seconds(destination))

func _clock(seconds: float):
	var t := floori(seconds * 100)
	return "%d:%02d.%02d" % [t / 6000, (t / 100) % 60, t % 100]

func _process(delta):
	if not visible: return
	if analysis:
		if analysis.thread.is_alive(): $AutoOffset.text = "Analyzing   %d%%" % analysis.progress
		else: _finish_analysis()
	var direction := int(up_held) - int(down_held)
	if direction:
		repeat_delay -= delta
		if repeat_delay <= 0:
			repeat_delay = clampf((tempo.seconds(_cursor()+timeline.stride)-play_time) / player.pitch_scale,0.045,0.25)
			_scroll(direction)
	if player.playing:
		var position_now := audio_clock.update(player)
		play_time = clampf(position_now, play_time, _length())
		if $Loop.button_pressed and play_time >= loop_b:
			_record(false)
			play_time = loop_a
			_start_player()
		fx_preview.advance(play_time)
		_cues()
		timeline.display(_cursor())
		if recording: _preview_take()
	elif scrolling:
		var cursor := lerpf(_cursor(), destination, 1.0 - exp(-48.0 * delta))
		if absf(destination - cursor) * timeline.scale_y < 0.2:
			cursor = destination
			scrolling = false
		play_time = tempo.seconds(cursor)
		timeline.display(cursor)
	if audition.playing and scrub_fade:
		fx_preview.advance(audition_start + scrub_fade.get_total_elapsed_time() * audition.pitch_scale)
	var tick := floori(_cursor() + 0.00001)
	$Position.text = "INTRO" if tick < 0 else "BAR  %03d      BEAT  %d" % [tick / BAR + 1, (tick % BAR) / (BAR / 4) + 1]
	notice_time -= delta
	if notice_time > 0: $Position.text = notice
	elif timeline.selection.size() == 1:
		var us: int = shifts[level].get(timeline.selection.keys()[0],0)
		$Position.text = "NOTE   %+.1f ms" % (us / 1000.0)
	elif not timeline.selection.is_empty(): $Position.text = "%d SELECTED" % timeline.selection.size()
	$Play.text = "Pause" if player.playing else "Play"
	if transport_key!=KEY_SPACE: $Play.text+="  ↵" if transport_key==KEY_ENTER else " *"
	$Time.text = _clock(play_time)
	$Seek.set_value_no_signal(play_time)
	if $Density.head != play_time:
		$Density.head = play_time
		$Density.queue_redraw()

func _notification(what):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		pending_alt=false
		_record(false)
		timeline.cancel_drag()
		_cancel_scroll()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready() and visible:
		request_quit()

func fail(message: String):
	$Error.dialog_text = message
	$Error.popup_centered()

func _autosave():
	if recording or not visible or not dirty or picking != Pick.NONE or $Discard.visible or $Error.visible: return
	# Keep the audio and cover pickers available while a new song is being set up.
	if selected < 0 and patterns.all(func(p): return p.is_empty()): return
	save(true)

func _save_error(message: String, automatic: bool):
	save_status = "Save !"
	$Save.text = save_status
	$Save.tooltip_text = message
	if not automatic: fail(message)

func save(automatic := false):
	if not automatic: _record(false)
	$Autosave.stop()
	if not player.stream: return _save_error("Choose an audio file first.", automatic)
	if $SongTitle.text.strip_edges().is_empty(): return _save_error("Enter a song title.", automatic)
	if not $Bpm.text.is_valid_float() or not ($Bpm.text.to_float()>=1 and $Bpm.text.to_float()<=999):
		return _save_error("BPM must be between 1 and 999.", automatic)
	if not $Offset.text.is_valid_float() or $Offset.text.to_float()<0 or _offset()>=_length():
		return _save_error("Enter an offset in milliseconds within the audio duration.", automatic)
	var output := chart.duplicate(true)
	output.title = $SongTitle.text.strip_edges()
	output.genre = $Genre.text.strip_edges()
	output.bpm = $Bpm.text.to_float()
	output.offset_ms = $Offset.text.to_float()
	var numbers := []
	for i in 4:
		var text: String = ratings[i]
		if not text.is_empty() and (not text.is_valid_int() or int(text) < 1 or int(text) > 99):
			if not automatic: set_level(i)
			return _save_error("Level must be blank or between 1 and 99.",automatic)
		numbers.append(text.to_int())
	if numbers.max() > 0: output.chart_levels = numbers
	else: output.erase("chart_levels")
	_put_metadata(output)
	if not Tempo.valid(output.get("bpm_changes",[]),output.bpm):
		return _save_error("Section offsets would reverse time. Check Song tools.",automatic)
	var save_tempo := Tempo.new(output.bpm,_offset(),output.get("bpm_changes",[]))
	var limit := ceili(save_tempo.tick_at(_length()) - 0.000001)
	Store.encode_all(output,patterns,endings,shifts,grids)
	for i in 4:
		for tick in patterns[i]:
			var last: int = tick
			for lane in patterns[i][tick]:
				last = maxi(last, endings[i].get(Vector2i(tick, lane), tick))
			if last >= limit:
				if not automatic:
					_stop_player()
					_cancel_scroll()
					play_time = save_tempo.seconds(tick)
					set_level(i)
				return _save_error("Some notes fall beyond the audio. Adjust BPM or offset, or remove red notes.", automatic)
		if not Store.valid_shifts(output,i,patterns[i],_length()):
			return _save_error("Check note timing after the tempo or offset change.",automatic)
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
	entry.erase("revisions")
	chart = output
	original_id = result.id
	original_level = level
	_clear_draft()
	draft_path = _draft_name()
	$SongPicker.set_item_text(selected, chart.title)
	dirty = false
	saved = true
	save_status = "Autosaved" if automatic else "Saved"
	$Save.tooltip_text = ""
	$Save.text = save_status

func _input(event):
	if not visible: return
	if $AutoChart.visible:
		if $AutoChart.get_node("VideoFile").visible: return
		if event is InputEventKey:
			if event.pressed and event.keycode in [KEY_LEFT,KEY_RIGHT]:
				var direction := 1 if event.keycode == KEY_RIGHT else -1
				$AutoChart.adjust_percent(direction * (5 if event.shift_pressed else 1))
			elif event.pressed and not event.echo:
				match event.keycode:
					KEY_ESCAPE: $AutoChart.dismiss()
					KEY_F5: $AutoChart.test()
					KEY_UP: $AutoChart.step(1)
					KEY_DOWN: $AutoChart.step(-1)
					KEY_HOME: $AutoChart._seek(0)
			get_viewport().set_input_as_handled()
		return
	var received_us := Time.get_ticks_usec()
	if event is InputEventMouseButton and event.pressed:
		pending_alt=false
		select_all_time = -10000
		prior_selection = {}
	if event is InputEventKey and event.pressed and event.keycode!=KEY_ALT: pending_alt=false
	if recording and event is InputEventMouseButton and event.pressed and not $Record.get_global_rect().has_point(event.position):
		_record(false)
	if $StudioPanel.visible:
		if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
			$StudioPanel.hide()
			get_viewport().set_input_as_handled()
		return
	var lane := -1
	if event is InputEventKey:
		var physical: int=event.physical_keycode if event.physical_keycode else event.keycode
		lane=edit_keys.find(physical)
		if use_game_keys and edit_keys[5]==KEY_ALT and physical==KEY_K and lane<0:
			lane=5
	if recording and event is InputEventKey and lane>=0 and not event.ctrl_pressed and event.keycode!=KEY_F8:
		if not event.echo: _live(lane,event.pressed,input_time.event_us(event,received_us))
		get_viewport().set_input_as_handled()
		return
	if recording and event is InputEventKey and event.pressed and event.keycode not in [KEY_F8,transport_key] and not event.echo:
		_record(false)
	if $Shortcuts.visible:
		if event is InputEventKey:
			if event.pressed and not event.echo and event.keycode in [KEY_ESCAPE,KEY_F1]:
				$Help.button_pressed = false
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and not event.pressed:
		if event.keycode==KEY_ALT and pending_alt:
			pending_alt=false
			_key_note(5)
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_UP: up_held = false
		if event.keycode == KEY_DOWN: down_held = false
		return
	if picking != Pick.NONE or $Recover.visible or $OpenFile.visible or $Discard.visible or $Error.visible or $SongPicker.get_popup().visible: return
	var focus = get_viewport().gui_get_focus_owner()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and focus is LineEdit and not focus.get_global_rect().has_point(event.position):
			focus.release_focus()
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and (timeline.get_global_rect().has_point(event.position) or $Density.get_global_rect().has_point(event.position)):
			var amount: float = event.factor if event.factor > 0 else 1.0
			var direction := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if event.ctrl_pressed and timeline.drag_lane < 0:
				_zoom(0.25*direction)
			else: _scroll(amount * direction)
			get_viewport().set_input_as_handled()
	if not event is InputEventKey or not event.pressed or event.echo: return
	# Accept both a simultaneous chord and a quick Ctrl+A followed by I.
	var chord: bool = event.keycode == KEY_I and Time.get_ticks_msec()-select_all_time < 1000
	if event.ctrl_pressed:
		chord = chord or (event.keycode == KEY_I and Input.is_key_pressed(KEY_A))
		chord = chord or (event.keycode == KEY_A and Input.is_key_pressed(KEY_I))
	if chord and not focus is LineEdit:
		if select_all_time >= 0:
			timeline.selection = prior_selection
			timeline.display(_cursor())
		select_all_time = -10000
		prior_selection = {}
		_open_generator()
		get_viewport().set_input_as_handled()
		return
	select_all_time = -10000
	prior_selection = {}
	if event.ctrl_pressed and event.keycode == KEY_S: save()
	elif recording and event.keycode==KEY_F8: _record(false)
	elif lane>=0 and not focus is LineEdit and not event.ctrl_pressed and not (event.alt_pressed and event.keycode in [KEY_LEFT,KEY_RIGHT]):
		# A standalone Alt enters FX. Alt+arrow is reserved for offset changes.
		if event.keycode==KEY_ALT: pending_alt=true
		else: _key_note(lane)
	elif event.keycode == KEY_F1: $Help.button_pressed=true
	elif event.keycode == KEY_F5: _test()
	elif event.keycode == KEY_F8: _record(not recording)
	elif event.alt_pressed and event.keycode in [KEY_LEFT,KEY_RIGHT] and not focus is LineEdit:
		var n := 10 if event.shift_pressed else 5 if event.ctrl_pressed else 1
		_set_offset(maxf(0,$Offset.text.to_float()+n*(1 if event.keycode==KEY_RIGHT else -1)))
	elif event.keycode == KEY_ESCAPE:
		if timeline.drag_lane >= 0: timeline.cancel_drag()
		elif focus is LineEdit: focus.release_focus()
		elif not timeline.selection.is_empty(): timeline.clear_selection()
		else: request_close()
	elif focus is LineEdit: return
	elif event.ctrl_pressed and event.keycode>=KEY_1 and event.keycode<=KEY_8: set_grid(GRIDS[event.keycode-KEY_1])
	elif event.ctrl_pressed and event.keycode == KEY_Z:
		if event.shift_pressed: redo()
		else: undo()
	elif event.ctrl_pressed and event.keycode == KEY_Y: redo()
	elif event.ctrl_pressed and event.keycode in [KEY_LEFT,KEY_RIGHT,KEY_0]:
		_nudge(0 if event.keycode == KEY_0 else 100 if event.keycode == KEY_RIGHT else -100)
	elif event.ctrl_pressed and event.keycode == KEY_A:
		select_all_time = Time.get_ticks_msec()
		prior_selection = timeline.selection.duplicate()
		timeline.select_region(0,timeline.last_tick,0,5)
	elif event.ctrl_pressed and event.keycode == KEY_C: _copy()
	elif event.ctrl_pressed and event.keycode == KEY_X:
		_copy()
		_batch(timeline.selection,{})
	elif event.ctrl_pressed and event.keycode == KEY_V: _paste()
	elif event.ctrl_pressed and event.keycode == KEY_D: _repeat_selection()
	elif event.ctrl_pressed and event.keycode == KEY_M: _move_selection(0,0,true)
	elif event.keycode == KEY_DELETE: _batch(timeline.selection,{})
	elif event.ctrl_pressed or event.alt_pressed: return
	elif event.keycode == transport_key: toggle_play()
	elif event.keycode==KEY_HOME: seek(0)
	elif event.keycode==KEY_END: seek(_length())
	elif event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN]: _jump_note(-1 if event.keycode==KEY_PAGEUP else 1)
	elif event.keycode == KEY_BRACKETLEFT: _mark(true)
	elif event.keycode == KEY_BRACKETRIGHT: _mark(false)
	elif event.keycode == KEY_R:
		if event.shift_pressed: _clear_loop()
		elif not $Loop.disabled:
			$Loop.set_pressed_no_signal(not $Loop.button_pressed)
			_toggle_loop()
	elif event.keycode in [KEY_LEFT, KEY_RIGHT]:
		_scroll(1 if event.keycode == KEY_RIGHT else -1, true)
	elif event.keycode in [KEY_UP, KEY_DOWN]:
		if event.keycode == KEY_UP: up_held = true
		else: down_held = true
		repeat_delay = 0.28
		_scroll(1 if event.keycode == KEY_UP else -1)
	else: return
	get_viewport().set_input_as_handled()

func _read_metadata(source: Dictionary):
	metadata = {}
	for field in META + ["bpm_changes"]:
		if source.has(field): metadata[field] = source[field]
	metadata = metadata.duplicate(true)

func _put_metadata(target: Dictionary):
	for field in META + ["bpm_changes"]:
		if metadata.has(field): target[field] = metadata[field]
		else: target.erase(field)

func _open_studio():
	_record(false)
	_settle()
	_stop_player()
	timeline.cancel_drag()
	get_viewport().gui_release_focus()
	for i in META.size(): sheet.get_node(FIELDS[i]).text = str(metadata.get(META[i],""))
	if metadata.has("preview_ms"): sheet.get_node("Preview").text = str(int(metadata.preview_ms))
	staged_changes = metadata.get("bpm_changes",[]).duplicate(true)
	staged_bpm = $Bpm.text
	_fill_tempo(maxi(0,roundi(_cursor()/timeline.stride)*timeline.stride))
	sheet.get_node("File").text = $Filename.text
	_refresh_changes()
	_show_estimate()
	sheet.get_node("Summary").text = $Density.summary
	var list: ItemList = sheet.get_node("Issues")
	list.clear()
	for issue in $Density.issues: list.add_item(issue.text)
	if list.item_count: list.select(0)
	sheet.get_node("Seek").disabled = list.item_count == 0
	$StudioPanel.show()

func _show_estimate():
	var rows: ItemList = sheet.get_node("Sections")
	rows.clear()
	if loop_a>=0 and loop_b-loop_a>=2.0 and not analysis:
		var local := Analysis.Estimate.section(timeline.onset_bins,timeline.strengths,loop_a,loop_b,clampf($Bpm.text.to_float(),1,999))
		if local>0:
			rows.add_item("A – B    /    %.2f BPM" % local)
			rows.set_item_metadata(0,{"time":loop_a,"bpm":local})
	for item in sections:
		rows.add_item("%s – %s    /    %.2f BPM" % [_clock(item.time),_clock(item.end),item.bpm])
		rows.set_item_metadata(rows.item_count-1,item)
	sheet.get_node("Scan").text = "Analyzing…" if analysis else "SECTION BPM" if rows.item_count else "No steady pulse detected"
	var list: ItemList = sheet.get_node("Onsets")
	list.clear()
	sheet.get_node("Guess").text = "Analyzing…" if analysis else "No beat detected"
	if estimate.is_empty(): return
	sheet.get_node("Guess").text = "EST. %.1f BPM   /   ONSETS" % estimate.bpm
	for t in estimate.onsets: list.add_item("%d ms" % t)

func _set_offset(ms: float):
	if not player.stream or ms >= _length()*1000: return
	align_import = false
	undo_stack.append({"offset":true,"before":$Offset.text,"after":str(ms)})
	redo_stack.clear()
	$Offset.text = str(ms)
	_sync_fields()
	_changed("")
	seek(_offset())

func _choose_onset(index: int):
	if not _apply_studio(): return
	_set_offset(estimate.onsets[index])

func _refresh_changes():
	var list: ItemList = sheet.get_node("Changes")
	list.clear()
	var offset := 0.0
	for c in staged_changes:
		offset = c.get("offset_ms",offset)
		list.add_item("%d     /     %s BPM     /     %+.3f ms" % [c.tick,String.num(c.bpm,4),offset])
	sheet.get_node("Tempo").text = "TEMPO MAP    /    Base %s" % staged_bpm

func _fill_tempo(tick: int):
	var bpm := staged_bpm.to_float()
	var offset := 0.0
	for c in staged_changes:
		if c.tick>tick: break
		bpm = c.bpm
		offset = c.get("offset_ms",offset)
	sheet.get_node("Tick").text = str(tick)
	sheet.get_node("BPM").text = String.num(bpm,4)
	sheet.get_node("SectionOffset").text = String.num(offset,3)

func _edit_change(index: int):
	_fill_tempo(staged_changes[index].tick)

func _pick_section(index: int):
	var item: Dictionary = sheet.get_node("Sections").get_item_metadata(index)
	var map := Tempo.new(clampf(staged_bpm.to_float(),1,999),_offset(),staged_changes)
	_fill_tempo(maxi(0,roundi(map.tick_at(item.time)/timeline.stride)*timeline.stride))
	sheet.get_node("BPM").text = String.num(item.bpm,2)

func _add_tempo():
	var tick: String = sheet.get_node("Tick").text
	var bpm: String = sheet.get_node("BPM").text
	var offset: String = sheet.get_node("SectionOffset").text.strip_edges()
	if not tick.is_valid_int() or tick.to_int()<0 or tick.to_int()>2147483647 or not bpm.is_valid_float() or not (bpm.to_float()>=1 and bpm.to_float()<=999):
		return fail("Use a non-negative tick and BPM from 1 to 999.")
	if not offset.is_valid_float() or not is_finite(offset.to_float()) or absf(offset.to_float())>_length()*1000:
		return fail("Check the additional offset in milliseconds.")
	if tick.to_int()==0:
		if offset.to_float()!=0: return fail("Use the main OFFSET field for tick 0.")
		if not Tempo.valid(staged_changes,bpm.to_float()): return fail("Section offsets would reverse time.")
		staged_bpm = String.num(bpm.to_float(),4)
		_refresh_changes()
		return
	var trial := staged_changes.duplicate(true)
	trial = trial.filter(func(c): return c.tick!=tick.to_int())
	trial.append({"tick":tick.to_int(),"bpm":bpm.to_float(),"offset_ms":offset.to_float()})
	trial.sort_custom(func(a,b): return a.tick<b.tick)
	if not Tempo.valid(trial,staged_bpm.to_float()): return fail("Check the base BPM, reversed time or more than 63 changes.")
	var map := Tempo.new(staged_bpm.to_float(),_offset(),trial)
	if map.seconds(tick.to_int())>=_length(): return fail("The section begins outside the song.")
	staged_changes = trial
	_refresh_changes()

func _remove_tempo():
	var items = sheet.get_node("Changes").get_selected_items()
	if items.size():
		staged_changes.remove_at(items[0])
		_refresh_changes()

func _seek_issue():
	var items = sheet.get_node("Issues").get_selected_items()
	if items.is_empty(): return
	var time: float = $Density.issues[items[0]].at
	if _apply_studio(): seek(time)

func _apply_studio() -> bool:
	if not Tempo.valid(staged_changes,clampf(staged_bpm.to_float(),1,999)):
		fail("Section offsets would reverse time.")
		return false
	var updated := {}
	for i in META.size():
		var value: String = sheet.get_node(FIELDS[i]).text.strip_edges()
		if value.is_empty(): continue
		if META[i]=="preview_ms":
			if not value.is_valid_int() or value.to_int()<0 or value.to_int()>=_length()*1000:
				fail("Preview must be inside the song, in milliseconds.")
				return false
			updated.preview_ms = value.to_int()
		else: updated[META[i]] = value
	if staged_changes.size(): updated.bpm_changes = staged_changes.duplicate(true)
	if metadata!=updated or staged_bpm!=$Bpm.text:
		undo_stack.append({"metadata":true,"before":metadata,"after":updated,"base":$Bpm.text,"next_base":staged_bpm})
		redo_stack.clear()
		$Bpm.text = staged_bpm
		_sync_fields()
		metadata = updated
		_changed("")
	$StudioPanel.hide()
	return true

func _record(enable: bool):
	pending_alt=false
	if not is_node_ready(): return
	$Record.set_pressed_no_signal(enable and player.stream!=null)
	if recording==enable or (enable and not player.stream): return
	if enable:
		get_viewport().gui_release_focus()
		timeline.cancel_drag()
		if not player.playing: toggle_play()
		input_time.reset()
		take_level = level
		take_time = play_time
		take = {}
		take_shifts = {}
		visible_take.clear()
		pressed_at.clear()
		recording = true
		timeline.set_recording(true)
		$Record.text = "■ STOP"
		$Record.modulate = Color("ff9588")
		$Studio.disabled = true
		$Record.tooltip_text = "Stop recording and place all notes"
	else:
		for lane in pressed_at.keys(): _live(lane,false)
		recording = false
		visible_take.clear()
		timeline.set_recording(false)
		$Record.text = "REC"
		$Record.modulate = Color.WHITE
		$Studio.disabled = false
		$Record.tooltip_text = "Live recording  /  F8"
		if not take.is_empty() and take_level==level:
			var current := play_time
			play_time = take_time
			_batch({},take,take_shifts)
			play_time = current
			if player.playing: fx_preview.begin(play_time)
			timeline.display(_cursor())
		take = {}
		take_shifts = {}
		if dirty: $Autosave.start()

func _record_tick(t: float) -> int:
	var raw := tempo.tick_at(t)
	return roundi(raw) if timeline.free_mode else roundi(raw/timeline.stride)*int(timeline.stride)

func _preview_take():
	# Recording and selection drag are mutually exclusive. Reuse the pooled
	# preview nodes, keeping the committed chart untouched until F8.
	var now: float = play_time-record_offset_ms/1000.0*player.pitch_scale
	for lane in pressed_at:
		var press: Array = pressed_at[lane]
		var last: int = press[0]
		if now-press[1] >= 0.15: last = clampi(_record_tick(now),last,timeline.limit-1)
		visible_take[Vector2i(press[0],lane)] = last
	for key in visible_take.keys():
		if timeline._y(visible_take[key]) > timeline.get_node("Window").size.y+24:
			visible_take.erase(key)
	timeline.show_move_preview(visible_take,take_shifts,true)

func _live(lane: int, down: bool, event_us := -1):
	if lane>=4 and level!=3: return
	var t := play_time
	if player.playing:
		t = audio_clock.at(event_us if event_us >= 0 else Time.get_ticks_usec())
	t -= record_offset_ms/1000.0*player.pitch_scale
	var tick := _record_tick(t)
	if down:
		if tick<0 or tick>=timeline.limit or pressed_at.has(lane): return
		var key := Vector2i(tick,lane)
		if take.has(key) or not timeline.can_place(tick,lane,tick) or lane in patterns[level].get(tick,[]):
			return _notice("Skipped overlap")
		pressed_at[lane] = [tick,t]
		if timeline.free_mode: take_shifts[key] = _fine_shift(tick,tick,tempo.tick_at(t))
		_preview_take()
	elif pressed_at.has(lane):
		var start: int = pressed_at[lane][0]
		var first: float = pressed_at[lane][1]
		var last := start if t-first<0.15 else clampi(tick,start,timeline.limit-1)
		var key := Vector2i(start,lane)
		pressed_at.erase(lane)
		visible_take.erase(key)
		take_shifts.erase(key)
		_preview_take()
		if not timeline.can_place(start,lane,last) or lane in patterns[level].get(start,[]):
			return _notice("Skipped overlap")
		for k in take:
			if k.y==lane and start<=take[k] and last>=k.x: return _notice("Skipped overlap")
		take[key] = last
		visible_take[key] = last
		if timeline.free_mode:
			var us := _fine_shift(start,last,tempo.tick_at(first))
			if us: take_shifts[key] = us
		_preview_take()
		$Record.text = "■   %d" % take.size()
		_notice("REC   %d" % take.size())
