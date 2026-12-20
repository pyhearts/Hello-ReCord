extends SceneTree

const Clock = preload("res://core/audio_clock.gd")
const Store = preload("res://song_store.gd")
const Analysis = preload("res://ui/audio_analysis.gd")
var failures := 0

func _initialize():
	_run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func _run():
	var timer := Clock.new()
	timer.reset(500000,0,104300)
	for n in 360:
		var t := 20000 + n * 5556
		var jitter := 5000 if n % 2 else -5000
		timer.observe(500000+t,(t+jitter)/1e6,0)
		if n > 180:
			check(absi(timer.at_us(500000+t) - (t-104300)) < 100,"Clock smoothing")
	timer.reset(3000000,3.75,10000,0.5)
	check(timer.at_us(3010000)==3750000,"Reset and playback rate")
	var pcm := PackedVector2Array()
	pcm.resize(2048)
	pcm[609] = Vector2.ONE
	check(absf(Analysis._refine(pcm,48000,0,12,0.05)-12.688)<0.001,"Sample onset")
	var chart := {"title":"Timing","bpm":120.0,"offset_ms":1000.2,"charts":["","","","[0A]--1"],"holds":[[],[],[],[[0,4,48]]]}
	var old := Store.revision(chart,3)
	var offsets := {Vector2i(0,4):-300,Vector2i(0,0):100}
	var legacy: Dictionary = chart.duplicate(true)
	legacy.timing_us = [[],[],[],[[0,0,100],[0,4,-300]]]
	legacy = JSON.parse_string(JSON.stringify(legacy))
	var key := Store.revision(legacy,3)
	Store.upgrade(legacy)
	var migrated: Dictionary = JSON.parse_string(Store._serialize(legacy))
	check(Store.valid(migrated) and Store.revision(migrated,3)==key,"Preserve legacy record key with fine shifts")
	check(Store.shifts(migrated,3)==offsets and Store.holds(migrated,3)=={Vector2i(0,4):48},"Migrate shifts and FX holds")
	migrated.editor_snap[3] = 64
	check(Store.revision(migrated,3)==key,"Manual SNAP does not change score key")
	Store.encode(chart,3,Store.decode(chart,3),Store.holds(chart,3),offsets)
	check(Store.valid(chart) and Store.revision(chart,3)!=old,"Chart revision includes fine timing")
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(chart))
	check(Store.valid(parsed) and Store.shifts(parsed,3)==offsets,"Timing JSON round trip")
	Store.encode(chart,3,Store.decode(chart,3),Store.holds(chart,3),{Vector2i(0,0):6000})
	check(not Store.valid(chart),"Reject excessive shift")
	Store.encode(chart,3,Store.decode(chart,3),Store.holds(chart,3),{})
	check(Store.revision(chart,3)==old,"Unchanged legacy revision")
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	game.prefs_dirty = false
	game.data = parsed
	game.level = 3
	game.offset_ms = 0.1
	game.visual_ms = -0.2
	game.lane_mode = 0
	game.auto = false
	game.start()
	game.music.stop()
	game.lead_in = 0
	game.audio_done = false
	game.clock = 1.035
	game.audio_clock.reset(500000,0.0,0)
	for note in game.notes:
		game.spawn(note)
		game.cursor += 1
	check(game.notes[0].lane==4 and absf(game.notes[0].time-1.0)<0.000001,"Offsets reorder a chord")
	game.set_lane(4,true,1500000)
	game.set_lane(0,true,1500400)
	check(game.counts[0]==1 and game.run.events[2][0]==game.run.events[3][0],"Historical event and result share one time")
	check(absf(game.run.events[3][4])<0.000001,"35 ms render delay does not affect a tap")
	game.clock = 1.55
	game.set_lane(4,false,1999000)
	check(game.counts[0]==2 and game.run.events[4][0]==game.run.events[5][0],"Historical hold release")
	game.preview.stream=null
	game.music.stream=null
	game.queue_free()
	await process_frame
	print("Timing test failures: ",failures)
	quit(int(failures>0))
