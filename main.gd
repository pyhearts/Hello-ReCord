extends Control

const NOTE = preload("res://ui/note.tscn")
const HOLD_BODY = preload("res://ui/hold_body.tscn")
const FX_NOTE = preload("res://ui/fx_note.tscn")
const Rules = preload("res://core/judgement.gd")
const KeyNames = preload("res://ui/key_names.gd")
const RunStats = preload("res://core/run_stats.gd")
const Tempo = preload("res://core/tempo_map.gd")
const Replay = preload("res://core/replay.gd")
var run := Replay.new()
var replaying := false
var preferred_level := 3
@onready var scoreboard = $Menu/ChartInfo/Scoreboard
var stats: RunStats
var visual_ms := 0.0
var auto := false
var lane_mode := 0
var audio_done := false
var chord := {}
var last_feedback := -INF
var chart_bounds := {}
var free_bars := [[],[],[],[]]
var has_fx := false
var practice := false
var practice_from := 0.0
var practice_to := 0.0
var song_tempo: Tempo
var segment := -1
var run_first := 0.0
var run_last := 0.0
var end_clock := 0.0
@onready var effects = $Game/Highway/Effects
@onready var guide = $Game/TutorialGuide
@onready var selection_guide = $SelectionGuide
@onready var empty_score_text: String = $Menu/ChartInfo/Scoreboard/Empty.text
const TUTORIAL_SPEED := 1.1
var tutorial := ""
@onready var mode_label = $Game/Left/Modifiers


const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
const BAND_EDGES := [35.0, 185.0, 650.0, 2500.0, 12000.0]
const LEVELS = ["NORMAL", "HARD", "MAXIMUM", "SC + FX"]
var bindings: Array = []
var all_songs: Array = []
var tutorial_filter := ""
var last_id := ""
var prefs_dirty := false
var prefs_delay := 0.0
@onready var settings = $Settings
const GRADES = ["PERFECT+", "PERFECT", "GREAT", "GOOD", "MISS"]
const HIT_WINDOW := Rules.WINDOW
const CENTER_ROW := 2
const SCROLL_RATE := 26.0
# Keep the original time on screen at 1x when repositioning the judgment line.
const NOTE_TRAVEL_SECONDS := 590.0 / 408.0
const RESUME_SECONDS := 3.0
const PAPER = Color("f0ead2")
const LIME = Color("d0fa72")
const HIT_ACCENT = Color("36ff72")
const LIGHT = Color("dde5b6")
const INK = Color("14201f")
const PANEL = Color("20302f")
const GRAY = Color("a7b4ae")
const WHITE = Color("f7f8ec")
enum { MENU, PLAY, PAUSE, RESULT, EDITOR, COUNTDOWN, EFFECT_TEST }
var testing := false
var effect_test := false
var test_start := 0.0
var test_end := 0.0
var resume_seconds := 0.0
var offset_ms := 0.0
var fast := 0
var slow := 0
var error_sum := 0.0
var chart_end := 0.0
var previous_best := 0
var score_bins := PackedInt32Array()
var count_bins := PackedInt32Array()
var catalog: Array = []
var folder_list := PackedStringArray()
var scan_delay := 0.0
var preview_start := 0.0
var analysis: Analysis
var gain_db := 0.0
var level_fade: Tween
var spectrum: AudioEffectSpectrumAnalyzerInstance
var bars := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var lead_in := 0.0
var lead_extra_scroll := 0.0
@onready var song_window: Control = $Menu/Library/SongWindow
@onready var rows := song_window.get_children()
@onready var row_spacing: float = rows[1].position.y - rows[0].position.y
@onready var row_indent: float = rows[0].position.x - rows[CENTER_ROW].position.x
var scroll_goal := 0
var scroll_pos := 0.0
var scroll_velocity := 0.0
var state = MENU:
	set(value):
		if state == PLAY and value != PLAY: _release_mouse()
		state = value
var track := 0
var level := 3
var speed := 2.5
var data: Dictionary
var config := ConfigFile.new()
var notes: Array = []
var active: Array = []
var missed_bars: Array = []
var cursor := 0
var combo := 0
var peak := 0
var counts := [0,0,0,0,0]
var points := 0
var clock := 0.0
var audio_clock := preload("res://core/audio_clock.gd").new()
const MusicFX = preload("res://core/music_fx.gd")
var music_fx := MusicFX.new()
var fx_variants := {}
var input_time := preload("res://core/input_time.gd").new()
var output_ms := 0.0
var play_delay := 0.0
var clock_tick_us := 0
var held := [false,false,false,false,false,false]
const MOTION_GRACE := 0.09
const FX_MOUSE_BUTTON := -1
var last_motion := -INF
var mouse_holds := {}
var fx_contacts := {}
var previous_mouse_mode := -1
var fx_warp_target := Vector2.INF
var alt_down := false
var fallback_down := false
var display_score := 0.0
var selection: Tween
var difficulty: Tween
var feedback: Tween
var reveal: Tween
var preview_fade: Tween
var preview_delay := 0.0
var pulse := 0.0
var hover: Control
var tint := Store.DEFAULT_TINT
@onready var music: AudioStreamPlayer = $Music
@onready var preview: AudioStreamPlayer = $Preview
@onready var game_level := music.volume_db
@onready var preview_level := preview.volume_db
@onready var deck = $Menu/Deck
@onready var library = $Menu/Library
@onready var chart_info = $Menu/ChartInfo
@onready var deck_x: float = deck.position.x
@onready var list_y: float = library.position.y
@onready var chart_y: float = chart_info.position.y
@onready var tabs = [$Menu/ChartInfo/Tab0, $Menu/ChartInfo/Tab1, $Menu/ChartInfo/Tab2, $Menu/ChartInfo/Tab3]
@onready var tab_y: float = tabs[0].position.y
@onready var board = $Game/Highway
@onready var normal_beam: GradientTexture2D = $Game/Highway/Beam0.texture
@onready var key_nodes := [$Game/Highway/Key0, $Game/Highway/Key1, $Game/Highway/Key2,
		$Game/Highway/Key3, $Game/Highway/Key4, $Game/Highway/Key5]
@onready var key_rest_y := key_nodes.map(func(button): return button.position.y)
@onready var note_area: Control = $Game/Highway/Notes
@onready var strike_y: float = $Game/Highway/Line.get_rect().get_center().y
@onready var travel_distance: float = strike_y - note_area.position.y
@onready var timing = $Game/Highway/TimingIndicator
@onready var health = $Game/Health
@onready var stage: ShaderMaterial = $Background.material

func _ready():
	Input.use_accumulated_input = false
	scoreboard.requested.connect(_watch)
	$Menu/Keyboard/Card/Close.pressed.connect($Menu/Keyboard.hide)
	$Menu/Search.tooltip_text = "Ctrl+F   /   Search songs"
	$Menu/Options.tooltip_text = "F2   /   Settings"
	$Menu/Favorite.tooltip_text = "F   /   Favorite track"
	var bus := AudioServer.get_bus_index("Preview")
	if bus >= 0 and AudioServer.get_bus_effect_count(bus) > 0:
		preview.bus = &"Preview"
		spectrum = AudioServer.get_bus_effect_instance(bus, 0) as AudioEffectSpectrumAnalyzerInstance
	preview.finished.connect(_preview_finished)
	config.load("user://records.cfg")
	$ChartEditor.playtest.connect(_test_chart)
	settings.setup(config)
	$PauseMenu/Card/Inspect.pressed.connect(_inspect)
	$PauseMenu/Card/Practice.pressed.connect(_practice_section)
	$PauseMenu/Card/Detail/Back.pressed.connect(func(): $PauseMenu/Card/Detail.hide())
	$PauseMenu/Card/Trend.gui_input.connect(_pick_section)
	music.finished.connect(func(): audio_done = state == PLAY)
	settings.applied.connect(_apply_settings)
	$Menu/Options.pressed.connect(func():
		settings.speed.value = roundi(speed*10)
		settings.refresh_output(config)
		settings.show())
	$Menu/Search.text_changed.connect(func(_text): _filter(last_id))
	$Menu/Search.text_submitted.connect(func(_text):
		$Menu/Search.release_focus()
		if not catalog.is_empty(): _start_from_menu())
	for label in ["Default","Title","BPM","Favorites"]:
		$Menu/Sort.add_item(label)
	$Menu/Sort.item_selected.connect(func(_index): _filter(last_id))
	$Menu/Favorite.pressed.connect(_favorite)
	preferred_level = clampi(config.get_value("play","level",3),0,3)
	level = preferred_level
	last_id = config.get_value("play","track","")
	_apply_settings()
	refresh_catalog(last_id)

func _apply_settings():
	bindings = settings.keys.duplicate()
	speed = settings.speed.value / 10.0
	offset_ms = settings.offset.value
	visual_ms = settings.visual.value
	$ChartEditor.output_ms = settings.output.value
	$ChartEditor.record_offset_ms = offset_ms
	effects.strength = settings.fx.value / 100.0
	timing.limit = int(settings.get_node("Display/History").value)
	timing.colors(settings.get_node("Display/Early").color,settings.get_node("Display/Late").color)
	timing.opacity = settings.indicator.value / 100.0
	timing.visible = timing.opacity > 0
	timing.get_node("Offset").visible = settings.get_node("Display/OffsetText").button_pressed
	timing.position.y = settings.indicator_y.value
	board.get_node("Feedback").position.y = settings.judge_y.value
	$Game/Highway/Cover.size.y = settings.cover.value
	strike_y = 518.0 - settings.lift.value
	$Game/Highway/Line.position.y = strike_y-2
	travel_distance = strike_y-note_area.position.y
	for i in 6:
		key_rest_y[i] = (566.0 if i<4 else 618.0) - settings.lift.value
		key_nodes[i].position.y = key_rest_y[i]
	note_area.size.y = strike_y + 48.0
	lane_mode = settings.layout_mode_index()
	$Game/Dim.color.a = settings.dim.value/100.0
	_update_key_labels()
	prefs_dirty = true
	prefs_delay = 0.4
	var kind := "mouse" if settings.mouse_fx.button_pressed else "keyboard"
	if tutorial_filter != kind:
		tutorial_filter = kind
		if not all_songs.is_empty(): _filter(last_id)
	elif not catalog.is_empty():
		refresh_settings()

func _update_key_labels(mouse_fx := false):
	for lane in 6:
		var label: String = "MOUSE" if mouse_fx and lane >= 4 else settings.label(lane)
		var node: Label = key_nodes[lane].get_node("Label")
		node.text = label if lane < 4 else "FX   " + label
		if lane == 5 and not mouse_fx and _fallback(): node.text += " / K"
		node.clip_text = true
		KeyNames.fit(node, node.text, 13 if label.length() > 4 else 17)

