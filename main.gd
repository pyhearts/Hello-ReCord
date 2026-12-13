extends Control

const NOTE = preload("res://ui/note.tscn")
const HOLD_BODY = preload("res://ui/hold_body.tscn")
const FX_NOTE = preload("res://ui/fx_note.tscn")
const SPARK = preload("res://ui/spark.tscn")

const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
const BAND_EDGES := [35.0, 185.0, 650.0, 2500.0, 12000.0]
const LEVELS = ["NORMAL", "HARD", "MAXIMUM", "SC + FX"]
const KEYS = [KEY_S, KEY_D, KEY_L, KEY_SEMICOLON, KEY_SPACE, KEY_ALT]
const GRADES = ["PERFECT+", "PERFECT", "GREAT", "GOOD", "MISS"]
const HIT_WINDOW := 0.15
const CENTER_ROW := 2
const SCROLL_RATE := 26.0
# Keep the original time on screen at 1x when repositioning the judgment line.
const NOTE_TRAVEL_SECONDS := 590.0 / 408.0
const PAPER = Color("f0ead2")
const LIME = Color("d0fa72")
const LIGHT = Color("dde5b6")
const INK = Color("14201f")
const PANEL = Color("20302f")
const GRAY = Color("a7b4ae")
const WHITE = Color("f7f8ec")
enum { MENU, PLAY, PAUSE, RESULT, EDITOR }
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
@onready var song_window: Control = $Menu/Library/SongWindow
@onready var rows := song_window.get_children()
@onready var row_spacing: float = rows[1].position.y - rows[0].position.y
@onready var row_indent: float = rows[0].position.x - rows[CENTER_ROW].position.x
var scroll_goal := 0
var scroll_pos := 0.0
var scroll_velocity := 0.0
var state = MENU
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
var latency := 0.0
var held := [false,false,false,false,false,false]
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
@onready var key_nodes := [$Game/Highway/Key0, $Game/Highway/Key1, $Game/Highway/Key2,
		$Game/Highway/Key3, $Game/Highway/Key4, $Game/Highway/Key5]
@onready var key_rest_y := key_nodes.map(func(button): return button.position.y)
@onready var note_area: Control = $Game/Highway/Notes
@onready var strike_y: float = $Game/Highway/Line.get_rect().get_center().y
@onready var travel_distance: float = strike_y - note_area.position.y
@onready var timing = $Game/Highway/TimingIndicator
@onready var stage: ShaderMaterial = $Background.material

func _ready():
	Input.use_accumulated_input = false
	spectrum = AudioServer.get_bus_effect_instance(AudioServer.get_bus_index(preview.bus), 0)
	preview.finished.connect(_preview_finished)
	config.load("user://records.cfg")
	refresh_catalog()

func refresh_catalog(id := ""):
	folder_list = Store.folders()
	scan_delay = 1.5
	catalog = Store.scan()
	track = 0
	for i in catalog.size():
		if catalog[i].id == id:
			track = i
			break
	menu()

func open_editor():
	_stop_analysis()
	preview.stop()
	state = EDITOR
	$Menu.hide()
	$ChartEditor.open(catalog,track,level)

func close_editor(id: String, difficulty_index: int):
	level = difficulty_index
	refresh_catalog(id)

