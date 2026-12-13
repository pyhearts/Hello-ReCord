extends Control

signal edited(tick: int, lane: int, erase: bool)
signal seek_tick(tick: int)

const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
@onready var wave: ShaderMaterial = $Window/Waveform.material
const BAR = Store.TICKS_PER_BAR
const QUARTER = BAR / 4
const ROW = preload("res://ui/beat_row.tscn")
const NOTE = preload("res://ui/note.tscn")
const COLORS = [Color("f0ead2"), Color("a3ccbc"), Color("a3ccbc"), Color("f0ead2"), Color("d0fa72"), Color("d0fa72")]

@onready var lanes := [$Lane0, $Lane1, $Lane2, $Lane3, $Lane4, $Lane5]
@onready var baseline: float = $Window/Playhead.position.y + 1
var notes: Dictionary
var fx := false
var stride := BAR / 8
var scale_y := 1.5
var origin := 0.0
var seconds_per_tick := 0.0
var offset := 0.0
var limit := 0
var last_tick := 0

func _ready():
	mouse_exited.connect($Window/Ghost.hide)

func set_waveform(data: Dictionary):
	$Window/Waveform.hide()
	wave.set_shader_parameter("envelope", null)
	if data.is_empty() or data.peaks.is_empty(): return
	var peaks: PackedFloat32Array = data.peaks
	var rms: PackedFloat32Array = data.rms
	var width := 1024
	var height := ceili(peaks.size() / float(width))
	var bytes := PackedByteArray()
	bytes.resize(width * height * 2)
	var gain := 1.0 / maxf(0.01, data.peak)
	for i in peaks.size():
		bytes[2*i] = roundi(255 * peaks[i] * gain)
		bytes[2*i+1] = roundi(255 * rms[i] * gain)
	var image := Image.create_from_data(width, height, false, Image.FORMAT_RG8, bytes)
	wave.set_shader_parameter("envelope", ImageTexture.create_from_image(image))
	wave.set_shader_parameter("bin_count", peaks.size())
	wave.set_shader_parameter("height_px", $Window/Waveform.size.y)
	$Window/Waveform.show()

func configure(pattern: Dictionary, sc: bool, division: int, seconds: float, start: float, length: float):
	notes = pattern
	fx = sc
	stride = BAR / division
	# Keep dense grids clickable, zooming about the playhead.
	scale_y = maxf(1.5, 22.0 / stride)
	seconds_per_tick = seconds
	offset = start
	limit = maxi(0, ceili((length - offset) / seconds_per_tick - 0.000001))
	last_tick = limit - 1
	for tick in notes:
		last_tick = maxi(last_tick, tick)
	for i in [4, 5]:
		for prefix in ["Lane", "Stripe", "Key", "Head"]:
			get_node(prefix + str(i)).modulate.a = 1.0 if sc else 0.36

func _y(tick: int) -> float:
	return origin - tick * scale_y

func _tick(y: float) -> int:
	return roundi((origin - y) / (scale_y * stride)) * stride

func _pooled(parent: Control, scene: PackedScene, index: int) -> Control:
	if index == parent.get_child_count():
		parent.add_child(scene.instantiate())
	var item := parent.get_child(index) as Control
	item.show()
	return item

func _has_note(tick: int, lane: int) -> bool:
	return notes.has(tick) and lane in notes[tick]

func _bar_position(bar: Control, tick: int, lane: int):
	var track: Control = lanes[lane]
	# Separate tightly spaced notes when viewing them on a coarser grid.
	var height := 16.0
	for gap in range(1, ceili(17.0 / scale_y)):
		if _has_note(tick - gap, lane) or _has_note(tick + gap, lane):
			height = maxf(1.0, gap * scale_y - 1.0)
			break
	bar.position = Vector2(track.position.x + 2, _y(tick) - height / 2.0)
	bar.size = Vector2(track.size.x - 4, 16)
	bar.scale.y = height / 16.0
	bar.color = COLORS[lane] if tick < limit else Color("ff857c")