func _fallback() -> bool:
	return bindings[5] == KEY_ALT and not KEY_K in bindings

func _save_preferences():
	settings.persist(config)
	config.set_value("play","keys",bindings)
	config.set_value("play","offset",offset_ms)
	config.set_value("play","speed",speed)
	config.set_value("play","volume",settings.volume.value)
	config.set_value("play","level",preferred_level)
	config.set_value("play","track",last_id)
	prefs_dirty = config.save("user://records.cfg") != OK
	prefs_delay = 2.0

func _favorite():
	if catalog.is_empty(): return
	var key := last_id.sha256_text()
	config.set_value("favorites",key,not config.get_value("favorites",key,false))
	_save_preferences()
	_filter(last_id)

func refresh_catalog(id := ""):
	folder_list = Store.folders()
	scan_delay = 1.5
	all_songs = Store.scan()
	_migrate_records(all_songs)
	_filter(id)

func _song_visible(entry: Dictionary) -> bool:
	var kind = entry.chart.get("tutorial","")
	return kind not in ["keyboard","mouse"] or kind == tutorial_filter

func _filter(id: String):
	var query: String = $Menu/Search.text.strip_edges().to_lower()
	catalog = []
	var replace_lesson := false
	for entry in all_songs:
		if not _song_visible(entry):
			if entry.id == id: replace_lesson = true
			continue
		if $Menu/Sort.selected == 3 and not config.get_value("favorites",entry.id.sha256_text(),false): continue
		if query.is_empty() or query in (entry.chart.title + " " + entry.chart.get("genre","")+" "+entry.chart.get("artist","")+" "+entry.chart.get("tags","")+" "+entry.chart.get("charter","")).to_lower():
			catalog.append(entry)
	if $Menu/Sort.selected == 1:
		catalog.sort_custom(func(a,b): return a.chart.title.naturalnocasecmp_to(b.chart.title) < 0)
	elif $Menu/Sort.selected == 2:
		catalog.sort_custom(func(a,b): return a.chart.bpm < b.chart.bpm)
	track = 0
	for i in catalog.size():
		if catalog[i].id == id or (replace_lesson and catalog[i].chart.get("tutorial") == tutorial_filter):
			track = i
			break
	menu()

func open_editor():
	settings.refresh_output(config)
	$ChartEditor.output_ms = settings.output.value
	_stop_analysis()
	preview.stop()
	state = EDITOR
	$Menu.hide()
	var songs := all_songs.filter(_song_visible)
	var index := 0
	if not catalog.is_empty(): index = songs.find(catalog[track])
	$ChartEditor.game_keys=bindings.duplicate()
	$ChartEditor.tap_sweep = settings.fx_audio.selected == MusicFX.Mode.TAP_SWEEP
	$ChartEditor.use_game_keys=config.get_value("editor","game_keys",false)
	$ChartEditor.wave_index=clampi(config.get_value("editor","wave",0),0,3)
	$ChartEditor.onset_mode=clampi(config.get_value("editor","onsets",0),0,2)
	$ChartEditor.wave_view=clampi(config.get_value("editor","wave_view",4),0,4)
	$ChartEditor.open(songs,maxi(0,index),level)
	$ChartEditor/Pitch.button_pressed = config.get_value("editor","pitch",false)

func close_editor(id: String, difficulty_index: int):
	config.set_value("editor","game_keys",$ChartEditor.use_game_keys)
	config.set_value("editor","wave",$ChartEditor.wave_index)
	config.set_value("editor","onsets",$ChartEditor.onset_mode)
	config.set_value("editor","wave_view",$ChartEditor.wave_view)
	config.set_value("editor","pitch",$ChartEditor/Pitch.button_pressed)
	preferred_level = difficulty_index
	level = difficulty_index
	$Menu/Search.text = ""
	if $Menu/Sort.selected == 3 and not config.get_value("favorites",id.sha256_text(),false): $Menu/Sort.select(0)
	refresh_catalog(id)

func _revision_key(entry: Dictionary, index: int) -> String:
	if not entry.has("revisions"): entry.revisions = {}
	if not entry.revisions.has(index):
		entry.revisions[index] = Store.revision(entry.chart, index)
	return (entry.id + "/" + str(index) + "/" + entry.revisions[index]).sha256_text()

func _migrate_records(entries: Array):
	var changed := false
	for entry in entries:
		for i in 4:
			var old: String = entry.id + str(i)
			if not config.has_section_key("scores",old) or config.has_section_key("migrated",old): continue
			var key := _revision_key(entry,i)
			config.set_value("scores",key,maxi(config.get_value("scores",old),config.get_value("scores",key,0)))
			config.set_value("migrated",old,true)
			changed = true
	if changed: config.save("user://records.cfg")

func record_key() -> String:
	return _revision_key(catalog[track], level)

func number(n: int) -> String:
	var digits := "%07d" % n
	return digits.left(1)+","+digits.substr(1,3)+","+digits.right(3)

func duration(seconds: float) -> String:
	return "%d:%02d" % [int(seconds/60), int(seconds)%60]

func motion():
	return create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func show_screen(screen):
	if reveal: reveal.kill()
	screen.modulate.a = 0.0
	reveal = motion()
	reveal.tween_property(screen,"modulate:a",1.0,0.27)
	stage.set_shader_parameter("energy",1.0 if screen == $Menu else 0.35)
	if screen == $Game:
		reveal.tween_property($Game/Left,"position:x",58.0,0.42).from(-18.0)
		reveal.tween_property($Game/Right,"position:x",957.0,0.42).from(1033.0)
	else:
		reveal.tween_property(library,"position:y",list_y,0.36).from(list_y+18)
		reveal.tween_property(chart_info,"position:y",chart_y,0.36).from(chart_y+12)
		reveal.tween_property(chart_info,"modulate:a",1.0,0.28).from(0.0)

func menu():
	music_fx.stop()
	if not tutorial.is_empty():
		tutorial = ""
		guide.hide()
		$Game/Left.show()
		$Game/Highway/Cover.show()
		health.show()
		timing.visible = timing.opacity > 0
	if effect_test:
		_set_preview_visible(false)
		effect_test = false
		_prepare_hit_effects()
	else:
		effects.reset()
	replaying = false
	scoreboard.selected = -1
	practice = false
	$PauseMenu/Card/Detail.hide()
	state = MENU
	music.stop()
	music.stream_paused = false
	$Menu.show()
	$Game.hide()
	$PauseMenu.hide()
	hover = null
	select_track()
	show_screen($Menu)

func _scroll_rows(delta: float):
	if scroll_pos == scroll_goal and scroll_velocity == 0.0: return
	# Critically damped motion keeps position and velocity on repeated input.
	var error := scroll_pos - scroll_goal
	var slope := scroll_velocity + SCROLL_RATE * error
	var decay := exp(-SCROLL_RATE * delta)
	scroll_pos = scroll_goal + (error + slope * delta) * decay
	scroll_velocity = (scroll_velocity - SCROLL_RATE * slope * delta) * decay
	if absf(scroll_pos - scroll_goal) * row_spacing < 0.1 and absf(scroll_velocity) < 0.04:
		scroll_pos = scroll_goal
		scroll_velocity = 0.0
	_layout_rows()
	hover = item_at(get_global_mouse_position())

func _layout_rows(reset := false):
	# Keep one extra row for the incoming song. Wrap indices only when reading the catalog.
	var first := -mini(CENTER_ROW, (catalog.size() - 1) >> 1)
	var last := mini(CENTER_ROW, catalog.size() >> 1)
	for slot in rows.size():
		var logical := floori(scroll_pos) + slot - CENTER_ROW
		var row: Control = rows[posmod(logical + CENTER_ROW, rows.size())]
		var distance := logical - scroll_pos
		var edge := maxf(first - distance, distance - last)
		row.visible = edge < 1.0
		if reset and row.has_meta("logical"):
			row.remove_meta("logical")
		if not row.visible: continue
		if not row.has_meta("logical") or row.get_meta("logical") != logical:
			row.set_meta("logical", logical)
			var index := posmod(logical, catalog.size())
			var item: Dictionary = catalog[index]
			row.get_node("Song").text = item.chart.title
			row.get_node("Tag").text = item.chart.get("genre","CUSTOM")
			var mark := 0
			for i in 4:
				if Store.count(item.chart,i): mark = maxi(mark,config.get_value("marks",_revision_key(item,i),0))
			if mark>0: row.get_node("Tag").text += "    /    " + RunStats.MARKS[mini(5,mark)]
			row.get_node("Number").text = "%02d" % (index+1)
			row.get_node("Thumb").texture = Store.artwork(item)
			row.modulate = Color.WHITE
		var focus := 1.0 - smoothstep(0.0, 1.0, absf(distance))
		row.position = Vector2(-song_window.position.x - row_indent * focus, (CENTER_ROW + distance) * row_spacing)
		row.modulate.a = 1.0 - smoothstep(0.0, 1.0, edge)
		row.get_node("Plate").color = PANEL.lerp(LIME, focus)
		# Switch text polarity before it blends into the moving highlight.
		for field in ["Song","Number","Tag"]:
			var color := WHITE if field == "Song" else GRAY.lerp(WHITE, smoothstep(0.0, 0.36, focus))
			row.get_node(field).add_theme_color_override("font_color", INK if focus >= 0.36 else color)
		for j in 4:
			var beat = row.get_node("Beat"+str(j))
			beat.visible = focus > 0.35
			beat.modulate.a = smoothstep(0.35, 1.0, focus)

