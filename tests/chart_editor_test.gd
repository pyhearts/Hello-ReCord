# Run with godot --headless --script res://tests/chart_editor_test.gd
extends SceneTree

const Store = preload("res://song_store.gd")
var failures := 0

func _initialize():
	_run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func key(editor, code: Key, down := true, ctrl := false):
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	event.ctrl_pressed = ctrl
	editor._input(event)

func mouse(timeline, tick: int, lane: int, down: bool, button := MOUSE_BUTTON_LEFT):
	var event := InputEventMouseButton.new()
	event.position = Vector2(timeline.lanes[lane].get_rect().get_center().x, timeline._y(tick))
	event.pressed = down
	event.button_index = button
	timeline._gui_input(event)

func pointer(pos: Vector2, down: bool, button := MOUSE_BUTTON_LEFT, ctrl := false):
	var event := InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = button
	event.ctrl_pressed = ctrl
	event.pressed = down
	if down: event.button_mask = 1 << (button - 1)
	root.push_input(event, true)

func motion(pos: Vector2):
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(event, true)

func click(pos: Vector2, button := MOUSE_BUTTON_LEFT):
	pointer(pos, true, button)
	pointer(pos, false, button)

func point(tl, tick: int, lane: int) -> Vector2:
	return tl.get_global_transform() * Vector2(tl.lanes[lane].get_rect().get_center().x, tl._y(tick))

func test_selection(editor):
	var tl = editor.timeline
	var history: int = editor.undo_stack.size()
	editor.set_grid(8)
	editor.seek(1.25)
	editor.edit_cell(96,0,96)
	editor.edit_cell(96,1,144)
	editor.edit_cell(120,0,120)
	editor.edit_cell(144,2,144)
	editor.edit_cell(99,4,99)
	var before: int = editor.undo_stack.size()
	var group := {Vector2i(96,0):96, Vector2i(96,1):144, Vector2i(120,0):120}
	var head := point(tl,96,0)
	pointer(head,true,MOUSE_BUTTON_LEFT,true)
	pointer(head,true,MOUSE_BUTTON_WHEEL_UP,true)
	pointer(head,false)
	check(tl.zoom == 1.0 and tl.selection == {Vector2i(96,0):96,Vector2i(120,0):120}, "Ctrl wheel scrolls a box across rows")
	editor.seek(1.25)
	var start := point(tl,84,0)
	var finish := point(tl,132,1)
	pointer(start,true,MOUSE_BUTTON_LEFT,true)
	motion(finish)
	check(tl.selecting and tl.get_node("Window/Region").visible, "Ctrl drag from blank shows box")
	pointer(finish,false)
	check(tl.selection == group and editor.undo_stack.size() == before, "Ctrl drag selects chord and hold without editing")
	click(head)
	check(tl.selection == group and tl._has_note(96,0) and editor.undo_stack.size() == before, "Click on selection cannot erase or move notes")
	for count in [4,3]:
		var fx := point(tl,99,4)
		pointer(fx,true,MOUSE_BUTTON_LEFT,true)
		pointer(fx,false)
		check(tl.selection.size() == count and tl._has_note(99,4), "Ctrl click toggles off-grid FX")
	var body := point(tl,120,1)
	pointer(body,true)
	pointer(point(tl,120,4),false)
	check(editor.notice == "Outside lanes" and tl.selection == group and editor.undo_stack.size() == before, "Moving beyond FX edge is atomic")
	pointer(body,true)
	pointer(point(tl,24,1),false)
	check(tl.selection == group, "Out-of-view release cancels move")
	editor.seek(0.25)
	pointer(point(tl,120,1),true)
	pointer(point(tl,0,1),false)
	check(editor.notice == "Outside audio" and tl.selection == group and editor.undo_stack.size() == before, "Reject a move before tick zero")
	editor.seek(1.25)
	var blocked := point(tl,144,2)
	var target := point(tl,192,2)
	var preview = tl.get_node("Window/MovePreview")
	pointer(body,true)
	motion(blocked)
	check(preview.visible and preview.get_node("Bars").get_child(0).color == Color("ff615b"), "Preview flags collision")
	pointer(blocked,false)
	check(tl.selection == group and editor.undo_stack.size() == before and editor.notice == "Notes overlap", "Reject whole move")
	pointer(body,true)
	motion(target)
	check(preview.visible and preview.get_node("Bars").get_child_count() == 3 and preview.get_node("Holds").get_child_count() == 1, "Preview whole pattern")
	key(editor,KEY_ESCAPE)
	pointer(target,false)
	check(not preview.visible and tl.selection == group and editor.undo_stack.size() == before, "Escape cancels drag")
	pointer(body,true)
	pointer(target,false)
	var moved := {Vector2i(168,1):168, Vector2i(168,2):216, Vector2i(192,1):192}
	check(tl.selection == moved and not tl.notes.has(96) and tl.tail_at(168,2) == 216, "Drag by hold body moves pattern")
	key(editor,KEY_C,true,true)
	key(editor,KEY_RIGHT)
	key(editor,KEY_V,true,true)
	var pasted := {Vector2i(288,1):288, Vector2i(288,2):336, Vector2i(312,1):312}
	check(tl.selection == pasted and tl.tail_at(288,2) == 336 and tl._has_note(168,1), "Paste at settled playhead")
	key(editor,KEY_V,true,true)
	check(editor.undo_stack.size() == before + 2 and tl.selection == pasted, "Reject duplicate paste")
	key(editor,KEY_DELETE)
	check(not tl.notes.has(288) and not tl.notes.has(312) and tl._has_note(168,1), "Delete pasted group only")
	key(editor,KEY_Z,true,true)
	check(tl.selection == pasted and tl.tail_at(288,2) == 336, "Undo grouped delete")
	key(editor,KEY_Y,true,true)
	check(not tl.notes.has(288), "Redo grouped delete")
	while editor.undo_stack.size() > before: editor.undo()
	check(tl.selection == group and tl.tail_at(96,1) == 144, "Undo move restores selection")
	pointer(point(tl,120,0),true,MOUSE_BUTTON_LEFT,true)
	pointer(point(tl,108,1),false)
	check(tl.selection == {Vector2i(120,0):120,Vector2i(96,1):144}, "Reverse box from selected note intersects hold")
	key(editor,KEY_ESCAPE)
	check(tl.selection.is_empty() and editor.visible, "Escape clears selection")
	while editor.undo_stack.size() > history: editor.undo()

