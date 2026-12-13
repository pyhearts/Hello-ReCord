extends Control

signal closed(id: String, level: int)

const Store = preload("res://song_store.gd")
const PAGE = 16
const ACCENT = Color("d0fa72")
const IDLE = Color("263738")
var catalog: Array
var entry: Dictionary
var chart: Dictionary
var selected: int
var level: int
var page: int
var dirty := false
var loading := false
var undo_stack: Array = []
var redo_stack: Array = []
var pending: Callable
var picking_audio := false
var tip := ""
var play_time := 0.0
var original_id := ""
var original_level := 0
@onready var player: AudioStreamPlayer = $AudioPlayer

func _ready():
	$Back.pressed.connect(request_close)
	$NewSong.pressed.connect(func(): _guard(_new_song))
	$SongPicker.item_selected.connect(func(i):
		$SongPicker.select(selected)
		_guard(_load_song.bind(i)))
	$Save.pressed.connect(save)
	$Play.pressed.connect(toggle_play)
	$Undo.pressed.connect(undo)
	$Redo.pressed.connect(redo)
	$Prev.pressed.connect(move_page.bind(-1))
	$Next.pressed.connect(move_page.bind(1))
	$Audio.pressed.connect(_choose.bind(true))
	$Cover.pressed.connect(_choose.bind(false))
	$OpenFile.file_selected.connect(import_file)
	$Seek.value_changed.connect(seek)
	$Discard.confirmed.connect(func(): pending.call())
	for input in [$SongTitle,$Genre,$Bpm,$Offset]:
		input.text_changed.connect(_changed)
		input.text_submitted.connect(func(_text): get_viewport().gui_release_focus())
	for i in 4:
		get_node("Level"+str(i)).pressed.connect(set_level.bind(i))
	for r in PAGE:
		var row = $Rows.get_child(r)
		row.get_node("Beat").pressed.connect(_seek_row.bind(r))
		for lane in 6:
			var button = row.get_node("Lane"+str(lane))
			button.pressed.connect(edit_cell.bind(r,lane,false))
			button.gui_input.connect(_right_click.bind(r,lane))
			button.mouse_entered.connect(_hover.bind(button,true))
			button.mouse_exited.connect(_hover.bind(button,false))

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
	if not dirty:
		action.call()
	else:
		pending = action
		$Discard.popup_centered()

func request_close():
	_guard(_close)

func _close():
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
	player.stop()
	play_time = 0.0
	page = 0
	$SongPicker.clear()
	for song in catalog: $SongPicker.add_item(song.chart.title)
	if selected < 0: $SongPicker.add_item("New song")
	$SongPicker.select(selected if selected >= 0 else catalog.size())
	$Audio.disabled = selected >= 0
	$Cover.disabled = selected >= 0
	$SongTitle.text = chart.title
	$Bpm.text = String.num(chart.bpm, 4)
	$Offset.text = str(int(chart.get("offset_ms",0)))
	$Genre.text = chart.get("genre","CUSTOM")
	undo_stack.clear()
	redo_stack.clear()
	dirty = false
	tip = ""
	loading = false
	_sync_audio()
	_refresh()

func _sync_audio():
	$Filename.text = entry.audio.get_file() if player.stream else "Choose OGG, MP3 or WAV"
	$Seek.max_value = _length()
	$Seek.set_value_no_signal(0.0)
	$Play.disabled = not player.stream
	$Seek.editable = player.stream != null

func _choose(audio: bool):
	picking_audio = audio
	player.stop()
	$OpenFile.filters = PackedStringArray(["*.ogg,*.mp3,*.wav ; Audio"]) if audio else PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Cover"])
	$OpenFile.title = "Choose audio" if audio else "Choose cover"
	$OpenFile.popup_centered_ratio(0.75)

func import_file(path: String):
	if selected >= 0: return
	if picking_audio:
		if path.get_extension().to_lower() not in Store.AUDIO: return fail("Choose an OGG, MP3 or WAV file.")
		var stream = Store.load_audio(path)
		if not stream: return fail("Cannot decode the selected audio.")
		if $SongTitle.text.strip_edges().is_empty() or $SongTitle.text == entry.audio.get_file().get_basename():
			$SongTitle.text = path.get_file().get_basename().left(64)
		entry.audio = path
		player.stream = stream
		play_time = 0
		page = 0
		_sync_audio()
	else:
		if path.get_extension().to_lower() not in ["png","jpg","jpeg","webp"]: return fail("Choose PNG, JPG or WebP.")
		var texture = Store.image(path)
		if not texture: return fail("Cannot open this cover.")
		entry.cover = path
		$Artwork.texture = texture
	_changed("")