func select_track(step := 0):
	var rapid := step != 0 and selection != null and selection.is_running()
	chart_bounds.clear()
	_stop_analysis()
	if level_fade: level_fade.kill()
	if preview_fade: preview_fade.kill()
	bars.fill(0.0)
	var empty := catalog.is_empty()
	chart_info.visible = not empty
	deck.visible = not empty
	$Menu/Artist.visible = not empty
	$Menu/Start.visible = not empty
	$Menu/Controls.visible = not empty
	library.get_node("Count").text = "%02d    /    %02d" % [0 if empty else track+1,catalog.size()]
	$Menu/Favorite.disabled = empty
	library.get_node("Heading").text = ("NO SONGS" if all_songs.is_empty() else "NO MATCH") if empty else "MUSIC LIST"
	if empty:
		$Menu/Favorite.text = "☆"
		$Menu/FxTag.hide()
		$Menu/Fx.hide()
		for row in rows: row.hide()
		preview.stop()
		return
	var entry: Dictionary = catalog[track]
	if not selection_guide.visible: last_id = entry.id
	$Menu/Favorite.text = "★" if config.get_value("favorites",entry.id.sha256_text(),false) else "☆"
	data = entry.chart
	music.stream = Store.load_audio(entry.audio)
	gain_db = 0.0
	if music.stream:
		gain_db = Analysis.cached_gain(entry.audio, music.stream)
		if is_nan(gain_db):
			analysis = Analysis.new()
			gain_db = -6.0
			if analysis.begin(music.stream) != OK:
				analysis = null
				gain_db = 0.0
	music.volume_db = game_level + gain_db
	var length := music.stream.get_length() if music.stream else 0.0
	preview_start = minf(32.0*60.0/data.bpm,length*0.25)
	if data.has("preview_ms") and data.preview_ms < length*1000: preview_start = data.preview_ms / 1000.0
	deck.get_node("Cover").texture = Store.artwork(entry)
	deck.get_node("Song").text = data.title
	deck.get_node("Cover").tooltip_text = data.get("description","")
	deck.get_node("Cover").mouse_filter = Control.MOUSE_FILTER_PASS
	var details := PackedStringArray()
	for key in ["artist","charter","chart_status"]:
		if not data.get(key,"").is_empty(): details.append(data[key])
	$Menu/Artist.text = "   /   ".join(details)
	deck.get_node("Catalog").text = "HRC    /    %03d" % (track+1)
	level = preferred_level
	if Store.count(data,level)==0:
		for i in 4:
			if Store.count(data,i)>0:
				level=i
				break
	if selection: selection.kill()
	selection = motion()
	selection.tween_property(deck,"position:x",deck_x,0.12 if rapid else 0.28).from(deck_x-(5 if rapid else 18))
	selection.tween_property(deck,"modulate:a",1.0,0.10 if rapid else 0.22).from(0.82 if rapid else 0.42)
	selection.tween_method(update_tint,tint,Color.from_string(data.get("tint",""),Store.DEFAULT_TINT),0.17 if rapid else 0.35)
	if step:
		scroll_goal += step
	else:
		scroll_goal = track
		scroll_pos = track
		scroll_velocity = 0.0
		_layout_rows(true)
	refresh_settings()
	preview_fade = motion()
	preview_fade.tween_property(preview,"volume_db",-50.0,0.13)
	preview_fade.chain().tween_callback(preview.stop)
	preview_delay = 0.17

func _stop_analysis():
	if analysis:
		analysis.stop()
		analysis = null

func _exit_tree():
	_release_mouse()
	music_fx.stop()
	if prefs_dirty and is_node_ready(): _save_preferences()
	_stop_analysis()

func _finish_analysis():
	var result: Dictionary = analysis.thread.wait_to_finish()
	analysis = null
	gain_db = result.gain_db
	Analysis.save_gain(catalog[track].audio, music.stream, gain_db)
	if music.playing:
		level_fade = motion()
		level_fade.tween_property(music, "volume_db", game_level + gain_db, 0.45)
	else:
		music.volume_db = game_level + gain_db
	if state == MENU and preview_delay <= 0 and preview.playing:
		_fade_preview_in()

func _fade_preview_in():
	if preview_fade: preview_fade.kill()
	preview_fade = motion()
	preview_fade.tween_property(preview, "volume_db", preview_level + gain_db, 0.46)

func _preview_finished():
	if state == MENU and preview_delay <= 0 and preview.stream == music.stream:
		preview_delay = 0.4

func _update_bars(delta: float):
	var audible := preview_delay <= 0 and preview.playing and spectrum != null
	for i in bars.size():
		var target := 0.0
		if audible:
			var band := spectrum.get_magnitude_for_frequency_range(BAND_EDGES[i], BAND_EDGES[i+1])
			var db := linear_to_db(maxf(band.x, band.y)) - preview_level
			# Compensate for the lower energy of upper bands in typical mixes.
			target = smoothstep(-60.0, -12.0, db + 4.0 * i)
		var rate := 45.0 if target > bars[i] else 10.0
		bars[i] = lerpf(bars[i], target, 1.0 - exp(-rate * delta))

func update_tint(color):
	tint = color
	stage.set_shader_parameter("tint",tint)

func _finish_time(last: float, length: float, adjust: float, section: bool) -> float:
	var deadline := last + maxf(0,adjust) + HIT_WINDOW
	if section: return maxf(minf(length,last+1.0),deadline)
	return last+3.0 if length-last > 15.0 else maxf(length,deadline)

func _tutorial_start(first_note: float) -> float:
	# Skip the empty intro without changing note or replay timestamps.
	return maxf(0.0,first_note-1.5)

func _menu_duration(length: float) -> float:
	if not chart_bounds.has(level):
		var tempo := Tempo.new(data.bpm,data.get("offset_ms",0)/1000.0,data.get("bpm_changes",[]))
		var pattern := Store.decode(data,level)
		var tails := Store.holds(data,level)
		var shifts := Store.shifts(data,level)
		var first := INF
		var last := 0.0
		for tick in pattern:
			for lane in pattern[tick]:
				var key := Vector2i(tick,lane)
				var shift := float(shifts.get(key,0))/1e6
				var head := tempo.seconds(tick) + shift
				if head < -0.000001 or head >= length-0.000001: continue
				first = minf(first,head)
				last = maxf(last,minf(length,tempo.seconds(tails.get(key,tick))+shift))
		chart_bounds[level] = Vector2(first if first != INF else 0.0,last)
	var bounds: Vector2 = chart_bounds[level]
	var intro := 0.0 if _tutorial_kind().is_empty() else _tutorial_start(bounds.x)
	return _finish_time(bounds.y,length,offset_ms/1000.0,false)-intro

func _tutorial_kind() -> String:
	var kind: String = str(data.get("tutorial",""))
	return kind if level == 3 and kind in ["mouse","keyboard"] else ""

func _uses_mouse(kind: String) -> bool:
	return settings.mouse_fx.button_pressed if kind.is_empty() else kind == "mouse"

func _play_speed(kind: String) -> float:
	return speed if kind.is_empty() else minf(speed,TUTORIAL_SPEED)

func refresh_settings():
	prefs_dirty = true
	prefs_delay = 0.4
	if difficulty: difficulty.kill()
	difficulty = motion()
	var lesson := _tutorial_kind()
	scoreboard.get_node("Empty").text = empty_score_text if lesson.is_empty() else "처음이신가요? Enter를 눌러 선곡부터 연습해 보세요."
	$Menu/Rate.text = "−  +" if lesson.is_empty() else "연습"
	$Menu/Speed.text = "%.1f×" % _play_speed(lesson)
	has_fx = Store.has_fx(data,level)
	scoreboard.refresh(config,record_key())
	var count := Store.count(data,level)
	var info: Label = chart_info.get_node("Notes")
	info.text = "NO CHART" if music.stream else "AUDIO ERROR"
	if count and music.stream:
		info.text = "%d NOTES    /    %s" % [count,duration(_menu_duration(music.stream.get_length()))]
	var mark: int = clampi(config.get_value("marks",record_key(),0),0,5)
	$Menu/ChartInfo/Difficulty.text = RunStats.MARKS[mark] if mark else ""
	$Menu/ChartInfo/Difficulty.modulate = LIME if mark >= RunStats.CLEAR else GRAY
	$Menu/Start.modulate.a = 1.0 if count and music.stream else 0.35
	$Menu/FxTag.visible = has_fx
	$Menu/Fx.visible = has_fx
	for i in 4:
		var tab = tabs[i]
		var available := Store.count(data,i) > 0
		var badge: ColorRect = tab.get_node("Mark")
		var best_mark: int = config.get_value("marks",_revision_key(catalog[track],i),0) if available else 0
		badge.visible = best_mark>0
		badge.color = [GRAY,GRAY,LIGHT,Color("64d9ff"),Color("ffbb73"),WHITE][clampi(best_mark,0,5)]
		tab.modulate.a = 1.0 if available else 0.28
		var rating := Store.rating(data,i)
		var suffix := "  %d" % rating if rating else ""
		var name_text: String = LEVELS[i] if i < 3 else "SC" if lesson.is_empty() else "연습"
		tab.get_node("Name").text = name_text + (suffix if available else "  —")
		tab.get_node("Name").add_theme_font_size_override("font_size",13 if i == 2 and (rating or not available) else 16)
		tab.get_node("Name").tooltip_text = "" if available else "No chart for this difficulty"
		tab.get_node("Name").add_theme_color_override("font_color",INK if i==level else WHITE)
		difficulty.tween_property(tab.get_node("Plate"),"color",LIME if i==level else PANEL,0.15)
	var names := PackedStringArray()
	for i in 4: names.append(settings.label(i))
	$Menu/Controls.clip_text = true
	$Menu/Controls.text = "   ".join(names)
	if has_fx and _uses_mouse(lesson):
		$Menu/Controls.text += "    /    MOUSE"
	elif has_fx:
		$Menu/Controls.text += "    /    " + settings.label(4) + "   " + settings.label(5) + (" (K)" if _fallback() else "")
	KeyNames.fit($Menu/Controls, $Menu/Controls.text, 15)

func menu_frame(delta):
	scan_delay -= delta
	if scan_delay <= 0 and not selection_guide.visible:
		scan_delay = 1.5
		if Store.folders() != folder_list:
			refresh_catalog("" if catalog.is_empty() else catalog[track].id)
			return
	if catalog.is_empty(): return
	var blend = 1.0-exp(-16.0*delta)
	deck.get_node("Record").rotation += delta*0.7
	if music.stream and preview_delay > 0:
		preview_delay -= delta
		if preview_delay <= 0:
			if preview_fade: preview_fade.kill()
			preview.stream = music.stream
			preview.volume_db = -50
			preview.play(preview_start)
			_fade_preview_in()
	_update_bars(delta)
	pulse += delta*data.bpm/60.0*TAU
	_scroll_rows(delta)
	for row in rows:
		if not row.visible: continue
		var brightness := 1.25 if hover == row and row.get_meta("logical") != scroll_goal else 1.0
		row.modulate = row.modulate.lerp(Color(brightness,brightness,brightness,row.modulate.a),blend)
		if row.get_node("Beat0").visible:
			for j in 4:
				row.get_node("Beat"+str(j)).scale.y = 0.15 + 1.5 * bars[j]
	for i in 4:
		var tab = tabs[i]
		var lift = 2.0 if i == level or (hover == tab and tab.modulate.a == 1.0) else 0.0
		tab.position.y = lerpf(tab.position.y,tab_y-lift,blend)
	$Menu/Start.position.x = lerpf($Menu/Start.position.x,943 if hover==$Menu/Start else 961,blend)
	$Menu/Start/Arrow.position.x = 269+4*sin(pulse*0.5)

