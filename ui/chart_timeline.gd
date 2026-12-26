extends Control

signal edited(tick: int, lane: int, tail: int)
signal placed(tick: int, lane: int, tail: int, raw: float)
var free_mode := false
var free_drag := false
var raw_anchor := 0.0
signal settle_scroll
signal edit_rejected(message: String)
signal seek_tick(tick: int)
signal seek_onset(seconds: float)
signal move_selection(ticks: int, columns: int)
signal preview_move(ticks: int, columns: int)
const ORDER = [4,0,1,2,3,5]
const SELECTED = Color("52deff")
var selection := {}
var selecting := false
var moving := false
var toggle_note := false
var move_delta := Vector2i.ZERO
var zoom := 1.0
var playhead := 0.0

const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
@onready var wave: ShaderMaterial = $Window/Waveform.material
const MARKER = preload("res://ui/onset_marker.tscn")
const ACCENT := 0.70
var onset_bins := PackedInt32Array()
var strengths := PackedFloat32Array()
var onset_mode := 0
enum WaveView { MIX, MELODY, BASS, DRUMS, SPLIT }
var wave_view := WaveView.SPLIT
var has_layers := false
var onset_parts := PackedByteArray()
var hovered: ColorRect
const BAR = Store.TICKS_PER_BAR
const QUARTER = BAR / 4
const ROW = preload("res://ui/beat_row.tscn")
const HOLD = preload("res://ui/hold_body.tscn")
const NOTE = preload("res://ui/note.tscn")
const COLORS = [Color("f0ead2"), Color("a3ccbc"), Color("a3ccbc"), Color("f0ead2"), Color("d0fa72"), Color("d0fa72")]

@onready var lanes := [$Lane0, $Lane1, $Lane2, $Lane3, $Lane4, $Lane5]
@onready var rounded_material: Material = $Window/Ghost.material
@onready var baseline: float = $Window/Playhead.position.y + 1
@onready var edit_baseline := baseline
var recording := false
var notes: Dictionary
var tails: Dictionary
var shifts := {}
var heads := [[], [], [], [], [], []]
var drag_lane := -1
var anchor_tick := -1
var press_pos := Vector2.ZERO
var press_grid := 0
var press_origin := 0.0
var drag_scrolled := false
var resizing_body: Control
var fx := false
var stride := BAR / 8
var scale_y := 1.5
var origin := 0.0
var tempo
var seconds_per_tick := 0.0
var offset := 0.0
var limit := 0
var last_tick := 0

func _ready():
	mouse_exited.connect(func():
		$Window/Ghost.hide()
		_highlight(null))

func set_wave_style(opacity: float, mode: int, view: int):
	wave_view = view
	wave.set_shader_parameter("view",wave_view if has_layers else WaveView.MIX)
	$Window/Waveform.modulate.a = opacity*(0.28 if $Window/PitchRoll.visible else 1.0)
	$Window/Onsets.modulate.a = sqrt(opacity)
	onset_mode = mode
	wave.set_shader_parameter("emphasis",mode != 2)
	wave.set_shader_parameter("threshold",ACCENT if mode == 1 else 0.0)
	if $Window/Waveform.visible: display(playhead)

