# Run with godot --headless --script res://tests/auto_chart_test.gd
extends SceneTree

const Generator = preload("res://core/chart_generator.gd")
const Tempo = preload("res://core/tempo_map.gd")
const Store = preload("res://song_store.gd")
var failures := 0

func _initialize():
	_run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func key(code: Key, ctrl := false, shift := false):
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	event.pressed = true
	root.push_input(event,true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event,true)

func tones() -> AudioStreamWAV:
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = 24000
	var pcm := PackedByteArray()
	pcm.resize(8*audio.mix_rate*2)
	var frequencies := [220.0,293.66,392.0,523.25,65.41,440.0]
	for i in frequencies.size():
		var start := roundi((i+0.25)*audio.mix_rate)
		for j in int(audio.mix_rate*0.75):
			var t := float(j)/audio.mix_rate
			var gain := minf(1.0,minf(t,0.75-t)*100)
			pcm.encode_s16((start+j)*2, roundi(20000*gain*sin(TAU*frequencies[i]*t)))
	audio.data = pcm
	return audio

func on_grid(tick: int) -> bool:
	for div in Generator.DIVISIONS:
		if tick % (192/div) == 0: return true
	return false

func test_full_detection():
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 24000
	var pcm := PackedByteArray()
	pcm.resize(2*stream.mix_rate)
	for i in range(12000):
		var time := float(i)/stream.mix_rate
		var sample := 0.0
		for frequency in [261.63,329.63,392.0,493.88]:
			sample += sin(TAU*frequency*time)
		pcm.encode_s16(2*(i+6000),roundi(6000*sample*minf(1.0,minf(time,0.5-time)*100)))
	stream.data = pcm
	var job := Generator.new()
	check(job.begin(stream)==OK,"Start polyphonic analysis")
	var audio: Dictionary = job.thread.wait_to_finish()
	var map := Tempo.new(120,0.25)
	var chord := Generator.generate(audio,map,100,true,false)
	for lane in 4:
		check(chord.get(Vector2i(0,lane),-1)==0,"Detect simultaneous tone %d" % lane)
	test_percentages(audio,map)
	var pair := Generator.generate(audio,map,50,true,false)
	check(pair.size()==2 and pair.keys()[0].y / 2 != pair.keys()[1].y / 2,"Reduce a chord across both hands")
	var frames := PackedVector4Array()
	frames.resize(96)
	for tick in [0,6,12,16,24,32,48,72]:
		frames[tick] = Vector4(1,1,60,0)
	var sample_data := {"frames":frames,"length":1.0,"period":1.0/96,"peak":1.0}
	var all := Generator.generate(sample_data,Tempo.new(120,0),100,false,false)
	check(all.size()==8,"Keep distinct fast attacks inside the old 85 ms limit")
	var strong := Generator.generate(sample_data,Tempo.new(120,0),25,false,false)
	check(strong.keys()[0].x==0 and strong.keys()[1].x==48,"Prefer main beats at low density")

func test_percentages(data: Dictionary, map: Tempo):
	var plan := Generator.build(data,map,true,false)
	var previous := {}
	for percent in range(1,101):
		var notes := Generator.select(plan,percent)
		check(notes.size() == maxi(1,roundi(plan.notes.size()*percent/100.0)), "Percentage count")
		for k in previous:
			check(notes.get(k,-1)==previous[k],"Keep original lane, tick and tail")
		var diff := 0
		for k in notes: diff += 1 if k.y<2 else -1
		check(absi(diff)<=2,"Balanced at %d%%" % percent)
		previous = notes
	check(previous == plan.notes,"100% restores the full chart")

func check_intervals(notes: Dictionary, tempo: Tempo, length: float):
	var last := -1
	var fx_tick := -1
	var hold_end := -1
	for key in notes:
		check(key.x >= last and key.x > hold_end, "No taps or FX during holds")
		check(key.x != fx_tick and (key.y < 4 or key.x != last), "No FX chords")
		check(on_grid(key.x) and on_grid(notes[key]), "Mixed grid alignment")
		check(key.x >= 0 and notes[key] >= key.x and tempo.seconds(notes[key]) < length, "Audio boundaries")
		if key.y >= 4: fx_tick = key.x
		if notes[key] != key.x:
			check(last != key.x, "No chord at hold head")
			hold_end = notes[key]
		last = key.x