func _cycle_mode():
	auto = not auto
	$Menu/Mode.visible = auto

func _difficulty_name() -> String:
	match _tutorial_kind():
		"keyboard": return "튜토리얼"
		"mouse": return "마우스 FX"
	return "SC" if level == 3 and not has_fx else LEVELS[level]

func _test_chart(snapshot: Dictionary, difficulty_index: int, first: float, last: float):
	if prefs_dirty: _save_preferences()
	testing = true
	test_start = first
	test_end = last
	data = snapshot
	level = difficulty_index
	music.stream = $ChartEditor.original_audio()
	music.volume_db = game_level + $ChartEditor.player.volume_db - $ChartEditor.editor_level
	$ChartEditor.hide()
	start()

func _return_to_editor():
	music_fx.stop()
	testing = false
	state = EDITOR
	effects.reset()
	music.stop()
	music.stream_paused = false
	$Game.hide()
	$PauseMenu.hide()
	$ChartEditor.show()
	$ChartEditor.resume_editing()

func _watch(id: String):
	if state!=MENU or not music.stream or not Store.count(data,level): return
	var recording := Replay.new()
	if not recording.load_run(record_key(),id):
		scoreboard.get_node("Hint").text="Replay unavailable"
		return
	run=recording
	replaying=true
	start()

func _recording() -> bool:
	return not (replaying or auto or testing or practice or effect_test)

func _set_preview_visible(show_preview: bool):
	reset_keys()
	effects.reset()
	effects.previewing = show_preview
	_update_key_visuals(1.0)
	$Game/EffectTest.visible = show_preview
	$Game/Left.visible = not show_preview
	$Game/Right.visible = not show_preview
	health.visible = not show_preview
	note_area.visible = not show_preview
	board.get_node("Feedback").visible = not show_preview
	timing.visible = not show_preview and timing.opacity > 0

func _prepare_hit_effects():
	effects.x_mode = effect_test
	effects.strength = settings.fx.value / 100.0
	var beam := normal_beam
	if effect_test:
		effects.prepare_crosses(HIT_ACCENT)
		$Game/EffectTest/Emblem.material.set_shader_parameter("accent",HIT_ACCENT)
		if effects.strength <= 0: effects.strength = 0.85
		beam = normal_beam.duplicate()
		beam.gradient = Gradient.new()
		beam.gradient.colors = PackedColorArray([Color(HIT_ACCENT,0.0),Color(HIT_ACCENT,0.47)])
	for i in 4:
		board.get_node("Beam"+str(i)).texture = beam

func _open_effect_test():
	state = EFFECT_TEST
	_update_key_labels()
	effect_test = true
	preview.stop()
	$Menu.hide()
	$Game/Countdown.hide()
	$Game.show()
	_set_preview_visible(true)
	_prepare_hit_effects()
	for i in [4,5]: key_nodes[i].modulate.a = 1.0
	var playable := not catalog.is_empty() and music.stream != null and Store.count(data,level) > 0
	$Game/EffectTest/Play.visible = playable
	$Game/EffectTest/Track.visible = playable
	if playable:
		$Game/EffectTest/Track.text = data.title
		var shortcut := "TAB" if KEY_ENTER in bindings else "ENTER"
		$Game/EffectTest/Play.text = shortcut + ("     Auto play" if auto else "     Play track")
	show_screen($Game)

func _preview_lane(lane: int, down: bool):
	_show_key(lane,down)
	var rect: Rect2 = key_nodes[lane].get_rect()
	if down:
		effects.sustain[lane] = Vector2(rect.get_center().x,strike_y)
	else:
		effects.sustain.erase(lane)
		# Continue the original contraction for taps, restart it after a hold.
		if effects.preview_is_tap(lane): return
	effects.flash(lane,rect,strike_y,LIME,0,0,Time.get_ticks_usec()/1e6,not down)

func _play_events():
	while run.cursor<run.events.size():
		var event: Array=run.events[run.cursor]
		if event[0]>clock: break
		run.cursor+=1
		var index: int=event[2]
		match event[1]:
			Replay.KEY_UP_EVENT, Replay.KEY_DOWN_EVENT:
				_show_key(index,event[1]==Replay.KEY_DOWN_EVENT)
			Replay.HOLD:
				_begin_hold(notes[index],event[3],event[4])
			Replay.RESULT:
				judge(notes[index],event[3],event[4])

func _start_from_menu():
	if not auto and not _tutorial_kind().is_empty() and selection_guide.begin():
		return
	start()

func start():
	if (not testing and catalog.is_empty()) or not music.stream or Store.count(data,level)==0: return
	if state == EFFECT_TEST: _set_preview_visible(false)
	state = PLAY
	audio_done = false
	chord.clear()
	last_feedback = -INF
	effects.reset()
	$PauseMenu/Card/Detail.hide()
	has_fx = Store.has_fx(data,level)
	tutorial = "" if testing or effect_test else _tutorial_kind()
	$Game/Left.visible = tutorial.is_empty()
	$Game/Highway/Cover.visible = tutorial.is_empty()
	health.visible = tutorial.is_empty()
	timing.visible = tutorial.is_empty() and timing.opacity > 0
	guide.visible = not tutorial.is_empty()
	if replaying:
		run.cursor=0
	else:
		run=Replay.new()
		run.mouse_fx = has_fx and not auto and _uses_mouse(tutorial)
		run.mode=lane_mode if not testing and tutorial.is_empty() else 0
		run.layout=Rules.order(run.mode)
		run.offset=offset_ms
		run.visual=visual_ms
		run.speed=_play_speed(tutorial)
	_update_key_labels(run.mouse_fx or tutorial=="mouse")
	mode_label.text = ("REPLAY   /   UNRANKED" if replaying else "AUTO   /   UNRANKED" if auto else "PRACTICE   /   UNRANKED" if practice else "")
	if replaying: mode_label.text+="\nSPACE   Pause     R   Restart     Q   Back"
	if effect_test: mode_label.text = "X TEST   /   UNRANKED" + ("   /   AUTO" if auto else "")
	if run.mode: mode_label.text += "\n" + ["","MIRROR","RANDOM"][run.mode]
	$Game/Countdown.hide()
	preview.stop()
	$Menu.hide()
	$PauseMenu.hide()
	$Game.show()
	show_screen($Game)
	$Game/Left/Cover.texture = $ChartEditor.get_node("Artwork").texture if testing else deck.get_node("Cover").texture
	$Game/Left/Song.text = data.title
	$Game/Left/Info.text = ("TEST  /  " if testing else "") + _difficulty_name()
	for i in [4,5]:
		board.get_node("Key"+str(i)).modulate.a = 1.0 if has_fx else 0.28
	for old in active + missed_bars: recycle(old)
	notes.clear()
	active.clear()
	missed_bars.clear()
	var pattern := Store.decode(data,level)
	var tails := Store.holds(data,level)
	var shifts := Store.shifts(data,level)
	fx_variants.clear()
	if has_fx and settings.fx_audio.selected == MusicFX.Mode.TAP_SWEEP:
		var source: String = $ChartEditor.entry.audio if testing else catalog[track].audio
		fx_variants = MusicFX.variants(MusicFX.song_seed(source),pattern,tails)
	var tempo := Tempo.new(data.bpm,data.get("offset_ms",0)/1000.0,data.get("bpm_changes",[]),Store.scroll_changes(data,level))
	song_tempo = tempo
	segment = -1
	run_first = test_start if testing else practice_from if practice else 0.0
	run_last = test_end if testing else practice_to if practice else music.stream.get_length()
	chart_end = 0.0
	var adjust := run.offset/1000.0
	var visual_delay := run.visual/1000.0
	for tick in pattern:
		for lane in pattern[tick]:
			var key := Vector2i(tick,lane)
			var shift := float(shifts.get(key,0)) / 1e6
			var original := tempo.seconds(tick) + shift
			if original < run_first-0.000001 or original >= run_last-0.000001: continue
			var tail := minf(run_last,tempo.seconds(tails.get(key,tick)) + shift)
			var head_scroll := tempo.scroll_at(original)
			var enter := tempo.time_at_scroll(head_scroll - 1.55/run.speed) + visual_delay
			# Fast sections can cross the whole lane in less than the input window.
			notes.append({"index":notes.size(),"raw":original,"time":original+adjust,"lane":run.layout[lane],
				"end":tail+adjust,"tick":tick,"scroll_head":head_scroll,"scroll_tail":tempo.scroll_at(tail),
				"spawn_at":minf(enter,original+adjust-HIT_WINDOW-0.05)})
			chart_end = maxf(chart_end,tail)
	if not shifts.is_empty():
		notes.sort_custom(func(a,b): return a.time < b.time if a.time != b.time else a.index < b.index)
		for index in notes.size(): notes[index].index = index
	if notes.is_empty() and not testing:
		menu()
		return
	if not tutorial.is_empty() and not practice:
		run_first = _tutorial_start(notes[0].raw)
	end_clock = _finish_time(chart_end,run_last,run.offset/1000.0,testing or practice)
	if practice: end_clock = maxf(end_clock,run_last)
	if notes.is_empty() and testing:
		_return_to_editor()
		$ChartEditor.fail("There are no notes in this section.")
		return
	if replaying and not run.valid_for(notes,end_clock):
		menu()
		scoreboard.get_node("Hint").text="Incompatible replay"
		return
	# Keep judgement and replay scoring, but never fail a lesson on HP.
	stats = run.new_stats(notes) if tutorial.is_empty() else RunStats.new(notes.size(),notes,[0,0,0,0,0])
	previous_best = 0 if testing else config.get_value("scores",record_key(),0)
	fast = 0
	slow = 0
	error_sum = 0.0
	count_bins.resize(RunStats.BIN_COUNT)
	count_bins.fill(0)
	score_bins.resize(RunStats.BIN_COUNT)
	score_bins.fill(0)
	cursor = 0
	points = 0
	combo = 0
	peak = 0
	settings.refresh_output(config)
	output_ms = settings.output.value
	play_delay = maxf(0,AudioServer.get_output_latency() + output_ms / 1000.0)
	if not auto and not replaying: input_time.reset()
	else: input_time.enabled = false
	var first := run_first
	var first_visible := tempo.time_at_scroll(notes[0].scroll_head - NOTE_TRAVEL_SECONDS/run.speed) + visual_delay
	var prepare := minf(notes[0].time,notes[0].raw + visual_delay) - 1.5
	lead_in = clampf(first - minf(prepare,first_visible),0.0,RESUME_SECONDS)
	clock = first - maxf(lead_in, play_delay)
	# Mid-song practice can start in a very slow section. Keep the first
	# note above the highway without requiring a long silent wait.
	lead_extra_scroll = maxf(0.0,tempo.scroll_at(clock - visual_delay) + NOTE_TRAVEL_SECONDS/run.speed - notes[0].scroll_head)
	_update_tempo_display()
	clock_tick_us = Time.get_ticks_usec()
	display_score = 0
	counts.fill(0)
	reset_keys()
	_capture_mouse()
	if feedback: feedback.kill()
	board.get_node("Feedback").modulate.a = 0
	timing.clear()
	health.reset()
	if not tutorial.is_empty():
		guide.begin(tutorial=="mouse",settings,strike_y,"리플레이 재생 중" if replaying else mode_label.text)
		guide.advance(clock,notes,cursor,active)
	update_score()
	music.stop()
	effects.wave_mode = has_fx and not effect_test and settings.fx_visual.selected == 1
	music_fx.start(music, settings.fx_audio.selected if has_fx else MusicFX.Mode.OFF)
	music.stream_paused = false
	if lead_in <= play_delay: _play_music()