func test_pointer(editor):
	var tl = editor.timeline
	var history: int = editor.undo_stack.size()
	editor.set_grid(16)
	editor.seek(1.25)
	var p: Vector2 = tl.get_global_transform() * Vector2(tl.lanes[0].get_rect().get_center().x, tl._y(96))
	for dy in [-9, -4, 0, 4, 9]:
		var end := p + Vector2(0,dy)
		click(p)
		pointer(p,true)
		motion(p + Vector2.UP * 24)
		motion(end)
		pointer(end,false)
		check(tl.notes.is_empty(), "Return to same row deletes tap, dy=%d" % dy)
	editor.set_grid(8)
	click(p)
	click(p + Vector2.UP * 14, MOUSE_BUTTON_RIGHT)
	check(tl.notes.is_empty(), "Right click within row")
	click(p)
	click(p + Vector2.UP * 13)
	check(tl.notes.is_empty(), "Left click within row")
	editor.set_grid(16)
	for delay in [0.0, 0.004, 0.012, 0.016]:
		editor.seek(1.25)
		click(p)
		click(p,MOUSE_BUTTON_WHEEL_UP)
		editor._process(delay)
		click(p)
		check(tl._has_note(96,0) and tl._has_note(108,0), "Wheel then add at destination %s" % delay)
		click(p,MOUSE_BUTTON_WHEEL_DOWN)
		click(p,MOUSE_BUTTON_RIGHT)
		check(not tl._has_note(96,0) and tl._has_note(108,0), "Wheel then erase at destination")
		mouse(tl,108,0,true,MOUSE_BUTTON_RIGHT)
	editor.seek(1.25)
	pointer(p,true)
	key(editor,KEY_D)
	pointer(p,false)
	check(tl.notes.get(96) == [0,1], "Keyboard and mouse chord")
	click(p,MOUSE_BUTTON_RIGHT)
	pointer(p,true)
	var other: Vector2 = p + Vector2(tl.lanes[1].position.x - tl.lanes[0].position.x,0)
	click(other,MOUSE_BUTTON_RIGHT)
	pointer(p,false)
	check(tl.notes.get(96) == [0], "Right click in another lane keeps pending left click")
	click(p,MOUSE_BUTTON_RIGHT)
	key(editor,KEY_UP)
	key(editor,KEY_S)
	check(editor.up_held and tl._has_note(108,0), "Edit keeps arrow repeat active")
	key(editor,KEY_UP,false)
	editor.seek(1.25)
	pointer(p,true)
	pointer(p + Vector2.UP * 20,false)
	check(editor.notice == "Notes overlap" and not tl._has_note(96,0), "Rejected hold explains overlap")
	mouse(tl,108,0,true,MOUSE_BUTTON_RIGHT)
	pointer(p,true)
	click(p,MOUSE_BUTTON_WHEEL_UP)
	pointer(p,false)
	check(tl.tail_at(96,0) == 108, "Scroll during drag extends hold")
	click(p)
	check(tl.notes.is_empty(), "Click a hold tail without resizing it")
	editor.set_grid(8)
	editor.edit_cell(108,0,108)
	key(editor,KEY_S)
	check(tl.notes.is_empty(), "Keyboard removes exact off-grid note at playhead")
	editor.seek(1.25)
	editor.edit_cell(96,0,96)
	editor.edit_cell(99,0,99)
	click(p + Vector2.UP * 4,MOUSE_BUTTON_RIGHT)
	check(tl._has_note(96,0) and not tl._has_note(99,0), "Delete closest fine-grid note only")
	click(p)
	for zoom in [1.0, 3.0]:
		tl.zoom = zoom
		for grid in editor.GRIDS:
			editor.set_grid(grid)
			var step: Vector2 = tl.get_global_transform().basis_xform(Vector2.UP * tl.stride * tl.scale_y)
			pointer(p,true)
			motion(p + step * 0.4)
			pointer(p + step * 0.4,false)
			check(tl._has_note(96,0) and tl.tails.is_empty(), "Small movement adds tap at %s / %s" % [zoom,grid])
			click(p + step,MOUSE_BUTTON_RIGHT)
			check(tl._has_note(96,0), "Adjacent blank row is safe")
			pointer(p,true)
			pointer(p + step,false)
			check(tl.tail_at(96,0) == 96 + tl.stride, "One-row drag creates hold")
			click(p + step * 0.6)
			check(tl.notes.is_empty(), "Body click deletes hold")
	tl.zoom = 1.0
	while editor.undo_stack.size() > history: editor.undo()
	editor.set_grid(8)

