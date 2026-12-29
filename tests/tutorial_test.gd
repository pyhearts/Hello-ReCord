extends SceneTree

const Store = preload("res://song_store.gd")
var failures := 0
var game

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func _initialize():
	_run.call_deferred()

func step(at: float):
	game._process(at-game.clock)

func key(code: Key):
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._input(event)

func click(rect: Rect2):
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = rect.get_center()
	event.pressed = true
	game._input(event)

func menu_lesson(mouse: bool):
	var guide = game.selection_guide
	var id: String = game.last_id
	var start := game.get_node("Menu/Start") as Control
	if mouse: click(start.get_global_rect())
	else: key(KEY_ENTER)
	check(guide.visible and game.state==game.MENU and guide.stage==guide.PICK,"Start on actual menu")
	key(KEY_ENTER)
	game.prefs_dirty = false
	game._process(15.0)
	check(guide.stage==guide.PICK,"Wrong key and elapsed time cannot skip the prompt")
	for i in guide.SHORTCUTS.size():
		check(guide.stage==i and guide.visible,"Interactive step %d" % i)
		if mouse: click(guide.target)
		else: key(guide.SHORTCUTS[i])
		match i:
			guide.PICK: check(game.catalog[game.track].id!=id and game.level==1,"Move to HARD example")
			guide.DIFFICULTY: check(game.level==0,"Choose NORMAL")
			guide.SPEED: check(game.get_node("Menu/Speed").text=="2.4×","Try speed")
			guide.OPTIONS: check(game.settings.visible,"Actual key bindings visible")
			guide.KEYS: check(not game.settings.visible,"Settings closed")
			guide.RETURN: check(game.catalog[game.track].id==id,"Return to lesson")
	check(not guide.visible and game.state==game.PLAY,"Enter plays the lesson")
	check(game.preferred_level==0 and game.speed==2.5 and game.last_id==id,"Preferences unchanged")

func begin(from_menu := false):
	if not from_menu: game.start()
	game.music.stop()
	game.audio_done = true
	game.input_time.enabled = false
	game.lead_in = 0
	game.clock = game.run_first
	game.prefs_dirty = false