func display(cursor: float):
	origin = baseline + cursor * scale_y
	$Window/Playhead.visible = limit > 0 and cursor < limit
	if $Window/Waveform.visible:
		var bins_per_pixel := Analysis.BINS_PER_SECOND * seconds_per_tick / scale_y
		wave.set_shader_parameter("bins_per_pixel", bins_per_pixel)
		wave.set_shader_parameter("top_bin", offset * Analysis.BINS_PER_SECOND + origin * bins_per_pixel)
	var first := maxi(0, floori((origin - $Window.size.y - 12) / scale_y))
	var end := mini(last_tick + 1, ceili((origin + 12) / scale_y))
	var rows := 0
	var bars := 0
	# Only visit ticks in the clipped viewport, regardless of song length.
	for tick in range(first, end):
		if tick % stride == 0:
			var row := _pooled($Window/Grid, ROW, rows)
			rows += 1
			row.position.y = _y(tick)
			var measure := tick % BAR == 0
			var beat := tick % QUARTER == 0
			var line := row.get_node("Line") as ColorRect
			line.color = Color("81977f") if measure else Color("4a6160") if beat else Color("2d3d3d")
			line.size.y = 2 if measure else 1
			var label := row.get_node("Beat") as Label
			label.visible = beat
			if beat:
				label.text = "%03d" % (tick / BAR + 1) if measure else str(tick % BAR / QUARTER + 1)
				label.modulate = Color.WHITE if measure else Color(0.58, 0.65, 0.65)
			var stamp := row.get_node("Time") as Label
			stamp.visible = measure
			if measure:
				var s := floori(offset + tick * seconds_per_tick)
				stamp.text = "%d:%02d" % [s / 60, s % 60]
		if notes.has(tick):
			for lane in notes[tick]:
				var bar := _pooled($Window/Bars, NOTE, bars)
				bars += 1
				_bar_position(bar, tick, lane)
	for i in range(rows, $Window/Grid.get_child_count()): $Window/Grid.get_child(i).hide()
	for i in range(bars, $Window/Bars.get_child_count()): $Window/Bars.get_child(i).hide()
	_hover(get_local_mouse_position())

func _lane(pos: Vector2) -> int:
	for i in (6 if fx else 4):
		var rect: Rect2 = lanes[i].get_rect().grow_individual(1, 0, 1, 0)
		if rect.has_point(pos): return i
	return -1

# A click beside an off-grid note can add another lane at that exact time.
func _pick(pos: Vector2, lane: int, erase_only := false) -> int:
	var center := (origin - pos.y) / scale_y
	var picked := _tick(pos.y)
	var distance := 8.01 if erase_only else minf(8.01, absf(_y(picked) - pos.y))
	for tick in range(maxi(0, ceili(center - 8 / scale_y)), floori(center + 8 / scale_y) + 1):
		var d := absf(_y(tick) - pos.y)
		if d < distance and (_has_note(tick, lane) or (not erase_only and d <= 4 and notes.has(tick))):
			distance = d
			picked = tick
	return picked

func _hover(pos: Vector2):
	var lane := _lane(pos)
	$Window/Ghost.hide()
	if lane < 0: return
	var tick := _pick(pos, lane)
	if tick >= 0 and tick < limit and not _has_note(tick, lane):
		_bar_position($Window/Ghost, tick, lane)
		$Window/Ghost.show()

func _gui_input(event):
	if event is InputEventMouseMotion:
		_hover(event.position)
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]: return
	var pos: Vector2 = event.position
	if not $Window.get_rect().has_point(pos): return
	if pos.x < $Track.position.x or pos.x >= $Track.get_rect().end.x:
		if event.button_index == MOUSE_BUTTON_LEFT:
			seek_tick.emit(clampi(_tick(pos.y), 0, maxi(0, last_tick)))
		return
	var lane := _lane(pos)
	if lane < 0: return
	var tick := _pick(pos, lane, event.button_index == MOUSE_BUTTON_RIGHT)
	if tick < 0: return
	var erase := _has_note(tick, lane)
	if event.button_index == MOUSE_BUTTON_RIGHT and not erase: return
	if tick < limit or erase:
		edited.emit(tick, lane, erase)