func set_waveform(data: Dictionary):
	$Window/PitchRoll.pitches = data.get("pitches",PackedVector2Array())
	$Window/PitchRoll.queue_redraw()
	$Window/Waveform.hide()
	$Window/Onsets.hide()
	_highlight(null)
	var attacks: Dictionary = data.get("attacks",{})
	onset_bins = attacks.get("bins",PackedInt32Array())
	strengths = attacks.get("strengths",PackedFloat32Array())
	wave.set_shader_parameter("envelope", null)
	wave.set_shader_parameter("layers",null)
	has_layers = false
	onset_parts.clear()
	if data.is_empty() or data.peaks.is_empty(): return
	var peaks: PackedFloat32Array = data.peaks
	var rms: PackedFloat32Array = data.rms
	var width := 1024
	var height := ceili(peaks.size() / float(width))
	var bytes := PackedByteArray()
	bytes.resize(width * height * 4)
	var gain := 1.0 / maxf(0.01, data.peak)
	# Centered 320 ms reference keeps headroom for peaks even during a
	# compressed chorus. Retain original peak and RMS for the plain view.
	var total := 0.0
	var left := 0
	var right := 0
	for i in peaks.size():
		while right < mini(i+41,peaks.size()):
			total += rms[right]
			right += 1
		if left < i-40:
			total -= rms[left]
			left += 1
		var reference := maxf(0.02, maxf(0.10*data.peak,total/(right-left)))
		bytes[4*i] = roundi(255 * peaks[i] * gain)
		bytes[4*i+1] = roundi(255 * rms[i] * gain)
		bytes[4*i+2] = roundi(255 * clampf(0.5*rms[i]/reference,0.0,1.0))
	for j in onset_bins.size():
		var at := onset_bins[j]
		for i in range(at,mini(at+10,peaks.size())):
			bytes[4*i+3] = roundi(255 * strengths[j] * (1.0-(i-at)*0.1))
	var image := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, bytes)
	wave.set_shader_parameter("envelope", ImageTexture.create_from_image(image))
	wave.set_shader_parameter("bin_count", peaks.size())
	wave.set_shader_parameter("height_px", $Window/Waveform.size.y)
	var instruments: PackedVector3Array = data.get("layers",PackedVector3Array())
	has_layers = instruments.size() == peaks.size()
	if has_layers: _upload_layers(instruments,width,height)
	wave.set_shader_parameter("view",wave_view if has_layers else WaveView.MIX)
	$Window/Waveform.show()

func _upload_layers(levels: PackedVector3Array, width: int, height: int):
	var bytes := PackedByteArray()
	bytes.resize(width*height*4)
	# Use a robust ceiling per instrument, but don't amplify faint bleed
	# to full scale when the source is almost absent.
	var ceiling := Vector3.ZERO
	var values := PackedFloat32Array()
	values.resize(levels.size())
	for part in 3:
		for i in levels.size(): values[i] = levels[i][part]
		values.sort()
		ceiling[part] = maxf(values[floori(0.99*values.size())],values[-1]*0.45)
	var floor_level := maxf(0.001,ceiling[ceiling.max_axis_index()]*0.3)
	ceiling = ceiling.max(Vector3.ONE*floor_level)
	for i in levels.size():
		var scaled := (levels[i]/ceiling).clamp(Vector3.ZERO,Vector3.ONE)
		for part in 3: bytes[i*4+part] = roundi(scaled[part]*255)
	# In solo views, keep only markers with a rise in the selected part.
	# The actual timestamps still come from the original audio.
	for j in onset_bins.size():
		var at := onset_bins[j]
		var before := Vector3.ZERO
		var after := Vector3.ZERO
		for i in range(maxi(0,at-9),maxi(0,at-3)): before += levels[i]/6.0
		for i in range(maxi(0,at-1),mini(at+6,levels.size())): after = after.max(levels[i])
		var mask := 0
		for part in 3:
			if after[part]-before[part] > maxf(0.10*ceiling[part],before[part]*0.25):
				mask |= 1 << (part+1)
		onset_parts.append(mask)
		# Alpha carries the part mask and the strong-accent flag. Brighten
		# only the parts which actually attack together, for 12 ms.
		for i in range(at,mini(at+3,levels.size())):
			bytes[4*i+3] = mask | int(strengths[j]>=ACCENT)
	var image := Image.create_from_data(width,height,false,Image.FORMAT_RGBA8,bytes)
	wave.set_shader_parameter("layers",ImageTexture.create_from_image(image))

func _display_onsets():
	var group := $Window/Onsets
	_highlight(null)
	group.visible = onset_mode != 2 and group.modulate.a > 0 and not onset_bins.is_empty()
	if not group.visible: return
	var bottom: float = tempo.seconds((origin-$Window.size.y)/scale_y)
	var first := onset_bins.bsearch(ceili(bottom*Analysis.BINS_PER_SECOND))
	var count := 0
	for i in range(first,onset_bins.size()):
		var seconds := float(onset_bins[i])/Analysis.BINS_PER_SECOND
		var y: float = origin-tempo.tick_at(seconds)*scale_y
		if y < 0: break
		if has_layers and wave_view in [WaveView.MELODY,WaveView.BASS,WaveView.DRUMS]:
			if not (onset_parts[i] & (1 << wave_view)): continue
		var strong := strengths[i] >= ACCENT
		if onset_mode == 1 and not strong: continue
		var mark := _pooled(group,MARKER,count)
		mark.position.y = y-1
		mark.size.x = 5.0 + 17.0*strengths[i]
		mark.modulate = Color("ffca70") if strong else Color("68dcff")
		mark.get_node("Guide").modulate.a = 1.0 if strong else 0.57
		mark.set_meta("seconds",seconds)
		count += 1
	for i in range(count,group.get_child_count()): group.get_child(i).hide()