func _changed(_value):
	if loading: return
	dirty = true
	tip = ""
	_refresh()

func _length() -> float:
	return player.stream.get_length() if player.stream else 0.0

func _step() -> float:
	return 30.0 / clampf($Bpm.text.to_float(),1.0,999.0)

func _offset() -> float:
	return maxf(0.0,$Offset.text.to_float()/1000.0)

func _steps() -> int:
	return maxi(0, ceili((_length()-_offset())/_step()))

func _page_count() -> int:
	var end = maxi(_steps(),Store.pattern(chart,level).rstrip("-").length())
	return maxi(1, ceili(float(end)/PAGE))

func set_level(index: int):
	level = index
	tip = ""
	_refresh()

func move_page(by: int):
	page = clampi(page+by,0,_page_count()-1)
	seek(minf(_length(),_offset()+page*PAGE*_step()),false)
	_refresh()

func _seek_row(r):
	seek(_offset()+(page*PAGE+r)*_step())

func _right_click(event,r,lane):
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		edit_cell(r,lane,true)

func _hover(button, inside):
	button.modulate = Color(1.55,1.55,1.55) if inside and not button.disabled else Color.WHITE

func edit_cell(r: int, lane: int, erase: bool):
	if lane >= 4 and level != 3: return
	var i := page*PAGE + r
	var before := Store.pattern(chart,level)
	var after := before.rpad(i+1,"-")
	if erase or after[i] == Store.SYMBOLS[lane]:
		if after[i] == "-": return
		after[i] = "-"
	elif i < _steps():
		after[i] = Store.SYMBOLS[lane]
	else:
		return
	undo_stack.append([level,page,chart.charts[level],after])
	if undo_stack.size() > 160: undo_stack.pop_front()
	redo_stack.clear()
	chart.charts[level] = after
	_changed("")

func undo():
	if undo_stack.is_empty(): return
	var op = undo_stack.pop_back()
	redo_stack.append(op)
	_restore(op,2)

func redo():
	if redo_stack.is_empty(): return
	var op = redo_stack.pop_back()
	undo_stack.append(op)
	_restore(op,3)

func _restore(op, index):
	player.stop()
	level = op[0]
	page = op[1]
	chart.charts[level] = op[index]
	_changed("")

func _refresh():
	var pages := _page_count()
	page = clampi(page,0,pages-1)
	$Prev.disabled = page == 0
	$Next.disabled = page == pages-1
	$Page.text = "%02d   /   %02d" % [page+1,pages]
	$Undo.disabled = undo_stack.is_empty()
	$Redo.disabled = redo_stack.is_empty()
	$Save.text = ("*  " if dirty else "")+"Save    Ctrl+S"
	$Total.text = "%d NOTES    /    1⁄8    /    %s" % [Store.count(chart,level),"4B + FX" if level == 3 else "4B"]
	for i in 4:
		get_node("Level"+str(i)).add_theme_color_override("font_color",ACCENT if i==level else Color("bac8be"))
	$Hint.text = tip if tip else "Click to toggle   /   Right-click to erase   /   Click beat to seek   /   Wheel to turn page   /   FX on SC"
	var line := Store.pattern(chart,level)
	var limit := _steps()
	for r in PAGE:
		var tick := page*PAGE + r
		var row = $Rows.get_child(r)
		var beat = row.get_node("Beat")
		beat.text = "%02d . %d%s" % [1+floori(tick/8.0),1+floori(r/2.0)%4," +" if r%2 else ""]
		beat.disabled = tick >= limit
		beat.add_theme_color_override("font_color",ACCENT if r%8==0 else Color("96ada9") if r%2==0 else Color("667c7b"))
		var symbol := line[tick] if tick < line.length() else "-"
		for lane in 6:
			var button = row.get_node("Lane"+str(lane))
			var active := symbol == Store.SYMBOLS[lane]
			button.disabled = (tick>=limit and not active) or (lane>=4 and level!=3)
			var base := Color("354947") if r%8==0 else IDLE if r%2==0 else Color("202e2f")
			if button.disabled: base = Color("132022")
			if active:
				base = ACCENT if lane>=4 else Color("f0ead2") if lane in [0,3] else Color("a3ccbc")
				if tick>=limit: base = Color("ff857c")
			button.get_node("Cell").color = base