func _play_music():
	lead_in = 0.0
	audio_clock.begin(run_first, output_ms)
	music.play(run_first)

func score():
	return roundi(10000.0*points/notes.size())

func accuracy():
	var total = cursor-active.size()
	return float(points)/total if total else 100.0

func update_score():
	health.display(stats.hp)
	$Game/Right/Peak.text = str(peak)
	$Game/Right/Accuracy.text = "%.2f%%" % accuracy()
	for i in 5:
		$Game/Right.get_node("Value"+str(i)).text = str(counts[i])

func spawn(note):
	var lane: int = note.lane
	var fx := lane >= 4
	var pool := int(fx)*2 + int(note.end>note.time)
	note.pool = pool
	var bar: ColorRect
	if free_bars[pool].is_empty():
		bar = (FX_NOTE if fx else NOTE).instantiate()
		note_area.add_child(bar)
	else: bar = free_bars[pool].pop_back()
	bar.show()
	bar.modulate = Color.WHITE
	bar.color = Color("d0fa72") if fx else PAPER
	if settings.skin.selected == 1: bar.color = Color("ffbb73") if fx else Color("ecf8ff")
	elif settings.skin.selected == 2: bar.color = Color("ff81ce") if fx else Color("a5fcff")
	var key_rect: Rect2 = key_nodes[lane].get_rect()
	var head := key_rect.grow(-1.0)
	if fx:
		# Reach the highway edge and leave a 2 px seam between simultaneous FX.
		var center: float = note_area.get_rect().get_center().x
		head.position.x = note_area.position.x if lane == 4 else center + 1.0
		head.size.x = note_area.size.x * 0.5 - 1.0
	bar.size.x = head.size.x
	bar.position.x = head.position.x - note_area.position.x
	var inner_lane := lane == 1 or lane == 2
	if not fx:
		bar.set_instance_shader_parameter(&"inner_lane", inner_lane)
		bar.set_instance_shader_parameter(&"fx_overlap", false)
	# A tap may share the FX head or sit anywhere along its hold.
	for other in active:
		if (other.lane >= 4) == fx: continue
		var wide: Dictionary = note if fx else other
		var narrow: Dictionary = other if fx else note
		if (narrow.lane >> 1) != wide.lane-4: continue
		if narrow.time <= wide.end + 0.000001 and narrow.end >= wide.time - 0.000001:
			var head_bar: ColorRect = other.bar if fx else bar
			head_bar.set_instance_shader_parameter(&"fx_overlap", true)
	if inner_lane:
		bar.color = [Color("a3ccbc"),Color("91a7ff"),Color("bc9dff")][settings.skin.selected]
	if note.end > note.time:
		var body := bar.get_node_or_null("HoldBody") as ColorRect
		if not body:
			body = HOLD_BODY.instantiate()
			bar.add_child(body)
		body.show_behind_parent = true
		body.modulate = bar.color
		body.color.a = 0.14 if fx else 0.26
		# Keep the hold centered on its key even when its head protrudes.
		var inset := 5 if fx else 13
		body.size.x = key_rect.size.x - inset*2
		body.position.x = key_rect.position.x + inset - head.position.x
		body.get_node("Core").hide()
		for edge in ["Left","Right"]: body.get_node(edge).color.a=0.57
		note.body = body
	# Draw FX behind regular notes, including when reusing pooled bars.
	if fx: note_area.move_child(bar, 0)
	if not tutorial.is_empty(): guide.label_note(bar,lane)
	note.bar = bar
	active.append(note)

func recycle(note: Dictionary):
	if not note.has("bar"): return
	var tag = note.bar.get_node_or_null("GuideKey")
	if tag:
		note.bar.remove_child(tag)
		tag.queue_free()
	note.bar.hide()
	free_bars[note.pool].append(note.bar)
	note.erase("bar")

func burst(note: Dictionary, grade: int, final: bool):
	var lane: int = note.lane
	var tail := final and note.has("body") and grade != 4
	effects.flash(lane,key_nodes[lane].get_rect(),strike_y,GRADE_COLORS[grade],grade,
		combo if final else 0,note.end if tail else note.time,tail)
	if effects.wave_mode and lane >= 4 and grade < 4 and not tail and effects.strength > 0:
		# Compress the struck key against its lower edge without moving the lane.
		var key: Control = key_nodes[lane]
		var travel: float = 6.0 * effects.strength * effects.POWER[grade]
		key.position.y = key_rest_y[lane] + 5.0 + travel
		key.scale.y = 1.0 - travel / key.size.y

func _feedback_for(note: Dictionary, grade: int, suffix: String, error: float):
	var group: float = note.end if note.has("grade") and note.has("body") and suffix != "" else note.time
	if not chord.has(group) or grade >= chord[group].grade:
		chord[group] = {"grade":grade,"error":error,"label":suffix}
	var worst: Dictionary = chord[group]
	_flash_grade(worst.grade,worst.label,note.get("broken_combo",0))
	if grade == 4: timing.show_miss(GRADE_COLORS[grade])
	else: timing.show_offset(error,HIT_WINDOW,GRADE_COLORS[grade])
	if grade != worst.grade: timing.represent(worst.grade,worst.error,HIT_WINDOW,GRADE_COLORS[worst.grade])

func judge(note, grade, offset := 0.0, at := INF):
	if _recording(): run.add(clock if is_inf(at) else at,Replay.RESULT,note.index,grade,offset)
	if note.lane >= 4:
		if note.has("body"):
			if note.has("grade"): music_fx.release(note.lane, clock)
		elif grade < 4:
			music_fx.hit(note.lane, false, clock, song_tempo.bpms[song_tempo.segment_at(note.raw)], INF, fx_variants.get(note.tick,0))
	active.erase(note)
	if grade == 4 and music.playing:
		# Keep scrolling after the timing window closes, without accepting more hits.
		if note.has("body"):
			note.bar.modulate.a = 0.45
			note.bar.color=Color("be9390")
			note.body.modulate=Color("a78f90")
			note.body.color.a=0.18
			note.body.get_node("Core").hide()
		note.missed = true
		missed_bars.append(note)
	else:
		recycle(note)
	counts[grade] += 1
	var earned: int = Rules.WEIGHTS[grade]
	if note.has("body"): effects.sustain.erase(note.lane)
	effects.queue_redraw()
	points += earned
	var bin := clampi(floori((note.raw-run_first) * count_bins.size() / maxf(0.001,chart_end-run_first)),0,count_bins.size()-1)
	stats.add(note,grade,earned,offset*1000.0,bin)
	if grade == 4: note.erase("grade")
	score_bins[bin] += earned
	count_bins[bin] += 1
	if grade < 4:
		fast += int(offset < -0.0005)
		slow += int(offset > 0.0005)
		error_sum += offset * 1000.0
	if grade == 4 and combo > 1: note.broken_combo = combo
	combo = combo+1 if grade < 4 else 0
	peak = maxi(peak,combo)
	_feedback_for(note,grade,"  HOLD" if note.has("body") and grade<4 else "",offset)
	burst(note,grade,true)
	update_score()
	# Practice and test modes let the player finish the selected section.
	# Older full replays continue to their last recorded event.
	if stats.hp == 0 and not (testing or practice or effect_test):
		if not replaying or run.cursor == run.events.size():
			finish()

const GRADE_COLORS = [LIME,WHITE,LIGHT,Color("e9b58a"),Color("ff9383")]

func _flash_grade(grade: int, suffix: String, broken := 0):
	var popup = board.get_node("Feedback")
	var digits: Label = popup.get_node("Combo")
	var label: Label = popup.get_node("Judge")
	var rapid := clock-last_feedback < 0.115
	last_feedback = clock
	var milestone := combo > 0 and combo % 100 == 0
	digits.text = str(broken) if broken else str(combo) if combo > 1 else ""
	digits.modulate = GRADE_COLORS[4] if broken else LIME if milestone else Color.WHITE
	label.text = GRADES[grade] + suffix
	label.add_theme_color_override("font_color",GRADE_COLORS[grade])
	if feedback: feedback.kill()
	feedback = motion()
	popup.modulate.a = 0.91
	feedback.tween_property(digits,"scale",Vector2.ONE,0.12).from(Vector2.ONE*(1.13 if milestone else 1.025 if rapid else 1.065))
	feedback.tween_property(label,"scale",Vector2.ONE,0.09).from(Vector2.ONE*(1.008 if rapid else 1.045))
	if broken: feedback.tween_property(digits,"modulate:a",0.0,0.17).set_delay(0.06)
	feedback.tween_property(popup,"modulate:a",0.0,0.18).set_delay(0.31)

func song_time(event_us := -1) -> float:
	if state != PLAY: return clock
	if lead_in > 0 or audio_done:
		if event_us < 0: return clock
		return clock + (event_us - clock_tick_us) / 1e6
	# Historical events must be allowed to precede the last rendered frame.
	if event_us >= 0: return audio_clock.at(event_us)
	return maxf(clock, audio_clock.at(Time.get_ticks_usec()))