func _marker_at(pos: Vector2) -> ColorRect:
	var group := $Window/Onsets
	if not group.visible or not group.get_rect().has_point(pos): return null
	var best: ColorRect
	var distance := 6.0
	for mark in group.get_children():
		if not mark.visible: break
		var d := absf(mark.position.y+1-pos.y)
		if d < distance:
			distance = d
			best = mark
	return best

func _highlight(mark: ColorRect):
	if hovered == mark: return
	if hovered:
		hovered.get_node("Guide").color.a = 0.42
		hovered.get_node("Guide").offset_right = -81
	hovered = mark
	if mark:
		mark.get_node("Guide").color.a = 1.0
		mark.get_node("Guide").offset_right = 0

func _get_tooltip(pos: Vector2) -> String:
	var mark := _marker_at(pos)
	if not mark: return ""
	var seconds: float = mark.get_meta("seconds")
	var tick := roundi(tempo.tick_at(seconds)/stride)*stride
	var delta_ms: float = (seconds-tempo.seconds(tick))*1000.0
	return "Onset   %d:%06.3f    /    SNAP   %+.1f ms\nClick to seek to the sound" % [int(seconds/60),fmod(seconds,60),delta_ms]

func configure(pattern: Dictionary, endings: Dictionary, sc: bool, division: int, seconds: float, start: float, length: float):
	notes = pattern
	tails = endings
	fx = sc
	stride = BAR / division
	# Keep dense grids clickable, zooming about the playhead.
	scale_y = maxf(1.5, 22.0 / stride) * zoom
	seconds_per_tick = seconds
	offset = start
	limit = maxi(0, ceili(tempo.tick_at(length) - 0.000001))
	last_tick = limit - 1
	for group in heads: group.clear()
	for tick in notes:
		for lane in notes[tick]:
			heads[lane].append(tick)
			last_tick = maxi(last_tick, tail_at(tick, lane))
	for group in heads: group.sort()
	for i in [4, 5]:
		for prefix in ["Lane", "Stripe", "Key", "Head"]:
			get_node(prefix + str(i)).modulate.a = 1.0 if sc else 0.36

func _y(tick: int) -> float:
	return origin - tick * scale_y

func _note_y(tick: int, lane: int, head: int, timing := shifts) -> float:
	var us: int = timing.get(Vector2i(head,lane),0)
	if not us: return _y(tick)
	return origin - tempo.tick_at(tempo.seconds(tick) + us / 1e6) * scale_y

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

func tail_at(tick: int, lane: int) -> int:
	return tails.get(Vector2i(tick, lane), tick)

func can_place(tick: int, lane: int, tail: int) -> bool:
	if tick < 0 or tail < tick or tail >= limit: return false
	var group: Array = heads[lane]
	var index := group.bsearch(tick)
	if index > 0 and tail_at(group[index - 1], lane) >= tick: return false
	if index < group.size() and group[index] == tick: index += 1
	return index == group.size() or group[index] > tail

func _note_color(tick: int, lane: int) -> Color:
	return SELECTED if selection.has(Vector2i(tick,lane)) else COLORS[lane]

func _body_position(body: Control, tick: int, lane: int, tail: int, color: Color, timing := shifts):
	var track: Control = lanes[lane]
	body.position = Vector2(track.position.x + 9, _note_y(tail,lane,tick,timing))
	body.size = Vector2(track.size.x - 18, _note_y(tick,lane,tick,timing) - body.position.y)
	body.modulate = color