func test_mixed():
	var map := Tempo.new(120,0)
	var frames := PackedVector4Array()
	frames.resize(96*24)
	var beats := [0,12,24,36,48,64,80,96,114,132,152,172]
	for bar in 12:
		for tick in beats:
			frames[bar*192 + tick] = Vector4(1,1,45 if bar < 6 else 84,0)
	var data := {"frames":frames,"length":24.0,"period":1.0/96,"peak":1.0}
	var mixed := Generator.generate(data,map,100,false,false)
	test_percentages(data,map)
	check_intervals(mixed,map,24)
	var last := -1
	var run := 0
	var diff := 0
	var pattern := {}
	for key in mixed:
		if not pattern.has(key.x): pattern[key.x] = []
		pattern[key.x].append(key.y)
	for tick in beats: check(pattern.has(tick),"Retain musical position %d" % tick)
	for tick in pattern:
		var lanes: Array = pattern[tick]
		if lanes.size()==2:
			check(lanes[0]/2 != lanes[1]/2, "Split chords across hands")
			last = -1
			continue
		var hand: int = lanes[0]/2
		run = run+1 if last==hand else 1
		last = hand
		diff += 1 if hand==0 else -1
		check(absi(diff)<=2 and run<=2,"Balanced through low and high phrases")
	var saved := {"title":"Mixed","bpm":120,"charts":["","","",""]}
	Store.encode(saved,2,pattern,{}, {})
	var parsed: Dictionary = JSON.parse_string(Store._serialize(saved))
	check(Store.valid(parsed) and Store.decode(parsed,2)==pattern,"Mixed note positions survive saving")