func hit(lane, now: float):
	var target: Dictionary = {}
	var skipped := []
	var closest := INF
	# Active notes are chronological. Prefer the earlier note on an exact tie.
	for note in active:
		if note.lane != lane: continue
		if note.has("grade"):
			if now < note.end and now <= note.get("resume_until",INF):
				note.erase("resume_until")
				return
			skipped.append(note)
			continue
		var diff: float = now - note.time
		if diff < -HIT_WINDOW: break
		if diff > HIT_WINDOW or (note.has("body") and now >= note.end):
			skipped.append(note)
			continue
		if not target.is_empty() and Rules.prefer_earlier(closest,absf(diff)): break
		if not target.is_empty(): skipped.append(target)
		target = note
		closest = absf(diff)
	for note in skipped:
		judge(note,4,0.0,now)
		if state != PLAY: return
	if target.is_empty(): return
	var grade := Rules.grade(closest)
	var offset: float = now - target.time
	if not target.has("body"):
		judge(target,grade,offset,now)
		return
	if _recording(): run.add(now,Replay.HOLD,target.index,grade,offset)
	_begin_hold(target,grade,offset)

func _begin_hold(target: Dictionary, grade: int, offset: float):
	var lane: int=target.lane
	if lane >= 4 and grade < 4:
		music_fx.hit(lane, true, clock, song_tempo.bpms[song_tempo.segment_at(target.raw)],target.end,fx_variants.get(target.tick,0))
	target.grade = grade
	target.offset = offset
	target.body.color.a = 0.40 if lane >= 4 else 0.64
	target.body.get_node("Core").show()
	target.body.modulate=target.bar.color.lerp(Color.WHITE,0.32)
	for edge in ["Left","Right"]: target.body.get_node(edge).color.a=1.0
	if effects.strength>0: effects.sustain[lane] = Vector2(key_nodes[lane].get_rect().get_center().x,strike_y)
	if not chord.has(target.time) or grade >= chord[target.time].grade:
		chord[target.time] = {"grade":grade,"error":offset,"label":""}
	_flash_grade(chord[target.time].grade,"")
	burst(target,grade,false)

func release_hold(lane: int, now: float):
	for note in active:
		if note.lane != lane or not note.has("grade"): continue
		var complete: bool = (note.has("mouse_auto_hold") and now >= note.end) or Rules.release_ok(note,now)
		judge(note, note.grade if complete else 4, note.offset,now)
		return

func _update_tempo_display():
	var at := clock - run.visual/1000.0
	var current := song_tempo.scroll_segment_at(at)
	if current == segment: return
	segment = current
	var effective := run.speed * song_tempo.scroll_rates[segment]
	var bpm := song_tempo.bpms[song_tempo.segment_at(at)]
	$Game/Left/BPM.text = "%s BPM     /     %s×" % [String.num(bpm,4),String.num(effective,2)]

func _current_scroll() -> float:
	var distance := song_tempo.scroll_at(clock - run.visual/1000.0)
	if lead_in > 0 and lead_extra_scroll > 0:
		distance -= lead_extra_scroll * pow(lead_in/RESUME_SECONDS,2)
	return distance

func position_note(note, scroll_now := NAN, approach := 0.0):
	var visual_clock := clock - run.visual/1000.0
	if is_nan(scroll_now): scroll_now = _current_scroll()
	var head: float = scroll_now if note.has("grade") else note.scroll_head
	# During the count-in, move the whole note without lengthening an active hold.
	var remaining: float = (head - scroll_now + approach) * run.speed / NOTE_TRAVEL_SECONDS
	note.bar.position.y = travel_distance * (1.0 - remaining) - note.bar.size.y
	# Fade late notes without changing their scroll speed.
	if not note.has("grade") and not note.has("missed"):
		var late := clampf((visual_clock - note.raw - (resume_seconds if state == COUNTDOWN else 0.0)) / HIT_WINDOW,0,1)
		note.bar.modulate.a = 1.0 - 0.65 * late
	if note.has("body"):
		if note.has("grade"): note.bar.modulate.a = 1.0
		var height := maxf(0, (note.scroll_tail - head) * travel_distance * run.speed / NOTE_TRAVEL_SECONDS)
		note.body.size.y = height
		note.body.position.y = note.bar.size.y - height

func _process(delta):
	if prefs_dirty:
		prefs_delay -= delta
		if prefs_delay <= 0: _save_preferences()
	if analysis and not analysis.thread.is_alive(): _finish_analysis()
	if state == MENU:
		menu_frame(delta)
		return
	if state == EFFECT_TEST:
		update_keys(delta)
		return
	if state == COUNTDOWN:
		resume_seconds = maxf(0.0, resume_seconds - delta)
		if resume_seconds > 0:
			_update_key_visuals(delta)
			_display_countdown()
		else:
			resume_game()
		return
	if state != PLAY: return
	# A Windows message can still be queued while the frame begins. Keep
	# the note one more frame, but judge strictly against its event timestamp.
	var previous_clock := clock
	clock_tick_us = Time.get_ticks_usec()
	if lead_in > 0:
		lead_in = maxf(0,lead_in-delta)
		clock = run_first - maxf(lead_in,play_delay)
		if lead_in <= play_delay: _play_music()
	elif audio_done or not music.playing:
		audio_done = true
		clock += delta
	else:
		clock = maxf(clock, audio_clock.update(music))
		if (testing or practice) and clock >= run_last:
			music.stop()
			audio_done = true
	_update_tempo_display()
	var scroll_now := _current_scroll()
	var length := end_clock
	var from := run_first
	$Game/Right/Progress.size.x = 265*clampf((clock-from) / maxf(0.001,length-from),0,1)
	var origin := from if not tutorial.is_empty() and not practice else 0.0
	$Game/Right/Time.text = duration(maxf(clock-origin,0))+"   /   "+duration(length-origin)
	display_score = lerpf(display_score,score(),1.0-exp(-31*delta))
	$Game/Right/Score.text = number(roundi(display_score))
	update_keys(delta)
	if state != PLAY: return
	if previous_mouse_mode != -1 and Input.mouse_mode == Input.MOUSE_MODE_CONFINED_HIDDEN:
		_recenter_fx_pointer()
	if not mouse_holds.is_empty():
		_expire_motion(clock)
		if state != PLAY: return
	if auto and not replaying: held.fill(false)
	while cursor < notes.size() and notes[cursor].spawn_at <= clock:
		spawn(notes[cursor])
		cursor += 1
	if replaying: _play_events()
	if state != PLAY: return
	for note in active.duplicate():
		if replaying:
			position_note(note,scroll_now)
			continue
		if auto and clock >= note.time:
			held[note.lane] = true
			if not note.has("grade"):
				if not note.has("body"):
					judge(note,0,0.0)
					continue
				_begin_hold(note,0,0.0)
			if clock >= note.end: judge(note,0,0.0)
			else: position_note(note,scroll_now)
			continue
		if note.has("grade"):
			if not held[note.lane] and clock >= minf(note.end,note.get("resume_until", -INF)):
				judge(note, 4)
			elif clock >= note.end:
				judge(note, note.grade if Rules.release_ok(note,clock) else 4, note.offset)
			else:
				position_note(note,scroll_now)
		elif clock - note.time > HIT_WINDOW and (not input_time.enabled or auto or previous_clock - note.time > HIT_WINDOW):
			judge(note,4)
		else:
			position_note(note,scroll_now)
		if state != PLAY: return
	if not tutorial.is_empty(): guide.advance(clock,notes,cursor,active)
	music_fx.advance(clock)
	health.advance(delta)
	for i in range(missed_bars.size()-1, -1, -1):
		var note = missed_bars[i]
		position_note(note,scroll_now)
		var top: float = note.bar.position.y
		if note.has("body"): top += minf(0, note.body.position.y)
		if top >= note_area.size.y or not music.playing:
			recycle(note)
			missed_bars.remove_at(i)
	if lead_in == 0 and clock >= length and cursor == notes.size() and active.is_empty():
		if testing: _return_to_editor()
		else: finish()

func show_panel(mark := RunStats.NONE, new_record := false):
	$PauseMenu.present(mark, $Game/Left/Cover.texture, data.title,
			_difficulty_name() + "    /    %s BPM" % String.num(data.bpm,4), score(), peak, counts, stats.hp, new_record)
	var hits: int = cursor - active.size() - counts[4]
	if not tutorial.is_empty():
		$PauseMenu/Card/Health.text = "%d / %d" % [hits,notes.size()]
		if mark != RunStats.NONE:
			$PauseMenu/Card/Header.text = "연습 완료"
			$PauseMenu/Card/Info.text = "%d개 중 %d개 성공   ·   Enter로 다시 연습" % [notes.size(),hits]
	$PauseMenu.stats(accuracy(),fast,slow,error_sum / maxi(1,hits),score()-previous_best,
			score_bins,count_bins,mark,previous_best > 0)

func finish():
	music.stop()
	music_fx.stop()
	state = RESULT
	$Game.hide()
	var ranked := _recording()
	if not auto and not replaying:
		settings.offset.tooltip_text = "Last section  /  GameInput: %d    Godot: %d" % [input_time.matched,input_time.fallback]
	var saved := true
	var mark := RunStats.mark(counts,stats.hp)
	var new_record: bool = ranked and score() > previous_best
	if ranked:
		saved = run.save_run(config,record_key(),score(),peak)
		scoreboard.page=0
		if new_record: config.set_value("scores",record_key(),score())
		RunStats.record(config,record_key(),mark,accuracy(),peak)
		_save_preferences()
	show_panel(mark,new_record)
	if not ranked: $PauseMenu/Card/Delta.modulate = GRAY
	elif not saved or prefs_dirty: $PauseMenu/Card/Delta.modulate = Color("ff9988")
	if replaying:
		$PauseMenu/Card/Delta.text = "REPLAY   /   UNRANKED"
		$PauseMenu/Card/Practice.hide()
		$PauseMenu/Card/Trend.mouse_filter=Control.MOUSE_FILTER_IGNORE
	elif not saved or (ranked and prefs_dirty):
		$PauseMenu/Card/Delta.text = "Save failed" if prefs_dirty else "Score only   /   Replay save failed"
	elif not ranked:
		$PauseMenu/Card/Delta.text = "AUTO   /   UNRANKED" if auto else "PRACTICE   /   UNRANKED"
		if effect_test: $PauseMenu/Card/Delta.text = "X TEST   /   UNRANKED"

func _inspect():
	var hits: int = cursor-active.size()-counts[4]
	var names := []
	for i in 6:
		if run.mouse_fx and i >= 4: names.append("FX L" if i == 4 else "FX R")
		else: names.append(settings.label(i))
	var msg := stats.detail(hits,error_sum/maxi(1,hits),names)
	var key := record_key()
	var recent: Array = config.get_value("recent",key,[])
	msg += "\nBEST COMBO   %d     •     %d PLAYS" % [config.get_value("combo",key,0),config.get_value("plays",key,0)]
	$PauseMenu/Card/Detail/Graph.display(stats.histogram,recent)
	$PauseMenu/Card/Detail/Breakdown.text = msg
	$PauseMenu/Card/Detail.show()

