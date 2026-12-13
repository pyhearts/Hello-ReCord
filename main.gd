extends Control

const NOTE = preload("res://ui/note.tscn")
const FX_NOTE = preload("res://ui/fx_note.tscn")
const SPARK = preload("res://ui/spark.tscn")

const SONGS = ["meadow", "cedar", "orbit"]
const GENRES = ["CHILL HOUSE", "ELECTRO POP", "FUTURE BASS"]
const TINTS = [Color("618651"), Color("b7663d"), Color("6658ad")]
const LEVELS = ["NORMAL", "HARD", "MAXIMUM", "SC + FX"]
const KEYS = [KEY_S, KEY_D, KEY_L, KEY_SEMICOLON, KEY_SPACE, KEY_ALT]
const GRADES = ["PERFECT+", "PERFECT", "GREAT", "GOOD", "MISS"]
const PAPER = Color("f0ead2")
const LIME = Color("d0fa72")
const LIGHT = Color("dde5b6")
const INK = Color("14201f")
const PANEL = Color("20302f")
const GRAY = Color("a7b4ae")
const WHITE = Color("f7f8ec")
enum { MENU, PLAY, PAUSE, RESULT }
var state = MENU
var track := 0
var level := 3
var speed := 1.0
var data: Dictionary
var config := ConfigFile.new()
var notes: Array = []
var active: Array = []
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
var hover := -1
var tint := Color("618651")
@onready var music: AudioStreamPlayer = $Music
@onready var preview: AudioStreamPlayer = $Preview
@onready var deck = $Menu/Deck
@onready var library = $Menu/Library
@onready var chart_info = $Menu/ChartInfo
@onready var deck_x: float = deck.position.x
@onready var list_y: float = library.position.y
@onready var chart_y: float = chart_info.position.y
@onready var tabs = [$Menu/ChartInfo/Tab0, $Menu/ChartInfo/Tab1, $Menu/ChartInfo/Tab2, $Menu/ChartInfo/Tab3]
@onready var tab_y: float = tabs[0].position.y
@onready var board = $Game/Highway
@onready var stage: ShaderMaterial = $Background.material

func _ready():
	Input.use_accumulated_input = false
	config.load("user://records.cfg")
	menu()

func record_key():
	return SONGS[track] + str(level)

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
	hover = -1
	select_track()
	show_screen($Menu)

func select_track():
	var path = "res://songs/" + SONGS[track] + "/"
	data = JSON.parse_string(FileAccess.get_file_as_string(path+"chart.json"))
	music.stream = load(path+"song.ogg")
	deck.get_node("Cover").texture = load(path+"cover.svg")
	deck.get_node("Song").text = data.title
	deck.get_node("CoverTitle").text = data.title.to_upper()
	deck.get_node("Catalog").text = "HRC    /    00%d" % (track+1)
	deck.get_node("Metadata").text = "%s      /      %d BPM      /      %s" % [GENRES[track],data.bpm,duration(music.stream.get_length())]
	library.get_node("Count").text = "0%d    /    03" % (track+1)
	if selection: selection.kill()
	selection = motion()
	selection.tween_property(deck,"position:x",deck_x,0.33).from(deck_x-20)
	selection.tween_property(deck,"modulate:a",1.0,0.25).from(0.35)
	selection.tween_method(update_tint,tint,TINTS[track],0.43)
	for i in SONGS.size():
		var row = library.get_node("Row"+str(i))
		var chosen = i == track
		selection.tween_property(row,"position:x",-24.0 if chosen else 0.0,0.24)
		selection.tween_property(row.get_node("Plate"),"color",LIME if chosen else PANEL,0.19)
		for field in ["Song","Number","BPM","Tempo","Tag"]:
			var color = WHITE if field in ["Song","Tempo"] else GRAY
			row.get_node(field).add_theme_color_override("font_color",INK if chosen else color)
		for j in 4:
			row.get_node("Beat"+str(j)).visible = chosen
	refresh_settings()
	if preview_fade: preview_fade.kill()
	preview_fade = motion()
	preview_fade.tween_property(preview,"volume_db",-50.0,0.13)
	preview_delay = 0.17

func update_tint(color):
	tint = color
	stage.set_shader_parameter("tint",tint)