func _display_holds(first: int, end: int):
	resizing_body = null
	var used := 0
	for lane in heads.size():
		var group: Array = heads[lane]
		# Include the last head before the viewport if its tail is still visible.
		for index in range(maxi(0, group.bsearch(first) - 1), group.size()):
			var tick: int = group[index]
			if tick >= end: break
			var tail := tail_at(tick, lane)
			if tail == tick or tail < first: continue
			var body := _pooled($Window/Holds, HOLD, used)
			var tint := _note_color(tick,lane)
			_body_position(body, tick, lane, tail, tint if tail < limit else Color("ff857c"))
			body.set_meta("head", Vector2i(tick, lane))
			if lane == drag_lane and tick == anchor_tick:
				resizing_body = body
			used += 1
	for i in range(used, $Window/Holds.get_child_count()): $Window/Holds.get_child(i).hide()

func _bar_height(tick: int, lane: int) -> float:
	# Separate tightly spaced notes when viewing them on a coarser grid.
	for gap in range(1, ceili(17.0 / scale_y)):
		if _has_note(tick - gap, lane) or _has_note(tick + gap, lane):
			return maxf(1.0, gap * scale_y - 1.0)
	return 16.0

func _bar_position(bar: Control, tick: int, lane: int, timing := shifts):
	var track: Control = lanes[lane]
	bar.material = rounded_material if lane < 4 else null
	if lane < 4: bar.set_instance_shader_parameter(&"inner_lane", lane == 1 or lane == 2)
	var height := _bar_height(tick,lane)
	bar.position = Vector2(track.position.x + 2, _note_y(tick,lane,tick,timing) - height / 2.0)
	bar.size = Vector2(track.size.x - 4, 16)
	bar.scale.y = height / 16.0
	bar.color = _note_color(tick,lane)
	var selected := selection.has(Vector2i(tick,lane))
	var highlight: ColorRect = bar.get_node("Highlight")
	highlight.color = Color.WHITE if selected else Color(1,1,1,0.75)
	highlight.offset_bottom = 5.0 if selected else 4.0
	if lane < 4: bar.set_instance_shader_parameter(&"selected",selected)
	if tail_at(tick, lane) >= limit: bar.color = Color("ff857c")

func display(cursor: float):
	if moving: $Window/MovePreview.position.y += (cursor - playhead) * scale_y
	playhead = cursor
	origin = baseline + cursor * scale_y
	if $Window/PitchRoll.visible: $Window/PitchRoll.display(tempo,origin,scale_y)
	$Window/Playhead.visible = limit > 0 and cursor < limit
	if $Window/Waveform.visible:
		var segments := PackedVector3Array()
		var start := maxi(0,tempo.ticks.bsearch(floori((origin-$Window.size.y)/scale_y),false)-1)
		for i in range(start,tempo.ticks.size()):
			var y := _y(tempo.ticks[i])
			if i>start and y < 0: break
			segments.append(Vector3(y,tempo.times[i]*Analysis.BINS_PER_SECOND,tempo.steps[i]*Analysis.BINS_PER_SECOND/scale_y))
		wave.set_shader_parameter("segment_count",segments.size())
		segments.resize(128)
		wave.set_shader_parameter("segments",segments)
		_display_onsets()
	var first := maxi(0, floori((origin - $Window.size.y - 12) / scale_y))
	var end := mini(last_tick + 1, ceili((origin + 12) / scale_y))
	_display_holds(first, end)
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
				var s := floori(tempo.seconds(tick))
				stamp.text = "%d:%02d" % [s / 60, s % 60]
				stamp.offset_left = 637 if $Window/Onsets.visible else 620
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

# Prefer a visible note or hold over the grid, including on mixed subdivisions.
func _pick(pos: Vector2, lane: int, erase_only := false) -> int:
	var center := (origin - pos.y) / scale_y
	var snapped := _tick(pos.y)
	var picked := -1
	var distance := 8.01
	var chord := snapped
	var chord_distance := minf(4.01, absf(_y(snapped) - pos.y))
	for tick in range(maxi(0, ceili(center - 8 / scale_y - 0.5)), floori(center + 8 / scale_y + 0.5) + 1):
		var d := absf(_note_y(tick,lane,tick) - pos.y)
		if d < distance and _has_note(tick, lane):
			distance = d
			picked = tick
		if d < chord_distance and notes.has(tick):
			chord_distance = d
			chord = tick
	if picked >= 0: return picked
	var body := _hold_at(pos.y, lane)
	if body >= 0: return body
	if not erase_only and not _has_note(chord, lane): return chord
	# Keep blank space safe at coarse grids and high zoom.
	var radius := minf(18.0, stride * scale_y * 0.5)
	if _has_note(snapped, lane) and absf(_note_y(snapped, lane, snapped) - pos.y) <= radius:
		return snapped
	return -1