func _pick_section(event):
	if replaying or state != RESULT or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return
	var pos := clampf(event.position.x / $PauseMenu/Card/Trend.size.x,0,1)
	var at := lerpf(run_first,chart_end,pos)
	var nearest: float = notes[0].raw
	for note in notes:
		if absf(note.raw-at)<absf(nearest-at): nearest = note.raw
	_practice_section(nearest)

func _practice_section(at := -1.0):
	if replaying or state != RESULT: return
	if at < 0: at = stats.practice_target(score_bins,count_bins)
	practice = true
	auto = false
	$Menu/Mode.hide()
	var bar := Store.TICKS_PER_BAR
	var length := music.stream.get_length()
	var first := floori(song_tempo.tick_at(at-3.0)/bar)*bar
	var last := ceili(song_tempo.tick_at(at+5.0)/bar)*bar
	# Expand to complete measures, including holds that cross either edge.
	# Read the full chart even when practising again from a section result.
	var holds := Store.holds(data,level)
	var shifts := Store.shifts(data,level)
	var spans := []
	for key in holds:
		var shift := float(shifts.get(key,0))/1e6
		spans.append([song_tempo.seconds(key.x)+shift,song_tempo.seconds(holds[key])+shift])
	spans.sort_custom(func(a,b): return a[1]>b[1])
	for span in spans:
		var start_time := song_tempo.seconds(first)
		if span[0] < start_time-0.000001 and span[1] > start_time+0.000001:
			first = floori(song_tempo.tick_at(span[0])/bar)*bar
	spans.sort_custom(func(a,b): return a[0]<b[0])
	for span in spans:
		var end_time := song_tempo.seconds(last)
		if span[0] < end_time-0.000001 and span[1] > end_time+0.000001:
			last = ceili(song_tempo.tick_at(span[1])/bar)*bar
	practice_from = maxf(0,song_tempo.seconds(first))
	practice_to = minf(length,song_tempo.seconds(last))
	start()

func pause_game():
	if testing:
		_return_to_editor()
		return
	$Game/Countdown.hide()
	state = PAUSE
	music.stream_paused = true
	if _recording():
		for i in 6:
			if held[i]: run.add(clock,Replay.KEY_UP_EVENT,i)
	if not replaying: reset_keys()
	show_panel()

func begin_resume():
	if state != PAUSE: return
	state = COUNTDOWN
	resume_seconds = RESUME_SECONDS
	# Already scored misses must not look like new playable notes.
	for note in missed_bars: recycle(note)
	missed_bars.clear()
	$PauseMenu.hide()
	_display_countdown()
	$Game/Countdown.show()

func _display_countdown():
	$Game/Countdown.text = str(ceili(resume_seconds))
	var now := clock - run.visual/1000.0
	var scroll_now := _current_scroll()
	var at_pause := song_tempo.scroll_at(now)
	var approach := at_pause - song_tempo.scroll_at(now-resume_seconds)
	# In very slow sections, ease in from above the screen and reach the
	# chart's exact speed at the end of the three-second countdown.
	var travel := at_pause - song_tempo.scroll_at(now-RESUME_SECONDS)
	approach += maxf(0.0,NOTE_TRAVEL_SECONDS/run.speed-travel)*pow(resume_seconds/RESUME_SECONDS,2)
	for note in active:
		position_note(note,scroll_now,approach)

func resume_game():
	if state not in [PAUSE,COUNTDOWN]: return
	resume_seconds = 0.0
	for note in active: position_note(note)
	$Game/Countdown.hide()
	$PauseMenu.hide()
	state = PLAY
	_capture_mouse()
	clock_tick_us = Time.get_ticks_usec()
	if lead_in == 0 and not audio_done:
		audio_clock.begin(clock + play_delay, output_ms)
	if not replaying and not auto: input_time.reset()
	if replaying:
		music.stream_paused = false
		return
	for note in active:
		if not note.has("grade"): continue
		note.resume_until = clock + 0.2
		var lane: int = note.lane
		if lane >= 4 and _mouse_fx_enabled():
			if not note.has("mouse_auto_hold"): continue
			# Keep the original head judgement and resume without a new hit.
			note.erase("resume_until")
			mouse_holds[lane] = note.end
			_show_key(lane,true)
			if _recording(): run.add(clock,Replay.KEY_DOWN_EVENT,lane)
			continue
		if Input.is_physical_key_pressed(bindings[lane]) or (lane == 5 and _fallback() and Input.is_physical_key_pressed(KEY_K)):
			held[lane] = true
			if _recording(): run.add(clock,Replay.KEY_DOWN_EVENT,lane)
			if lane == 5 and bindings[5] == KEY_ALT:
				alt_down = Input.is_physical_key_pressed(KEY_ALT)
				fallback_down = _fallback() and Input.is_physical_key_pressed(KEY_K)
	music.stream_paused = false

func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST and testing:
		_return_to_editor()
		$ChartEditor.request_quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and state in [PLAY, COUNTDOWN]:
		pause_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == EFFECT_TEST:
		reset_keys()
		effects.reset()

func reset_keys():
	held.fill(false)
	for lane in [4,5]: key_nodes[lane].scale.y = 1.0
	mouse_holds.clear()
	last_motion = -INF
	fx_contacts.clear()
	alt_down = false
	fallback_down = false

func _mouse_fx_enabled() -> bool:
	return state == PLAY and not replaying and run.mouse_fx

func _capture_mouse():
	if not _mouse_fx_enabled() or previous_mouse_mode != -1: return
	previous_mouse_mode = Input.mouse_mode
	# Keep the ordinary Windows pointer path available to laptop touchpads.
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN if OS.get_name() == "Windows" else Input.MOUSE_MODE_CAPTURED

func _release_mouse():
	if previous_mouse_mode == -1: return
	Input.mouse_mode = previous_mouse_mode
	previous_mouse_mode = -1
	fx_warp_target = Vector2.INF

func _recenter_fx_pointer():
	var viewport := get_viewport()
	var pos := viewport.get_mouse_position()
	var bounds := viewport.get_visible_rect()
	if Rect2(bounds.position + bounds.size * 0.1,bounds.size * 0.8).has_point(pos): return
	fx_warp_target = bounds.get_center()
	viewport.warp_mouse(fx_warp_target)

func _fx_motion(event, now: float):
	var movement: Vector2 = event.screen_relative if event.screen_relative != Vector2.ZERO else event.relative
	if event is InputEventMouseMotion:
		if fx_warp_target != Vector2.INF:
			# Ignore the synthetic jump, preserving real motion in the same event.
			movement = event.position - fx_warp_target
			fx_warp_target = Vector2.INF
			if maxf(absf(movement.x),absf(movement.y)) < 1.0: return
		if fx_contacts.has(FX_MOUSE_BUTTON) and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_touch_fx(FX_MOUSE_BUTTON,false,now)
	if movement != Vector2.ZERO: _move_fx(now)

func _expire_motion(now: float):
	for lane in mouse_holds.keys():
		var until: float = mouse_holds[lane]
		if now < until: continue
		mouse_holds.erase(lane)
		_lane_input(lane,false,until)
		if state != PLAY: return

func _move_fx(now: float):
	if not mouse_holds.is_empty(): _expire_motion(now)
	if state != PLAY: return
	var continuing := now - last_motion <= MOTION_GRACE
	last_motion = now
	# Pick a single beat for both FX lanes before hit() mutates active.
	# A nearby staggered note must not be consumed as part of a chord.
	var beat := INF
	var lanes := 0
	var resume := 0
	for note in active:
		if note.time > now + HIT_WINDOW: break
		var lane: int = note.lane
		if lane < 4 or mouse_holds.has(lane): continue
		if note.has("grade"):
			if not held[lane] and now < note.end and now <= note.get("resume_until",-INF):
				resume |= 1 << lane
			continue
		if now - note.time > HIT_WINDOW or (note.has("body") and now >= note.end): continue
		if continuing and note.time > now and Rules.grade(note.time - now) != 0: continue
		if beat != note.time:
			if beat != INF and Rules.prefer_earlier(absf(now - beat),absf(now - note.time)): break
			beat = note.time
			lanes = 0
		lanes |= 1 << lane
	for lane in [4,5]:
		if state != PLAY: return
		if (lanes | resume) & (1 << lane):
			_press_motion_fx(lane,now)
		elif not continuing and not held[lane]:
			_flash_key(lane)

func _press_motion_fx(lane: int, now: float):
	if held[lane]:
		# A contact may own both keys. Never release a live hold to retrigger.
		for note in active:
			if note.lane == lane and note.has("grade"): return
		_lane_input(lane,false,now)
	_lane_input(lane,true,now)
	if state != PLAY or _keep_mouse_hold(lane): return
	if fx_contacts.is_empty(): _lane_input(lane,false,now)

func _keep_mouse_hold(lane: int) -> bool:
	# Only a successful hit can start an automatic hold.
	for target in active:
		if target.lane == lane and target.has("grade"):
			target.mouse_auto_hold = true
			mouse_holds[lane] = target.end
			return true
	return false

func _touch_fx(id: int, down: bool, now: float):
	# One chord from first contact to last release, even with multiple fingers.
	if down:
		if fx_contacts.has(id): return
		fx_contacts[id] = true
		if fx_contacts.size() > 1: return
		if not mouse_holds.is_empty(): _expire_motion(now)
		last_motion = now
	else:
		if not fx_contacts.erase(id) or not fx_contacts.is_empty(): return
	for lane in [4,5]:
		if state != PLAY: return
		if mouse_holds.has(lane): continue
		if held[lane] != down:
			_lane_input(lane,down,now)
			if state == PLAY and down and id == FX_MOUSE_BUTTON: _keep_mouse_hold(lane)

func set_lane(i, down, event_us := -1):
	if i >= 4 and _mouse_fx_enabled(): return
	if held[i] == down: return
	if state == EFFECT_TEST:
		_preview_lane(i,down)
		return
	if state != PLAY or replaying or auto or (i >= 4 and not has_fx): return
	_lane_input(i,down,song_time(event_us))

func _lane_input(i: int, down: bool, now: float):
	if _recording(): run.add(now,Replay.KEY_DOWN_EVENT if down else Replay.KEY_UP_EVENT,i)
	_show_key(i,down)
	if down: hit(i,now)
	else: release_hold(i,now)