func test_clipboard_switch(editor):
	editor.timeline.select_region(0,0,0,5)
	key(editor,KEY_C,true,true)
	editor.set_level(2)
	editor.seek(editor.tempo.seconds(96))
	key(editor,KEY_V,true,true)
	check(editor.patterns[2].get(96)==[0,1] and editor.timeline.tail_at(96,0)==240,"SC to MX skips only FX")
	check(editor.shifts[2].get(Vector2i(96,0))==-100,"Difficulty switch preserves fine timing")
	editor.undo()
	check(editor.patterns[2].is_empty() and editor.patterns[3][0]==[0,1,4],"Undo affects destination only")
	var other := {"id":"clipboard_target","audio":editor.entry.audio,"cover":"",
		"chart":{"title":"Target","bpm":180,"offset_ms":500,"charts":["","","",""]}}
	editor.catalog.append(other)
	editor._load_song(1)
	editor.set_level(3)
	editor.seek(editor.tempo.seconds(48))
	key(editor,KEY_V,true,true)
	check(editor.patterns[3].get(48)==[0,1,4] and editor.timeline.tail_at(48,0)==192,"Paste original chord and hold at destination BPM")
	check(editor.shifts[3].get(Vector2i(48,4))==-100,"Song switch preserves FX timing")
	editor.undo()
	check(editor.patterns[3].is_empty(),"Undo cross-song paste")
	editor.catalog.pop_back()
	editor._load_song(0)