func refresh_settings():
	if difficulty: difficulty.kill()
	difficulty = motion()
	$Menu/Speed.text = "%.1f×" % speed
	chart_info.get_node("Best").text = number(config.get_value("scores",record_key(),0))
	var pattern: String = data.charts[level].replace(" ","").replace("-","")
	chart_info.get_node("Notes").text = "%d NOTES" % pattern.length()
	$Menu/FxTag.visible = level == 3
	$Menu/Fx.visible = level == 3
	for i in 4:
		var tab = tabs[i]
		tab.get_node("Name").add_theme_color_override("font_color",INK if i==level else WHITE)
		difficulty.tween_property(tab.get_node("Plate"),"color",LIME if i==level else PANEL,0.15)
	$Menu/Controls.text = "S   D   L   ;      /      SPACE    ALT (K)" if level==3 else "S   D   L   ;"

func menu_frame(delta):
	var blend = 1.0-exp(-16.0*delta)
	deck.get_node("Record").rotation += delta*0.7
	if preview_delay > 0:
		preview_delay -= delta
		if preview_delay <= 0:
			preview.stream = music.stream
			preview.play(32.0*60.0/data.bpm)
			preview.volume_db = -44
			preview_fade = motion()
			preview_fade.tween_property(preview,"volume_db",-16.0,0.46)
	if preview_delay <= 0 and (not preview.playing or preview.get_playback_position()>64.0*60.0/data.bpm-0.4):
		preview_delay = 0.4
		preview_fade = motion()
		preview_fade.tween_property(preview,"volume_db",-48.0,0.38)
	pulse += delta*data.bpm/60.0*TAU
	for i in 3:
		var row = library.get_node("Row"+str(i))
		row.modulate = row.modulate.lerp(Color(1.28,1.28,1.28) if hover==i and i!=track else Color.WHITE,blend)
		if i == track:
			for j in 4:
				row.get_node("Beat"+str(j)).scale.y = 0.65+0.4*sin(pulse+j*1.75)
	for i in 4:
		var tab = tabs[i]
		var lift = 5.0 if i == level or hover == i+3 else 0.0
		tab.position.y = lerpf(tab.position.y,tab_y-lift,blend)
	$Menu/Start.position.x = lerpf($Menu/Start.position.x,943 if hover==7 else 961,blend)
	$Menu/Start/Arrow.position.x = 269+4*sin(pulse*0.5)

func start():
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
	$Game/Left/BPM.text = "%d BPM     /     %.1f×" % [data.bpm,speed]
	for child in board.get_node("Notes").get_children():
		child.queue_free()
	notes.clear()
	active.clear()
	var pattern: String = data.charts[level].replace(" ","")
	for i in pattern.length():
		var lane = "0123AB".find(pattern[i])
		if lane >= 0:
			notes.append({"time": i*30.0/data.bpm, "lane":lane})
	cursor = 0
	points = 0
	combo = 0
	peak = 0
	clock = 0
	display_score = 0
	counts.fill(0)
	reset_keys()
	if feedback: feedback.kill()
	board.get_node("Feedback").modulate.a = 0
	update_score()
	latency = AudioServer.get_output_latency()
	music.stream_paused = false
	music.play()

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
	bar.position.x = 4 + (256*(lane-4) if fx else 128*lane)
	if lane == 5:
		bar.get_node("Label").text = "▶    ALT    ▶"
	elif lane in [1,2]:
		bar.color = Color("a3ccbc")
	board.get_node("Notes").add_child(bar)
	note.bar = bar
	active.append(note)

func burst(lane):
	var origin = Vector2(68+128*lane if lane<4 else 132+256*(lane-4),586)
	for i in 8:
		var spark := SPARK.instantiate() as ColorRect
		if lane >= 4: spark.color = LIME
		spark.scale.y = randf_range(0.6,1.5)
		spark.position = origin+Vector2(randf_range(-47,47),0)
		spark.rotation = randf_range(-0.5,0.5)
		board.add_child(spark)
		var tween = spark.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark,"position",spark.position+Vector2(randf_range(-38,38),randf_range(-106,-25)),0.28)
		tween.tween_property(spark,"modulate:a",0.0,0.28)
		tween.chain().tween_callback(spark.queue_free)