func lesson(mouse: bool):
	var kind := "mouse" if mouse else "keyboard"
	game.settings.mouse_fx.button_pressed = mouse
	game.settings.close()
	game.track = 0
	game.select_track()
	game._stop_analysis()
	check(game.catalog.filter(func(song): return song.chart.has("tutorial")).size()==1,"Exactly one visible tutorial")
	check(game.data.get("tutorial") == kind and game.level == 3, "Tutorial selected by default order")
	check(game.data.title == ("튜토리얼 · 마우스 FX" if mouse else "튜토리얼"), "Tutorial title")
	check(game.deck.get_node("Cover").texture != Store.DEFAULT_COVER, "Tutorial artwork")
	check(game.get_node("Menu/Controls").text.contains("MOUSE")==mouse, "Menu shows effective controls")
	menu_lesson(mouse)
	begin(true)
	check(game.end_clock > 58 and game.end_clock < 60 and game.music.stream.get_length() < 60, "Short lesson")
	check(game.guide.step==0 and game.guide.get_node("Title").text=="첫 번째 키","Start directly with the first key")
	check(is_equal_approx(game.notes[0].time-game.run_first,1.5),"Skip the empty intro")
	check(is_equal_approx(game._menu_duration(game.music.stream.get_length()),game.end_clock-game.run_first),"Displayed duration excludes intro")
	step(game.run_first+0.3)
	check(game.notes[0].has("bar") and game.get_node("Game/Right/Time").text.begins_with("0:00"),"First note appears immediately")
	check(game.notes.size()==18,"Two practices and one review per lane")
	for i in 18:
		var n: Dictionary = game.notes[i]
		check(n.lane==(i>>1 if i<12 else i-12), "Lane order")
		check((n.end > n.time)==(i<12 and i%2==1),"Second attempt is a hold")
		if i>0: check(n.tick-game.notes[i-1].tick==(576 if i<=12 else 384),"Practice spacing")
	check(game.run.mouse_fx == mouse and game.run.mode == 0 and game.run.speed == 1.1, "Lesson overrides")
	check(game.guide.visible and not game.health.visible and not game.timing.visible, "Guide and key labels unobstructed")
	var sections := {}
	for note in game.notes:
		step(note.time)
		sections[game.guide.step] = true
		var move: bool = mouse and note.lane >= 4
		var text: String = "마우스" if move else game.settings.label(note.lane)
		check(note.bar.get_node("GuideKey").text == text, "Falling note shows binding")
		check(game.guide.get_node("Cue/Key").text == text and game.guide.ready_now, "Cue at judgement")
		if move:
			var event := InputEventMouseMotion.new()
			event.relative = Vector2(0,1)
			game.fx_warp_target = Vector2.INF
			game.clock_tick_us = Time.get_ticks_usec()
			game._input(event)
		else:
			game.set_lane(note.lane,true)
		if note.end > note.time:
			step(note.time+0.2)
			check(note.has("grade"),"Hold entered")
			step(note.end+0.001)
		if not move: game.set_lane(note.lane,false)
	check(sections.size()==7, "Six keys then review")
	check(game.counts[0]==game.notes.size(), "All notes playable including holds")
	check(game.run.valid_for(game.notes,game.end_clock), "Replay validation")
	# Suppress writes to the local scoreboard.
	game.practice = true
	step(game.end_clock+0.1)
	check(game.state==game.RESULT and game.get_node("PauseMenu/Card/Header").text=="연습 완료","Completion")
	game.menu()
	game._stop_analysis()
	check(game.settings.mouse_fx.button_pressed == mouse and game.speed==2.5 and game.lane_mode==1,"Preferences preserved")
	begin()
	while game.state == game.PLAY and game.clock < 60:
		if game.clock + 0.1 >= game.end_clock: game.practice = true
		game._process(0.1)
	check(game.clock>=50 and game.state==game.RESULT and game.stats.hp==100 and game.counts[4]==game.notes.size(),"No failure on all misses")
	game.menu()
	game._stop_analysis()
	check(not game.guide.visible and game.health.visible and game.get_node("Game/Highway/Cover").visible,"Ordinary HUD restored")
	check(game.timing.visible == (game.timing.opacity > 0), "Timing indicator restored")

func _run():
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._stop_analysis()
	game.auto = false
	game.settings.speed.value = 25
	game.settings.get_node("Display/Layout").select(1)
	game.settings.offset.value = 0
	game.settings.visual.value = 0
	game.preferred_level = 0
	lesson(false)
	lesson(true)
	game.settings.mouse_fx.button_pressed = false
	game.settings.close()
	check(game.data.get("tutorial")=="keyboard","Setting switches the selected tutorial immediately")
	game.get_node("Menu/Search").text = "튜토리얼"
	game._filter(game.last_id)
	key(KEY_ENTER)
	key(KEY_DOWN)
	key(KEY_ESCAPE)
	check(game.catalog.size()==1 and game.data.tutorial=="keyboard" and game.state==game.MENU,"Cancel restores search result")
	key(KEY_ENTER)
	key(KEY_DOWN)
	key(KEY_LEFT)
	key(KEY_MINUS)
	key(KEY_F2)
	key(KEY_TAB)
	check(game.state==game.PLAY and not game.settings.visible and game.tutorial=="keyboard","Skip from settings plays the selected tutorial")
	game.menu()
	game.get_node("Menu/Search").text = ""
	game._filter(game.last_id)
	game._stop_analysis()
	game.data = {"title":"Regular", "bpm":120, "chart_version":2, "charts":[[],[],[],[[96,0,96,0],[192,4,192,0]]]}
	begin()
	step(1.0)
	check(game.run.speed==2.5 and game.run.mode==1 and not game.run.mouse_fx, "Regular controls restored")
	check(not game.notes[0].bar.has_node("GuideKey"), "Pooled notes lose tutorial labels")
	step(1.4)
	check(game.stats.hp==90, "Regular HP restored")
	game.queue_free()
	await create_timer(0.3).timeout
	print("Tutorial test failures: ",failures)
	quit(int(failures>0))