func toggle_play():
	if not player.stream: return
	if player.playing:
		play_time = player.get_playback_position()
		player.stop()
	else:
		if play_time >= _length()-0.01: play_time = 0
		player.play(play_time)

func seek(seconds: float, follow := true):
	play_time = clampf(seconds,0,_length())
	if player.playing:
		if play_time >= _length(): player.stop()
		else: player.play(play_time)
	if follow: _follow()

func _follow():
	var next := clampi(floori((play_time-_offset())/(_step()*PAGE)),0,_page_count()-1)
	if next != page:
		page = next
		_refresh()

func _clock(seconds: float):
	return "%d:%02d" % [int(seconds/60),int(seconds)%60]

func _process(_delta):
	if not visible: return
	if player.playing:
		play_time = player.get_playback_position()
		_follow()
	$Play.text = "Pause   Space" if player.playing else "Play   Space"
	$Time.text = _clock(play_time)+"  /  "+_clock(_length())
	$Seek.set_value_no_signal(play_time)
	var row := (play_time-_offset())/_step()-page*PAGE
	$Playhead.visible = player.stream != null and row>=0 and row<PAGE
	$Playhead.position.y = $Rows.position.y + row * ($Rows.size.y/PAGE)

func fail(message: String):
	$Error.dialog_text = message
	$Error.popup_centered()

func save():
	if not player.stream: return fail("Choose an audio file first.")
	if $SongTitle.text.strip_edges().is_empty(): return fail("Enter a song title.")
	if not $Bpm.text.is_valid_float() or not ($Bpm.text.to_float()>=1 and $Bpm.text.to_float()<=999):
		return fail("BPM must be between 1 and 999.")
	if not $Offset.text.is_valid_int() or $Offset.text.to_int()<0 or _offset()>=_length():
		return fail("Enter an offset in milliseconds within the audio duration.")
	var output := chart.duplicate(true)
	output.title = $SongTitle.text.strip_edges()
	output.genre = $Genre.text.strip_edges()
	output.bpm = $Bpm.text.to_float()
	output.offset_ms = $Offset.text.to_int()
	for i in 4:
		var line := Store.pattern(chart,i)
		if line.rstrip("-").length()>_steps():
			set_level(i)
			return fail("Some notes fall beyond the audio. Adjust BPM or offset, or remove red notes.")
		if not chart.charts[i].contains(" "):
			var chunks := PackedStringArray()
			for j in range(0,line.length(),8): chunks.append(line.substr(j,8).rpad(8,"-"))
			output.charts[i] = " ".join(chunks)
	var result := Store.save(entry,output)
	if result.has("error"): return fail(result.error)
	catalog = Store.scan()
	for i in catalog.size():
		if catalog[i].id == result.id:
			original_id = result.id
			original_level = level
			var saved_page := page
			var saved_time := play_time
			_load_song(i)
			page = saved_page
			seek(saved_time,false)
			tip = "Saved   /   "+entry.dir+"   /   Esc to return to music list"
			_refresh()
			return
	fail("Saved, but the song could not be reloaded.")

func _input(event):
	if not visible or $OpenFile.visible or $Discard.visible or $Error.visible: return
	var focus = get_viewport().gui_get_focus_owner()
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and focus is LineEdit and not focus.get_global_rect().has_point(event.position):
			focus.release_focus()
		if $Board.get_global_rect().has_point(event.position) and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			move_page(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			get_viewport().set_input_as_handled()
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.ctrl_pressed and event.keycode==KEY_S: save()
	elif event.keycode==KEY_ESCAPE:
		if focus is LineEdit: focus.release_focus()
		else: request_close()
	elif focus is LineEdit: return
	elif event.ctrl_pressed and event.keycode==KEY_Z: undo()
	elif event.ctrl_pressed and event.keycode==KEY_Y: redo()
	elif event.keycode==KEY_SPACE: toggle_play()
	elif event.keycode==KEY_LEFT: move_page(-1)
	elif event.keycode==KEY_RIGHT: move_page(1)
	else: return
	get_viewport().set_input_as_handled()
