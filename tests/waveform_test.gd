# Run with godot --headless --script res://tests/waveform_test.gd
extends SceneTree

const Detector = preload("res://core/onset_detector.gd")
var failures := 0

func check(ok: bool, message: String):
	if not ok:
		push_error(message)
		failures += 1

func _initialize():
	_run.call_deferred()

func test_detection():
	var detector := Detector.new()
	var rms := PackedFloat32Array()
	var hits := [400,650,900,1025,1150,1275,1600]
	# Quieter attacks under sustained bass. Opposite stereo phase must not
	# cancel the signal. The bass release at 1900 ms isn't a new note.
	for b in 500:
		var frames := PackedVector2Array()
		var sum := 0.0
		for i in 192:
			var t := (192*b+i)/48000.0
			var v := 0.6*sin(TAU*55*(t-0.1)) if t>0.1 and t<1.9 else 0.0
			for hit in hits:
				var dt: float = t-hit/1000.0
				if dt>=0 and dt<0.063: v += 0.2*sin(TAU*640*dt)*exp(-30*dt)
			frames.append(Vector2(v,-v))
			sum += v*v
		rms.append(sqrt(sum/192))
		detector.push(frames,0,192,sum)
	var data := detector.finish(rms)
	check(detector.instruments.size()==rms.size(),"Layers use the same clock as the mix")
	var steady := detector.instruments[75]
	check(steady.y>0.3 and steady.x<0.02 and steady.z<0.05,"Sustained bass stays separate")
	check(detector.instruments[103].x>steady.x+0.08,"Simultaneous quieter melody survives")
	hits.push_front(100)
	check(data.bins.size()==hits.size(),"Each attack once, no sustained or release triggers")
	for i in mini(data.bins.size(),hits.size()):
		check(absi(data.bins[i]*4-hits[i])<=8,"Timing of attack %d ms" % hits[i])
		check(data.strengths[i]>0 and data.strengths[i]<=1,"Normalized strength")
	var silent := Detector.new()
	var zeros := PackedVector2Array()
	zeros.resize(192)
	for i in 3: silent.push(zeros,0,192,0.0)
	check(silent.finish(PackedFloat32Array([0,0,0])).bins.is_empty(),"Short silence")
	check(silent.instruments.size()==3 and silent.instruments[2]==Vector3.ZERO,"Short silent tail")

func test_layers():
	var detector := Detector.new()
	var rms := PackedFloat32Array()
	var noise := RandomNumberGenerator.new()
	noise.seed = 17
	for b in 251:
		var frames := PackedVector2Array()
		var power := 0.0
		for i in 192:
			var t := (192*b+i)/48000.0
			var v := 0.45*sin(TAU*440.0*t) if t<0.45 else 0.0
			if t>=0.65 and t<0.68: v = noise.randf_range(-0.8,0.8)
			frames.append(Vector2(v,v))
			power += v*v
		detector.push(frames,0,192,power)
		rms.append(sqrt(power/192))
	detector.finish(rms)
	var melody := detector.instruments[60]
	var hit := detector.instruments[164]
	check(melody.x>0.3 and melody.y<0.02 and melody.z<0.04,"Sustained melody")
	check(hit.z>0.25 and hit.z>hit.x+hit.y,"Short broadband drum hit")
	check(detector.instruments[150]==Vector3.ZERO,"No energy before the drum")

func _run():
	test_detection()
	test_layers()
	var editor = preload("res://ui/chart_editor.tscn").instantiate()
	root.add_child(editor)
	editor.open([],0,0)
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 24000
	var bytes := PackedByteArray()
	bytes.resize(48000)
	stream.data = bytes
	editor.player.stream = stream
	editor.audition.stream = stream
	editor.metadata.bpm_changes = [{"tick":48,"bpm":180}]
	editor.get_node("Offset").text = "100"
	editor.set_grid(16)
	var tl = editor.timeline
	var levels := PackedFloat32Array()
	levels.resize(500)
	levels.fill(0.4)
	tl.set_waveform({"peaks":levels,"rms":levels,"peak":0.4,
		"attacks":{"bins":PackedInt32Array([100,160]),"strengths":PackedFloat32Array([0.4,1])}})
	editor.seek(0.4)
	var group = tl.get_node("Window/Onsets")
	check(group.visible and group.get_child_count()==2,"Both markers visible")
	editor._zoom(0.5)
	var mark = group.get_child(1)
	var pos := Vector2(group.position.x+6,mark.position.y+1)
	var expected: float = tl.origin-editor.tempo.tick_at(0.64)*tl.scale_y
	check(absf(pos.y-expected)<0.001,"Unsnapped position after offset, tempo change and zoom")
	check(tl._get_tooltip(pos).contains("+40.0 ms"),"Time relative to nearest SNAP")
	var click := InputEventMouseButton.new()
	click.position = pos
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	tl._gui_input(click)
	check(is_equal_approx(editor.play_time,0.64) and editor.audition.playing,"Seek and scrub at actual attack")
	await create_timer(0.30).timeout
	editor.get_node("Onsets").pressed.emit()
	check(group.get_child(0).get_meta("seconds")==0.64 and not mark.visible,"Strong filter")
	editor.get_node("Onsets").pressed.emit()
	check(not group.visible and not tl.wave.get_shader_parameter("emphasis"),"Plain waveform")
	editor.get_node("Onsets").pressed.emit()
	editor.get_node("Wave").pressed.emit()
	editor.get_node("Wave").pressed.emit()
	check(not group.visible and not tl._marker_at(pos),"Off disables marker interaction")
	editor.get_node("Onsets").pressed.emit()
	check(group.visible and not editor.dirty,"Re-enable markers without changing chart")
	var layers := PackedVector3Array()
	layers.resize(500)
	for i in range(100,120): layers[i] = Vector3(0.8,0,0)
	for i in range(160,180): layers[i] = Vector3(0,0.7,0.9)
	tl.set_waveform({"peaks":levels,"rms":levels,"peak":0.4,"layers":layers,
		"attacks":{"bins":PackedInt32Array([100,160]),"strengths":PackedFloat32Array([0.4,1])}})
	editor.seek(0.4)
	check(tl.wave.get_shader_parameter("view")==4 and group.get_child(1).visible,"Default split")
	var texture = tl.wave.get_shader_parameter("layers")
	for i in 4:
		editor.get_node("WaveViews").get_child(i).pressed.emit()
		check(tl.wave.get_shader_parameter("view")==i,"Select waveform %d" % i)
		check(group.get_child(1).visible==(i==0),"Solo onset filtering")
		check(group.get_child(0).get_meta("seconds")== (0.4 if i<2 else 0.64),"Solo onset timing")
		check(tl.wave.get_shader_parameter("layers")==texture,"Switch without reanalysis")
	editor.get_node("WaveViews/Drums").pressed.emit()
	check(tl.wave.get_shader_parameter("view")==4 and not editor.dirty,"Click again to compare")
	tl.set_waveform({})
	check(tl.wave.get_shader_parameter("layers")==null,"Release separated texture")
	check(not group.visible and tl.onset_bins.is_empty(),"Clear old song markers")
	editor._close()
	editor.queue_free()
	await create_timer(0.65).timeout
	print("Waveform test failures: ",failures)
	quit(int(failures>0))
