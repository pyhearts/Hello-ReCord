extends SceneTree

const Store = preload("res://song_store.gd")
const Tempo = preload("res://core/tempo_map.gd")
const Beats = preload("res://core/beat_estimate.gd")
var failures := 0

func _initialize():
	_run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func test_map():
	var changes := [{"tick":192,"bpm":150,"offset_ms":31.25},{"tick":384,"bpm":120},
		{"tick":576,"bpm":120,"offset_ms":0},{"tick":768,"bpm":120,"offset_ms":-31.25}]
	var map := Tempo.new(120,0.2,changes)
	check(is_equal_approx(map.seconds(192),2.23125),"Apply section offset")
	check(is_equal_approx(map.seconds(384),3.83125),"BPM-only point inherits offset")
	check(is_equal_approx(map.seconds(576),5.8),"Restore original offset")
	check(is_equal_approx(map.seconds(768),7.76875),"Negative offset")
	for i in 3300:
		var tick := i/4.0
		check(absf(map.tick_at(map.seconds(tick))-tick)<0.00001,"Inverse section map")
	check(not Tempo.valid([{"tick":1,"bpm":120,"offset_ms":-50}],120),"No reversal")
	var chart := {"title":"Test","bpm":120,"offset_ms":200,"charts":["0","","",""],"bpm_changes":changes}
	var revision := Store.revision(chart,0)
	Store.upgrade(chart)
	var loaded: Dictionary = JSON.parse_string(Store._serialize(chart))
	check(Store.valid(loaded) and Store.revision(loaded,0)==revision,"Section map round trip")
	loaded.bpm_changes[0].offset_ms = 30
	check(Store.revision(loaded,0)!=revision,"Section offset invalidates old replay")

func test_bpm():
	var bins := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in range(0,2000,125): bins.append(i)
	for i in range(2000,4000,100): bins.append(i)
	weights.resize(bins.size())
	weights.fill(1.0)
	var sections := Beats.sections(bins,weights,16,120)
	check(sections.size()==2 and absf(sections[0].bpm-120)<0.3 and absf(sections[1].bpm-150)<0.3,"Local 120 and 150 BPM")
	check(Beats.section(bins,weights,8,12,120)==150,"A-B estimate")
	check(Beats.section(bins,weights,18,22,120)==0,"No suggestion in silence")

func pointer(tl, tick: float, down: bool, alt: bool):
	var event := InputEventMouseButton.new()
	event.position = Vector2(tl.lanes[0].get_rect().get_center().x,tl.origin-tick*tl.scale_y)
	event.alt_pressed = alt
	event.pressed = down
	event.button_index = MOUSE_BUTTON_LEFT
	tl._gui_input(event)

func shortcut(e,code: Key):
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.ctrl_pressed = true
	e._input(event)

