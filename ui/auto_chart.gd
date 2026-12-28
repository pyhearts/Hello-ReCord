extends ColorRect

signal test_requested(pattern: Dictionary, tails: Dictionary, start: float)
signal apply_requested(notes: Dictionary)
signal dismissed

const Generator = preload("res://core/chart_generator.gd")
const Tempo = preload("res://core/tempo_map.gd")
const VideoJob = preload("res://core/video_job.gd")
const Store = preload("res://song_store.gd")
const VIEW_DIVISION := 16
const VIEW_STEP := Generator.BAR / VIEW_DIVISION
const NAMES := ["NORMAL","HARD","MAXIMUM","SC"]
@onready var view = $Sheet/Timeline
@onready var graph = $Sheet/Density
var job: Generator
var video_job: VideoJob
var video_mode := false
var video_scroll := []
var audio_path := ""
var source: AudioStream
var features := {}
var plan := {}
var candidate := {}
var pattern := {}
var tails := {}
var tempo: Tempo
var level := 0
var length := 0.0
var cursor := 0.0

func _ready():
	set_process(false)
	$Sheet/Amount.value_changed.connect(_set_percent)
	$Sheet/Long.toggled.connect(_regenerate)
	$Sheet/FX.toggled.connect(_regenerate)
	$Sheet/Cancel.pressed.connect(dismiss)
	$Sheet/Test.pressed.connect(test)
	$Sheet/Apply.pressed.connect(_apply)
	$Sheet/Surface.gui_input.connect(_scroll)
	$Sheet/Video.pressed.connect(func(): $VideoFile.popup_centered())
	$VideoFile.file_selected.connect(_import_video)
	$Sheet/Audio.pressed.connect(_audio_mode)
	graph.jump.connect(_seek)

func open(stream: AudioStream, map: Tempo, difficulty: int, title: String, count: int, path := ""):
	source = stream
	audio_path = path
	tempo = map
	level = difficulty
	length = stream.get_length()
	cursor = 0.0
	$Sheet/Track.text = title
	$Sheet/Chart.text = "%s    /    %d existing notes" % [NAMES[level],count]
	$Sheet/Warning.text = "Apply replaces only the %s chart.\nCtrl + Z restores the previous notes." % NAMES[level]
	$Sheet/Amount.set_value_no_signal([25,50,75,100][level])
	$Sheet/Percent.text = "%d%%" % $Sheet/Amount.value
	$Sheet/Long.set_pressed_no_signal(true)
	$Sheet/FX.set_pressed_no_signal(level==3)
	$Sheet/FX.disabled = level != 3
	show()
	_show_tempo()
	_audio_mode()

func _set_source(video: bool):
	_stop_jobs()
	video_mode = video
	video_scroll = []
	cursor = 0.0
	for control in [$Sheet/DensityLabel,$Sheet/Amount,$Sheet/Percent,$Sheet/Long,$Sheet/FX]:
		control.visible = not video
	$Sheet/Audio.visible = video
	$Sheet/VideoHint.visible = video
	$Sheet/Rhythm.text = "Video   /   4K" if video else "Auto   /   Mixed"

func _audio_mode():
	_set_source(false)
	if not features.is_empty():
		_regenerate()
		return
	_empty("Analyzing rhythm and pitch…")
	job = Generator.new()
	if job.begin(source) != OK:
		job = null
		_empty("Audio decoder unavailable.")
		return
	$Sheet/Progress.value = 0
	$Sheet/Progress.show()
	set_process(true)

func _import_video(path: String):
	_set_source(true)
	_empty("Checking the song against the video audio…")
	video_job = VideoJob.new()
	var error := video_job.start(audio_path,path,tempo,length)
	if not error.is_empty():
		_stop_jobs()
		return _empty(error)
	$Sheet/Progress.value = 0
	$Sheet/Progress.show()
	set_process(true)

func _video_progress():
	var result := video_job.poll()
	if result.is_empty(): return
	if result.has("progress"):
		$Sheet/Progress.value = result.progress
		if result.progress >= 25:
			$Sheet/Empty.text = "Song matched. Reading notes and scroll speed…"
		$Sheet/Status.text = "Video analysis    %d%%" % result.progress
		return
	_stop_jobs()
	_video_result(result)

func _video_result(result: Dictionary):
	_empty("")
	if result.has("error"): return _empty(result.error)
	var rows: Array = result.get("notes",[])
	var scroll: Array = result.get("scroll",[])
	var draft := {"chart_version":2,"title":"Video","bpm":tempo.bpms[0],
		"charts":[rows,[],[],[]],"scroll_changes":[scroll,[],[],[]]}
	if result.get("match",0) < 0.43 or rows.is_empty() or not Store.valid(draft):
		return _empty("Cannot verify this video chart.")
	for row in rows:
		if tempo.seconds(row[2]) >= length: return _empty("Notes extend beyond the current audio.")
		candidate[Vector2i(row[0],row[1])] = int(row[2])
	video_scroll = scroll
	_preview(candidate.size(),"Song matched    /    %d speed changes" % scroll.size())