func _run():
	test_mixed()
	test_full_detection()
	var audio := tones()
	var dir := "user://auto_chart_" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir)
	var path := ProjectSettings.globalize_path(dir+"/song.wav")
	check(audio.save_to_wav(path) == OK,"Create audio")
	var chart := {"title":"Tone test","bpm":120,"offset_ms":250,"charts":["0","","","---2"],
		"holds":[[],[],[],[[72,2,144]]],"timing_us":[[],[],[],[[72,2,100]]]}
	var raw := JSON.stringify(chart)
	var file := FileAccess.open(dir+"/chart.json",FileAccess.WRITE)
	file.store_string(raw)
	file.close()
	var entry := {"id":dir.get_file(),"dir":dir,"chart":chart,"hash":raw.sha256_text(),"audio":path,"cover":""}
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game._stop_analysis()
	game.preview.stop()
	game.state = game.EDITOR
	game.get_node("Menu").hide()
	var editor = game.get_node("ChartEditor")
	editor.open([entry],0,3)
	var panel = editor.get_node("AutoChart")
	var original: Array = editor.patterns.duplicate(true)
	key(KEY_A,true)
	check(editor.timeline.selection.size()==1,"Ctrl+A still selects all")
	key(KEY_I,true)
	check(panel.visible and editor.timeline.selection.is_empty(), "Ctrl+A+I opens draft without changing selection")
	while panel.job: await process_frame
	check(panel.candidate.size()>0 and not panel.tails.is_empty(),"Generate notes and sustained tones")
	check_intervals(panel.candidate,editor.tempo,8)
	var first: Dictionary = panel.candidate.duplicate()
	var slider = panel.get_node("Sheet/Amount")
	check(slider.value==100 and first==panel.plan.notes,"SC starts at full density")
	slider.value = 50
	check(panel.candidate.size()==roundi(first.size()*0.5),"Slider updates draft count")
	for k in panel.candidate:
		check(panel.candidate[k]==first.get(k,-1),"Adjusting density keeps exact notes")
	key(KEY_LEFT)
	check(slider.value==49 and panel.get_node("Sheet/Percent").text=="49%","Fine keyboard control")
	key(KEY_RIGHT,false,true)
	check(slider.value==54,"Shift changes density by five points")
	slider.value = 100
	check(panel.candidate==first,"Slider restores original notes")
	check(not editor.dirty and editor.patterns == original and editor.undo_stack.is_empty(),"No edits before applying")
	var features: Dictionary = panel.features
	var melody := Generator.generate(features,editor.tempo,100,true,false)
	for i in 4:
		check(melody.has(Vector2i(i*96,i)),"Ascending pitch follows lanes on beat %d" % i)
	check(melody.size()==6,"Six tones, no notes in silence")
	check(Generator.generate({"frames":PackedVector4Array([Vector4.ZERO]),"period":0.02,"peak":0,"length":2.0},editor.tempo,100,true,true).is_empty(),"Silence yields no notes")
	var changed := Tempo.new(120,0.25,[{"tick":192,"bpm":180}])
	var output := Generator.generate(features,changed,100,true,true)
	check_intervals(output,changed,8)
	check(output.has(Vector2i(480,4)),"Bass accent follows tempo change")
	panel.get_node("Sheet/Long").button_pressed = false
	panel.get_node("Sheet/FX").button_pressed = false
	check(panel.tails.is_empty() and panel.candidate.keys().all(func(k): return k.y<4),"Disable LN and FX")
	key(KEY_DELETE)
	key(KEY_S,true)
	check(editor.patterns == original and not editor.dirty,"Modal blocks editing and saving")
	key(KEY_ESCAPE)
	check(not panel.visible and editor.patterns == original,"Cancel leaves chart intact")
	editor.set_level(0)
	editor.get_node("Generate").pressed.emit()
	check(slider.value==25,"Normal starts at 25%")
	check(panel.get_node("Sheet/FX").disabled and panel.candidate.keys().all(func(k): return k.y<4),"No FX outside SC")
	panel.dismiss()
	editor.set_level(3)
	editor.set_grid(64)
	key(KEY_A,true)
	key(KEY_I)
	check(panel.candidate == first,"Generator ignores manual editor SNAP")
	slider.value = 75
	panel.get_node("Sheet/Density").jump.emit(1.0)
	var draft: Dictionary = panel.candidate.duplicate()
	key(KEY_F5)
	check(game.testing and not editor.visible and game.run_first == 1.0,"Start isolated test at graph position")
	check(Store.count(game.data,3)==draft.size() and Store.shifts(game.data,3).is_empty(),"Test uses only generated notes")
	check(editor.patterns == original and not editor.dirty,"Test does not apply draft")
	key(KEY_ESCAPE)
	check(not game.testing and panel.visible and editor.visible and panel.candidate==draft,"Return to same draft")
	check(slider.value==75,"Playtest preserves percentage")
	check(FileAccess.get_file_as_string(dir+"/chart.json")==raw,"No automatic writes")
	panel.get_node("Sheet/Apply").pressed.emit()
	check(not panel.visible and editor.dirty and editor.undo_stack.size()==1,"Apply as a single edit")
	check(editor.patterns[0]==original[0] and editor.shifts[3].is_empty(),"Only replace active difficulty")
	editor.undo()
	check(editor.patterns==original and editor.endings[3].get(Vector2i(72,2))==144 and editor.shifts[3].get(Vector2i(72,2))==100,"Undo restores holds and offsets")
	editor.redo()
	editor.save()
	var saved = JSON.parse_string(FileAccess.get_file_as_string(dir+"/chart.json"))
	check(Store.valid(saved) and saved.chart_version==2 and Store.count(saved,3)==draft.size(),"Applied draft saves correctly")
	editor._open_generator()
	panel._set_source(true)
	panel._video_result({"error":"Song mismatch"})
	key(KEY_F5)
	panel._apply()
	check(panel.candidate.is_empty() and not game.testing and not editor.dirty,"Mismatch blocks stale preview, test and apply")
	var video := {"match":0.95,"notes":[[24,1,96,0],[48,2,48,0]],"scroll":[{"tick":48,"rate":0.5}]}
	panel._video_result(video)
	key(KEY_F5)
	check(game.testing and game.song_tempo.scroll_rates.size()==2 and not editor.dirty,"Video speed is tested before applying")
	key(KEY_ESCAPE)
	panel._apply()
	check(editor.endings[3].get(Vector2i(24,1))==96 and Store.scroll_changes(editor.chart,3)==video.scroll,"Import hold and speed")
	editor.undo()
	check(editor.patterns[3]==Store.decode(saved,3) and not editor.chart.has("scroll_changes"),"Undo video notes and speed together")
	editor.redo()
	check(Store.scroll_changes(editor.chart,3)==video.scroll and Store.scroll_changes(editor.chart,0).is_empty(),"Redo changes only this level")
	editor._sync_audio()
	editor._open_generator()
	panel.dismiss()
	check(not panel.job and panel.features.is_empty(),"Cancel analysis on demand")
	editor._close()
	game.prefs_dirty = false
	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(dir+"/chart.json")
	DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute("user://backups/"+entry.id+".json")
	print("Auto chart test failures: ",failures)
	quit(int(failures>0))