func test_edits(e):
	var tl = e.timeline
	e.set_grid(4)
	pointer(tl,14.25,true,true)
	pointer(tl,14.25,false,true)
	var origin := Vector2i(14,0)
	check(e.shifts[0].get(origin)==2604,"Alt placement bypasses coarse grid with microseconds")
	e.get_node("Free").button_pressed = true
	pointer(tl,31.125,true,false)
	pointer(tl,39.125,false,false)
	check(tl.tail_at(31,0)==39,"Free hold")
	e.get_node("Free").button_pressed = false
	tl.select_region(0,40,0,5)
	shortcut(e,KEY_D)
	check(tl.tail_at(65,0)==73 and e.shifts[0].get(Vector2i(48,0))==2604,"Repeat with tail and shift")
	shortcut(e,KEY_M)
	check(tl.tail_at(65,3)==73 and e.shifts[0].get(Vector2i(48,3))==2604,"Mirror preserves fine shift")
	e.undo()
	e.undo()
	check(not e.patterns[0].has(48) and e.patterns[0].size()==2,"Undo grouped edits")
	check(tl._note_color(0,0)==tl._note_color(24,0) and tl._note_color(12,1)==tl._note_color(16,1),"Lane colors stay constant across beats")
	e._open_studio()
	e.sheet.get_node("Tick").text = "192"
	e.sheet.get_node("SectionOffset").text = "31.25"
	e._add_tempo()
	check(e._apply_studio() and is_equal_approx(e.tempo.seconds(192),2.03125),"Apply section offset in editor")
	e.undo()
	check(is_equal_approx(e.tempo.seconds(192),2.0),"Undo tempo")
	e.redo()
	check(is_equal_approx(e.tempo.seconds(192),2.03125),"Redo tempo")
	var snapshots := []
	e.playtest.connect(func(chart,_level,_first,_last): snapshots.append(chart))
	e._play_snapshot(e.patterns[0],e.endings[0],e.shifts[0],0.0,4.0)
	check(snapshots.size()==1,"Start test with free notes")
	if snapshots.is_empty(): return
	var saved: Dictionary = JSON.parse_string(Store._serialize(snapshots[0]))
	check(saved.bpm_changes[0].offset_ms==31.25 and Store.shifts(saved,0).get(origin)==2604,"Test chart keeps section and note offsets")
	check(Store.holds(saved,0).get(Vector2i(31,0))==39,"Test chart keeps free hold")

func fixture() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 24000
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(24000*4*2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 24000*4:
		var t := float(i)/24000
		var v := sin(TAU*440*t) if t<1 else sin(TAU*110*t) if t<2 else 0.0
		if t>=2 and fmod(t,0.5)<0.04: v = rng.randf_range(-1,1)
		pcm.encode_s16(i*2,roundi(16000*v))
	wave.data = pcm
	return wave

func rms(wave: AudioStreamWAV, start: float) -> float:
	var pcm := wave.data
	var power := 0.0
	for i in 100:
		var value := float(pcm.decode_s16((roundi(start*wave.mix_rate)+i)*2))
		power += value*value
	return sqrt(power/100)

func _run():
	test_map()
	test_bpm()
	var e = preload("res://ui/chart_editor.tscn").instantiate()
	root.add_child(e)
	e.open([],0,0)
	var audio := fixture()
	e.player.stream = audio
	e.entry.audio = "user://tools_test.wav"
	e._sync_audio()
	e._refresh()
	while e.analysis: await process_frame
	check(e.parts.size()==3,"Three audio tracks")
	var pitches: PackedVector2Array = e.timeline.get_node("Window/PitchRoll").pitches
	check(pitches[60].x==69 and pitches[180].y==45,"Pitch A4 and A2")
	for i in 3:
		var time := [0.5,1.5,2.005][i] as float
		var energy := rms(e.parts[i],time)
		for j in 3:
			if i!=j: check(energy>2*rms(e.parts[j],time),"Solo energy for part %d" % i)
		check(absf(e.parts[i].get_length()-audio.get_length())<0.005,"Solo length")
	e.seek(0.5)
	e.toggle_play()
	e.get_node("Solo").button_pressed = true
	check(e.player.playing and e.player.stream==e.parts[0] and e.original_audio()==audio,"Solo with original preserved")
	e.get_node("WaveViews/Bass").pressed.emit()
	check(e.audition.stream==e.parts[1] and e.player.stream==e.parts[1],"Scrub follows solo")
	e.get_node("WaveViews/Split").pressed.emit()
	check(e.player.stream==audio and e.player.playing and not e.get_node("Solo").button_pressed,"Return to mix")
	e.player.stop()
	# A newly selected source can replace the player before the old WAV parts are cleared.
	for stream in [AudioStreamMP3.new(), AudioStreamOggVorbis.new(), audio]:
		e.player.stream = stream
		check(e.original_audio() == stream, "Use selected source for " + stream.get_class())
	e.seek(0.0)
	test_edits(e)
	e.dirty=false
	e._close()
	e.queue_free()
	await create_timer(0.65).timeout
	print("Editor tools failures: ",failures)
	quit(int(failures>0))