func _show_tempo():
	$Sheet/Tempo.text = "%s BPM    /    %s ms    /    %d tempo changes" % [
		String.num(tempo.bpms[0],2),String.num(tempo.times[0]*1000,2),tempo.changes_count]

func update_tempo(map: Tempo):
	var changed := tempo.times != map.times or tempo.steps != map.steps or tempo.ticks != map.ticks
	tempo = map
	_show_tempo()
	if video_mode and changed:
		_stop_jobs()
		_empty("Song timing changed. Please select the video again.")
		return
	_regenerate()

func _empty(message: String):
	plan = {}
	candidate = {}
	pattern = {}
	tails = {}
	view.hide()
	graph.hide()
	$Sheet/Surface.color = Color("0d181a")
	$Sheet/Empty.text = message
	$Sheet/Empty.show()
	$Sheet/Status.text = ""
	$Sheet/Stats.text = ""
	$Sheet/Hands.text = ""
	$Sheet/Time.text = ""
	$Sheet/Progress.hide()
	$Sheet/Apply.disabled = true
	$Sheet/Test.disabled = true

func _process(_delta):
	if video_job: return _video_progress()
	if job.thread.is_alive():
		$Sheet/Status.text = "Analyzing audio    %d%%" % job.progress
		$Sheet/Progress.value = job.progress
		return
	set_process(false)
	features = job.thread.wait_to_finish()
	job = null
	$Sheet/Progress.hide()
	if features.is_empty():
		_empty("Could not read this audio.")
	else:
		_regenerate()

func _regenerate(_value = null):
	if video_mode or features.is_empty(): return
	plan = Generator.build(features,tempo,
		$Sheet/Long.button_pressed,level == 3 and $Sheet/FX.button_pressed)
	_set_percent($Sheet/Amount.value)

func adjust_percent(delta: int):
	if video_mode: return
	$Sheet/Amount.value += delta

func _set_percent(value: float):
	$Sheet/Percent.text = "%d%%" % value
	if plan.is_empty(): return
	candidate = Generator.select(plan,int(value))
	if candidate.is_empty():
		_empty("No notes detected. Check the audio, BPM or offset.")
		return
	_preview(plan.notes.size(),"All detected notes" if value == 100 else "Draft ready")

func _preview(total: int, status: String):
	pattern = {}
	tails = {}
	var fx := 0
	var hands := [0,0]
	for key in candidate:
		if not pattern.has(key.x): pattern[key.x] = []
		pattern[key.x].append(key.y)
		if candidate[key] > key.x: tails[key] = candidate[key]
		if key.y >= 4: fx += 1
		else: hands[key.y / 2] += 1
	$Sheet/Hands.text = "1–2    %d         3–4    %d" % hands
	$Sheet/Stats.text = "%d / %d notes    %d LN    %d FX" % [candidate.size(),total,tails.size(),fx]
	$Sheet/Status.text = status
	$Sheet/Empty.hide()
	$Sheet/Surface.color = Color.TRANSPARENT
	$Sheet/Apply.disabled = false
	view.tempo = tempo
	view.configure(pattern,tails,level==3,VIEW_DIVISION,tempo.steps[0],tempo.times[0],length)
	view.show()
	graph.analyze(pattern,tails,tempo,length)
	graph.show()
	_seek(cursor)

func _seek(seconds: float):
	if candidate.is_empty(): return
	cursor = clampf(seconds,0,length)
	graph.head = cursor
	graph.queue_redraw()
	view.display(maxf(0,tempo.tick_at(cursor)))
	view.get_node("Window/Ghost").hide()
	var can_test := tempo.seconds(pattern.keys().back()) >= cursor-0.000001
	$Sheet/Test.disabled = not can_test
	$Sheet/Time.text = "Start   %02d:%05.2f" % [int(cursor/60),fmod(cursor,60)]
	if not can_test: $Sheet/Time.text += "     No notes ahead"

func _scroll(event):
	if candidate.is_empty() or not event is InputEventMouseButton or not event.pressed: return
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		step(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		accept_event()

func step(direction: int):
	if candidate.is_empty(): return
	var tick := maxi(0,roundi(tempo.tick_at(cursor)/VIEW_STEP)*VIEW_STEP) + direction*VIEW_STEP
	_seek(tempo.seconds(tick) if tick >= 0 else 0.0)

func test():
	if not candidate.is_empty() and not $Sheet/Test.disabled:
		test_requested.emit(pattern,tails,cursor)

func _apply():
	if not candidate.is_empty(): apply_requested.emit(candidate)

func _stop_jobs():
	set_process(false)
	if video_job:
		video_job.stop()
		video_job = null
	if job:
		job.stop()
		job = null

func dismiss():
	_stop_jobs()
	source = null
	_empty("")
	hide()
	dismissed.emit()

func reset():
	if visible: dismiss()
	features = {}

func _exit_tree():
	_stop_jobs()