# A hold can be selected anywhere along its body, including off-grid tails.
func _hold_at(y: float, lane: int) -> int:
	var group: Array = heads[lane]
	var index := group.bsearch(floori((origin - y) / scale_y), false) - 1
	if index < 0: return -1
	var tick: int = group[index]
	var tail := tail_at(tick, lane)
	return tick if tail > tick and y >= _note_y(tail,lane,tick) - 4 else -1

func _can_drag(span: Vector2i) -> bool:
	# A backwards drag starting in a gap must not replace an earlier note.
	if span.x != anchor_tick and _has_note(span.x, drag_lane): return false
	return can_place(span.x, drag_lane, span.y)

# Find candidates in sorted lane order, including a hold starting before the range.
func _interval_indices(group: Array, first: int, last: int) -> Array:
	return range(maxi(0, group.bsearch(first) - 1), group.bsearch(last, false))

func overlaps(tick: int, lane: int, tail: int, removed: Dictionary) -> bool:
	var group: Array = heads[lane]
	for i in _interval_indices(group,tick,tail):
		var other: int = group[i]
		if tail_at(other,lane) >= tick and not removed.has(Vector2i(other,lane)): return true
	return false

func select_region(first: int, last: int, left: int, right: int, box := Rect2()):
	selection.clear()
	for col in range(left, right + 1):
		var lane: int = ORDER[col]
		var group: Array = heads[lane]
		for i in _interval_indices(group,first,last):
			var tick: int = group[i]
			var tail := tail_at(tick, lane)
			if tail < first: continue
			if box != Rect2():
				var half := _bar_height(tick,lane) * 0.5
				var y := _note_y(tick,lane,tick)
				var top := minf(y - half, _note_y(tail,lane,tick) - 4) if tail > tick else y - half
				if y + half < box.position.y or top > box.end.y: continue
			selection[Vector2i(tick,lane)] = tail
	display(playhead)

func clear_selection():
	selection.clear()
	display(playhead)

func cancel_drag():
	free_drag = false
	selecting = false
	moving = false
	toggle_note = false
	move_delta = Vector2i.ZERO
	mouse_default_cursor_shape = CURSOR_ARROW
	$Window/MovePreview.hide()
	$Window/Region.hide()
	if resizing_body:
		resizing_body.show()
		resizing_body = null
	drag_lane = -1
	drag_scrolled = false
	$Window/Ghost.hide()
	$Window/DragBody.hide()

func _is_drag(pos: Vector2) -> bool:
	# Only deliberate scrolling moves the press point. Playback can advance during a click.
	var scroll_delta := origin - press_origin if drag_scrolled else 0.0
	var travel := absf(pos.y - press_pos.y - scroll_delta)
	if free_drag: return travel>=4.0 and roundi((origin-pos.y)/scale_y)!=anchor_tick
	return travel >= stride * scale_y * 0.5 and _tick(pos.y) != press_grid

func _drag_range(pos: Vector2) -> Vector2i:
	var target := clampi(_tick(pos.y), 0, maxi(0, limit - 1))
	if free_drag: target = clampi(roundi((origin-pos.y)/scale_y),0,maxi(0,limit-1))
	if _has_note(anchor_tick, drag_lane):
		return Vector2i(anchor_tick, maxi(anchor_tick, target))
	return Vector2i(mini(anchor_tick, target), maxi(anchor_tick, target))

func _box(pos: Vector2) -> Rect2:
	var start := press_pos + Vector2(0, origin - press_origin)
	return Rect2(start, pos - start).abs()