func record_key():
	return catalog[track].id + str(level)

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
	_stop_analysis()
	if level_fade: level_fade.kill()
	if preview_fade: preview_fade.kill()
	bars.fill(0.0)
	var empty := catalog.is_empty()
	chart_info.visible = not empty
	deck.visible = not empty
	$Menu/Start.visible = not empty
	library.get_node("Count").text = "%02d    /    %02d" % [0 if empty else track+1,catalog.size()]
	library.get_node("Heading").text = "Ctrl+E    Add a song" if empty else "MUSIC LIST"
	if empty:
		for row in rows: row.hide()
		preview.stop()
		return
	var entry: Dictionary = catalog[track]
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
	deck.get_node("Cover").texture = Store.artwork(entry)
	deck.get_node("Song").text = data.title
	deck.get_node("CoverTitle").text = data.title.to_upper()
	deck.get_node("Catalog").text = "HRC    /    %03d" % (track+1)
	deck.get_node("Metadata").text = "%s      /      %s BPM      /      %s" % [data.get("genre","CUSTOM"),String.num(data.bpm,4),duration(length)]
	if Store.count(data,level)==0:
		for i in 4:
			if Store.count(data,i)>0:
				level=i
				break
	if selection: selection.kill()
	selection = motion()
	selection.tween_property(deck,"position:x",deck_x,0.33).from(deck_x-20)
	selection.tween_property(deck,"modulate:a",1.0,0.25).from(0.35)
	selection.tween_method(update_tint,tint,Color.from_string(data.get("tint",""),Store.DEFAULT_TINT),0.43)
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

func refresh_settings():
	if difficulty: difficulty.kill()
	difficulty = motion()
	$Menu/Speed.text = "%.1f×" % speed
	chart_info.get_node("Best").text = number(config.get_value("scores",record_key(),0))
	var count := Store.count(data,level)
	chart_info.get_node("Notes").text = ("%d NOTES" % count if count else "NO CHART") if music.stream else "AUDIO ERROR"
	$Menu/Start.modulate.a = 1.0 if count and music.stream else 0.35
	$Menu/FxTag.visible = level == 3
	$Menu/Fx.visible = level == 3
	for i in 4:
		var tab = tabs[i]
		tab.modulate.a = 1.0 if Store.count(data,i) else 0.35
		tab.get_node("Name").add_theme_color_override("font_color",INK if i==level else WHITE)
		difficulty.tween_property(tab.get_node("Plate"),"color",LIME if i==level else PANEL,0.15)
	$Menu/Controls.text = "S   D   L   ;      /      SPACE    ALT (K)" if level==3 else "S   D   L   ;"

func menu_frame(delta):
	scan_delay -= delta
	if scan_delay <= 0:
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
		var lift = 5.0 if i == level or hover == tab else 0.0
		tab.position.y = lerpf(tab.position.y,tab_y-lift,blend)
	$Menu/Start.position.x = lerpf($Menu/Start.position.x,943 if hover==$Menu/Start else 961,blend)
	$Menu/Start/Arrow.position.x = 269+4*sin(pulse*0.5)

func start():
	if catalog.is_empty() or not music.stream or Store.count(data,level)==0: return
	state = PLAY
	preview.stop()
	$Menu.hide()
	$PauseMenu.hide()
	$Game.show()
	show_screen($Game)
	$Game/Left/Cover.texture = deck.get_node("Cover").texture
	$Game/Left/Song.text = data.title
	$Game/Left/Info.text = LEVELS[level]
	for i in [4,5]:
		board.get_node("Key"+str(i)).modulate.a = 1.0 if level==3 else 0.28
	$Game/Left/BPM.text = "%s BPM     /     %.1f×" % [String.num(data.bpm,4),speed]
	for child in board.get_node("Notes").get_children():
		child.queue_free()
	notes.clear()
	active.clear()
	missed_bars.clear()
	var pattern := Store.decode(data,level)
	var tails := Store.holds(data,level)
	var tick_seconds := 240.0 / (float(data.bpm) * Store.TICKS_PER_BAR)
	for tick in pattern:
		var time: float = data.get("offset_ms",0)/1000.0 + tick * tick_seconds
		for lane in pattern[tick]:
			var end_tick: int = tails.get(Vector2i(tick, lane), tick)
			notes.append({"time":time, "lane":lane, "end":time + (end_tick - tick) * tick_seconds})
	cursor = 0
	points = 0
	combo = 0
	peak = 0
	lead_in = maxf(0.0,1.5-notes[0].time)
	clock = -lead_in
	display_score = 0
	counts.fill(0)
	reset_keys()
	if feedback: feedback.kill()
	board.get_node("Feedback").modulate.a = 0
	timing.clear()
	update_score()
	latency = AudioServer.get_output_latency()
	music.stop()
	music.stream_paused = false
	if lead_in == 0: music.play()