func _run():
	for dir in Store.folders():
		if not dir.begins_with("res://"): continue
		var old = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("chart.json")))
		check(Store.valid(old), "Existing chart " + dir)
		for i in 4:
			var copy: Dictionary = old.duplicate(true)
			Store.upgrade(copy)
			copy = JSON.parse_string(Store._serialize(copy))
			check(Store.valid(copy) and Store.decode(old,i) == Store.decode(copy,i), "Event round trip " + dir)
			check(Store.revision(old,i)==Store.revision(copy,i),"Existing score key " + dir)
	var chart := {"title":"Test", "bpm":120, "offset_ms":250, "charts":["","","",""]}
	var dir := "user://editor_test_" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir)
	var raw := JSON.stringify(chart)
	var file := FileAccess.open(dir + "/chart.json", FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = 22050
	var pcm := PackedByteArray()
	pcm.resize(22050*2*32)
	audio.data = pcm
	var audio_path := ProjectSettings.globalize_path(dir + "/song.wav")
	check(audio.save_to_wav(audio_path)==OK,"Create test sound")
	var entry := {"id":dir.get_file(), "dir":dir, "chart":chart, "hash":raw.sha256_text(),
		"audio":audio_path, "cover":""}
	var editor = preload("res://ui/chart_editor.tscn").instantiate()
	root.add_child(editor)
	editor.open([entry], 0, 3)
	var timeline = editor.timeline
	var help = editor.get_node("Help")
	var shortcuts = editor.get_node("Shortcuts")
	check(not shortcuts.visible, "Shortcut sheet starts hidden")
	help.button_pressed = true
	key(editor, KEY_S)
	key(editor, KEY_UP)
	check(shortcuts.visible and editor.patterns[3].is_empty() and not editor.scrolling, "Help blocks editing")
	key(editor, KEY_ESCAPE)
	check(editor.visible and not shortcuts.visible and not help.button_pressed, "Escape closes only help")
	# Let the first audio mix and the initial resource load finish before timing input.
	await process_frame
	await process_frame
	key(editor, KEY_UP)
	key(editor, KEY_UP, false)
	check(editor.audition.playing and not editor.player.playing, "Independent step audition")
	var position: float = editor.audition.get_playback_position()
	check(absf(position - 0.50) < 0.04, "Audition starts at target")
	var advanced := false
	var until := Time.get_ticks_msec()+160
	while Time.get_ticks_msec()<until and editor.audition.playing:
		await process_frame
		if editor.audition.get_playback_position()>position: advanced = true
	check(absf(editor.play_time - 0.50) < 0.002, "Offset and BPM step")
	check(advanced, "Audition advances independently")
	await create_timer(0.18).timeout
	check(not editor.audition.playing, "Short audition ends")
	key(editor, KEY_DOWN)
	key(editor, KEY_DOWN, false)
	key(editor, KEY_BRACKETLEFT)
	key(editor, KEY_RIGHT)
	key(editor, KEY_BRACKETRIGHT)
	check(editor.loop_a == 0.25 and editor.loop_b == 2.25, "Loop endpoints")
	editor.toggle_play()
	check(editor.player.playing and editor.play_time == 0.25, "Play starts at A")
	editor.seek(2.24)
	await create_timer(0.16).timeout
	check(editor.player.playing and editor.play_time < 1, "Wrap at B")
	editor.toggle_play()
	editor._clear_loop()
	editor._change_rate()
	editor._change_rate()
	check(editor.player.pitch_scale == 0.5, "Half speed preview")
	editor._change_rate()
	editor.seek(0.25)
	editor.get_node("Scrub").button_pressed = false
	key(editor, KEY_UP)
	await create_timer(0.38).timeout
	key(editor, KEY_UP, false)
	check(editor.destination >= 48 and not editor.audition.playing, "Held arrow and scrub mute")
	test_pointer(editor)
	test_selection(editor)
	editor.seek(0.25)
	mouse(timeline, 0, 0, true)
	mouse(timeline, 96, 0, false)
	check(timeline.tail_at(0, 0) == 96, "Drag hold")
	mouse(timeline, 96, 0, true)
	mouse(timeline, 144, 0, false)
	check(timeline.tail_at(0, 0) == 144, "Resize tail")
	editor.undo()
	check(timeline.tail_at(0, 0) == 96, "Undo resize")
	editor.redo()
	mouse(timeline, 216, 0, true)
	mouse(timeline, 0, 0, false)
	check(timeline.tail_at(0, 0) == 144, "Reverse drag cannot overwrite a note")
	editor.edit_cell(72, 0, 72)
	editor.edit_cell(144, 0, 168)
	check(editor.patterns[3].size() == 1, "Reject overlap and shared end")
	key(editor, KEY_D)
	mouse(timeline, 96, 4, true)
	mouse(timeline, 0, 4, false)
	check(editor.patterns[3][0] == [0,1,4], "Chord and reverse drag")
	mouse(timeline, 72, 0, true, MOUSE_BUTTON_RIGHT)
	check(editor.patterns[3][0] == [1,4], "Remove only one hold by body")
	editor.undo()
	timeline.select_region(0,0,0,5)
	editor._nudge(-100)
	check(editor.shifts[3].size()==3,"Fine timing applies to selection")
	editor.undo()
	check(editor.shifts[3].is_empty(),"Undo fine timing")
	editor.redo()
	editor._copy()
	editor.seek(2.25)
	editor._paste()
	check(editor.patterns[3][192] == [0,1,4] and timeline.tail_at(192,0) == 336, "Paste holds and chord")
	editor._move_selection(0,0,true)
	check(editor.shifts[3].get(Vector2i(192,5))==-100,"Paste and mirror preserve fine timing")
	check(editor.patterns[3][192] == [2,3,5] and timeline.tail_at(192,3) == 336,"Mirror FX and normal notes")
	editor.undo()
	editor.undo()
	check(not editor.patterns[3].has(192),"Undo grouped paste")
	editor.seek(0.25)
	editor.set_level(0)
	key(editor, KEY_J)
	check(editor.patterns[0].is_empty(), "FX restricted to SC")
	editor.set_grid(4)
	editor.edit_cell(0,0,0)
	mouse(timeline,20,0,true)
	mouse(timeline,20,0,false)
	check(editor.patterns[0].has(0),"Distant left click cannot erase an existing note")
	mouse(timeline,20,0,true,MOUSE_BUTTON_RIGHT)
	check(editor.patterns[0].has(0),"Right click in empty space is safe")
	mouse(timeline,0,0,true,MOUSE_BUTTON_RIGHT)
	check(editor.patterns[0].is_empty(),"Right click on note removes it")
	editor.edit_cell(8, 1, 11)
	editor.set_level(3)
	editor.edit_cell(192, 2, 768)
	timeline.display(400)
	check(timeline.get_node("Window/Holds").get_child(0).visible, "Hold spanning viewport")
	editor.save()
	check(editor.saved, "Save valid notes")
	editor._open_studio()
	editor.sheet.get_node("Artist").text = "Studio"
	editor.sheet.get_node("Preview").text = "1500"
	editor.sheet.get_node("Tick").text = "192"
	editor.sheet.get_node("BPM").text = "135"
	editor._add_tempo()
	check(editor._apply_studio(),"Save song tools")
	editor.save()
	var detail = JSON.parse_string(FileAccess.get_file_as_string(dir + "/chart.json"))
	check(detail.artist=="Studio" and detail.preview_ms==1500 and detail.bpm_changes[0].tick==192,"Metadata serialization")
	editor.undo()
	editor.save()
	var saved = JSON.parse_string(FileAccess.get_file_as_string(dir + "/chart.json"))
	check(Store.valid(saved) and Store.count(saved, 3) == 4, "Saved chart counts")
	check(Store.holds(saved, 0) == {Vector2i(8,1):11}, "Mixed grid precision")
	check(saved.chart_version==2 and not saved.has("divisions") and saved.charts[0]==[[8.0,1.0,11.0,0.0]], "Sparse event format")
	var legacy := {"title":"Old","bpm":120,"charts":["","","","0-0"],"holds":[[],[],[],[]]}
	for invalid in [[[0,0,0]], [[12,1,36]], [[0,0,12],[0,0,24]], [[0,0,1.5]]]:
		var broken: Dictionary = legacy.duplicate(true)
		broken.holds[3] = invalid
		check(not Store.valid(broken), "Reject malformed tails")
	var overlap: Dictionary = legacy.duplicate(true)
	overlap.holds[3] = [[0,0,48]]
	check(not Store.valid(overlap), "Reject occupied endpoints")
	for invalid in [[[0,0,48,0],[48,0,48,0]],[[12,0,0,0]],[[1,1,1,0],[0,0,0,0]],[[1,0,1,0],[1,0,1,0]],[[1,4,1,0]],[[0,0,1.5,0]],[[0,1,1]],[[0,1,1,99999]]]:
		var broken: Dictionary = saved.duplicate(true)
		broken.charts[0] = invalid
		check(not Store.valid(broken),"Reject invalid event list")
	var old_revision := Store.revision(saved,3)
	saved.title = "New cover and title"
	check(Store.revision(saved,3) == old_revision,"Metadata independent record")
	saved.offset_ms += 1
	check(Store.revision(saved,3) != old_revision,"Timing changes record")
	saved.offset_ms -= 1
	test_clipboard_switch(editor)
	check(editor.endings[3].size() == 3, "Reload saved holds")
	editor.edit_cell(0, 0, 120)
	editor.save()
	check(Store.holds(entry.chart, 3)[Vector2i(0,0)] == 120, "Save tail-only edit")
	check(Store.revision(entry.chart,3) != old_revision,"Hold changes record")
	editor.get_node("Bpm").text = "121"
	editor.get_node("Bpm").text_changed.emit("121")
	editor.undo()
	check(float(editor.get_node("Bpm").text) == 120,"Undo BPM")
	editor.edit_cell(0, 0, timeline.limit - 1)
	editor.get_node("Bpm").text = "60"
	editor.save(true)
	check(editor.save_status == "Save !", "Reject tail past audio")
	editor.request_quit()
	check(not auto_accept_quit and editor.get_node("Discard").visible,"Block quit after failed save")
	check(FileAccess.file_exists(editor.draft_path),"Recovery copy created")
	editor.get_node("Discard").hide()
	editor._close()
	editor.open([entry],0,3)
	check(editor.get_node("Recover").visible,"Offer recovery on next open")
	editor.get_node("Recover").hide()
	editor._recover()
	check(editor.dirty and editor.get_node("Bpm").text == "60" and editor.endings[3][Vector2i(0,0)] > 1000,"Recover invalid BPM and holds")
	editor._clear_draft()
	editor._close()
	check(auto_accept_quit,"Restore normal window closure")
	editor.queue_free()
	DirAccess.remove_absolute(audio_path)
	DirAccess.remove_absolute(dir + "/chart.json")
	DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute("user://backups/" + entry.id + ".json")
	await process_frame
	await test_play(saved)
	print("Chart editor test failures: ", failures)
	quit(1 if failures else 0)

func test_play(chart: Dictionary):
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	game.offset_ms = 0
	game.data = chart
	game.level = 3
	game.start()
	game.lead_in = 1.0
	game.clock = 0.25
	for i in 3:
		game.spawn(game.notes[i])
		game.cursor += 1
	game.set_lane(0, true)
	game.set_lane(1, true)
	game.set_lane(4, true)
	check(game.active.size() == 2 and game.counts[0] == 1, "Tap scores, holds remain active")
	game.clock = 0.5
	game.set_lane(4, false)
	check(game.counts[4] == 1, "Early release")
	game.pause_game()
	game.resume_game()
	game.set_lane(0, true)
	game.clock = 1.75
	game.set_lane(0, false)
	check(game.counts[0] == 2 and game.active.is_empty(), "Resume and complete hold")
	game.spawn(game.notes[3])
	game.cursor += 1
	game.clock = game.notes[3].time
	game.set_lane(2, true)
	game.lead_in = 0
	game.music.play()
	game.clock = game.notes[3].end
	game._process(0.016)
	check(game.counts[0] == 3 and game.score() == 750000, "Automatic completion and score")
	check(game.timing.history.size() == 4, "One timing record per note")
	game.music.stop()
	game.data = {"title":"Burst", "bpm":230, "offset_ms":260, "divisions":[8,8,8,16], "charts":["","","","0-0-0"]}
	game.speed = 5.0
	game.start()
	game.lead_in = 1.0
	for note in game.notes:
		game.spawn(note)
		game.cursor += 1
	game.clock = game.notes[1].time
	game.set_lane(0,true)
	check(game.counts == [1,0,0,0,1] and game.active.size() == 1, "Nearest jack wins, earlier note missed once")
	# A late note continues below the judgement line at the same velocity.
	game.clock = game.notes[2].time
	game.position_note(game.notes[2])
	var at_line: float = game.notes[2].bar.position.y
	game.clock += 0.12
	game.position_note(game.notes[2])
	var distance: float = game.travel_distance * game.run.speed * 0.12 / game.NOTE_TRAVEL_SECONDS
	check(absf(game.notes[2].bar.position.y - at_line - distance)<0.01,"Constant speed after crossing at 5x")
	# A pending tap should approach from above at the current speed without
	# replaying the scored notes or advancing the judgement clock.
	game.clock = game.notes[2].time - 0.04
	game.position_note(game.notes[2])
	var target_y: float = game.notes[2].bar.position.y
	var frozen: float = game.clock
	game.pause_game()
	game.begin_resume()
	check(game.notes[2].bar.get_rect().end.y <= 0,"Resume starts offscreen")
	for frame in 168: game._process(1.0/60.0)
	game._process(0.08)
	check(game.board.get_node("Beam0").modulate.a<0.01,"Old input beam fades during count-in")
	check(absf(game.notes[2].bar.position.y - target_y + distance)<0.01,"Count-in follows 5x travel speed")
	check(game.clock==frozen and game.counts==[1,0,0,0,1] and game.active.size()==1,"No scoring or song progress during count-in")
	game.pause_game()
	game.begin_resume()
	check(game.notes[2].bar.get_rect().end.y <= 0,"Re-pausing restarts the approach")
	game._process(3.01)
	check(game.state==game.PLAY and is_equal_approx(game.notes[2].bar.position.y,target_y),"Restore exact note position at resume")
	game.clock = game.notes[2].time
	game.set_lane(0,true)
	check(game.counts==[2,0,0,0,1] and game.active.is_empty(),"Pending tap can be hit exactly once after resuming")
	game.data = {"title":"Pause", "bpm":120,"charts":["","","","0"],"holds":[[],[],[],[[0,0,96]]]}
	game.start()
	game.lead_in = 1
	game.clock = 0
	game.spawn(game.notes[0])
	game.cursor = 1
	game.set_lane(0,true)
	game.clock = 0.84
	game.position_note(game.notes[0])
	var length_before: float = game.notes[0].body.size.y
	game.pause_game()
	game.begin_resume()
	check(game.notes[0].bar.get_rect().end.y<=0,"Held note starts above the highway")
	game._process(1.0)
	check(game.state == game.COUNTDOWN and game.clock == 0.84,"Countdown freezes gameplay")
	game._process(1.88)
	check(absf(game.notes[0].bar.get_rect().end.y-game.travel_distance+distance)<0.01,"Held note approaches the line")
	check(is_equal_approx(game.notes[0].body.size.y,length_before),"Count-in preserves remaining hold length")
	game._process(0.13)
	check(is_equal_approx(game.notes[0].bar.get_rect().end.y,game.travel_distance),"Held note arrives at resume")
	game.lead_in = 0
	game.music.play()
	game.clock = 1.01
	game._process(0.01)
	check(game.counts == [0,0,0,0,1],"No free hold completion after pause")
	game.music.stop()
	check(game.preview.bus == &"Preview" and game.spectrum != null,"Preview analyzer connected")
	game.music.stream = null
	game.preview.stream = null
	game.prefs_dirty = false
	game.queue_free()
	await create_timer(0.45).timeout