func _finish_selection(pos: Vector2):
	var area := _box(pos)
	var lane := drag_lane
	var toggle := toggle_note and area.size.length() < 4.0
	cancel_drag()
	if toggle:
		var tick := _pick(area.get_center(), lane, true)
		if tick < 0:
			clear_selection()
			return
		var key := Vector2i(tick,lane)
		if selection.has(key): selection.erase(key)
		else: selection[key] = tail_at(tick,lane)
		display(playhead)
		return
	var first := ceili((origin - area.end.y - 8) / scale_y - 0.5)
	var last := floori((origin - area.position.y + 8) / scale_y + 0.5)
	var left := 0 if fx else 1
	var right := 5 if fx else 4
	while left < right and lanes[ORDER[left]].get_rect().end.x < area.position.x: left += 1
	while right > left and lanes[ORDER[right]].position.x > area.end.x: right -= 1
	select_region(first, last, left, right, area)

func _move_delta(pos: Vector2) -> Vector2i:
	var lane := _lane(pos)
	if lane < 0: return Vector2i.ZERO
	# Quantize the distance, so grabbing a hold body or an off-grid note never jumps.
	var travel := press_pos.y - pos.y
	if not drag_scrolled and absf(travel) < 4.0 and lane == drag_lane: return Vector2i.ZERO
	travel += origin - press_origin
	var step := 1 if free_drag else stride
	return Vector2i(roundi(travel / (step * scale_y)) * step, ORDER.find(lane) - ORDER.find(drag_lane))

func set_recording(enabled: bool):
	recording = enabled
	# Leave space below the playhead to see the notes just recorded.
	baseline = roundf($Window.size.y*0.60) if enabled else edit_baseline
	$Window/Playhead.position.y = baseline-1
	$Window/MovePreview.hide()
	display(playhead)

func show_move_preview(targets: Dictionary, timing: Dictionary, valid: bool):
	var preview := $Window/MovePreview
	preview.position.y = 0
	var color := SELECTED if valid else Color("ff615b")
	var bars := 0
	var bodies := 0
	for key in targets:
		var tail: int = targets[key]
		if _y(key.x) < -12 or _y(tail) > $Window.size.y + 12: continue
		if tail > key.x:
			var body := _pooled(preview.get_node("Holds"), HOLD, bodies)
			_body_position(body, key.x, key.y, tail, color, timing)
			bodies += 1
		var bar := _pooled(preview.get_node("Bars"), NOTE, bars)
		_bar_position(bar, key.x, key.y, timing)
		bar.color = color
		bars += 1
	for i in range(bars, $Window/MovePreview/Bars.get_child_count()): $Window/MovePreview/Bars.get_child(i).hide()
	for i in range(bodies, $Window/MovePreview/Holds.get_child_count()): $Window/MovePreview/Holds.get_child(i).hide()
	preview.show()

func _hover(pos: Vector2, alt := Input.is_key_pressed(KEY_ALT)):
	$Window/Ghost.hide()
	$Window/DragBody.hide()
	if recording: return
	_highlight(_marker_at(pos) if drag_lane < 0 else null)
	if moving:
		mouse_default_cursor_shape = CURSOR_MOVE
		var delta := _move_delta(pos)
		if delta != move_delta:
			move_delta = delta
			$Window/MovePreview.hide()
			if delta != Vector2i.ZERO: preview_move.emit(delta.x, delta.y)
		return
	if selecting:
		mouse_default_cursor_shape = CURSOR_CROSS
		var area := _box(pos).grow(1)
		$Window/Region.position = area.position
		$Window/Region.size = area.size
		$Window/Region.show()
		return
	if drag_lane >= 0:
		var dragging := _is_drag(pos)
		if resizing_body: resizing_body.visible = not dragging
		var span := _drag_range(pos) if dragging else Vector2i(anchor_tick, anchor_tick)
		var valid := _can_drag(span)
		_bar_position($Window/Ghost, span.x, drag_lane)
		if free_drag and not _has_note(span.x,drag_lane):
			var raw := raw_anchor if span.x==anchor_tick else (origin-pos.y)/scale_y
			$Window/Ghost.position.y -= (raw-span.x)*scale_y
		$Window/Ghost.color = COLORS[drag_lane] if valid else Color("ff615b")
		$Window/Ghost.show()
		if span.y > span.x:
			_body_position($Window/DragBody, span.x, drag_lane, span.y, $Window/Ghost.color)
			$Window/DragBody.show()
		return
	mouse_default_cursor_shape = CURSOR_ARROW
	if not $Window.get_rect().has_point(pos): return
	if hovered:
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		return
	var lane := _lane(pos)
	if lane < 0: return
	var free := free_mode or alt
	var tick := roundi((origin-pos.y)/scale_y) if free else _pick(pos,lane)
	if selection.has(Vector2i(tick,lane)):
		mouse_default_cursor_shape = CURSOR_MOVE
		return
	if not _has_note(tick, lane):
		_bar_position($Window/Ghost, tick, lane)
		if free: $Window/Ghost.position.y = pos.y-_bar_height(tick,lane)*0.5
		if not can_place(tick,lane,tick): $Window/Ghost.color = Color("ff615b")
		$Window/Ghost.show()