func score():
	return roundi(10000.0*points/notes.size())

func accuracy():
	var total = cursor-active.size()
	return float(points)/total if total else 100.0

func update_score():
	$Game/Right/Peak.text = str(peak)
	$Game/Right/Accuracy.text = "%.2f%%" % accuracy()
	for i in 5:
		$Game/Right.get_node("Value"+str(i)).text = str(counts[i])

func spawn(note):
	var lane: int = note.lane
	var fx := lane >= 4
	var bar := (FX_NOTE if fx else NOTE).instantiate() as ColorRect
	var key_rect: Rect2 = key_nodes[lane].get_rect()
	bar.size.x = key_rect.size.x - 2.0
	bar.position.x = key_rect.position.x + 1.0 - note_area.position.x
	if lane == 5:
		bar.get_node("Label").text = "▶    ALT    ▶"
	elif lane in [1,2]:
		bar.color = Color("a3ccbc")
	if note.end > note.time:
		var body := HOLD_BODY.instantiate() as ColorRect
		body.show_behind_parent = true
		body.modulate = bar.color
		if fx: body.color.a = 0.20
		body.size.x = bar.size.x - 16
		body.position.x = 8
		bar.add_child(body)
		note.body = body
	note_area.add_child(bar)
	# The taller FX bar stays visible above the regular notes in a chord.
	if fx: note_area.move_child(bar, 0)
	note.bar = bar
	active.append(note)

func burst(lane):
	var key_rect: Rect2 = key_nodes[lane].get_rect()
	var origin = Vector2(key_rect.get_center().x, strike_y - 4.0)
	var spread := key_rect.size.x * 0.36
	for i in 8:
		var spark := SPARK.instantiate() as ColorRect
		if lane >= 4: spark.color = LIME
		spark.scale.y = randf_range(0.6,1.5)
		spark.position = origin+Vector2(randf_range(-spread,spread),0)
		spark.rotation = randf_range(-0.5,0.5)
		board.add_child(spark)
		var tween = spark.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark,"position",spark.position+Vector2(randf_range(-38,38),randf_range(-106,-25)),0.28)
		tween.tween_property(spark,"modulate:a",0.0,0.28)
		tween.chain().tween_callback(spark.queue_free)

func judge(note, grade, offset := 0.0):
	active.erase(note)
	if grade == 4 and music.playing:
		# Keep scrolling after the timing window closes, without accepting more hits.
		if note.has("body"):
			note.erase("grade")
			note.bar.modulate.a = 0.38
		missed_bars.append(note)
	else:
		note.bar.queue_free()
	counts[grade] += 1
	points += [100,95,70,40,0][grade]
	combo = combo+1 if grade < 4 else 0
	peak = maxi(peak,combo)
	var popup = board.get_node("Feedback")
	popup.get_node("Combo").text = str(combo) if combo > 1 else ""
	popup.get_node("Judge").text = GRADES[grade]
	var grade_color: Color = [LIME,WHITE,LIGHT,Color("e9b58a"),Color("ff9383")][grade]
	popup.get_node("Judge").add_theme_color_override("font_color",grade_color)
	if feedback: feedback.kill()
	feedback = motion()
	popup.modulate.a = 1
	feedback.tween_property(popup,"scale",Vector2.ONE,0.14).from(Vector2.ONE*1.14)
	feedback.tween_property(popup,"modulate:a",0.0,0.18).set_delay(0.31)
	if grade < 4:
		timing.show_offset(offset, HIT_WINDOW, grade_color)
		burst(note.lane)
	else:
		timing.show_miss(grade_color)
	update_score()

func song_time():
	if lead_in > 0: return clock
	return maxf(clock,music.get_playback_position()+AudioServer.get_time_since_last_mix()-latency)

