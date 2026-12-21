extends SceneTree

var failures := 0
func _initialize():
	_run.call_deferred()

func check(ok, msg):
	if not ok:
		push_error(msg)
		failures += 1

func _run():
	var game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	for i in game.catalog.size():
		if game.catalog[i].id=="record_afterglow":
			game.track = i
			game.select_track()
			break
	game.data = {"title":"Intro","genre":"TEST","bpm":144,"offset_ms":1500,"charts":["","","","[03]12[03]"]}
	game.level = 3
	game.refresh_settings()
	game.prefs_dirty = false
	check(not game.get_node("Menu/Fx").visible,"SC without FX")
	game.settings.visual.value = 32
	game.settings.offset.value = 15
	game.settings.get_node("Display/History").value = 5
	game._apply_settings()
	var test_config := ConfigFile.new()
	game.settings.persist(test_config)
	check(test_config.get_value("display","Visual")==32,"Visual saved")
	game.prefs_dirty = false
	game._cycle_mode()
	game.start()
	await create_timer(0.7).timeout
	check(game.clock > 0.1,"Real audio clock advanced")
	game.pause_game()
	var frozen: float = game.clock
	await create_timer(0.25).timeout
	check(game.clock==frozen,"Pause freezes audio clock")
	game.begin_resume()
	await create_timer(1.0).timeout
	check(game.state==game.COUNTDOWN and game.music.stream_paused and game.clock==frozen,"Count-in keeps music and judgement frozen")
	await create_timer(2.35).timeout
	check(game.state==game.PLAY and not game.music.stream_paused and game.clock>frozen and game.clock<frozen+1.0,"Continue audio at the paused position")
	await create_timer(6.2).timeout
	check(game.state==game.RESULT and game.score()==1000000,"Real-time autoplay reached results")
	check(game.timing.history.size()==5,"Custom history size")
	game._inspect()
	game.menu()
	game.prefs_dirty = false
	game.open_editor()
	var editor = game.get_node("ChartEditor")
	var deadline := Time.get_ticks_msec()+18000
	while editor.analysis and Time.get_ticks_msec()<deadline: await process_frame
	check(not editor.analysis and not editor.estimate.is_empty(),"Audio analysis completed")
	check(editor.timeline.get_node("Window/Waveform").visible,"Waveform visible")
	print("Transport test failures: ",failures)
	game.queue_free()
	await create_timer(0.65).timeout
	quit(int(failures>0))