func _show_key(i: int, down: bool):
	held[i] = down
	if down: _flash_key(i)

func _flash_key(i: int):
	key_nodes[i].position.y = key_rest_y[i] + 5.0
	for lane in 4:
		if lane == i or i == 4+(lane>>1):
			var beam = board.get_node("Beam"+str(lane))
			beam.offset_bottom = key_nodes[lane].position.y
			beam.modulate.a = 1.0

func set_alt(down, event_us := -1):
	alt_down = down
	set_lane(5,alt_down or fallback_down,event_us)

func play_key(event: InputEventKey, received_us: int):
	if auto and state != EFFECT_TEST: return
	var key = event.keycode
	var physical = event.physical_keycode
	if bindings[5] == KEY_ALT and KEY_ALT in [key,physical,event.key_label]:
		set_alt(event.pressed,input_time.event_us(event,received_us))
		return
	if _fallback() and KEY_K in [key,physical]:
		fallback_down = event.pressed
		set_lane(5,alt_down or fallback_down,input_time.event_us(event,received_us))
		return
	var lane = bindings.find(physical)
	if lane < 0: lane = bindings.find(key)
	if lane >= 0: set_lane(lane,event.pressed,input_time.event_us(event,received_us))

func update_keys(delta):
	# A modifier can be visible to Input even if the window missed its key event.
	var alt = Input.is_physical_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_ALT)
	if (state == EFFECT_TEST or (not replaying and not auto and level == 3)) and bindings[5] == KEY_ALT and alt != alt_down: set_alt(alt)
	_update_key_visuals(delta)

func _update_key_visuals(delta: float):
	var blend = 1.0-exp(-21*delta)
	for i in 6:
		var key = key_nodes[i]
		var base = key.get_node("Base")
		var idle = Color("26302f") if i<4 else Color("344734")
		base.color = base.color.lerp(Color("667948") if held[i] else idle,blend)
		key.position.y = lerpf(key.position.y,key_rest_y[i]+(4 if held[i] else 0),blend)
		if i >= 4 and key.scale.y != 1.0:
			key.scale.y = lerpf(key.scale.y,1.0,blend)
			if key.scale.y > 0.999: key.scale.y = 1.0
		if i<4:
			var beam = board.get_node("Beam"+str(i))
			beam.offset_bottom = key.position.y
			beam.modulate.a = lerpf(beam.modulate.a,0.7 if held[i] or held[4+(i>>1)] else 0.0,blend*0.55)

func item_at(pos) -> Control:
	if song_window.get_global_rect().has_point(pos):
		for row in rows:
			if row.visible and row.modulate.a > 0.1 and row.get_global_rect().has_point(pos): return row
	for tab in tabs:
		if tab.get_global_rect().has_point(pos): return tab
	if $Menu/Start.get_global_rect().has_point(pos): return $Menu/Start
	if $Menu/Deck/Cover.get_global_rect().has_point(pos): return $Menu/Deck/Cover
	return null

func move_track(step: int):
	if step == 0 or catalog.size() < 2: return
	track = posmod(track + step, catalog.size())
	select_track(step)

func _input(event):
	if selection_guide.visible:
		get_viewport().set_input_as_handled()
		selection_guide.handle(event)
		return
	var received_us := Time.get_ticks_usec()
	if _mouse_fx_enabled():
		# Ignore mouse events synthesized from touch (and vice versa).
		if event is InputEventScreenTouch:
			if event.device != InputEvent.DEVICE_ID_EMULATION:
				_touch_fx(event.index,event.pressed and not event.canceled,song_time(received_us))
			return
		if event is InputEventScreenDrag or event is InputEventMouseMotion:
			if event.device != InputEvent.DEVICE_ID_EMULATION:
				_fx_motion(event,song_time(received_us))
			return
		if event is InputEventMouseButton:
			if event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT:
				_touch_fx(FX_MOUSE_BUTTON,event.pressed and not event.canceled,song_time(received_us))
			return
	if state == EDITOR: return
	if state == EFFECT_TEST:
		if event is InputEventKey:
			get_viewport().set_input_as_handled()
			if event.echo: return
			if event.keycode == KEY_ESCAPE:
				if event.pressed: menu()
			elif event.keycode == KEY_TAB or (event.keycode in [KEY_ENTER,KEY_KP_ENTER] and not event.keycode in bindings):
				if event.pressed: start()
			else:
				play_key(event,received_us)
		return
	if state==MENU and $Menu/Keyboard.visible:
		if event is InputEventKey:
			if event.pressed and not event.echo and event.keycode in [KEY_ESCAPE,KEY_F1]:
				$Menu/Keyboard.hide()
			get_viewport().set_input_as_handled()
		return
	if $PauseMenu/Card/Detail.visible:
		if event is InputEventKey:
			if event.pressed and event.keycode == KEY_ESCAPE: $PauseMenu/Card/Detail.hide()
			get_viewport().set_input_as_handled()
		return
	if settings.visible:
		for picker in ["Early","Late","Layout","Skin"]:
			if settings.get_node("Display/"+picker).get_popup().visible: return
		if event is InputEventKey:
			if settings.handle(event): get_viewport().set_input_as_handled()
		return
	if state == MENU and $Menu/Sort.get_popup().visible: return
	if state == MENU and $Menu/Search.has_focus():
		if event is InputEventKey and event.pressed and event.keycode in [KEY_UP,KEY_DOWN]:
			$Menu/Search.release_focus()
			move_track(1 if event.keycode==KEY_DOWN else -1)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey:
			if event.pressed and event.keycode == KEY_ESCAPE:
				$Menu/Search.clear()
				$Menu/Search.release_focus()
				_filter(last_id)
				get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and not $Menu/Search.get_global_rect().has_point(event.position):
			$Menu/Search.release_focus()
	if state == MENU:
		if event is InputEventKey and event.pressed:
			if event.echo and event.keycode not in [KEY_UP,KEY_DOWN,KEY_MINUS,KEY_PLUS,KEY_EQUAL]:
				get_viewport().set_input_as_handled()
				return
			if event.ctrl_pressed and event.keycode in [KEY_T,KEY_M]:
				var other := KEY_M if event.keycode == KEY_T else KEY_T
				if Input.is_key_pressed(other) or Input.is_physical_key_pressed(other):
					_open_effect_test()
				get_viewport().set_input_as_handled()
				return
			if not catalog.is_empty() and scoreboard.handle(event.keycode):
				get_viewport().set_input_as_handled()
				return
			if event.ctrl_pressed and event.keycode==KEY_F:
				get_viewport().set_input_as_handled()
				$Menu/Search.grab_focus()
				$Menu/Search.select_all()
				return
			if event.keycode==KEY_F1:
				get_viewport().set_input_as_handled()
				$Menu/Keyboard.show()
				return
			if event.keycode==KEY_F2:
				get_viewport().set_input_as_handled()
				$Menu/Options.pressed.emit()
				settings.begin_navigation()
				return
			if event.keycode==KEY_F:
				_favorite()
				return
			if event.keycode == KEY_ESCAPE and (not $Menu/Search.text.is_empty() or $Menu/Sort.selected==3):
				get_viewport().set_input_as_handled()
				$Menu/Search.text=""
				$Menu/Sort.select(0)
				_filter(last_id)
				return
			if event.keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				preview.stop()
				if prefs_dirty: _save_preferences()
				get_tree().quit()
				return
			if event.ctrl_pressed and event.keycode == KEY_E:
				get_viewport().set_input_as_handled()
				open_editor()
				return
			if event.keycode == KEY_F5:
				refresh_catalog("" if catalog.is_empty() else catalog[track].id)
				return
		if catalog.is_empty(): return
	if state == MENU and event is InputEventMouseMotion:
		hover = item_at(event.position)
	if state == MENU and event is InputEventMouseButton and event.pressed:
		if scoreboard.get_global_rect().has_point(event.position):
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				scoreboard.turn(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
				get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if scoreboard.selected>=0:
				scoreboard.selected=-1
				scoreboard.render()
			var item = item_at(event.position)
			if item == $Menu/Start: _start_from_menu()
			elif item == $Menu/Deck/Cover: move_track(1)
			elif item in tabs and Store.count(data,tabs.find(item))>0:
				level = tabs.find(item)
				preferred_level = level
				refresh_settings()
			elif item in rows:
				move_track(int(item.get_meta("logical")) - scroll_goal)
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if song_window.get_global_rect().has_point(event.position):
				move_track(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
	if not event is InputEventKey: return
	if event.echo and state!=MENU: return
	var key = event.keycode
	if replaying and state in [PLAY,PAUSE,COUNTDOWN] and key in [KEY_SPACE,KEY_R,KEY_Q]:
		get_viewport().set_input_as_handled()
		if not event.pressed: return
		if key==KEY_Q: menu()
		elif key==KEY_R: start()
		elif state==PAUSE: begin_resume()
		else: pause_game()
		return
	if state == PLAY and key != KEY_ESCAPE:
		if not replaying: play_key(event, received_us)
		get_viewport().set_input_as_handled()
		return
	if not event.pressed: return
	match state:
		MENU:
			get_viewport().set_input_as_handled()
			match key:
				KEY_HOME, KEY_END:
					move_track(-track if key==KEY_HOME else catalog.size()-1-track)
					return
				KEY_PAGEUP, KEY_PAGEDOWN:
					move_track(clampi(track+(5 if key==KEY_PAGEDOWN else -5),0,catalog.size()-1)-track)
					return
				KEY_UP, KEY_DOWN:
					move_track(1 if key==KEY_DOWN else -1)
					return
				KEY_LEFT, KEY_RIGHT:
					for i in LEVELS.size():
						level = posmod(level + (1 if key==KEY_RIGHT else -1), LEVELS.size())
						if Store.count(data,level)>0:
							preferred_level=level
							break
				KEY_F6: _cycle_mode()
				KEY_MINUS, KEY_EQUAL, KEY_PLUS:
					if not _tutorial_kind().is_empty(): return
					speed = clampf(snappedf(speed + (-0.1 if key==KEY_MINUS else 0.1),0.1),0.6,5.0)
				KEY_ENTER, KEY_KP_ENTER:
					_start_from_menu()
					return
				_: return
			refresh_settings()
		PLAY, COUNTDOWN:
			if key == KEY_ESCAPE: pause_game()
		PAUSE:
			match key:
				KEY_ESCAPE: begin_resume()
				KEY_R: start()
				KEY_Q: menu()
		RESULT:
			if key == KEY_ESCAPE: menu()
