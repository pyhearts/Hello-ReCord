extends Control

signal edited(tick: int, lane: int, tail: int)
signal settle_scroll
signal edit_rejected(message: String)
signal seek_tick(tick: int)
signal move_selection(ticks: int, columns: int)
signal preview_move(ticks: int, columns: int)
const ORDER = [4,0,1,2,3,5]
const SELECTED = Color("64d9ff")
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
const BAR = Store.TICKS_PER_BAR
const QUARTER = BAR / 4
const ROW = preload("res://ui/beat_row.tscn")
const HOLD = preload("res://ui/hold_body.tscn")
const NOTE = preload("res://ui/note.tscn")
const COLORS = [Color("f0ead2"), Color("a3ccbc"), Color("a3ccbc"), Color("f0ead2"), Color("d0fa72"), Color("d0fa72")]

@onready var lanes := [$Lane0, $Lane1, $Lane2, $Lane3, $Lane4, $Lane5]
@onready var baseline: float = $Window/Playhead.position.y + 1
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
			var tint: Color = SELECTED if selection.has(Vector2i(tick,lane)) else COLORS[lane]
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
	var height := _bar_height(tick,lane)
	bar.position = Vector2(track.position.x + 2, _note_y(tick,lane,tick,timing) - height / 2.0)
	bar.size = Vector2(track.size.x - 4, 16)
	bar.scale.y = height / 16.0
	bar.color = SELECTED if selection.has(Vector2i(tick,lane)) else COLORS[lane]
	if tail_at(tick, lane) >= limit: bar.color = Color("ff857c")

func display(cursor: float):
	if moving: $Window/MovePreview.position.y += (cursor - playhead) * scale_y
	playhead = cursor
	origin = baseline + cursor * scale_y
	$Window/Playhead.visible = limit > 0 and cursor < limit
	if $Window/Waveform.visible:
		var segments := PackedVector3Array()
		var start := maxi(0,tempo.ticks.bsearch(floori((origin-$Window.size.y)/scale_y),false)-1)
		for i in range(start,tempo.ticks.size()):
			var y := _y(tempo.ticks[i])
			if i>start and y < 0: break
			segments.append(Vector3(y,tempo.times[i]*Analysis.BINS_PER_SECOND,tempo.steps[i]*Analysis.BINS_PER_SECOND/scale_y))
		wave.set_shader_parameter("segment_count",segments.size())
		segments.resize(64)
		wave.set_shader_parameter("segments",segments)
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
	return travel >= stride * scale_y * 0.5 and _tick(pos.y) != press_grid

func _drag_range(pos: Vector2) -> Vector2i:
	var target := clampi(_tick(pos.y), 0, maxi(0, limit - 1))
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
	return Vector2i(roundi(travel / (stride * scale_y)) * stride, ORDER.find(lane) - ORDER.find(drag_lane))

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

func _hover(pos: Vector2):
	$Window/Ghost.hide()
	$Window/DragBody.hide()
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
		$Window/Ghost.color = COLORS[drag_lane] if valid else Color("ff615b")
		$Window/Ghost.show()
		if span.y > span.x:
			_body_position($Window/DragBody, span.x, drag_lane, span.y, $Window/Ghost.color)
			$Window/DragBody.show()
		return
	mouse_default_cursor_shape = CURSOR_ARROW
	var lane := _lane(pos)
	if lane < 0: return
	var tick := _pick(pos, lane)
	if selection.has(Vector2i(tick,lane)):
		mouse_default_cursor_shape = CURSOR_MOVE
		return
	if can_place(tick, lane, tick) and not _has_note(tick, lane):
		_bar_position($Window/Ghost, tick, lane)
		$Window/Ghost.show()

func _gui_input(event):
	if event is InputEventMouseMotion:
		_hover(event.position)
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
		var span := _drag_range(pos)
		var moved := _is_drag(pos)
		var valid := _can_drag(span)
		cancel_drag()
		if not $Window.get_rect().has_point(pos): return
		if moved:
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
			seek_tick.emit(clampi(_tick(pos.y), 0, maxi(0, last_tick)))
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
	if tick == -1:
		edit_rejected.emit("Click closer to note")
		return
	if selection.has(Vector2i(tick,lane)):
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