func _gui_input(event):
	if event is InputEventMouseMotion:
		_hover(event.position,event.alt_pressed)
		return
	if not event is InputEventMouseButton: return
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]: return
	var pos: Vector2 = event.position
	if not event.pressed:
		if event.button_index != MOUSE_BUTTON_LEFT or drag_lane < 0: return
		settle_scroll.emit()
		var lane := drag_lane
		if selecting:
			_finish_selection(pos)
			return
		if moving:
			var delta := _move_delta(pos)
			cancel_drag()
			if delta != Vector2i.ZERO: move_selection.emit(delta.x, delta.y)
			return
		var moved := _is_drag(pos)
		var span := _drag_range(pos) if moved else Vector2i(anchor_tick,anchor_tick)
		var valid := _can_drag(span)
		var precise := free_drag and not _has_note(anchor_tick,lane)
		var raw := raw_anchor if not moved or span.x==anchor_tick else (origin-pos.y)/scale_y
		cancel_drag()
		if not $Window.get_rect().has_point(pos): return
		if precise:
			if valid: placed.emit(span.x,lane,span.y,raw)
			else: edit_rejected.emit("Notes overlap")
		elif moved:
			if valid: edited.emit(span.x, lane, span.y)
			else: edit_rejected.emit("Notes overlap")
		elif _has_note(anchor_tick, lane):
			edited.emit(anchor_tick, lane, -1)
		else:
			edited.emit(anchor_tick, lane, anchor_tick)
		return
	if not $Window.get_rect().has_point(pos): return
	settle_scroll.emit()
	var erase: bool = event.button_index == MOUSE_BUTTON_RIGHT
	if not erase: cancel_drag()
	if pos.x < $Track.position.x or pos.x >= $Track.get_rect().end.x:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var mark := _marker_at(pos)
			if mark: seek_onset.emit(mark.get_meta("seconds"))
			else: seek_tick.emit(clampi(_tick(pos.y), 0, maxi(0, last_tick)))
		return
	var lane := _lane(pos)
	if lane < 0: return
	if (event.ctrl_pressed or event.shift_pressed) and not erase:
		selecting = true
		toggle_note = event.ctrl_pressed
		drag_lane = lane
		press_pos = pos
		press_origin = origin
		_hover(pos)
		return
	var tick := _pick(pos, lane, erase)
	if erase:
		if selecting or moving: return
		if tick == anchor_tick and lane == drag_lane: cancel_drag()
		if tick >= 0: edited.emit(tick, lane, -1)
		return
	var free: bool = free_mode or event.alt_pressed
	raw_anchor = (origin-pos.y)/scale_y
	if free and not selection.has(Vector2i(tick,lane)) and not tails.has(Vector2i(tick,lane)):
		tick = roundi(raw_anchor)
	if tick == -1:
		edit_rejected.emit("Click closer to note")
		return
	if selection.has(Vector2i(tick,lane)):
		free_drag = free
		moving = true
		drag_lane = lane
		press_pos = pos
		press_origin = origin
		_hover(pos)
		return
	if not _has_note(tick, lane) and not can_place(tick, lane, tick):
		edit_rejected.emit("Outside audio" if tick < 0 or tick >= limit else "Notes overlap")
		return
	drag_lane = lane
	free_drag = free
	anchor_tick = tick
	press_grid = _tick(pos.y)
	press_origin = origin
	if tails.has(Vector2i(tick,lane)):
		for item in $Window/Holds.get_children():
			if item.visible and item.get_meta("head") == Vector2i(tick,lane):
				resizing_body = item
				break
	press_pos = pos
	_hover(pos)