func hit(lane):
	var now = song_time()
	for note in active.duplicate():
		if note.lane != lane:
			continue
		if note.has("grade"):
			note.erase("resume_until")
			if now < note.end: return
			judge(note, note.grade, note.offset)
			continue
		var diff = now-note.time
		if diff > HIT_WINDOW:
			judge(note,4)
			continue
		var error = absf(diff)
		if error <= HIT_WINDOW:
			var grade := 0 if error <= 0.028 else 1 if error <= 0.055 else 2 if error <= 0.095 else 3
			if note.has("body") and now < note.end:
				note.grade = grade
				note.offset = diff
				note.body.color.a = 0.33 if lane >= 4 else 0.52
				burst(lane)
			elif note.has("body"):
				judge(note, 4)
			else:
				judge(note, grade, diff)
		break

func release_hold(lane: int):
	for note in active:
		if note.lane != lane or not note.has("grade"): continue
		var tolerance := minf(0.07, (note.end - note.time) * 0.25)
		var complete: bool = song_time() >= note.end - tolerance
		judge(note, note.grade if complete else 4, note.offset)
		return

func position_note(note):
	var head: float = clock if note.has("grade") else note.time
	var remaining: float = (head - clock) * speed / NOTE_TRAVEL_SECONDS
	note.bar.position.y = travel_distance * (1.0 - remaining) - note.bar.size.y
	if note.has("body"):
		var height := maxf(0, (note.end - head) * travel_distance * speed / NOTE_TRAVEL_SECONDS)
		note.body.size.y = height
		note.body.position.y = note.bar.size.y - height

func _process(delta):
	if analysis and not analysis.thread.is_alive(): _finish_analysis()
	if state == MENU:
		menu_frame(delta)
		return
	if state != PLAY: return
	if lead_in > 0:
		lead_in = maxf(0,lead_in-delta)
		clock = -lead_in
		if lead_in == 0: music.play()
	else:
		clock = song_time()
	var length = music.stream.get_length()
	$Game/Right/Progress.size.x = 265*clampf(clock/length,0,1)
	$Game/Right/Time.text = duration(maxf(clock,0))+"   /   "+duration(length)
	display_score = lerpf(display_score,score(),1.0-exp(-31*delta))
	$Game/Right/Score.text = number(roundi(display_score))
	update_keys(delta)
	while cursor < notes.size() and notes[cursor].time-clock <= 1.55/speed:
		spawn(notes[cursor])
		cursor += 1
	for note in active.duplicate():
		if note.has("grade"):
			if not held[note.lane] and clock >= note.get("resume_until", -INF):
				judge(note, 4)
			elif clock >= note.end:
				judge(note, note.grade, note.offset)
			else:
				position_note(note)
		elif clock - note.time > HIT_WINDOW:
			judge(note,4)
		else:
			position_note(note)
	for i in range(missed_bars.size()-1, -1, -1):
		var note = missed_bars[i]
		position_note(note)
		var top: float = note.bar.position.y
		if note.has("body"): top += minf(0, note.body.position.y)
		if top >= note_area.size.y or not music.playing:
			note.bar.queue_free()
			missed_bars.remove_at(i)
	if lead_in == 0 and not music.playing:
		for note in active.duplicate():
			if note.has("grade") and held[note.lane] and note.end <= length:
				judge(note, note.grade, note.offset)
			else:
				judge(note, 4)
		while cursor < notes.size():
			spawn(notes[cursor])
			judge(notes[cursor],4)
			cursor += 1
		finish()

func show_panel(new_record := false):
	$PauseMenu.present(state == RESULT, $Game/Left/Cover.texture, data.title,
			LEVELS[level] + "    /    %d BPM" % data.bpm, score(), peak, counts, new_record)

func finish():
	state = RESULT
	$Game.hide()
	var new_record = score() > config.get_value("scores",record_key(),0)
	if new_record:
		config.set_value("scores",record_key(),score())
		config.save("user://records.cfg")
	show_panel(new_record)

func pause_game():
	state = PAUSE
	music.stream_paused = true
	reset_keys()
	show_panel()