func judge(note, grade):
	active.erase(note)
	note.bar.queue_free()
	counts[grade] += 1
	points += [100,95,70,40,0][grade]
	combo = combo+1 if grade < 4 else 0
	peak = maxi(peak,combo)
	var popup = board.get_node("Feedback")
	popup.get_node("Combo").text = str(combo) if combo > 1 else ""
	popup.get_node("Judge").text = GRADES[grade]
	popup.get_node("Judge").add_theme_color_override("font_color",[LIME,WHITE,LIGHT,Color("e9b58a"),Color("ff9383")][grade])
	if feedback: feedback.kill()
	feedback = motion()
	popup.modulate.a = 1
	feedback.tween_property(popup,"scale",Vector2.ONE,0.14).from(Vector2.ONE*1.14)
	feedback.tween_property(popup,"modulate:a",0.0,0.18).set_delay(0.31)
	if grade < 4: burst(note.lane)
	update_score()

func song_time():
	return maxf(clock,music.get_playback_position()+AudioServer.get_time_since_last_mix()-latency)

func hit(lane):
	var now = song_time()
	for note in active.duplicate():
		if note.lane != lane:
			continue
		var diff = now-note.time
		if diff > 0.15:
			judge(note,4)
			continue
		var error = absf(diff)
		if error <= 0.15:
			judge(note,0 if error <= 0.028 else 1 if error <= 0.055 else 2 if error <= 0.095 else 3)
		break

func _process(delta):
	if state == MENU:
		menu_frame(delta)
		return
	if state != PLAY: return
	clock = song_time()
	var length = music.stream.get_length()
	$Game/Right/Progress.size.x = 265*clampf(clock/length,0,1)
	$Game/Right/Time.text = duration(clock)+"   /   "+duration(length)
	display_score = lerpf(display_score,score(),1.0-exp(-31*delta))
	$Game/Right/Score.text = number(roundi(display_score))
	update_keys(delta)
	while cursor < notes.size() and notes[cursor].time-clock <= 1.55/speed:
		spawn(notes[cursor])
		cursor += 1
	for note in active.duplicate():
		var diff = note.time-clock
		note.bar.position.y = 590-note.bar.size.y-maxf(0,diff)*408*speed
		if diff < -0.15:
			judge(note,4)
	if not music.playing:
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
		board.get_node("Key"+str(i)).position.y = 605 if i<4 else 661
		for lane in 4:
			if lane == i or i == 4+(lane>>1):
				board.get_node("Beam"+str(lane)).modulate.a = 1.0
		hit(i)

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
		var key = board.get_node("Key"+str(i))
		var base = key.get_node("Base")
		var idle = Color("26302f") if i<4 else Color("344734")
		base.color = base.color.lerp(Color("667948") if held[i] else idle,blend)
		key.position.y = lerpf(key.position.y,(600 if i<4 else 656)+(4 if held[i] else 0),blend)
		if i<4:
			var beam = board.get_node("Beam"+str(i))
			beam.modulate.a = lerpf(beam.modulate.a,0.7 if held[i] or held[4+(i>>1)] else 0.0,blend*0.55)

func item_at(pos):
	for i in 3:
		if library.get_node("Row"+str(i)).get_global_rect().has_point(pos): return i
	for i in 4:
		if tabs[i].get_global_rect().has_point(pos): return i+3
	if $Menu/Start.get_global_rect().has_point(pos): return 7
	if deck.get_node("Cover").get_global_rect().has_point(pos): return 8
	return -1

func _input(event):
	if state == MENU and event is InputEventMouseMotion:
		hover = item_at(event.position)
	if state == MENU and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var item = item_at(event.position)
			if item == 7: start()
			elif item == 8 or item in [0,1,2]:
				track = (track+1)%3 if item==8 else item
				select_track()
			elif item in [3,4,5,6]:
				level = item-3
				refresh_settings()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			track = (track+(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else 2))%3
			select_track()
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
				KEY_LEFT, KEY_RIGHT:
					track = (track+(1 if key==KEY_RIGHT else 2))%3
					select_track()
					return
				KEY_UP: level = (level+1)%4
				KEY_DOWN: level = (level+3)%4
				KEY_MINUS: speed = maxf(0.6,speed-0.1)
				KEY_EQUAL, KEY_PLUS: speed = minf(2.5,speed+0.1)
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