func resume_game():
	if state != PAUSE: return
	$PauseMenu.hide()
	state = PLAY
	for note in active:
		if not note.has("grade"): continue
		note.resume_until = clock + 0.2
		var lane: int = note.lane
		if Input.is_physical_key_pressed(KEYS[lane]) or (lane == 5 and Input.is_physical_key_pressed(KEY_K)):
			held[lane] = true
			if lane == 5:
				alt_down = Input.is_physical_key_pressed(KEY_ALT)
				fallback_down = Input.is_physical_key_pressed(KEY_K)
	music.stream_paused = false

func _notification(what):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == PLAY:
		pause_game()

func reset_keys():
	held.fill(false)
	alt_down = false
	fallback_down = false

func set_lane(i, down):
	if held[i] == down: return
	held[i] = down
	if down:
		key_nodes[i].position.y = key_rest_y[i] + 5.0
		for lane in 4:
			if lane == i or i == 4+(lane>>1):
				var beam = board.get_node("Beam"+str(lane))
				beam.offset_bottom = key_nodes[lane].position.y
				beam.modulate.a = 1.0
		hit(i)
	else:
		release_hold(i)

func set_alt(down):
	alt_down = down
	set_lane(5,alt_down or fallback_down)

func play_key(event: InputEventKey):
	var key = event.keycode
	var physical = event.physical_keycode
	if KEY_ALT in [key,physical,event.key_label]:
		set_alt(event.pressed)
		return
	if KEY_K in [key,physical]:
		fallback_down = event.pressed
		set_lane(5,alt_down or fallback_down)
		return
	var lane = KEYS.find(physical)
	if lane < 0: lane = KEYS.find(key)
	if lane >= 0: set_lane(lane,event.pressed)

func update_keys(delta):
	# A modifier can be visible to Input even if the window missed its key event.
	var alt = Input.is_physical_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_ALT)
	if alt != alt_down: set_alt(alt)
	var blend = 1.0-exp(-21*delta)
	for i in 6:
		var key = key_nodes[i]
		var base = key.get_node("Base")
		var idle = Color("26302f") if i<4 else Color("344734")
		base.color = base.color.lerp(Color("667948") if held[i] else idle,blend)
		key.position.y = lerpf(key.position.y,key_rest_y[i]+(4 if held[i] else 0),blend)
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
	if state == EDITOR: return
	if state == MENU:
		if event is InputEventKey and event.pressed and not event.echo:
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
		if event.button_index == MOUSE_BUTTON_LEFT:
			var item = item_at(event.position)
			if item == $Menu/Start: start()
			elif item == $Menu/Deck/Cover: move_track(1)
			elif item in tabs and Store.count(data,tabs.find(item))>0:
				level = tabs.find(item)
				refresh_settings()
			elif item in rows:
				move_track(int(item.get_meta("logical")) - scroll_goal)
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			move_track(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
	if not event is InputEventKey or event.echo: return
	var key = event.keycode
	if state == PLAY and key != KEY_ESCAPE:
		play_key(event)
		get_viewport().set_input_as_handled()
		return
	if not event.pressed: return
	match state:
		MENU:
			match key:
				KEY_UP, KEY_DOWN:
					move_track(1 if key==KEY_DOWN else -1)
					return
				KEY_LEFT, KEY_RIGHT:
					for i in LEVELS.size():
						level = posmod(level + (1 if key==KEY_RIGHT else -1), LEVELS.size())
						if Store.count(data,level)>0: break
				KEY_MINUS: speed = maxf(0.6,speed-0.1)
				KEY_EQUAL, KEY_PLUS: speed = minf(5.0,speed+0.1)
				KEY_ENTER:
					start()
					return
				_: return
			refresh_settings()
		PLAY:
			if key == KEY_ESCAPE: pause_game()
		PAUSE:
			match key:
				KEY_ESCAPE: resume_game()
				KEY_R: start()
				KEY_Q: menu()
		RESULT:
			if key == KEY_ESCAPE: menu()



